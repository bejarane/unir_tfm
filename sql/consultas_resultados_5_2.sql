-- =====================================================================
-- Consultas para la sección 5.2 (Resultados) del TFM
-- Base: proyecto (PostgreSQL 18 + PostGIS). Esquemas: datos, capas, tabulados.
--
-- Organización del archivo
--   Parte A. Vistas de apoyo (esquema analisis). Se crean una vez; todas las
--            consultas de la parte B las usan. Para incorporarlas al proyecto,
--            pasar la parte A a un parche Liquibase (p. ej. patch_010.sql) y
--            añadir COMMENT ON a cada vista y columna, según la regla del proyecto.
--   Parte B. Consultas de resultados, numeradas Qxx y ordenadas según la
--            estructura de la sección 5.2. Cada una produce una tabla lista
--            para copiar al documento.
--
-- Decisiones que estas consultas asumen (revisar antes de ejecutar)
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


-- NOTA: la parte A (vistas del esquema analisis) está en
-- liquibase/changelog/patches/patch_010.sql; aplicarla con "make migrate".
-- Antes de usar los resultados, completar la descarga con "make python fincas".
--

-- =====================================================================
-- PARTE B. CONSULTAS DE RESULTADOS
-- =====================================================================

-- ---------------------------------------------------------------------
-- 5.2.1 Volumen de datos capturados
-- ---------------------------------------------------------------------

-- Q01. Tabla de volumen por año (una sola tabla de resultados) ----------
WITH bp AS (
    SELECT * FROM datos.boletines_procesados
)
SELECT orden, indicador, a2023, a2024, a2025, total FROM (
    SELECT 1 AS orden, 'Boletines descargados' AS indicador,
           count(*) FILTER (WHERE anho = 2023) AS a2023,
           count(*) FILTER (WHERE anho = 2024) AS a2024,
           count(*) FILTER (WHERE anho = 2025) AS a2025,
           count(*) AS total
    FROM datos.boletines WHERE contenido <> 'ERROR'
    UNION ALL
    SELECT 2, 'Edictos de remate hallados',
           sum(edictos_totales) FILTER (WHERE anho = 2023), sum(edictos_totales) FILTER (WHERE anho = 2024),
           sum(edictos_totales) FILTER (WHERE anho = 2025), sum(edictos_totales) FROM bp
    UNION ALL
    SELECT 3, 'Edictos de vehículos (omitidos)',
           sum(edictos_vehiculos) FILTER (WHERE anho = 2023), sum(edictos_vehiculos) FILTER (WHERE anho = 2024),
           sum(edictos_vehiculos) FILTER (WHERE anho = 2025), sum(edictos_vehiculos) FROM bp
    UNION ALL
    SELECT 4, 'Edictos de terrenos',
           sum(edictos_fincas) FILTER (WHERE anho = 2023), sum(edictos_fincas) FILTER (WHERE anho = 2024),
           sum(edictos_fincas) FILTER (WHERE anho = 2025), sum(edictos_fincas) FROM bp
    UNION ALL
    SELECT 5, 'Edictos sin identificar',
           sum(edictos_sin_identificar) FILTER (WHERE anho = 2023), sum(edictos_sin_identificar) FILTER (WHERE anho = 2024),
           sum(edictos_sin_identificar) FILTER (WHERE anho = 2025), sum(edictos_sin_identificar) FROM bp
    UNION ALL
    SELECT 6, 'Fincas guardadas (filas por publicación)',
           sum(fincas_guardadas) FILTER (WHERE anho = 2023), sum(fincas_guardadas) FILTER (WHERE anho = 2024),
           sum(fincas_guardadas) FILTER (WHERE anho = 2025), sum(fincas_guardadas) FROM bp
    UNION ALL
    SELECT 7, 'Fincas sin matrícula (fallidas)',
           sum(fincas_sin_matricula) FILTER (WHERE anho = 2023), sum(fincas_sin_matricula) FILTER (WHERE anho = 2024),
           sum(fincas_sin_matricula) FILTER (WHERE anho = 2025), sum(fincas_sin_matricula) FROM bp
    UNION ALL
    SELECT 8, 'Publicaciones únicas (matrícula, referencia)',
           count(DISTINCT (matricula, referencia)) FILTER (WHERE anho = 2023),
           count(DISTINCT (matricula, referencia)) FILTER (WHERE anho = 2024),
           count(DISTINCT (matricula, referencia)) FILTER (WHERE anho = 2025),
           count(DISTINCT (matricula, referencia))
    FROM datos.edictos
    UNION ALL
    SELECT 9, 'Procesos de remate (por año de inicio)',
           count(*) FILTER (WHERE extract(year FROM fecha_inicio) = 2023),
           count(*) FILTER (WHERE extract(year FROM fecha_inicio) = 2024),
           count(*) FILTER (WHERE extract(year FROM fecha_inicio) = 2025),
           count(*)
    FROM analisis.procesos
    UNION ALL
    SELECT 10, 'Procesos de ejecución hipotecaria',
           count(*) FILTER (WHERE hipotecaria AND extract(year FROM fecha_inicio) = 2023),
           count(*) FILTER (WHERE hipotecaria AND extract(year FROM fecha_inicio) = 2024),
           count(*) FILTER (WHERE hipotecaria AND extract(year FROM fecha_inicio) = 2025),
           count(*) FILTER (WHERE hipotecaria)
    FROM analisis.procesos
    UNION ALL
    SELECT 11, 'Fincas distintas (partido, matrícula)',
           count(DISTINCT (prov_partido, matricula)) FILTER (WHERE extract(year FROM fecha_inicio) = 2023),
           count(DISTINCT (prov_partido, matricula)) FILTER (WHERE extract(year FROM fecha_inicio) = 2024),
           count(DISTINCT (prov_partido, matricula)) FILTER (WHERE extract(year FROM fecha_inicio) = 2025),
           count(DISTINCT (prov_partido, matricula))
    FROM analisis.procesos
) t
ORDER BY orden;

-- Q02. Periodo observado por año (fechas extremas y números de boletín) -
SELECT anho,
       min(numero_publicacion) AS primer_boletin,
       max(numero_publicacion) AS ultimo_boletin,
       min(fecha_publicacion)  AS primera_fecha,
       max(fecha_publicacion)  AS ultima_fecha,
       count(*)                AS boletines
FROM datos.boletines
WHERE contenido <> 'ERROR'
GROUP BY anho
ORDER BY anho;

-- Q03. Figura: procesos por mes (serie para el gráfico) ----------------
SELECT date_trunc('month', fecha_inicio)::date       AS mes,
       count(*)                                     AS procesos,
       count(*) FILTER (WHERE hipotecaria)          AS hipotecarios
FROM analisis.procesos
GROUP BY 1
ORDER BY 1;


-- ---------------------------------------------------------------------
-- 5.2.2 Calidad de los datos
-- ---------------------------------------------------------------------

-- Q04. Tabla de métricas automáticas (una sola tabla de resultados) ----
WITH
cob AS (   -- cobertura aproximada: boletines con datos / rango de números observado
    SELECT sum(n) AS num, sum(rango) AS den FROM (
        SELECT anho, count(*) AS n, max(numero_publicacion) - min(numero_publicacion) + 1 AS rango
        FROM datos.boletines WHERE contenido <> 'ERROR' GROUP BY anho) x
),
proc AS (
    SELECT sum(fincas_guardadas) AS num,
           sum(fincas_guardadas) + sum(fincas_sin_matricula) + sum(edictos_sin_identificar) AS den
    FROM datos.boletines_procesados
),
comp AS (
    SELECT count(*) AS n,
           count(matricula) AS matricula, count(partido) AS partido, count(area) AS area,
           count(primera_base) AS primera_base, count(moneda) AS moneda,
           count(distrito) AS distrito, count(canton) AS canton, count(expediente) AS expediente,
           count(juzgado) AS juzgado, count(segunda_base) AS segunda_base, count(tercera_base) AS tercera_base
    FROM datos.edictos
),
dup AS (
    SELECT count(*) AS den,
           count(*) - count(DISTINCT (anho, numero_publicacion, referencia, matricula)) AS num
    FROM datos.edictos
),
snit AS (
    SELECT count(*) FILTER (WHERE estado = 'descargada') AS num, count(*) AS den
    FROM datos.fincas_procesadas
),
conc AS (
    SELECT
        count(*) FILTER (WHERE canton_texto = translate(canton, 'ñ', 'n'))       AS canton_ok,
        count(*) FILTER (WHERE canton_texto IS NOT NULL AND canton IS NOT NULL)   AS canton_den,
        count(*) FILTER (WHERE distrito_texto = translate(distrito, 'ñ', 'n'))   AS distrito_ok,
        count(*) FILTER (WHERE distrito_texto IS NOT NULL AND distrito IS NOT NULL) AS distrito_den,
        count(*) FILTER (WHERE abs(area - area_predio) / NULLIF(area_predio, 0) <= 0.10) AS area_ok,
        count(*) FILTER (WHERE area IS NOT NULL AND area_predio IS NOT NULL)      AS area_den
    FROM analisis.procesos_geo
),
reglas AS (
    SELECT
        count(*) AS n,
        count(*) FILTER (WHERE matricula BETWEEN 1 AND 9999999)                          AS r_matricula,
        count(*) FILTER (WHERE expediente ~* '-cj$')                                      AS r_expediente,
        count(*) FILTER (WHERE expediente IS NOT NULL)                                    AS expediente_den,
        count(*) FILTER (WHERE abs(segunda_base - 0.75 * primera_base) <= 0.01 * primera_base
                           AND abs(tercera_base - 0.25 * primera_base) <= 0.01 * primera_base) AS r_bases,
        count(*) FILTER (WHERE primera_base IS NOT NULL AND segunda_base IS NOT NULL
                           AND tercera_base IS NOT NULL)                                  AS bases_den,
        count(*) FILTER (WHERE primera_base IS NOT NULL AND moneda IS NOT NULL)           AS r_moneda,
        count(*) FILTER (WHERE primera_base IS NOT NULL)                                  AS moneda_den,
        count(*) FILTER (WHERE area > 0 AND primera_base > 0)                             AS r_positivos,
        count(*) FILTER (WHERE area IS NOT NULL AND primera_base IS NOT NULL)             AS positivos_den
    FROM datos.edictos
),
metricas (orden, metrica, num, den, umbral) AS (
    SELECT 1,  'Cobertura de boletines (aprox.)', num, den, 99 FROM cob
    UNION ALL SELECT 2, 'Edictos procesables', num, den, 95 FROM proc
    UNION ALL SELECT 3,  'Completitud: matrícula',    matricula,    n, 98 FROM comp
    UNION ALL SELECT 4,  'Completitud: partido',      partido,      n, 98 FROM comp
    UNION ALL SELECT 5,  'Completitud: área',         area,         n, 98 FROM comp
    UNION ALL SELECT 6,  'Completitud: primera base', primera_base, n, 98 FROM comp
    UNION ALL SELECT 7,  'Completitud: moneda',       moneda,       n, 98 FROM comp
    UNION ALL SELECT 8,  'Completitud: distrito',     distrito,     n, 95 FROM comp
    UNION ALL SELECT 9,  'Completitud: cantón',       canton,       n, 95 FROM comp
    UNION ALL SELECT 10, 'Completitud: expediente',   expediente,   n, 95 FROM comp
    UNION ALL SELECT 11, 'Completitud: juzgado',      juzgado,      n, 95 FROM comp
    UNION ALL SELECT 12, 'Completitud: segunda base', segunda_base, n, 95 FROM comp
    UNION ALL SELECT 13, 'Completitud: tercera base', tercera_base, n, 95 FROM comp
    UNION ALL SELECT 14, 'Filas duplicadas (debe ser 0 %)', num, den, NULL FROM dup
    UNION ALL SELECT 15, 'Correspondencia con el catastro', num, den, 90 FROM snit
    UNION ALL SELECT 16, 'Concordancia del cantón', canton_ok, canton_den, 85 FROM conc
    UNION ALL SELECT 17, 'Concordancia del distrito (informativa)', distrito_ok, distrito_den, NULL FROM conc
    UNION ALL SELECT 18, 'Concordancia del área (dif. <= 10 %)', area_ok, area_den, 90 FROM conc
    UNION ALL SELECT 19, 'Regla: formato de matrícula', r_matricula, n, 95 FROM reglas
    UNION ALL SELECT 20, 'Regla: expediente terminado en -cj', r_expediente, expediente_den, 95 FROM reglas
    UNION ALL SELECT 21, 'Regla: bases 100 / 75 / 25 %', r_bases, bases_den, 95 FROM reglas
    UNION ALL SELECT 22, 'Regla: moneda identificada', r_moneda, moneda_den, 95 FROM reglas
    UNION ALL SELECT 23, 'Regla: área y base positivas', r_positivos, positivos_den, 95 FROM reglas
)
SELECT orden, metrica, num AS numerador, den AS denominador,
       round(100.0 * num / NULLIF(den, 0), 1) AS porcentaje,
       umbral,
       CASE WHEN umbral IS NULL THEN NULL
            ELSE 100.0 * num / NULLIF(den, 0) >= umbral END AS cumple
FROM metricas
ORDER BY orden;

-- Q05. Atípicos de precio por m2 (regla d): fuera de 3 desviaciones del log
WITH base AS (
    SELECT id_proceso, moneda, ln(precio_m2) AS lp
    FROM analisis.procesos_geo
    WHERE precio_m2 > 0 AND moneda IS NOT NULL
),
est AS (
    SELECT moneda, avg(lp) AS media, stddev_samp(lp) AS de FROM base GROUP BY moneda
)
SELECT b.moneda,
       count(*)                                                      AS procesos,
       count(*) FILTER (WHERE abs(b.lp - e.media) > 3 * e.de)         AS atipicos,
       round(100.0 * count(*) FILTER (WHERE abs(b.lp - e.media) > 3 * e.de) / count(*), 2) AS pct_atipicos
FROM base b JOIN est e USING (moneda)
GROUP BY b.moneda;

-- Q06. Fincas no encontradas en el SNIT por causa probable --------------
-- Heurística: busca "filial" o "-f-" en los 2.500 caracteres del boletín
-- previos a la referencia del edicto. Puede alcanzar texto del edicto
-- anterior; revisar a mano una muestra de los clasificados.
WITH nf AS (
    SELECT DISTINCT ON (fp.matricula, fp.referencia)
           fp.matricula, fp.referencia, fp.estado, b.contenido
    FROM datos.fincas_procesadas fp
    JOIN datos.edictos e   ON e.matricula = fp.matricula AND e.referencia = fp.referencia
    JOIN datos.boletines b ON b.anho = e.anho AND b.numero_publicacion = e.numero_publicacion
    WHERE fp.estado IN ('no_encontrada', 'sin_provincia')
    ORDER BY fp.matricula, fp.referencia, e.anho, e.numero_publicacion
),
clas AS (
    SELECT estado,
           CASE
             WHEN estado = 'sin_provincia' THEN 'sin provincia de partido'
             WHEN strpos(contenido, referencia::text) > 0
              AND substring(contenido FROM greatest(strpos(contenido, referencia::text) - 2500, 1) FOR 2500)
                  ~* '(filial|-f-)' THEN 'probable filial sin polígono'
             ELSE 'otra causa (extracción o edicto)'
           END AS causa
    FROM nf
)
SELECT causa, count(*) AS fincas,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS porcentaje
FROM clas
GROUP BY causa
ORDER BY fincas DESC;

-- Q07. Pesos de los estratos para la muestra de validación --------------
WITH edicto AS (
    SELECT referencia, count(DISTINCT matricula) AS fincas_edicto
    FROM datos.edictos GROUP BY referencia
)
SELECT CASE WHEN fincas_edicto = 1 THEN 'una finca' ELSE 'varias fincas' END AS estrato,
       sum(fincas_edicto) AS fincas,
       round(100.0 * sum(fincas_edicto) / sum(sum(fincas_edicto)) OVER (), 1) AS peso_pct
FROM edicto
GROUP BY 1;

-- Q08. Selección de la muestra estratificada (40 + 40 fincas) -----------
-- Ejecutar primero setseed en la MISMA sesión para que la muestra sea
-- reproducible, y guardar el resultado (exportar a CSV) antes de revisar.
SELECT setseed(0.2026);

WITH pub AS (   -- una publicación por (matrícula, referencia): la primera
    SELECT DISTINCT ON (e.matricula, e.referencia)
           e.*, b.fecha_publicacion
    FROM datos.edictos e
    JOIN datos.boletines b ON b.anho = e.anho AND b.numero_publicacion = e.numero_publicacion
    ORDER BY e.matricula, e.referencia, e.anho, e.numero_publicacion
),
estr AS (
    SELECT p.*,
           CASE WHEN count(*) OVER (PARTITION BY p.referencia) = 1
                THEN 'una finca' ELSE 'varias fincas' END AS estrato
    FROM pub p
),
azar AS (
    SELECT e.*, row_number() OVER (PARTITION BY estrato ORDER BY random()) AS orden
    FROM estr e
)
SELECT estrato, orden, anho, numero_publicacion, fecha_publicacion, referencia, matricula,
       partido, provincia, canton, distrito, area, primera_base, segunda_base, tercera_base,
       moneda, expediente, juzgado, hipotecaria,
       NULL::text AS revision_matricula, NULL::text AS revision_partido, NULL::text AS revision_area,
       NULL::text AS revision_bases, NULL::text AS revision_moneda, NULL::text AS revision_ubicacion,
       NULL::text AS revision_expediente, NULL::text AS revision_juzgado, NULL::text AS revision_hipotecaria
FROM azar
WHERE orden <= 40
ORDER BY estrato, orden;

-- Q09. Selección de 10 boletines para medir la sensibilidad de detección -
SELECT setseed(0.2026);

SELECT b.anho, b.numero_publicacion, b.fecha_publicacion,
       bp.edictos_fincas, bp.fincas_guardadas, bp.fincas_sin_matricula,
       NULL::int AS fincas_contadas_a_mano
FROM datos.boletines b
JOIN datos.boletines_procesados bp USING (anho, numero_publicacion)
WHERE b.contenido <> 'ERROR'
ORDER BY random()
LIMIT 10;


-- ---------------------------------------------------------------------
-- 5.2.3 Distribución territorial y temporal
-- ---------------------------------------------------------------------

-- Q10. Tabla por provincia con total nacional ---------------------------
SELECT COALESCE(provincia, 'Costa Rica')                       AS provincia,
       sum(procesos)                                           AS procesos,
       sum(procesos_hip_res)                                   AS procesos_hip_res,
       round(sum(ocupadas))                                    AS viviendas_ocupadas,
       round(sum(viviendas_propias))                           AS viviendas_propias,
       round(1000.0 * sum(procesos) / NULLIF(sum(ocupadas) * max(anhos), 0), 3)                  AS tasa_total,
       round(1000.0 * sum(procesos_hip_res) / NULLIF(sum(viviendas_propias) * max(anhos), 0), 3) AS tasa_hip_res
FROM analisis.tasas_distrito
WHERE tiene_inec
GROUP BY GROUPING SETS ((provincia), ())
ORDER BY (provincia IS NULL), tasa_total DESC;

-- Q11. Diez cantones con mayor tasa total -------------------------------
SELECT provincia, canton,
       sum(procesos) AS procesos,
       round(sum(ocupadas)) AS viviendas_ocupadas,
       round(1000.0 * sum(procesos) / NULLIF(sum(ocupadas) * max(anhos), 0), 3) AS tasa_total,
       round(1000.0 * sum(procesos_hip_res) / NULLIF(sum(viviendas_propias) * max(anhos), 0), 3) AS tasa_hip_res
FROM analisis.tasas_distrito
WHERE tiene_inec
GROUP BY provincia, canton
ORDER BY tasa_total DESC
LIMIT 10;

-- Q12. Procesos que quedaron fuera del análisis territorial y por qué ---
SELECT CASE
         WHEN pg.cod_distrito IS NULL THEN 'sin predio en el SNIT o sin consultar'
         WHEN NOT i.tiene_inec        THEN 'distrito sin datos del INEC'
         WHEN NOT i.tiene_ids         THEN 'distrito sin IDS'
         ELSE 'incluido'
       END AS situacion,
       count(*) AS procesos,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS porcentaje
FROM analisis.procesos_geo pg
LEFT JOIN analisis.indicadores_distrito i ON i.codigo = pg.cod_distrito
GROUP BY 1
ORDER BY procesos DESC;

-- Q13. Figura: serie trimestral nacional y por provincia ---------------
SELECT date_trunc('quarter', fecha_inicio)::date AS trimestre,
       count(*)                                             AS costa_rica,
       count(*) FILTER (WHERE provincia_nombre = 'san jose')   AS san_jose,
       count(*) FILTER (WHERE provincia_nombre = 'alajuela')   AS alajuela,
       count(*) FILTER (WHERE provincia_nombre = 'cartago')    AS cartago,
       count(*) FILTER (WHERE provincia_nombre = 'heredia')    AS heredia,
       count(*) FILTER (WHERE provincia_nombre = 'guanacaste') AS guanacaste,
       count(*) FILTER (WHERE provincia_nombre = 'puntarenas') AS puntarenas,
       count(*) FILTER (WHERE provincia_nombre = 'limon')      AS limon,
       count(*) FILTER (WHERE cod_distrito IS NULL)            AS sin_ubicacion
FROM analisis.procesos_geo
GROUP BY 1
ORDER BY 1;

-- Q14. Tabla: categoría de uso según condición hipotecaria -------------
SELECT COALESCE(categoria_uso, 'Total')                          AS categoria_uso,
       count(*) FILTER (WHERE hipotecaria)                      AS hipotecarios,
       count(*) FILTER (WHERE NOT hipotecaria)                  AS no_hipotecarios,
       count(*)                                                 AS total,
       round(100.0 * count(*) FILTER (WHERE hipotecaria)
             / NULLIF(sum(count(*) FILTER (WHERE hipotecaria)) OVER () / 2, 0), 1) AS pct_de_los_hipotecarios
FROM analisis.procesos_geo
GROUP BY GROUPING SETS ((categoria_uso), ())
ORDER BY (categoria_uso IS NULL), total DESC;
-- Nota: el divisor "/ 2" compensa que la ventana suma también la fila Total.

-- Q15. Tabla: precio base por m2 y razón con el valor de Hacienda -------
SELECT COALESCE(categoria_uso, 'Todas') AS categoria_uso,
       moneda,
       count(*)                                                             AS procesos,
       round(percentile_cont(0.25) WITHIN GROUP (ORDER BY precio_m2)::numeric, 0) AS precio_m2_p25,
       round(percentile_cont(0.50) WITHIN GROUP (ORDER BY precio_m2)::numeric, 0) AS precio_m2_mediana,
       round(percentile_cont(0.75) WITHIN GROUP (ORDER BY precio_m2)::numeric, 0) AS precio_m2_p75,
       count(razon_base_hacienda)                                           AS con_valor_hacienda,
       round(percentile_cont(0.50) WITHIN GROUP (ORDER BY razon_base_hacienda)::numeric, 2) AS razon_mediana
FROM analisis.procesos_geo
WHERE precio_m2 > 0 AND moneda IS NOT NULL
GROUP BY GROUPING SETS ((categoria_uso, moneda), (moneda))
ORDER BY moneda, (categoria_uso IS NULL), procesos DESC;


-- ---------------------------------------------------------------------
-- 5.2.4 y 5.2.5 Insumos para Python (autocorrelación y modelos)
-- ---------------------------------------------------------------------

-- Q16. Capa distrital para geopandas (tasas + indicadores + geometría) --
-- Uso en Python: geopandas.read_postgis(Q16, conexion, geom_col='geometria')
SELECT t.*, d.geometria
FROM analisis.tasas_distrito t
JOIN capas.distritos d ON d.codigo = t.codigo;

-- Q17. Indicadores cantonales ponderados (modelos a escala cantonal) ----
-- Ponderación: viviendas ocupadas para indicadores de hogares/viviendas,
-- población total para indicadores de personas (aproximación: el INEC
-- publica porcentajes, no la población de 15 años y más por distrito).
SELECT provincia, canton,
       (min(codigo) / 100)                                                  AS cod_canton,
       sum(procesos)                                                        AS procesos,
       sum(procesos_hip_res)                                                AS procesos_hip_res,
       sum(ocupadas)                                                        AS ocupadas,
       sum(viviendas_propias)                                               AS viviendas_propias,
       1000.0 * sum(procesos) / NULLIF(sum(ocupadas) * max(anhos), 0)        AS tasa_total,
       1000.0 * sum(procesos_hip_res) / NULLIF(sum(viviendas_propias) * max(anhos), 0) AS tasa_hip_res,
       sum(porcentaje_hogares_carencia_bienes * ocupadas) / NULLIF(sum(ocupadas), 0)       AS pct_carencia_bienes,
       sum(porcentaje_carencia_conocimiento * ocupadas) / NULLIF(sum(ocupadas), 0)         AS pct_carencia_conocimiento,
       sum(porcentaje_de_viviendas_propias * ocupadas) / NULLIF(sum(ocupadas), 0)          AS pct_viviendas_propias,
       100.0 * sum(desocupadas) / NULLIF(sum(viviendas_individuales_total), 0)             AS pct_viviendas_desocupadas,
       sum(tasa_desempleo * poblacion_total) / NULLIF(sum(poblacion_total), 0)             AS tasa_desempleo,
       sum(poblacion_total) / NULLIF(sum(area_km2), 0)                                     AS densidad
FROM analisis.tasas_distrito
WHERE tiene_inec
GROUP BY provincia, canton;

-- Q18. Panel cantonal con el ICN (tasa anual por cantón y edición) ------
WITH anual AS (
    SELECT (pg.cod_distrito / 100)                 AS pc,
           extract(year FROM pg.fecha_inicio)::int AS anho,
           count(*)                                AS procesos
    FROM analisis.procesos_geo pg
    WHERE pg.cod_distrito IS NOT NULL
    GROUP BY 1, 2
),
viv AS (
    SELECT (codigo / 100) AS pc, sum(ocupadas) AS ocupadas
    FROM analisis.indicadores_distrito WHERE tiene_inec GROUP BY 1
)
SELECT i.*, a.procesos, v.ocupadas,
       1000.0 * COALESCE(a.procesos, 0) / NULLIF(v.ocupadas, 0) AS tasa_anual_sin_anualizar
FROM tabulados.icn_cantones i
JOIN viv v ON v.pc = i.pc
LEFT JOIN anual a ON a.pc = i.pc AND a.anho = i.ano_icn
WHERE i.ano_icn BETWEEN 2023 AND 2025;
-- Nota: 2023 es un año parcial; anualizar con la fracción observada (Q02)
-- antes de estimar, o usar efectos fijos por año, que absorben esa diferencia.
