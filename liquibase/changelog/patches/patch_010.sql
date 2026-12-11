--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-010-vistas-analisis
-- Vistas de apoyo para los resultados (sección 5.2) del TFM. Las consultas que las
-- usan están en sql/consultas_resultados_5_2.sql.
--
-- Decisiones que asumen estas vistas
--   1. Unidad de análisis: proceso = (provincia de partido, matrícula,
--      expediente), fechado en su primera publicación. Si falta el
--      expediente se usa la referencia como respaldo ('sin-exp-<referencia>').
--   2. Predio único por finca (regla PROVISIONAL): se prefiere zona_1 y,
--      dentro de ella, el predio de mayor área.
--   3. Distrito: punto interior del predio dentro de capas.distritos.
--   4. Valor del suelo: promedio ponderado por área de intersección; se
--      descartan intersecciones de 1 m2 o menos (bordes compartidos).
--   5. Tipología: la de la zona con mayor área de intersección, ignorando
--      zonas sin tipo_de_uso. Residencial = VC, VM, VE, AP.
--   6. Tasa: procesos por 1.000 viviendas ocupadas (INEC 2022) por año; la
--      residencial-hipotecaria usa viviendas propias como denominador.
--   7. Las bases en USD no se convierten (falta la serie de tipo de cambio
--      del BCCR); los precios se reportan por moneda.
-- =====================================================================


-- =====================================================================
-- PARTE A. VISTAS DE APOYO
-- =====================================================================

CREATE SCHEMA IF NOT EXISTS analisis;

-- A1. Publicaciones de fincas con su fecha y su resultado en el SNIT ----
CREATE OR REPLACE VIEW analisis.publicaciones AS
SELECT
    e.id,
    e.anho,
    e.numero_publicacion,
    b.fecha_publicacion,
    e.partido,
    e.matricula,
    e.referencia,
    e.expediente,
    COALESCE(e.expediente, 'sin-exp-' || e.referencia::text) AS expediente_clave,
    e.hipotecaria,
    e.area,
    e.primera_base,
    e.segunda_base,
    e.tercera_base,
    e.moneda,
    e.juzgado,
    e.distrito  AS distrito_texto,
    e.canton    AS canton_texto,
    e.provincia AS provincia_texto,
    fp.provincia AS prov_partido,   -- código 1-7 usado en la consulta al SNIT
    fp.estado    AS estado_snit
FROM datos.edictos e
JOIN datos.boletines b
  ON b.anho = e.anho AND b.numero_publicacion = e.numero_publicacion
LEFT JOIN datos.fincas_procesadas fp
  ON fp.matricula = e.matricula AND fp.referencia = e.referencia
WHERE b.contenido <> 'ERROR';


-- A2. Procesos de remate (unidad de análisis) ---------------------------
CREATE OR REPLACE VIEW analisis.procesos AS
SELECT
    md5(concat_ws('|', prov_partido, matricula, expediente_clave)) AS id_proceso,
    prov_partido,
    matricula,
    expediente_clave,
    min(fecha_publicacion)                AS fecha_inicio,
    max(fecha_publicacion)                AS fecha_ultima,
    count(*)                              AS publicaciones,
    count(DISTINCT referencia)            AS referencias,
    bool_or(hipotecaria)                  AS hipotecaria,
    (array_agg(area         ORDER BY fecha_publicacion, id) FILTER (WHERE area IS NOT NULL))[1]         AS area,
    (array_agg(primera_base ORDER BY fecha_publicacion, id) FILTER (WHERE primera_base IS NOT NULL))[1] AS primera_base,
    (array_agg(segunda_base ORDER BY fecha_publicacion, id) FILTER (WHERE segunda_base IS NOT NULL))[1] AS segunda_base,
    (array_agg(tercera_base ORDER BY fecha_publicacion, id) FILTER (WHERE tercera_base IS NOT NULL))[1] AS tercera_base,
    (array_agg(moneda       ORDER BY fecha_publicacion, id) FILTER (WHERE moneda IS NOT NULL))[1]       AS moneda,
    (array_agg(juzgado      ORDER BY fecha_publicacion, id) FILTER (WHERE juzgado IS NOT NULL))[1]      AS juzgado,
    (array_agg(canton_texto ORDER BY fecha_publicacion, id) FILTER (WHERE canton_texto IS NOT NULL))[1] AS canton_texto,
    (array_agg(distrito_texto ORDER BY fecha_publicacion, id) FILTER (WHERE distrito_texto IS NOT NULL))[1] AS distrito_texto,
    (array_agg(estado_snit  ORDER BY fecha_publicacion, id) FILTER (WHERE estado_snit IS NOT NULL))[1]  AS estado_snit
FROM analisis.publicaciones
GROUP BY prov_partido, matricula, expediente_clave;


-- A3. Un predio por finca, con su distrito ------------------------------
CREATE OR REPLACE VIEW analisis.finca_ubicacion AS
WITH predio AS (
    SELECT DISTINCT ON (f.provincia, f.matricula)
        f.provincia AS prov_cod,
        f.matricula,
        f.id        AS id_fila_predio,
        f.zona,
        f.identificador,
        f.geometria,
        f.punto_interior,
        ST_Area(f.geometria) AS area_predio,
        count(*) OVER (PARTITION BY f.provincia, f.matricula) AS n_predios
    FROM datos.fincas f
    ORDER BY f.provincia, f.matricula,
             (f.zona = 'zona_1') DESC,
             ST_Area(f.geometria) DESC
)
SELECT
    p.*,
    d.codigo    AS cod_distrito,
    d.provincia AS provincia_nombre,
    d.canton,
    d.distrito,
    d.region
FROM predio p
LEFT JOIN LATERAL (
    SELECT codigo, provincia, canton, distrito, region
    FROM capas.distritos d
    WHERE ST_Intersects(d.geometria, p.punto_interior)
    LIMIT 1
) d ON true;


-- A4. Valor del suelo ponderado por área y tipología predominante -------
CREATE OR REPLACE VIEW analisis.finca_zona AS
WITH inter AS (
    SELECT
        u.prov_cod,
        u.matricula,
        u.area_predio,
        z.valor,
        NULLIF(btrim(z.tipo_de_uso), '') AS tipo_de_uso,
        ST_Area(ST_Intersection(ST_MakeValid(z.geometria), u.geometria)) AS a
    FROM analisis.finca_ubicacion u
    JOIN capas.zonas_homogeneas_ont z
      ON z.geometria && u.geometria
     AND ST_Intersects(ST_MakeValid(z.geometria), u.geometria)
)
SELECT
    prov_cod,
    matricula,
    sum(valor * a) FILTER (WHERE valor IS NOT NULL)
        / NULLIF(sum(a) FILTER (WHERE valor IS NOT NULL), 0)        AS valor_ponderado,
    sum(a)                                                          AS area_cubierta,
    LEAST(sum(a) / NULLIF(max(area_predio), 0), 1)                  AS cobertura,  -- tope 1 por superposición de zonas
    count(*)                                                        AS n_zonas,
    (array_agg(tipo_de_uso ORDER BY a DESC) FILTER (WHERE tipo_de_uso IS NOT NULL))[1] AS tipologia
FROM inter
WHERE a > 1
GROUP BY prov_cod, matricula;


-- A5. Procesos con ubicación, zona y precio ----------------------------
CREATE OR REPLACE VIEW analisis.procesos_geo AS
SELECT
    p.*,
    u.cod_distrito,
    u.provincia_nombre,
    u.canton,
    u.distrito,
    u.region,
    u.area_predio,
    u.n_predios,
    z.valor_ponderado,
    z.cobertura,
    z.n_zonas,
    z.tipologia,
    CASE
        WHEN u.cod_distrito IS NULL                       THEN 'sin ubicacion'
        WHEN z.prov_cod IS NULL                           THEN 'sin zona'
        WHEN z.tipologia IS NULL                          THEN 'sin tipologia'
        WHEN upper(left(z.tipologia, 2)) IN ('VC','VM','VE','AP') THEN 'residencial'
        WHEN upper(left(z.tipologia, 2)) = 'CO'           THEN 'comercial'
        WHEN upper(left(z.tipologia, 1)) = 'I'
         AND upper(left(z.tipologia, 2)) <> 'IN'          THEN 'industrial'
        ELSE 'otros'
    END AS categoria_uso,
    (upper(left(z.tipologia, 2)) IN ('VC','VM','VE','AP')) AS residencial,
    p.primera_base / NULLIF(p.area, 0)                    AS precio_m2,
    CASE WHEN p.moneda = 'CRC'
         THEN (p.primera_base / NULLIF(p.area, 0)) / NULLIF(z.valor_ponderado, 0)
    END                                                   AS razon_base_hacienda
FROM analisis.procesos p
LEFT JOIN analisis.finca_ubicacion u
  ON u.prov_cod = p.prov_partido AND u.matricula = p.matricula
LEFT JOIN analisis.finca_zona z
  ON z.prov_cod = p.prov_partido AND z.matricula = p.matricula;


-- A6. Indicadores por distrito (INEC 2022 + IDS 2023) -------------------
CREATE OR REPLACE VIEW analisis.indicadores_distrito AS
WITH ids AS (
    SELECT * FROM tabulados.ids_tabla_15 UNION ALL
    SELECT * FROM tabulados.ids_tabla_16 UNION ALL
    SELECT * FROM tabulados.ids_tabla_17 UNION ALL
    SELECT * FROM tabulados.ids_tabla_18 UNION ALL
    SELECT * FROM tabulados.ids_tabla_19 UNION ALL
    SELECT * FROM tabulados.ids_tabla_20
)
SELECT
    d.codigo,
    d.provincia,
    d.canton,
    d.distrito,
    d.region,
    c11.poblacion_total,
    c11.viviendas_individuales_total,
    c11.ocupadas,
    c11.desocupadas,
    100.0 * c11.desocupadas / NULLIF(c11.viviendas_individuales_total, 0)  AS pct_viviendas_desocupadas,
    c12.area_km2,
    c12.densidad_de_poblacion,
    c5.porcentaje_poblacion_ocupada,
    c5.porcentaje_poblacion_desocupada,
    100.0 * c5.porcentaje_poblacion_desocupada
        / NULLIF(c5.porcentaje_poblacion_ocupada + c5.porcentaje_poblacion_desocupada, 0) AS tasa_desempleo,
    c5.porcentaje_poblacion_ocupada_en_sector_primario,
    c7.porcentaje_de_viviendas_propias,
    c11.ocupadas * c7.porcentaje_de_viviendas_propias / 100.0              AS viviendas_propias,
    c7.porcentaje_de_viviendas_en_mal_estado,
    c3.porcentaje_hogares_carencia_bienes,
    c3.porcentaje_de_hogares_con_carencia_de_acceso_al_conocimiento        AS porcentaje_carencia_conocimiento,
    c3.porcentaje_de_hogares_con_al_menos_una_carencia,
    c2.porcentaje_de_poblacion_con_ocupaciones_elementales,
    ids.ids_2023,
    ids.economico AS ids_economico,
    ids.educacion AS ids_educacion,
    (c11.distrito IS NOT NULL) AS tiene_inec,
    (ids.distrito IS NOT NULL) AS tiene_ids
FROM capas.distritos d
LEFT JOIN tabulados.poblacion_vivienda_cuadro_11 c11 USING (provincia, canton, distrito)
LEFT JOIN tabulados.poblacion_vivienda_cuadro_12 c12 USING (provincia, canton, distrito)
LEFT JOIN tabulados.sociales_vivienda_cuadro_5  c5  USING (provincia, canton, distrito)
LEFT JOIN tabulados.sociales_vivienda_cuadro_7  c7  USING (provincia, canton, distrito)
LEFT JOIN tabulados.economicos_cuadro_2         c2  USING (provincia, canton, distrito)
LEFT JOIN tabulados.economicos_cuadro_3         c3  USING (provincia, canton, distrito)
LEFT JOIN ids                                       USING (provincia, canton, distrito);


-- A7. Tasas por distrito (base de mapas, autocorrelación y modelos) ------
CREATE OR REPLACE VIEW analisis.tasas_distrito AS
WITH periodo AS (
    SELECT (max(fecha_publicacion) - min(fecha_publicacion) + 1) / 365.25 AS anhos
    FROM datos.boletines
    WHERE contenido <> 'ERROR'
),
conteo AS (
    SELECT
        cod_distrito,
        count(*)                                               AS procesos,
        count(*) FILTER (WHERE hipotecaria AND residencial)    AS procesos_hip_res
    FROM analisis.procesos_geo
    WHERE cod_distrito IS NOT NULL
    GROUP BY cod_distrito
)
SELECT
    i.*,
    per.anhos,
    COALESCE(c.procesos, 0)        AS procesos,
    COALESCE(c.procesos_hip_res, 0) AS procesos_hip_res,
    1000.0 * COALESCE(c.procesos, 0)        / NULLIF(i.ocupadas * per.anhos, 0)          AS tasa_total,
    1000.0 * COALESCE(c.procesos_hip_res, 0) / NULLIF(i.viviendas_propias * per.anhos, 0) AS tasa_hip_res
FROM analisis.indicadores_distrito i
CROSS JOIN periodo per
LEFT JOIN conteo c ON c.cod_distrito = i.codigo;
--rollback DROP VIEW analisis.tasas_distrito;
--rollback DROP VIEW analisis.indicadores_distrito;
--rollback DROP VIEW analisis.procesos_geo;
--rollback DROP VIEW analisis.finca_zona;
--rollback DROP VIEW analisis.finca_ubicacion;
--rollback DROP VIEW analisis.procesos;
--rollback DROP VIEW analisis.publicaciones;
--rollback DROP SCHEMA analisis;

--changeset emmanuel.rodriguez:patch-010-comentarios-analisis runOnChange:true
COMMENT ON SCHEMA analisis IS 'Vistas para el análisis estadístico de los remates (sección 5.2 del TFM): publicaciones, procesos, ubicación, valor del suelo, indicadores y tasas por distrito. Se calculan al consultarlas; no almacenan datos. Las consultas de resultados están en sql/consultas_resultados_5_2.sql.';

COMMENT ON VIEW analisis.publicaciones IS 'Una fila por finca y publicación de edicto (datos.edictos) con la fecha del boletín y el resultado de la consulta al SNIT. Excluye boletines con ERROR. Base de analisis.procesos. prov_partido queda vacío en las fincas aún no consultadas con make python fincas.';
COMMENT ON COLUMN analisis.publicaciones.id IS 'Identificador interno de la fila.';
COMMENT ON COLUMN analisis.publicaciones.anho IS 'Año del boletín.';
COMMENT ON COLUMN analisis.publicaciones.numero_publicacion IS 'Número del boletín donde apareció el edicto. Con anho referencia datos.boletines.';
COMMENT ON COLUMN analisis.publicaciones.fecha_publicacion IS 'Fecha de publicación. 1970-01-01 en las descargas fallidas.';
COMMENT ON COLUMN analisis.publicaciones.partido IS 'Provincia del partido registral de la matrícula (numeración de la finca). Texto en minúsculas, sin tildes ni eñes.';
COMMENT ON COLUMN analisis.publicaciones.matricula IS 'Número de matrícula (finca) en el Registro, sin la marca de filial ''F'' ni derechos. Única solo dentro de su provincia de partido.';
COMMENT ON COLUMN analisis.publicaciones.referencia IS 'Número de referencia de la publicación del edicto en el boletín. Un mismo edicto suele publicarse dos veces, en boletines distintos, con la misma referencia.';
COMMENT ON COLUMN analisis.publicaciones.expediente IS 'Número de expediente judicial.';
COMMENT ON COLUMN analisis.publicaciones.expediente_clave IS 'Expediente judicial; si el edicto no lo trae, ''sin-exp-<referencia>''.';
COMMENT ON COLUMN analisis.publicaciones.hipotecaria IS 'true si el texto del edicto contiene "ejecución hipotecaria", "ejecución prendaria hipotecaria" o "proceso hipotecario" (sin distinguir mayúsculas ni tildes; las dos primeras también con las palabras pegadas o unidas por "_", "/" o "-"); false si no contiene ninguna. Un false no descarta que el remate sea hipotecario con otra redacción. NULL: fila extraída antes de existir el campo.';
COMMENT ON COLUMN analisis.publicaciones.area IS 'Área declarada en el edicto, en metros cuadrados.';
COMMENT ON COLUMN analisis.publicaciones.primera_base IS 'Precio base del primer remate, en la moneda indicada en moneda.';
COMMENT ON COLUMN analisis.publicaciones.segunda_base IS 'Precio base del segundo remate (si el primero queda desierto), en la misma moneda.';
COMMENT ON COLUMN analisis.publicaciones.tercera_base IS 'Precio base del tercer remate, en la misma moneda.';
COMMENT ON COLUMN analisis.publicaciones.moneda IS 'Moneda de las bases: ''CRC'' colones, ''USD'' dólares; vacía si no se identificó. No sumar ni comparar bases de monedas distintas sin convertir.';
COMMENT ON COLUMN analisis.publicaciones.juzgado IS 'Juzgado que ordena el remate.';
COMMENT ON COLUMN analisis.publicaciones.distrito_texto IS 'Distrito según el texto del edicto (sin tildes ni eñes). Para el análisis usar el distrito obtenido del mapa.';
COMMENT ON COLUMN analisis.publicaciones.canton_texto IS 'Cantón según el texto del edicto (sin tildes ni eñes).';
COMMENT ON COLUMN analisis.publicaciones.provincia_texto IS 'Provincia según el texto del edicto (sin tildes ni eñes).';
COMMENT ON COLUMN analisis.publicaciones.prov_partido IS 'Código de la provincia de partido (1 a 7) usado en la consulta al SNIT. Vacío si la finca no se ha consultado o el edicto no traía provincia.';
COMMENT ON COLUMN analisis.publicaciones.estado_snit IS '''descargada'': hay predios en datos.fincas; ''no_encontrada'': el SNIT no la tiene (p. ej. filiales en pisos altos sin polígono); ''sin_provincia'': no se pudo consultar; ''error'': fallo del servicio.';

COMMENT ON VIEW analisis.procesos IS 'Unidad de análisis: proceso de remate = (provincia de partido, matrícula, expediente), fechado en su primera publicación. Sin expediente se usa la referencia (''sin-exp-<referencia>''). De cada dato se toma el primer valor no vacío por fecha. Mientras haya fincas sin consultar en el SNIT, un proceso puede aparecer partido en dos (con y sin prov_partido) y los conteos salen inflados.';
COMMENT ON COLUMN analisis.procesos.id_proceso IS 'Identificador del proceso: md5 de provincia de partido, matrícula y expediente_clave.';
COMMENT ON COLUMN analisis.procesos.prov_partido IS 'Código de la provincia de partido (1 a 7) usado en la consulta al SNIT. Vacío si la finca no se ha consultado o el edicto no traía provincia.';
COMMENT ON COLUMN analisis.procesos.matricula IS 'Número de matrícula (finca). Única solo dentro de su provincia de partido.';
COMMENT ON COLUMN analisis.procesos.expediente_clave IS 'Expediente judicial; si el edicto no lo trae, ''sin-exp-<referencia>''.';
COMMENT ON COLUMN analisis.procesos.fecha_inicio IS 'Fecha de la primera publicación del proceso.';
COMMENT ON COLUMN analisis.procesos.fecha_ultima IS 'Fecha de la última publicación del proceso.';
COMMENT ON COLUMN analisis.procesos.publicaciones IS 'Número de publicaciones (filas de analisis.publicaciones) del proceso.';
COMMENT ON COLUMN analisis.procesos.referencias IS 'Número de referencias (edictos) distintas del proceso.';
COMMENT ON COLUMN analisis.procesos.hipotecaria IS 'true si alguna publicación del proceso es hipotecaria.';
COMMENT ON COLUMN analisis.procesos.area IS 'Primer valor no vacío, por fecha de publicación, de el área según el edicto, en m2.';
COMMENT ON COLUMN analisis.procesos.primera_base IS 'Primer valor no vacío, por fecha de publicación, de la base del primer remate, en la moneda indicada.';
COMMENT ON COLUMN analisis.procesos.segunda_base IS 'Primer valor no vacío, por fecha de publicación, de la base del segundo remate.';
COMMENT ON COLUMN analisis.procesos.tercera_base IS 'Primer valor no vacío, por fecha de publicación, de la base del tercer remate.';
COMMENT ON COLUMN analisis.procesos.moneda IS 'Primer valor no vacío, por fecha de publicación, de la moneda de las bases (CRC o USD). Las bases en USD no se convierten.';
COMMENT ON COLUMN analisis.procesos.juzgado IS 'Primer valor no vacío, por fecha de publicación, de el juzgado.';
COMMENT ON COLUMN analisis.procesos.canton_texto IS 'Cantón según el texto del edicto (sin tildes ni eñes).';
COMMENT ON COLUMN analisis.procesos.distrito_texto IS 'Distrito según el texto del edicto (sin tildes ni eñes). Para el análisis usar el distrito obtenido del mapa.';
COMMENT ON COLUMN analisis.procesos.estado_snit IS 'Primer valor no vacío, por fecha de publicación, de datos.fincas_procesadas.estado: descargada, no_encontrada, sin_provincia o error.';

COMMENT ON VIEW analisis.finca_ubicacion IS 'Un predio por finca (provincia, matrícula) y el distrito donde cae su punto interior. Regla PROVISIONAL para fincas con varios predios: se prefiere zona_1 y, dentro de ella, el de mayor área. Cruce: (prov_cod, matricula).';
COMMENT ON COLUMN analisis.finca_ubicacion.prov_cod IS 'Código de la provincia de partido (1 a 7). Con matricula identifica la finca.';
COMMENT ON COLUMN analisis.finca_ubicacion.matricula IS 'Número de matrícula (finca). Única solo dentro de su provincia de partido.';
COMMENT ON COLUMN analisis.finca_ubicacion.id_fila_predio IS 'datos.fincas.id del predio elegido.';
COMMENT ON COLUMN analisis.finca_ubicacion.zona IS 'Zona catastral del predio elegido: zona_1 (oficializada) o zona_2 (pendiente).';
COMMENT ON COLUMN analisis.finca_ubicacion.identificador IS 'Código catastral del predio elegido (SNIT).';
COMMENT ON COLUMN analisis.finca_ubicacion.geometria IS 'Polígono del predio elegido (EPSG:8908).';
COMMENT ON COLUMN analisis.finca_ubicacion.punto_interior IS 'Punto dentro del predio elegido, usado para asignar el distrito.';
COMMENT ON COLUMN analisis.finca_ubicacion.area_predio IS 'Área del predio elegido según el catastro, en m2.';
COMMENT ON COLUMN analisis.finca_ubicacion.n_predios IS 'Número de predios que tiene la finca en datos.fincas.';
COMMENT ON COLUMN analisis.finca_ubicacion.cod_distrito IS 'Código del distrito (capas.distritos.codigo) donde cae el punto interior; vacío sin predio.';
COMMENT ON COLUMN analisis.finca_ubicacion.provincia_nombre IS 'Provincia de ubicación según el mapa (minúsculas, sin tildes).';
COMMENT ON COLUMN analisis.finca_ubicacion.canton IS 'Cantón de ubicación según el mapa.';
COMMENT ON COLUMN analisis.finca_ubicacion.distrito IS 'Distrito de ubicación según el mapa.';
COMMENT ON COLUMN analisis.finca_ubicacion.region IS 'Región de planificación de MIDEPLAN.';

COMMENT ON VIEW analisis.finca_zona IS 'Valor del suelo y tipología de cada finca según las zonas homogéneas de la ONT que intersecan su predio (se descartan intersecciones de 1 m2 o menos). Solo fincas con al menos una zona. Cruce: (prov_cod, matricula).';
COMMENT ON COLUMN analisis.finca_zona.prov_cod IS 'Código de la provincia de partido (1 a 7). Con matricula identifica la finca.';
COMMENT ON COLUMN analisis.finca_zona.matricula IS 'Número de matrícula (finca). Única solo dentro de su provincia de partido.';
COMMENT ON COLUMN analisis.finca_zona.valor_ponderado IS 'Valor del suelo de la ONT en colones por m2, promedio ponderado por el área de intersección de cada zona.';
COMMENT ON COLUMN analisis.finca_zona.area_cubierta IS 'Suma de las áreas de intersección con zonas, en m2; puede superar al predio si las zonas se solapan.';
COMMENT ON COLUMN analisis.finca_zona.cobertura IS 'Fracción (0 a 1) del predio cubierta por zonas, con tope en 1.';
COMMENT ON COLUMN analisis.finca_zona.n_zonas IS 'Número de zonas que intersecan el predio.';
COMMENT ON COLUMN analisis.finca_zona.tipologia IS 'tipo_de_uso de la zona con mayor área de intersección, ignorando las que no lo tienen.';

COMMENT ON VIEW analisis.procesos_geo IS 'analisis.procesos con ubicación, zona de valor y precio. Una fila por proceso; los que no tienen predio quedan con las columnas geográficas vacías.';
COMMENT ON COLUMN analisis.procesos_geo.id_proceso IS 'Identificador del proceso: md5 de provincia de partido, matrícula y expediente_clave.';
COMMENT ON COLUMN analisis.procesos_geo.prov_partido IS 'Código de la provincia de partido (1 a 7) usado en la consulta al SNIT. Vacío si la finca no se ha consultado o el edicto no traía provincia.';
COMMENT ON COLUMN analisis.procesos_geo.matricula IS 'Número de matrícula (finca). Única solo dentro de su provincia de partido.';
COMMENT ON COLUMN analisis.procesos_geo.expediente_clave IS 'Expediente judicial; si el edicto no lo trae, ''sin-exp-<referencia>''.';
COMMENT ON COLUMN analisis.procesos_geo.fecha_inicio IS 'Fecha de la primera publicación del proceso.';
COMMENT ON COLUMN analisis.procesos_geo.fecha_ultima IS 'Fecha de la última publicación del proceso.';
COMMENT ON COLUMN analisis.procesos_geo.publicaciones IS 'Número de publicaciones (filas de analisis.publicaciones) del proceso.';
COMMENT ON COLUMN analisis.procesos_geo.referencias IS 'Número de referencias (edictos) distintas del proceso.';
COMMENT ON COLUMN analisis.procesos_geo.hipotecaria IS 'true si alguna publicación del proceso es hipotecaria.';
COMMENT ON COLUMN analisis.procesos_geo.area IS 'Primer valor no vacío, por fecha de publicación, de el área según el edicto, en m2.';
COMMENT ON COLUMN analisis.procesos_geo.primera_base IS 'Primer valor no vacío, por fecha de publicación, de la base del primer remate, en la moneda indicada.';
COMMENT ON COLUMN analisis.procesos_geo.segunda_base IS 'Primer valor no vacío, por fecha de publicación, de la base del segundo remate.';
COMMENT ON COLUMN analisis.procesos_geo.tercera_base IS 'Primer valor no vacío, por fecha de publicación, de la base del tercer remate.';
COMMENT ON COLUMN analisis.procesos_geo.moneda IS 'Primer valor no vacío, por fecha de publicación, de la moneda de las bases (CRC o USD). Las bases en USD no se convierten.';
COMMENT ON COLUMN analisis.procesos_geo.juzgado IS 'Primer valor no vacío, por fecha de publicación, de el juzgado.';
COMMENT ON COLUMN analisis.procesos_geo.canton_texto IS 'Cantón según el texto del edicto (sin tildes ni eñes).';
COMMENT ON COLUMN analisis.procesos_geo.distrito_texto IS 'Distrito según el texto del edicto (sin tildes ni eñes). Para el análisis usar el distrito obtenido del mapa.';
COMMENT ON COLUMN analisis.procesos_geo.estado_snit IS 'Primer valor no vacío, por fecha de publicación, de datos.fincas_procesadas.estado: descargada, no_encontrada, sin_provincia o error.';
COMMENT ON COLUMN analisis.procesos_geo.cod_distrito IS 'Código del distrito (capas.distritos.codigo) donde cae el punto interior; vacío sin predio.';
COMMENT ON COLUMN analisis.procesos_geo.provincia_nombre IS 'Provincia de ubicación según el mapa (minúsculas, sin tildes).';
COMMENT ON COLUMN analisis.procesos_geo.canton IS 'Cantón de ubicación según el mapa.';
COMMENT ON COLUMN analisis.procesos_geo.distrito IS 'Distrito de ubicación según el mapa.';
COMMENT ON COLUMN analisis.procesos_geo.region IS 'Región de planificación de MIDEPLAN.';
COMMENT ON COLUMN analisis.procesos_geo.area_predio IS 'Área del predio elegido según el catastro, en m2.';
COMMENT ON COLUMN analisis.procesos_geo.n_predios IS 'Número de predios que tiene la finca en datos.fincas.';
COMMENT ON COLUMN analisis.procesos_geo.valor_ponderado IS 'Valor del suelo de la ONT en colones por m2, promedio ponderado por el área de intersección de cada zona.';
COMMENT ON COLUMN analisis.procesos_geo.cobertura IS 'Fracción (0 a 1) del predio cubierta por zonas, con tope en 1.';
COMMENT ON COLUMN analisis.procesos_geo.n_zonas IS 'Número de zonas que intersecan el predio.';
COMMENT ON COLUMN analisis.procesos_geo.tipologia IS 'tipo_de_uso de la zona con mayor área de intersección, ignorando las que no lo tienen.';
COMMENT ON COLUMN analisis.procesos_geo.categoria_uso IS 'residencial (VC, VM, VE, AP), comercial (CO), industrial (I), otros, sin tipologia, sin zona o sin ubicacion.';
COMMENT ON COLUMN analisis.procesos_geo.residencial IS 'true si la tipología es VC, VM, VE o AP; vacío si no hay tipología.';
COMMENT ON COLUMN analisis.procesos_geo.precio_m2 IS 'primera_base dividida entre el área del edicto, en la moneda de la base.';
COMMENT ON COLUMN analisis.procesos_geo.razon_base_hacienda IS 'precio_m2 entre valor_ponderado, solo para bases en colones; 1 significa que la base iguala el valor de Hacienda.';

COMMENT ON VIEW analisis.indicadores_distrito IS 'Una fila por distrito de capas.distritos con indicadores del INEC 2022 e IDS 2023 (une ids_tabla_15 a 20). tiene_inec y tiene_ids señalan los distritos sin datos. Cruce: codigo.';
COMMENT ON COLUMN analisis.indicadores_distrito.codigo IS 'Código de distrito: provincia (1 dígito), cantón (2) y distrito (2). Atributo CÓDIGO_DTA del servicio.';
COMMENT ON COLUMN analisis.indicadores_distrito.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN analisis.indicadores_distrito.canton IS 'Nombre del cantón (84 cantones).';
COMMENT ON COLUMN analisis.indicadores_distrito.distrito IS 'Nombre del distrito. Se repite entre cantones: no usarlo solo para cruzar.';
COMMENT ON COLUMN analisis.indicadores_distrito.region IS 'Región de planificación de MIDEPLAN: central, chorotega, brunca, pacifico central, huetar norte, huetar caribe.';
COMMENT ON COLUMN analisis.indicadores_distrito.poblacion_total IS 'Población total del distrito (personas).';
COMMENT ON COLUMN analisis.indicadores_distrito.viviendas_individuales_total IS 'Viviendas individuales (ocupadas más desocupadas). En 20 distritos la fuente publica un valor con decimales.';
COMMENT ON COLUMN analisis.indicadores_distrito.ocupadas IS 'Viviendas individuales ocupadas.';
COMMENT ON COLUMN analisis.indicadores_distrito.desocupadas IS 'Viviendas individuales desocupadas.';
COMMENT ON COLUMN analisis.indicadores_distrito.pct_viviendas_desocupadas IS 'Porcentaje de viviendas individuales desocupadas (0 a 100).';
COMMENT ON COLUMN analisis.indicadores_distrito.area_km2 IS 'Extensión territorial en km2.';
COMMENT ON COLUMN analisis.indicadores_distrito.densidad_de_poblacion IS 'Habitantes por km2.';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_poblacion_ocupada IS 'Porcentaje (0-100). Es la relación porcentual entre la población ocupada de 15 años y más, respecto a la población de 15 años y más.';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_poblacion_desocupada IS 'Porcentaje (0-100). Es la relación porcentual de la población desocupada de 15 años y más, respecto a la población de 15 años y más.';
COMMENT ON COLUMN analisis.indicadores_distrito.tasa_desempleo IS 'Desocupados sobre la fuerza de trabajo (ocupados más desocupados), en porcentaje.';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_poblacion_ocupada_en_sector_primario IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el sector primario (agricultura, silvicultura, caza, pesca).';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_de_viviendas_propias IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas propias, es decir totalmente pagadas o pagándose a plazos, respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN analisis.indicadores_distrito.viviendas_propias IS 'Viviendas propias estimadas: ocupadas por el porcentaje de viviendas propias. Denominador de tasa_hip_res.';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_de_viviendas_en_mal_estado IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas en mal estado (según paredes exteriores, techo y piso), respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_hogares_carencia_bienes IS 'Porcentaje (0-100) de hogares con carencia de acceso a otros bienes y servicios, método NBI.';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_carencia_conocimiento IS 'Porcentaje (0-100) de hogares con carencia de acceso al conocimiento, método de Necesidades Básicas Insatisfechas (NBI).';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_de_hogares_con_al_menos_una_carencia IS 'Porcentaje (0-100). Es la relación porcentual de los hogares con al menos una carencia según el método de Necesidades Básicas Insatisfechas NBI.';
COMMENT ON COLUMN analisis.indicadores_distrito.porcentaje_de_poblacion_con_ocupaciones_elementales IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: ocupaciones elementales.';
COMMENT ON COLUMN analisis.indicadores_distrito.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN analisis.indicadores_distrito.ids_economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN analisis.indicadores_distrito.ids_educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN analisis.indicadores_distrito.tiene_inec IS 'true si el distrito tiene datos del INEC.';
COMMENT ON COLUMN analisis.indicadores_distrito.tiene_ids IS 'true si el distrito tiene IDS por dimensiones.';

COMMENT ON VIEW analisis.tasas_distrito IS 'analisis.indicadores_distrito con el número de procesos y las tasas anuales por 1.000 viviendas. El periodo va de la primera a la última fecha de boletín descargado, así que boletines faltantes o fincas sin consultar en el SNIT subestiman las tasas. Base de mapas, autocorrelación y modelos.';
COMMENT ON COLUMN analisis.tasas_distrito.codigo IS 'Código de distrito: provincia (1 dígito), cantón (2) y distrito (2). Atributo CÓDIGO_DTA del servicio.';
COMMENT ON COLUMN analisis.tasas_distrito.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN analisis.tasas_distrito.canton IS 'Nombre del cantón (84 cantones).';
COMMENT ON COLUMN analisis.tasas_distrito.distrito IS 'Nombre del distrito. Se repite entre cantones: no usarlo solo para cruzar.';
COMMENT ON COLUMN analisis.tasas_distrito.region IS 'Región de planificación de MIDEPLAN: central, chorotega, brunca, pacifico central, huetar norte, huetar caribe.';
COMMENT ON COLUMN analisis.tasas_distrito.poblacion_total IS 'Población total del distrito (personas).';
COMMENT ON COLUMN analisis.tasas_distrito.viviendas_individuales_total IS 'Viviendas individuales (ocupadas más desocupadas). En 20 distritos la fuente publica un valor con decimales.';
COMMENT ON COLUMN analisis.tasas_distrito.ocupadas IS 'Viviendas individuales ocupadas.';
COMMENT ON COLUMN analisis.tasas_distrito.desocupadas IS 'Viviendas individuales desocupadas.';
COMMENT ON COLUMN analisis.tasas_distrito.pct_viviendas_desocupadas IS 'Porcentaje de viviendas individuales desocupadas (0 a 100).';
COMMENT ON COLUMN analisis.tasas_distrito.area_km2 IS 'Extensión territorial en km2.';
COMMENT ON COLUMN analisis.tasas_distrito.densidad_de_poblacion IS 'Habitantes por km2.';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_poblacion_ocupada IS 'Porcentaje (0-100). Es la relación porcentual entre la población ocupada de 15 años y más, respecto a la población de 15 años y más.';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_poblacion_desocupada IS 'Porcentaje (0-100). Es la relación porcentual de la población desocupada de 15 años y más, respecto a la población de 15 años y más.';
COMMENT ON COLUMN analisis.tasas_distrito.tasa_desempleo IS 'Desocupados sobre la fuerza de trabajo (ocupados más desocupados), en porcentaje.';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_poblacion_ocupada_en_sector_primario IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el sector primario (agricultura, silvicultura, caza, pesca).';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_de_viviendas_propias IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas propias, es decir totalmente pagadas o pagándose a plazos, respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN analisis.tasas_distrito.viviendas_propias IS 'Viviendas propias estimadas: ocupadas por el porcentaje de viviendas propias. Denominador de tasa_hip_res.';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_de_viviendas_en_mal_estado IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas en mal estado (según paredes exteriores, techo y piso), respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_hogares_carencia_bienes IS 'Porcentaje (0-100) de hogares con carencia de acceso a otros bienes y servicios, método NBI.';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_carencia_conocimiento IS 'Porcentaje (0-100) de hogares con carencia de acceso al conocimiento, método de Necesidades Básicas Insatisfechas (NBI).';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_de_hogares_con_al_menos_una_carencia IS 'Porcentaje (0-100). Es la relación porcentual de los hogares con al menos una carencia según el método de Necesidades Básicas Insatisfechas NBI.';
COMMENT ON COLUMN analisis.tasas_distrito.porcentaje_de_poblacion_con_ocupaciones_elementales IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: ocupaciones elementales.';
COMMENT ON COLUMN analisis.tasas_distrito.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN analisis.tasas_distrito.ids_economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN analisis.tasas_distrito.ids_educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN analisis.tasas_distrito.tiene_inec IS 'true si el distrito tiene datos del INEC.';
COMMENT ON COLUMN analisis.tasas_distrito.tiene_ids IS 'true si el distrito tiene IDS por dimensiones.';
COMMENT ON COLUMN analisis.tasas_distrito.anhos IS 'Duración del periodo observado en años: primera a última fecha de boletín descargado. Igual en todas las filas.';
COMMENT ON COLUMN analisis.tasas_distrito.procesos IS 'Número de procesos de remate ubicados en el distrito, en todo el periodo.';
COMMENT ON COLUMN analisis.tasas_distrito.procesos_hip_res IS 'Procesos hipotecarios en fincas residenciales del distrito.';
COMMENT ON COLUMN analisis.tasas_distrito.tasa_total IS 'Procesos por 1.000 viviendas ocupadas y por año.';
COMMENT ON COLUMN analisis.tasas_distrito.tasa_hip_res IS 'Procesos hipotecarios residenciales por 1.000 viviendas propias y por año.';
--rollback empty
