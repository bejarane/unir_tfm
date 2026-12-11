--liquibase formatted sql
-- Descripción de todas las tablas y columnas (COMMENT ON). Cada changeset lleva
-- runOnChange:true: al editar un texto, make migrate vuelve a aplicarlo; no hace
-- falta crear otro parche.

--changeset emmanuel.rodriguez:patch-008-comentarios-esquemas runOnChange:true
COMMENT ON SCHEMA datos IS 'Datos propios del proyecto (remates judiciales de fincas en Costa Rica). Flujo: (1) make python download baja boletines judiciales a datos.boletines. (2) make python extract convierte cada boletín en edictos de remate (datos.edictos; lo que falla va a datos.edictos_fallidos y el resumen a datos.boletines_procesados). (3) make python fincas descarga del catastro (SNIT) los predios de las fincas rematadas (datos.fincas; el resultado de cada consulta queda en datos.fincas_procesadas). (4) Los predios se cruzan espacialmente con las capas: capas.distritos para inferir o comprobar provincia, cantón y distrito, y capas.zonas_homogeneas_ont para el valor y uso del suelo (make gdal distritos, make gdal hacienda). (5) Con provincia, cantón y distrito se cruza con los indicadores del esquema tabulados (make python tabulados, make python cargaTabulados) para el análisis estadístico. Los cruces de los pasos 4 y 5 se hacen por consulta: no hay tablas que los materialicen.';
COMMENT ON SCHEMA capas IS 'Capas geográficas externas con las que se cruzan las fincas (EPSG:8908). capas.distritos aporta la ubicación administrativa y el enlace con el esquema tabulados; capas.zonas_homogeneas_ont aporta valor y uso del suelo.';
COMMENT ON SCHEMA tabulados IS 'Indicadores estadísticos oficiales por distrito (INEC 2022, IDS 2023 de MIDEPLAN) y por cantón (ICN 2021-2026 del CPC), para explicar los remates según el territorio de cada finca. Textos en minúsculas y sin tildes, conservan la ñ; en los nombres de columna la ñ es ''nh''. División territorial del IDS 2023. Cruce desde una finca: capas.distritos por punto_interior y de ahí por (provincia, canton, distrito). Nunca cruzar solo por distrito, porque los nombres se repiten.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-datos-boletines runOnChange:true
COMMENT ON TABLE datos.boletines IS 'Boletines Judiciales descargados de Nexus PJ (Poder Judicial). Una fila por boletín (anho, numero_publicacion). Origen de los edictos. Cruce: datos.edictos, datos.edictos_fallidos y datos.boletines_procesados por (anho, numero_publicacion). Un contenido igual a ''ERROR'' marca una descarga fallida (fecha_publicacion 1970-01-01): excluirlo de cualquier análisis.';
COMMENT ON COLUMN datos.boletines.id IS 'Identificador interno de la fila.';
COMMENT ON COLUMN datos.boletines.numero_publicacion IS 'Número del boletín dentro del año. Con anho forma la llave única.';
COMMENT ON COLUMN datos.boletines.anho IS 'Año de publicación del boletín.';
COMMENT ON COLUMN datos.boletines.fecha_publicacion IS 'Fecha de publicación. 1970-01-01 en las descargas fallidas.';
COMMENT ON COLUMN datos.boletines.fecha_captura IS 'Fecha y hora de la descarga.';
COMMENT ON COLUMN datos.boletines.id_publicacion IS 'Identificador del documento en Nexus PJ (idDocument). Vacío si la descarga falló.';
COMMENT ON COLUMN datos.boletines.contenido IS 'Texto completo del boletín, o ''ERROR'' si no se pudo descargar.';
COMMENT ON COLUMN datos.boletines.hash_contenido IS 'SHA-256 en hexadecimal de contenido; lo calcula un disparador.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-datos-edictos runOnChange:true
COMMENT ON TABLE datos.edictos IS 'Fincas en remate extraídas de los boletines con expresiones regulares. Una fila por finca y publicación (un edicto puede rematar varias fincas). ADVERTENCIA: el mismo remate aparece repetido porque cada edicto se publica normalmente dos veces; antes de contar o promediar, dejar una fila por (matricula, referencia), p. ej. SELECT DISTINCT ON (matricula, referencia) * FROM datos.edictos ORDER BY matricula, referencia, anho, numero_publicacion. Cruce con el catastro: JOIN datos.fincas_procesadas p USING (matricula, referencia) JOIN datos.fincas f ON f.provincia = p.provincia AND f.matricula = p.matricula. Cruce con boletines: (anho, numero_publicacion).';
COMMENT ON COLUMN datos.edictos.id IS 'Identificador interno de la fila.';
COMMENT ON COLUMN datos.edictos.numero_publicacion IS 'Número del boletín donde apareció el edicto. Con anho referencia datos.boletines.';
COMMENT ON COLUMN datos.edictos.anho IS 'Año del boletín.';
COMMENT ON COLUMN datos.edictos.partido IS 'Provincia del partido registral de la matrícula (numeración de la finca). Texto en minúsculas, sin tildes ni eñes.';
COMMENT ON COLUMN datos.edictos.matricula IS 'Número de matrícula (finca) en el Registro, sin la marca de filial ''F'' ni derechos. Única solo dentro de su provincia de partido.';
COMMENT ON COLUMN datos.edictos.distrito IS 'Distrito de ubicación según el texto del edicto; minúsculas, sin tildes ni eñes. Puede venir vacío o mal redactado: para estadística preferir el cruce espacial con capas.distritos.';
COMMENT ON COLUMN datos.edictos.canton IS 'Cantón de ubicación según el texto del edicto; minúsculas, sin tildes ni eñes. Misma advertencia que distrito.';
COMMENT ON COLUMN datos.edictos.provincia IS 'Provincia de ubicación según el texto del edicto; minúsculas, sin tildes ni eñes.';
COMMENT ON COLUMN datos.edictos.area IS 'Área declarada en el edicto, en metros cuadrados.';
COMMENT ON COLUMN datos.edictos.primera_base IS 'Precio base del primer remate, en la moneda indicada en moneda.';
COMMENT ON COLUMN datos.edictos.segunda_base IS 'Precio base del segundo remate (si el primero queda desierto), en la misma moneda.';
COMMENT ON COLUMN datos.edictos.tercera_base IS 'Precio base del tercer remate, en la misma moneda.';
COMMENT ON COLUMN datos.edictos.moneda IS 'Moneda de las bases: ''CRC'' colones, ''USD'' dólares; vacía si no se identificó. No sumar ni comparar bases de monedas distintas sin convertir.';
COMMENT ON COLUMN datos.edictos.expediente IS 'Número de expediente judicial.';
COMMENT ON COLUMN datos.edictos.juzgado IS 'Juzgado que ordena el remate.';
COMMENT ON COLUMN datos.edictos.referencia IS 'Número de referencia de la publicación del edicto en el boletín. Un mismo edicto suele publicarse dos veces, en boletines distintos, con la misma referencia.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-datos-edictos-fallidos runOnChange:true
COMMENT ON TABLE datos.edictos_fallidos IS 'Edictos de remate que no se pudieron extraer completos, para revisión manual y mejora del extractor. No usar en estadísticas. Mismas columnas que datos.edictos más motivo y texto. Cruce con boletines: (anho, numero_publicacion).';
COMMENT ON COLUMN datos.edictos_fallidos.id IS 'Identificador interno de la fila.';
COMMENT ON COLUMN datos.edictos_fallidos.numero_publicacion IS 'Número del boletín donde apareció el edicto. Con anho referencia datos.boletines.';
COMMENT ON COLUMN datos.edictos_fallidos.anho IS 'Año del boletín.';
COMMENT ON COLUMN datos.edictos_fallidos.partido IS 'Provincia del partido registral de la matrícula (numeración de la finca). Texto en minúsculas, sin tildes ni eñes.';
COMMENT ON COLUMN datos.edictos_fallidos.matricula IS 'Número de matrícula, si se encontró.';
COMMENT ON COLUMN datos.edictos_fallidos.distrito IS 'Distrito de ubicación según el texto del edicto; minúsculas, sin tildes ni eñes. Puede venir vacío o mal redactado: para estadística preferir el cruce espacial con capas.distritos.';
COMMENT ON COLUMN datos.edictos_fallidos.canton IS 'Cantón de ubicación según el texto del edicto; minúsculas, sin tildes ni eñes. Misma advertencia que distrito.';
COMMENT ON COLUMN datos.edictos_fallidos.provincia IS 'Provincia de ubicación según el texto del edicto; minúsculas, sin tildes ni eñes.';
COMMENT ON COLUMN datos.edictos_fallidos.area IS 'Área declarada en el edicto, en metros cuadrados.';
COMMENT ON COLUMN datos.edictos_fallidos.primera_base IS 'Precio base del primer remate, en la moneda indicada en moneda.';
COMMENT ON COLUMN datos.edictos_fallidos.segunda_base IS 'Precio base del segundo remate (si el primero queda desierto), en la misma moneda.';
COMMENT ON COLUMN datos.edictos_fallidos.tercera_base IS 'Precio base del tercer remate, en la misma moneda.';
COMMENT ON COLUMN datos.edictos_fallidos.moneda IS 'Moneda de las bases: ''CRC'' colones, ''USD'' dólares; vacía si no se identificó. No sumar ni comparar bases de monedas distintas sin convertir.';
COMMENT ON COLUMN datos.edictos_fallidos.expediente IS 'Número de expediente judicial.';
COMMENT ON COLUMN datos.edictos_fallidos.juzgado IS 'Juzgado que ordena el remate.';
COMMENT ON COLUMN datos.edictos_fallidos.referencia IS 'Número de referencia de la publicación del edicto en el boletín. Un mismo edicto suele publicarse dos veces, en boletines distintos, con la misma referencia.';
COMMENT ON COLUMN datos.edictos_fallidos.motivo IS '''sin_identificar'': no se reconoce como terreno ni como vehículo; ''sin_matricula'': es un terreno pero no se halló la matrícula.';
COMMENT ON COLUMN datos.edictos_fallidos.texto IS 'Texto normalizado del edicto o del fragmento de la finca.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-datos-boletines-procesados runOnChange:true
COMMENT ON TABLE datos.boletines_procesados IS 'Control y calidad de la extracción: una fila por boletín procesado (anho, numero_publicacion) con conteos y porcentaje de campos completos. Cruce con datos.boletines por (anho, numero_publicacion).';
COMMENT ON COLUMN datos.boletines_procesados.numero_publicacion IS 'Número del boletín.';
COMMENT ON COLUMN datos.boletines_procesados.anho IS 'Año del boletín.';
COMMENT ON COLUMN datos.boletines_procesados.fecha_proceso IS 'Fecha y hora de la última extracción.';
COMMENT ON COLUMN datos.boletines_procesados.edictos_totales IS 'Edictos de remate hallados en el boletín.';
COMMENT ON COLUMN datos.boletines_procesados.edictos_vehiculos IS 'Edictos de vehículos (se omiten).';
COMMENT ON COLUMN datos.boletines_procesados.edictos_fincas IS 'Edictos de terrenos.';
COMMENT ON COLUMN datos.boletines_procesados.edictos_sin_identificar IS 'Edictos no clasificados.';
COMMENT ON COLUMN datos.boletines_procesados.fincas_guardadas IS 'Filas guardadas en datos.edictos.';
COMMENT ON COLUMN datos.boletines_procesados.fincas_sin_matricula IS 'Fincas sin matrícula, enviadas a datos.edictos_fallidos.';
COMMENT ON COLUMN datos.boletines_procesados.pct_partido IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo partido relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_distrito IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo distrito relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_canton IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo cantón relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_provincia IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo provincia relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_area IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo área relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_primera_base IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo primera base relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_segunda_base IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo segunda base relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_tercera_base IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo tercera base relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_moneda IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo moneda relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_expediente IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo expediente relleno; vacío si no hubo fincas.';
COMMENT ON COLUMN datos.boletines_procesados.pct_juzgado IS 'Porcentaje (0 a 100) de las fincas guardadas con el campo juzgado relleno; vacío si no hubo fincas.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-datos-fincas runOnChange:true
COMMENT ON TABLE datos.fincas IS 'Predios del catastro de las fincas rematadas, descargados del buscador del visor del SNIT. Una fila por predio: una finca puede tener varios (hasta 4 observados), así que agrupar por (provincia, matricula) al contar fincas. Geometrías en EPSG:8908 (CR-SIRGAS / CRTM05, metros). Cruces: (a) edictos: JOIN datos.fincas_procesadas p ON p.provincia = f.provincia AND p.matricula = f.matricula JOIN datos.edictos e ON e.matricula = p.matricula AND e.referencia = p.referencia (quitar publicaciones repetidas). (b) distrito: JOIN capas.distritos d ON ST_Intersects(d.geometria, f.punto_interior); cada predio cae en exactamente un distrito. Es la vía recomendada para obtener provincia, cantón y distrito y luego cruzar con tabulados. (c) valor de zona: JOIN capas.zonas_homogeneas_ont z ON ST_Intersects(z.geometria, f.punto_interior); puede devolver varias zonas porque algunas se solapan. Comprobación: los 5 primeros dígitos de identificador son el código de distrito del catastro y coinciden con capas.distritos.codigo en el 99,7 % de los predios.';
COMMENT ON COLUMN datos.fincas.id IS 'Identificador interno de la fila.';
COMMENT ON COLUMN datos.fincas.provincia IS 'Código de la provincia consultada (partido de la matrícula): 1 San José, 2 Alajuela, 3 Cartago, 4 Heredia, 5 Guanacaste, 6 Puntarenas, 7 Limón.';
COMMENT ON COLUMN datos.fincas.matricula IS 'Número de matrícula (finca). Con provincia identifica la finca; es el mismo de datos.edictos.matricula.';
COMMENT ON COLUMN datos.fincas.zona IS 'Origen catastral del predio. ''zona_1'' (capa catastro_detallado del SNIT): zona catastrada, oficializada por decreto ejecutivo publicado en La Gaceta; la ubicación y medida del mapa se presumen ciertas por ley y solo se impugnan en vía judicial. ''zona_2'' (capa catastro_aldia): zona catastral con levantamiento concluido, pendiente de oficialización o en actualización; el dato es referencial.';
COMMENT ON COLUMN datos.fincas.id_predio IS 'Identificador del elemento en el SNIT: catastro_detallado.N (zona_1) o catastro_aldia.N (zona_2).';
COMMENT ON COLUMN datos.fincas.identificador IS 'Código catastral del predio (campo ''identifica'' del SNIT), 14 caracteres. Estructura deducida, no documentada: provincia (1), cantón (2), distrito (2), finca (7), duplicado (1), horizontal (1).';
COMMENT ON COLUMN datos.fincas.plano IS 'Número de plano catastrado.';
COMMENT ON COLUMN datos.fincas.atributos IS 'Todos los atributos originales del SNIT en JSON. Claves útiles: finca (matrícula con ceros), provincia, canton, distrito, di_zona (código de distrito de 5 dígitos), plano, horizontal (''F'' filial en condominio, ''M'' matriz según el uso registral, ''0'' no aplica), duplicado (''0'' o letra), identifica, shape_area (m2), shape_leng (perímetro en m), bloque, predio. El resto de claves (incons_*, modifica_*, rac, abre, uso, etc.) no tiene documentación disponible.';
COMMENT ON COLUMN datos.fincas.geometria IS 'Polígono del predio (MultiPolygon, EPSG:8908). Área en m2 con ST_Area(geometria).';
COMMENT ON COLUMN datos.fincas.centroide IS 'Centroide de geometria (columna generada). En polígonos cóncavos puede caer fuera del predio.';
COMMENT ON COLUMN datos.fincas.punto_interior IS 'Punto que siempre cae dentro de geometria (columna generada). Usarlo para los cruces punto-en-polígono.';
COMMENT ON COLUMN datos.fincas.fecha_captura IS 'Fecha y hora de la descarga.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-datos-fincas-procesadas runOnChange:true
COMMENT ON TABLE datos.fincas_procesadas IS 'Control de las consultas al SNIT y puente entre edictos y predios. Una fila por (matricula, referencia). Cruce con datos.edictos por (matricula, referencia) y con datos.fincas por (provincia, matricula). Varias referencias pueden apuntar a la misma finca (remates repetidos).';
COMMENT ON COLUMN datos.fincas_procesadas.matricula IS 'Número de matrícula consultada.';
COMMENT ON COLUMN datos.fincas_procesadas.referencia IS 'Referencia del edicto que la pidió (datos.edictos.referencia).';
COMMENT ON COLUMN datos.fincas_procesadas.provincia IS 'Código de provincia usado en la consulta (1 a 7, igual que datos.fincas.provincia). Vacío si el edicto no traía partido ni provincia.';
COMMENT ON COLUMN datos.fincas_procesadas.estado IS '''descargada'': hay predios en datos.fincas; ''no_encontrada'': el SNIT no la tiene (p. ej. filiales en pisos altos sin polígono); ''sin_provincia'': no se pudo consultar; ''error'': fallo del servicio.';
COMMENT ON COLUMN datos.fincas_procesadas.zona IS 'Zonas catastrales en que se hallaron predios: zona_1 (oficializada), zona_2 (pendiente de oficialización) o ambas. Ver datos.fincas.zona.';
COMMENT ON COLUMN datos.fincas_procesadas.predios IS 'Cantidad de predios devueltos.';
COMMENT ON COLUMN datos.fincas_procesadas.error IS 'Mensaje del fallo cuando estado es ''error''.';
COMMENT ON COLUMN datos.fincas_procesadas.fecha_proceso IS 'Fecha y hora de la consulta.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-capas-distritos runOnChange:true
COMMENT ON TABLE capas.distritos IS 'Límite distrital oficial (IGN, División Territorial Administrativa), WFS del SNIT. Un polígono por distrito (494). Nombres en minúsculas y sin tildes; conservan la ñ. Cruces: (a) fincas: ST_Intersects(d.geometria, f.punto_interior) con datos.fincas f. (b) tabulados.ids_tabla_4: codigo = codigo_pcd (490 distritos). (c) demás tablas de distrito (INEC e IDS 15-20): USING (provincia, canton, distrito); el INEC cubre 487 y el IDS 490. (d) tabulados.icn_cantones (cantonal): ON i.canton = d.canton AND i.ano_icn = <año>; también i.pc = d.codigo / 100. Sin datos en tabulados: puente salas (40207), pijije (50405), isla del coco (60110) y cabagra (60310). Para comparar con datos.edictos, que no tiene eñes, usar translate(nombre, ''ñ'', ''n'').';
COMMENT ON COLUMN capas.distritos.codigo IS 'Código de distrito: provincia (1 dígito), cantón (2) y distrito (2). Atributo CÓDIGO_DTA del servicio.';
COMMENT ON COLUMN capas.distritos.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN capas.distritos.canton IS 'Nombre del cantón (84 cantones).';
COMMENT ON COLUMN capas.distritos.distrito IS 'Nombre del distrito. Se repite entre cantones: no usarlo solo para cruzar.';
COMMENT ON COLUMN capas.distritos.region IS 'Región de planificación de MIDEPLAN: central, chorotega, brunca, pacifico central, huetar norte, huetar caribe.';
COMMENT ON COLUMN capas.distritos.geometria IS 'Polígono del distrito (MultiPolygon, EPSG:8908).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-capas-zonas-homogeneas-ont runOnChange:true
COMMENT ON TABLE capas.zonas_homogeneas_ont IS 'Zonas homogéneas de valor del suelo del Órgano de Normalización Técnica (ONT, Ministerio de Hacienda), WFS de Hacienda. Una fila por polígono. Zona homogénea: conjunto de inmuebles con características similares de desarrollo y uso, delimitado sobre el mapa predial municipal. Cruce con datos.fincas: ST_Intersects(z.geometria, f.punto_interior). Hay zonas solapadas y fincas que tocan varias; para ponderar usar ST_Area(ST_Intersection(ST_MakeValid(z.geometria), f.geometria)) como peso (hay algunas geometrías inválidas). No tiene código de distrito: la ubicación se obtiene de capas.distritos.';
COMMENT ON COLUMN capas.zonas_homogeneas_ont.id IS 'Identificador interno de la fila.';
COMMENT ON COLUMN capas.zonas_homogeneas_ont.cod_zonah IS 'Código de la zona según la ONT (p. ej. U01, R01/U01). Categorías: U urbana, R rural, RU pareada, UU mixta. NO es único en el país.';
COMMENT ON COLUMN capas.zonas_homogeneas_ont.nombre_zonah IS 'Nombre de la zona.';
COMMENT ON COLUMN capas.zonas_homogeneas_ont.valor IS 'Valor del suelo de la zona según la ONT, en colones por metro cuadrado.';
COMMENT ON COLUMN capas.zonas_homogeneas_ont.tipo_de_uso IS 'Tipología de uso predominante de la zona: prefijo más un número. VC, VM, VE, CÑ y AP son tipologías del Manual de Valores Base Unitarios por Tipología Constructiva (ONT, 2023; Alcance 187 a La Gaceta 178), donde el número es consecutivo y en general crece con el costo de reposición de la construcción (no con el valor del suelo): VC (VC01 a VC09) vivienda de concreto, uso residencial; VM (VM01 a VM03) vivienda de madera; VE (VE01) vivienda ensamblada; CÑ (CÑ01) cabañas; AP (AP01 a AP06) edificios de apartamentos, residencial vertical o multifamiliar. Los siguientes no están en ese manual: CO (CO01 a CO10) comercio y servicios, el número es la intensidad comercial, 01 la menor; I (I1 a I3) industria (fábricas, bodegas, talleres, parques industriales), el número es la intensidad industrial (los I1 a I3 que menciona el manual son índices de actualización de precios, sin relación); CM (CM01, CM02) e IN (IN01, IN03) por los nombres de sus zonas parecen cementerios e instituciones, sin confirmar. El campo puede venir vacío o nulo.';
COMMENT ON COLUMN capas.zonas_homogeneas_ont.geometria IS 'Polígono de la zona (MultiPolygon, EPSG:8908).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-poblacion-vivienda-cuadro-11 runOnChange:true
COMMENT ON TABLE tabulados.poblacion_vivienda_cuadro_11 IS 'Población por sexo, viviendas individuales por ocupación y promedio de ocupantes. Una fila por distrito. Cruce: USING (provincia, canton, distrito) con capas.distritos y con las demás tablas de distrito del esquema tabulados. Fuente: INEC, estimaciones 2022. 487 distritos (no incluye lagunillas, la victoria ni birrisito, que sí están en el IDS).';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.poblacion_total IS 'Población total del distrito (personas).';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.hombres IS 'Población masculina (personas).';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.mujeres IS 'Población femenina (personas).';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.viviendas_individuales_total IS 'Viviendas individuales (ocupadas más desocupadas). En 20 distritos la fuente publica un valor con decimales.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.ocupadas IS 'Viviendas individuales ocupadas.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.desocupadas IS 'Viviendas individuales desocupadas.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_11.promedio_de_ocupantes IS 'Promedio de ocupantes: población en viviendas individuales ocupadas entre viviendas individuales ocupadas.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-poblacion-vivienda-cuadro-12 runOnChange:true
COMMENT ON TABLE tabulados.poblacion_vivienda_cuadro_12 IS 'Extensión territorial, densidad, crecimiento de población y viviendas, y relación hombre-mujer. Una fila por distrito. Cruce: USING (provincia, canton, distrito) con capas.distritos y con las demás tablas de distrito del esquema tabulados. Fuente: INEC, estimaciones 2022. 487 distritos (no incluye lagunillas, la victoria ni birrisito, que sí están en el IDS).';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.area_km2 IS 'Extensión territorial en km2.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.densidad_de_poblacion IS 'Habitantes por km2.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.tasa_crecimiento_poblacional IS 'Tasa de crecimiento promedio anual de la población, por cien, entre los censos de 2011 y 2022.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.tasa_crecimiento_de_viviendas IS 'Tasa de crecimiento promedio anual de las viviendas, por cien, entre 2011 y 2022.';
COMMENT ON COLUMN tabulados.poblacion_vivienda_cuadro_12.relacion_hombre_mujer IS 'Hombres por cada 100 mujeres.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-sociales-vivienda-cuadro-5 runOnChange:true
COMMENT ON TABLE tabulados.sociales_vivienda_cuadro_5 IS 'Indicadores económicos: condición de actividad y sector de ocupación. Una fila por distrito. Cruce: USING (provincia, canton, distrito) con capas.distritos y con las demás tablas de distrito del esquema tabulados. Fuente: INEC, estimaciones 2022. 487 distritos (no incluye lagunillas, la victoria ni birrisito, que sí están en el IDS).';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.porcentaje_poblacion_ocupada IS 'Porcentaje (0-100). Es la relación porcentual entre la población ocupada de 15 años y más, respecto a la población de 15 años y más.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.porcentaje_poblacion_desocupada IS 'Porcentaje (0-100). Es la relación porcentual de la población desocupada de 15 años y más, respecto a la población de 15 años y más.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.porcentaje_poblacion_fuera_de_la_fuerza_de_trabajo IS 'Porcentaje (0-100). Es la relación porcentual entre la población fuera de la fuerza de trabajo de 15 años y más, respecto a la población de 15 años y más.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.porcentaje_poblacion_ocupada_en_sector_primario IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el sector primario (agricultura, silvicultura, caza, pesca).';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.porcentaje_poblacion_ocupada_en_sector_secundario IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el sector secundario (industria, construcción, minas).';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_5.porcentaje_poblacion_ocupada_en_sector_terciario IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el sector terciario (comercio y servicios).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-sociales-vivienda-cuadro-7 runOnChange:true
COMMENT ON TABLE tabulados.sociales_vivienda_cuadro_7 IS 'Características de las viviendas: tenencia, estado y ocupantes. Una fila por distrito. Cruce: USING (provincia, canton, distrito) con capas.distritos y con las demás tablas de distrito del esquema tabulados. Fuente: INEC, estimaciones 2022. 487 distritos (no incluye lagunillas, la victoria ni birrisito, que sí están en el IDS).';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.total_de_viviendas_individuales_ocupadas IS 'Total de viviendas individuales ocupadas.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.promedio_de_ocupantes_por_vivienda_individual_ocupada IS 'Es la relación entre la cantidad de ocupantes en viviendas individuales ocupadas, respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.porcentaje_de_viviendas_propias IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas propias, es decir totalmente pagadas o pagándose a plazos, respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.porcentaje_de_viviendas_alquiladas IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas alquiladas, respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.porcentaje_de_viviendas_en_buen_estado IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas en buen estado (según paredes exteriores, techo y piso), respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.porcentaje_de_viviendas_en_estado_regular IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas en estado regular (según paredes exteriores, techo y piso), respecto al total de viviendas individuales ocupadas.';
COMMENT ON COLUMN tabulados.sociales_vivienda_cuadro_7.porcentaje_de_viviendas_en_mal_estado IS 'Porcentaje (0-100). Es la relación porcentual entre las viviendas en mal estado (según paredes exteriores, techo y piso), respecto al total de viviendas individuales ocupadas.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-economicos-cuadro-2 runOnChange:true
COMMENT ON TABLE tabulados.economicos_cuadro_2 IS 'Ocupación por grandes grupos ocupacionales (porcentajes que suman cerca de 100). Una fila por distrito. Cruce: USING (provincia, canton, distrito) con capas.distritos y con las demás tablas de distrito del esquema tabulados. Fuente: INEC, estimaciones 2022. 487 distritos (no incluye lagunillas, la victoria ni birrisito, que sí están en el IDS).';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_ocupacion_nivel_directivo IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: nivel directivo público y privado.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_ocupacion_nivel_profesional IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: nivel profesional y científico.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_ocupacion_nivel_tecnico IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: nivel técnico y profesional medio.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_de_poblacion_con_ocupacion_en_apoyo_administrativo IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: apoyo administrativo.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_ocupacion_ventas_servicios IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: ventas en locales y servicios directos.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_ocupacion_agropecuario_pesca IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: agropecuario y pesca calificada.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_ocupacion_produccion_artesanal IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: producción artesanal y otros oficios calificados.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_ocupacion_operacion_maquinaria IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: operación de maquinaria y ensamblaje.';
COMMENT ON COLUMN tabulados.economicos_cuadro_2.porcentaje_de_poblacion_con_ocupaciones_elementales IS 'Porcentaje (0-100) de la población ocupada de 15 años y más en el grupo de ocupación: ocupaciones elementales.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-economicos-cuadro-3 runOnChange:true
COMMENT ON TABLE tabulados.economicos_cuadro_3 IS 'Condiciones de vida: hogares con carencias según Necesidades Básicas Insatisfechas. Una fila por distrito. Cruce: USING (provincia, canton, distrito) con capas.distritos y con las demás tablas de distrito del esquema tabulados. Fuente: INEC, estimaciones 2022. 487 distritos (no incluye lagunillas, la victoria ni birrisito, que sí están en el IDS).';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.porcentaje_de_hogares_con_al_menos_una_carencia IS 'Porcentaje (0-100). Es la relación porcentual de los hogares con al menos una carencia según el método de Necesidades Básicas Insatisfechas NBI.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.porcentaje_de_hogares_con_una_carencia IS 'Porcentaje (0-100). Es la relación porcentual de los hogares con una carencia según el método de Necesidades Básicas Insatisfechas NBI.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.porcentaje_de_hogares_con_dos_o_mas_carencias IS 'Porcentaje (0-100). Es la relación porcentual de los hogares que tienen dos o más carencias según el método de Necesidades Básicas Insatisfechas NBI.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.porcentaje_de_hogares_con_carencia_de_albergue_digno IS 'Porcentaje (0-100). Es la relación porcentual de los hogares que tienen carencia de albergue digno según el método de Necesidades Básicas Insatisfechas NBI.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.porcentaje_de_hogares_con_carencia_de_vida_saludable IS 'Porcentaje (0-100). Es la relación porcentual de los hogares que tienen carencia de vida saludable según el método de Necesidades Básicas Insatisfechas NBI.';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.porcentaje_de_hogares_con_carencia_de_acceso_al_conocimiento IS 'Porcentaje (0-100) de hogares con carencia de acceso al conocimiento, método de Necesidades Básicas Insatisfechas (NBI).';
COMMENT ON COLUMN tabulados.economicos_cuadro_3.porcentaje_hogares_carencia_bienes IS 'Porcentaje (0-100) de hogares con carencia de acceso a otros bienes y servicios, método NBI.';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-ids-tabla-4 runOnChange:true
COMMENT ON TABLE tabulados.ids_tabla_4 IS 'Índice de Desarrollo Social (IDS) 2023 de MIDEPLAN para los 490 distritos del país. Una fila por distrito. Es la única tabla de tabulados con código de distrito. Cruce: codigo_pcd = capas.distritos.codigo, o USING (provincia, canton, distrito). El detalle por dimensiones está en ids_tabla_15 a ids_tabla_20.';
COMMENT ON COLUMN tabulados.ids_tabla_4.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.ids_tabla_4.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.ids_tabla_4.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.ids_tabla_4.codigo_pcd IS 'Código de distrito: provincia (1 dígito), cantón (2) y distrito (2). Igual a capas.distritos.codigo; codigo_pcd / 100 es el código de cantón (icn_cantones.pc).';
COMMENT ON COLUMN tabulados.ids_tabla_4.valor IS 'Índice de Desarrollo Social 2023, de 0 a 100; más es mejor. Para Reventazón (Siquirres) la fuente difiere: 31,62 aquí y 32,33 en ids_tabla_19.';
COMMENT ON COLUMN tabulados.ids_tabla_4.posicion IS 'Posición nacional (1 = mayor IDS).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-ids-tabla-15 runOnChange:true
COMMENT ON TABLE tabulados.ids_tabla_15 IS 'IDS 2023 de MIDEPLAN por dimensiones, distritos de la región Central. Una fila por distrito. Las seis tablas ids_tabla_15 a ids_tabla_20 tienen las mismas columnas y juntas cubren los 490 distritos: unirlas con UNION ALL. Cruce: USING (provincia, canton, distrito) con capas.distritos y las demás tablas de distrito.';
COMMENT ON COLUMN tabulados.ids_tabla_15.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.ids_tabla_15.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.ids_tabla_15.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.ids_tabla_15.salud IS 'Índice de la dimensión Salud (pesa 25,5 % en el IDS). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_15.participa IS 'Índice de la dimensión Participación electoral (pesa 15,9 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_15.seguridad IS 'Índice de la dimensión Seguridad (pesa 6,5 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_15.educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_15.economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_15.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_15.quintil IS 'Quintil nacional del IDS: ''i'' (menor desarrollo) a ''v'' (mayor desarrollo).';
COMMENT ON COLUMN tabulados.ids_tabla_15.posicion_nacional IS 'Posición del distrito entre los 490 del país (1 = mayor IDS).';
COMMENT ON COLUMN tabulados.ids_tabla_15.posicion_regional IS 'Posición del distrito dentro de su región (1 = mayor IDS).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-ids-tabla-16 runOnChange:true
COMMENT ON TABLE tabulados.ids_tabla_16 IS 'IDS 2023 de MIDEPLAN por dimensiones, distritos de la región Pacífico Central. Una fila por distrito. Las seis tablas ids_tabla_15 a ids_tabla_20 tienen las mismas columnas y juntas cubren los 490 distritos: unirlas con UNION ALL. Cruce: USING (provincia, canton, distrito) con capas.distritos y las demás tablas de distrito.';
COMMENT ON COLUMN tabulados.ids_tabla_16.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.ids_tabla_16.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.ids_tabla_16.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.ids_tabla_16.salud IS 'Índice de la dimensión Salud (pesa 25,5 % en el IDS). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_16.participa IS 'Índice de la dimensión Participación electoral (pesa 15,9 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_16.seguridad IS 'Índice de la dimensión Seguridad (pesa 6,5 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_16.educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_16.economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_16.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_16.quintil IS 'Quintil nacional del IDS: ''i'' (menor desarrollo) a ''v'' (mayor desarrollo).';
COMMENT ON COLUMN tabulados.ids_tabla_16.posicion_nacional IS 'Posición del distrito entre los 490 del país (1 = mayor IDS).';
COMMENT ON COLUMN tabulados.ids_tabla_16.posicion_regional IS 'Posición del distrito dentro de su región (1 = mayor IDS).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-ids-tabla-17 runOnChange:true
COMMENT ON TABLE tabulados.ids_tabla_17 IS 'IDS 2023 de MIDEPLAN por dimensiones, distritos de la región Chorotega. Una fila por distrito. Las seis tablas ids_tabla_15 a ids_tabla_20 tienen las mismas columnas y juntas cubren los 490 distritos: unirlas con UNION ALL. Cruce: USING (provincia, canton, distrito) con capas.distritos y las demás tablas de distrito.';
COMMENT ON COLUMN tabulados.ids_tabla_17.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.ids_tabla_17.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.ids_tabla_17.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.ids_tabla_17.salud IS 'Índice de la dimensión Salud (pesa 25,5 % en el IDS). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_17.participa IS 'Índice de la dimensión Participación electoral (pesa 15,9 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_17.seguridad IS 'Índice de la dimensión Seguridad (pesa 6,5 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_17.educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_17.economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_17.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_17.quintil IS 'Quintil nacional del IDS: ''i'' (menor desarrollo) a ''v'' (mayor desarrollo).';
COMMENT ON COLUMN tabulados.ids_tabla_17.posicion_nacional IS 'Posición del distrito entre los 490 del país (1 = mayor IDS).';
COMMENT ON COLUMN tabulados.ids_tabla_17.posicion_regional IS 'Posición del distrito dentro de su región (1 = mayor IDS).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-ids-tabla-18 runOnChange:true
COMMENT ON TABLE tabulados.ids_tabla_18 IS 'IDS 2023 de MIDEPLAN por dimensiones, distritos de la región Brunca. Una fila por distrito. Las seis tablas ids_tabla_15 a ids_tabla_20 tienen las mismas columnas y juntas cubren los 490 distritos: unirlas con UNION ALL. Cruce: USING (provincia, canton, distrito) con capas.distritos y las demás tablas de distrito.';
COMMENT ON COLUMN tabulados.ids_tabla_18.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.ids_tabla_18.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.ids_tabla_18.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.ids_tabla_18.salud IS 'Índice de la dimensión Salud (pesa 25,5 % en el IDS). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_18.participa IS 'Índice de la dimensión Participación electoral (pesa 15,9 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_18.seguridad IS 'Índice de la dimensión Seguridad (pesa 6,5 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_18.educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_18.economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_18.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_18.quintil IS 'Quintil nacional del IDS: ''i'' (menor desarrollo) a ''v'' (mayor desarrollo).';
COMMENT ON COLUMN tabulados.ids_tabla_18.posicion_nacional IS 'Posición del distrito entre los 490 del país (1 = mayor IDS).';
COMMENT ON COLUMN tabulados.ids_tabla_18.posicion_regional IS 'Posición del distrito dentro de su región (1 = mayor IDS).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-ids-tabla-19 runOnChange:true
COMMENT ON TABLE tabulados.ids_tabla_19 IS 'IDS 2023 de MIDEPLAN por dimensiones, distritos de la región Huetar Caribe. Una fila por distrito. Las seis tablas ids_tabla_15 a ids_tabla_20 tienen las mismas columnas y juntas cubren los 490 distritos: unirlas con UNION ALL. Cruce: USING (provincia, canton, distrito) con capas.distritos y las demás tablas de distrito.';
COMMENT ON COLUMN tabulados.ids_tabla_19.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.ids_tabla_19.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.ids_tabla_19.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.ids_tabla_19.salud IS 'Índice de la dimensión Salud (pesa 25,5 % en el IDS). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_19.participa IS 'Índice de la dimensión Participación electoral (pesa 15,9 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_19.seguridad IS 'Índice de la dimensión Seguridad (pesa 6,5 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_19.educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_19.economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_19.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_19.quintil IS 'Quintil nacional del IDS: ''i'' (menor desarrollo) a ''v'' (mayor desarrollo).';
COMMENT ON COLUMN tabulados.ids_tabla_19.posicion_nacional IS 'Posición del distrito entre los 490 del país (1 = mayor IDS).';
COMMENT ON COLUMN tabulados.ids_tabla_19.posicion_regional IS 'Posición del distrito dentro de su región (1 = mayor IDS).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-ids-tabla-20 runOnChange:true
COMMENT ON TABLE tabulados.ids_tabla_20 IS 'IDS 2023 de MIDEPLAN por dimensiones, distritos de la región Huetar Norte. Una fila por distrito. Las seis tablas ids_tabla_15 a ids_tabla_20 tienen las mismas columnas y juntas cubren los 490 distritos: unirlas con UNION ALL. Cruce: USING (provincia, canton, distrito) con capas.distritos y las demás tablas de distrito.';
COMMENT ON COLUMN tabulados.ids_tabla_20.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.ids_tabla_20.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.ids_tabla_20.distrito IS 'Nombre del distrito. Se repite entre cantones: cruzar siempre junto con canton.';
COMMENT ON COLUMN tabulados.ids_tabla_20.salud IS 'Índice de la dimensión Salud (pesa 25,5 % en el IDS). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_20.participa IS 'Índice de la dimensión Participación electoral (pesa 15,9 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_20.seguridad IS 'Índice de la dimensión Seguridad (pesa 6,5 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_20.educacion IS 'Índice de la dimensión Educación (pesa 24,0 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_20.economico IS 'Índice de la dimensión Económica (pesa 28,1 %). Escala 0-100, más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_20.ids_2023 IS 'Índice de Desarrollo Social distrital 2023: suma ponderada de las cinco dimensiones, reescalada de 0 a 100; más es mejor.';
COMMENT ON COLUMN tabulados.ids_tabla_20.quintil IS 'Quintil nacional del IDS: ''i'' (menor desarrollo) a ''v'' (mayor desarrollo).';
COMMENT ON COLUMN tabulados.ids_tabla_20.posicion_nacional IS 'Posición del distrito entre los 490 del país (1 = mayor IDS).';
COMMENT ON COLUMN tabulados.ids_tabla_20.posicion_regional IS 'Posición del distrito dentro de su región (1 = mayor IDS).';
--rollback SELECT 1;

--changeset emmanuel.rodriguez:patch-008-comentarios-tabulados-icn-cantones runOnChange:true
COMMENT ON TABLE tabulados.icn_cantones IS 'Índice de Competitividad Nacional (ICN) del Consejo de Promoción de la Competitividad. Una fila por cantón y edición: 82 cantones x 6 años (2021-2026). Todas las columnas de índice, pilares (pil), dimensiones (dim) e indicadores (ind) son puntajes de 0 a 100; el sufijo del nombre es el código en el catálogo del ICN. Cruce: ON i.canton = d.canton AND i.ano_icn = <año> (d = capas.distritos u otra tabla de distrito); el valor cantonal se repite en todos los distritos del cantón. No separa los cantones monteverde ni puerto jimenez.';
COMMENT ON COLUMN tabulados.icn_cantones.provincia IS 'Nombre de la provincia.';
COMMENT ON COLUMN tabulados.icn_cantones.canton IS 'Nombre del cantón.';
COMMENT ON COLUMN tabulados.icn_cantones.ano_icn IS 'Año de la edición del ICN (2021 a 2026). Filtrar por una edición para no mezclar años; el periodo observado por cada indicador puede ser anterior.';
COMMENT ON COLUMN tabulados.icn_cantones.pc IS 'Código de cantón: provincia (1 dígito) y cantón (2). Igual a capas.distritos.codigo / 100.';
COMMENT ON COLUMN tabulados.icn_cantones.ano_icn_pc IS 'Llave de la fila: año de edición seguido del código de cantón.';
COMMENT ON COLUMN tabulados.icn_cantones.region_mideplan IS 'Región de planificación de MIDEPLAN.';
COMMENT ON COLUMN tabulados.icn_cantones.gam IS '''gam'' si el cantón está en la Gran Área Metropolitana, ''fuera de gam'' si no.';
COMMENT ON COLUMN tabulados.icn_cantones.region_icn IS 'Región según el ICN: gam, interior, costero o fronterizo.';
COMMENT ON COLUMN tabulados.icn_cantones.desempenho IS 'Categoría de desempeño del cantón: destacado, altamente competente, competente, emergente, limitado, deficiente.';
COMMENT ON COLUMN tabulados.icn_cantones.icn IS 'Índice ICN: Índice de Competitividad Nacional. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.instituciones_pil01 IS 'Pilar PIL01: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.infraestructura_pil02 IS 'Pilar PIL02: Infraestructura. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.adopcion_de_las_tecnologias_de_informacion_y_comunicacion_pil03 IS 'Pilar PIL03: Adopcion de las tecnologias de informacion y comunicacion. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.salud_pil04 IS 'Pilar PIL04: Salud. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.habilidades_y_competencias_pil05 IS 'Pilar PIL05: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.dinamismo_de_mercados_pil06 IS 'Pilar PIL06: Dinamismo de mercados. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.seguridad_dim01 IS 'Dimensión DIM01: Seguridad. Pilar: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.capital_social_dim02 IS 'Dimensión DIM02: Capital social. Pilar: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.transformacion_digital_dim03 IS 'Dimensión DIM03: Transformación digital. Pilar: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.tramites_agiles_dim04 IS 'Dimensión DIM04: Trámites ágiles. Pilar: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.transparencia_municipal_dim05 IS 'Dimensión DIM05: Transparencia municipal. Pilar: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.administracion_presupuestaria_dim06 IS 'Dimensión DIM06: Administración presupuestaria. Pilar: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.compromiso_con_la_sostenibilidad_dim07 IS 'Dimensión DIM07: Compromiso con la sostenibilidad. Pilar: Instituciones. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.infraestructura_de_transporte_dim08 IS 'Dimensión DIM08: Infraestructura de transporte. Pilar: Infraestructura. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.conectividad_vial_dim09 IS 'Dimensión DIM09: Conectividad vial. Pilar: Infraestructura. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.acceso_a_servicios_publicos_dim10 IS 'Dimensión DIM10: Acceso a servicios públicos. Pilar: Infraestructura. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.servicios_publicos_municipales_dim11 IS 'Dimensión DIM11: Servicios públicos municipales. Pilar: Infraestructura. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.redes_de_datos_moviles_internet_dim12 IS 'Dimensión DIM12: Redes de datos móviles (internet). Pilar: Adopcion de las tecnologias de informacion y comunicacion. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.redes_de_voz_movil_telefonia_dim13 IS 'Dimensión DIM13: Redes de voz móvil (telefonía). Pilar: Adopcion de las tecnologias de informacion y comunicacion. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.redes_de_datos_fijas_internet_dim14 IS 'Dimensión DIM14: Redes de datos fijas (internet). Pilar: Adopcion de las tecnologias de informacion y comunicacion. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.acceso_a_tics_en_hogares_dim15 IS 'Dimensión DIM15: Acceso a TICs en hogares. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.acceso_a_tics_en_el_sistema_educativo_dim16 IS 'Dimensión DIM16: Acceso a TICs en el sistema educativo. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.salud_dim17 IS 'Dimensión DIM17: Salud. Pilar: Salud. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.escolaridad_media_de_la_fuerza_laboral_actual_dim18 IS 'Dimensión DIM18: Escolaridad media de la fuerza laboral actual. Pilar: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.habilidades_tecnicas_de_la_fuerza_laboral_actual_dim19 IS 'Dimensión DIM19: Habilidades técnicas de la fuerza laboral actual. Pilar: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.habilidades_ciencia_tecnologia_laboral_dim20 IS 'Dimensión DIM20: Habilidades en ciencia y tecnología de la fuerza laboral actual. Pilar: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.cobertura_educativa_dim21 IS 'Dimensión DIM21: Cobertura educativa. Pilar: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.curriculo_completo_dim22 IS 'Dimensión DIM22: Currículo completo. Pilar: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.educacion_tecnica_dim23 IS 'Dimensión DIM23: Educación técnica. Pilar: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_educativa_dim24 IS 'Dimensión DIM24: Inversión educativa. Pilar: Habilidades y competencias. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.produccion_dim25 IS 'Dimensión DIM25: Producción. Pilar: Dinamismo de mercados. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.exportacion_de_bienes_dim26 IS 'Dimensión DIM26: Exportación de bienes. Pilar: Dinamismo de mercados. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.sector_constructivo_dim27 IS 'Dimensión DIM27: Sector constructivo. Pilar: Dinamismo de mercados. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.sector_electrico_dim28 IS 'Dimensión DIM28: Sector eléctrico. Pilar: Dinamismo de mercados. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.sector_laboral_dim29 IS 'Dimensión DIM29: Sector laboral. Pilar: Dinamismo de mercados. Puntaje de 0 a 100, más es mejor.';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_homicidio_ind001 IS 'Indicador IND001: Tasa de homicidio. Pilar: Instituciones. Dimensión: Seguridad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: por cada 100.000 habitantes (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_asaltos_ind002 IS 'Indicador IND002: Tasa de asaltos. Pilar: Instituciones. Dimensión: Seguridad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: por cada 100.000 habitantes (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_hurto_ind003 IS 'Indicador IND003: Tasa de hurto. Pilar: Instituciones. Dimensión: Seguridad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: por cada 100.000 habitantes (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_robos_ind004 IS 'Indicador IND004: Tasa de robos. Pilar: Instituciones. Dimensión: Seguridad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: por cada 100.000 habitantes (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_robo_de_vehiculos_ind005 IS 'Indicador IND005: Tasa de robo de vehículos. Pilar: Instituciones. Dimensión: Seguridad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: por cada 100.000 habitantes (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_tacha_de_vehiculos_ind006 IS 'Indicador IND006: Tasa de tacha de vehículos. Pilar: Instituciones. Dimensión: Seguridad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: por cada 100.000 habitantes (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.participacion_estructural_en_elecciones_nacionales_ind007 IS 'Indicador IND007: Participación estructural en elecciones nacionales. Pilar: Instituciones. Dimensión: Capital social. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.participacion_actual_en_elecciones_nacionales_ind008 IS 'Indicador IND008: Participación actual en elecciones nacionales. Pilar: Instituciones. Dimensión: Capital social. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.participacion_estructural_en_elecciones_municipales_ind009 IS 'Indicador IND009: Participación estructural en elecciones municipales. Pilar: Instituciones. Dimensión: Capital social. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.participacion_actual_en_elecciones_municipales_ind010 IS 'Indicador IND010: Participación actual en elecciones municipales. Pilar: Instituciones. Dimensión: Capital social. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.infraestructura_digital_ind011 IS 'Indicador IND011: Infraestructura digital. Pilar: Instituciones. Dimensión: Transformación digital. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.modelo_de_negocio_digital_ind012 IS 'Indicador IND012: Modelo de negocio digital. Pilar: Instituciones. Dimensión: Transformación digital. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.cultura_y_habilidades_digitales_ind013 IS 'Indicador IND013: Cultura y habilidades digitales. Pilar: Instituciones. Dimensión: Transformación digital. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.alineacion_estrategica_de_ti_con_el_negocio_ind014 IS 'Indicador IND014: Alineación estratégica de TI con el negocio. Pilar: Instituciones. Dimensión: Transformación digital. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.enfoque_en_la_persona_usuaria_ind015 IS 'Indicador IND015: Enfoque en la persona usuaria. Pilar: Instituciones. Dimensión: Transformación digital. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.adopcion_de_principios_y_practicas_por_conviccion_ind016 IS 'Indicador IND016: Adopción de principios y prácticas por convicción. Pilar: Instituciones. Dimensión: Transformación digital. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.capacidad_de_respuesta_ind017 IS 'Indicador IND017: Capacidad de respuesta. Pilar: Instituciones. Dimensión: Transformación digital. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.e_municipalidad_ind018 IS 'Indicador IND018: E-Municipalidad. Pilar: Instituciones. Dimensión: Trámites ágiles. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.regulacion_municipal_ind019 IS 'Indicador IND019: Regulación municipal. Pilar: Instituciones. Dimensión: Trámites ágiles. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.permisos_de_construccion_ind020 IS 'Indicador IND020: Permisos de construcción. Pilar: Instituciones. Dimensión: Trámites ágiles. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.uso_de_suelo_ind021 IS 'Indicador IND021: Uso de suelo. Pilar: Instituciones. Dimensión: Trámites ágiles. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Días (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.licencias_comerciales_ind022 IS 'Indicador IND022: Licencias comerciales. Pilar: Instituciones. Dimensión: Trámites ágiles. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Días (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.etica_y_probidad_publica_ind023 IS 'Indicador IND023: Ética y probidad pública. Pilar: Instituciones. Dimensión: Transparencia municipal. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Filas denuncia-tema (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.compras_y_contrataciones_publicas_ind024 IS 'Indicador IND024: Compras y contrataciones públicas. Pilar: Instituciones. Dimensión: Transparencia municipal. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Filas denuncia-tema (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.capacidad_de_gestion_y_desempenho_institucional_ind025 IS 'Indicador IND025: Capacidad de gestión y desempeño institucional. Pilar: Instituciones. Dimensión: Transparencia municipal. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Filas denuncia-tema (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.ejecucion_de_recursos_ind026 IS 'Indicador IND026: Ejecución de recursos. Pilar: Instituciones. Dimensión: Administración presupuestaria. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_morosidad_ind027 IS 'Indicador IND027: Tasa de morosidad. Pilar: Instituciones. Dimensión: Administración presupuestaria. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.dependencia_financiera_de_transferencias_ind028 IS 'Indicador IND028: Dependencia financiera de transferencias. Pilar: Instituciones. Dimensión: Administración presupuestaria. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.aprovechamiento_de_residuos_recolectados_ind029 IS 'Indicador IND029: Aprovechamiento de residuos recolectados. Pilar: Instituciones. Dimensión: Compromiso con la sostenibilidad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.cobertura_recoleccion_residuos_ordinario_ind030 IS 'Indicador IND030: Cobertura del servicio de recolección de residuos ordinario. Pilar: Instituciones. Dimensión: Compromiso con la sostenibilidad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.cobertura_recoleccion_residuos_selectivo_ind031 IS 'Indicador IND031: Cobertura del servicio de recolección de residuos selectivo. Pilar: Instituciones. Dimensión: Compromiso con la sostenibilidad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_en_el_servicio_de_recoleccion_de_residuos_ind032 IS 'Indicador IND032: Inversión en el servicio de recolección de residuos. Pilar: Instituciones. Dimensión: Compromiso con la sostenibilidad. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estado_de_la_red_vial_cantonal_ind033 IS 'Indicador IND033: Estado de la red vial cantonal. Pilar: Infraestructura. Dimensión: Infraestructura de transporte. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estado_de_los_puentes_de_la_red_vial_cantonal_ind034 IS 'Indicador IND034: Estado de los puentes de la red vial cantonal. Pilar: Infraestructura. Dimensión: Infraestructura de transporte. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.calidad_de_obras_ind035 IS 'Indicador IND035: Calidad de obras. Pilar: Infraestructura. Dimensión: Infraestructura de transporte. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_mantenimiento_caminos_calles_ind036 IS 'Indicador IND036: Inversión media por Km en mantenimiento de caminos y calles. Pilar: Infraestructura. Dimensión: Infraestructura de transporte. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Colones por Kilómetro (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.traslado_a_aeropuerto_juan_santa_maria_ind037 IS 'Indicador IND037: Traslado a aeropuerto Juan Santa María. Pilar: Infraestructura. Dimensión: Conectividad vial. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Minutos (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.traslado_a_aeropuerto_daniel_oduber_ind038 IS 'Indicador IND038: Traslado a aeropuerto Daniel Oduber. Pilar: Infraestructura. Dimensión: Conectividad vial. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Minutos (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.traslado_a_puerto_limon_moin_ind039 IS 'Indicador IND039: Traslado a Puerto Limón / Moín. Pilar: Infraestructura. Dimensión: Conectividad vial. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Minutos (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.traslado_a_puerto_caldera_ind040 IS 'Indicador IND040: Traslado a Puerto Caldera. Pilar: Infraestructura. Dimensión: Conectividad vial. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Minutos (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.atraso_promedio_en_carretera_ind041 IS 'Indicador IND041: Atraso promedio en carretera. Pilar: Infraestructura. Dimensión: Conectividad vial. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Segundos por cada 100 metros (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.carreteras_con_atascos_ind042 IS 'Indicador IND042: Carreteras con atascos. Pilar: Infraestructura. Dimensión: Conectividad vial. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.intensidad_de_atascos_ind043 IS 'Indicador IND043: Intensidad de atascos. Pilar: Infraestructura. Dimensión: Conectividad vial. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Reportes mensuales de atascos por segmento con al menos un atasco (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_a_agua_potable_ind044 IS 'Indicador IND044: Hogares con acceso a agua potable. Pilar: Infraestructura. Dimensión: Acceso a servicios públicos. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_a_agua_por_tuberia_ind045 IS 'Indicador IND045: Hogares con acceso a agua por tubería. Pilar: Infraestructura. Dimensión: Acceso a servicios públicos. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_a_electricidad_ind046 IS 'Indicador IND046: Hogares con acceso a electricidad. Pilar: Infraestructura. Dimensión: Acceso a servicios públicos. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_a_eliminacion_de_excretas_ind047 IS 'Indicador IND047: Hogares con acceso a eliminación de excretas. Pilar: Infraestructura. Dimensión: Acceso a servicios públicos. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_a_eliminacion_de_basura_ind048 IS 'Indicador IND048: Hogares con acceso a eliminación de basura. Pilar: Infraestructura. Dimensión: Acceso a servicios públicos. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_en_servicios_sociales_y_complementarios_ind049 IS 'Indicador IND049: Inversión en servicios sociales y complementarios. Pilar: Infraestructura. Dimensión: Servicios públicos municipales. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_educativos_culturales_deportivos_ind050 IS 'Indicador IND050: Inversión en servicios educativos, culturales y deportivos. Pilar: Infraestructura. Dimensión: Servicios públicos municipales. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.cobertura_del_servicio_de_aseo_de_vias_y_sitios_publicos_ind051 IS 'Indicador IND051: Cobertura del servicio de aseo de vías y sitios públicos. Pilar: Infraestructura. Dimensión: Servicios públicos municipales. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_aseo_vias_sitios_ind052 IS 'Indicador IND052: Inversión en el servicio de aseo de vías y sitios públicos. Pilar: Infraestructura. Dimensión: Servicios públicos municipales. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.desempenho_de_velocidad_de_descarga_3g_ind053 IS 'Indicador IND053: Desempeño de velocidad de descarga 3G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos móviles (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.desempenho_de_velocidad_de_subida_3g_ind054 IS 'Indicador IND054: Desempeño de velocidad de subida 3G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos móviles (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.desempenho_de_velocidad_de_descarga_4g_ind055 IS 'Indicador IND055: Desempeño de velocidad de descarga 4G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos móviles (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.desempenho_de_velocidad_de_subida_4g_ind056 IS 'Indicador IND056: Desempeño de velocidad de subida 4G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos móviles (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.llamadas_no_interrumpidas_3g_ind057 IS 'Indicador IND057: Llamadas no interrumpidas 3G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de voz móvil (telefonía). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.llamadas_exitosas_3g_ind058 IS 'Indicador IND058: Llamadas exitosas 3G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de voz móvil (telefonía). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.calidad_de_voz_3g_ind059 IS 'Indicador IND059: Calidad de voz 3G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de voz móvil (telefonía). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tiempo_establecimiento_llamadas_3g_ind060 IS 'Indicador IND060: Tiempo establecimiento llamadas 3G. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de voz móvil (telefonía). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.suscripciones_a_internet_de_banda_ancha_fija_ind061 IS 'Indicador IND061: Suscripciones a Internet de banda ancha fija. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos fijas (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.crecimiento_suscripciones_a_internet_de_banda_ancha_fija_ind062 IS 'Indicador IND062: Crecimiento suscripciones a Internet de banda ancha fija. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos fijas (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.velocidad_de_descarga_empresarial_ind063 IS 'Indicador IND063: Velocidad de descarga - Empresarial. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos fijas (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Mbps (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.velocidad_de_envio_empresarial_ind064 IS 'Indicador IND064: Velocidad de envío - Empresarial. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos fijas (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Mbps (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.velocidad_de_descarga_residencial_ind065 IS 'Indicador IND065: Velocidad de descarga - Residencial. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos fijas (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Mbps (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.velocidad_de_envio_residencial_ind066 IS 'Indicador IND066: Velocidad de envío - Residencial. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Redes de datos fijas (internet). Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Mbps (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_telefonos_celulares_ind067 IS 'Indicador IND067: Hogares con acceso teléfonos celulares. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Acceso a TICs en hogares. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_a_computadoras_ind068 IS 'Indicador IND068: Hogares con acceso a computadoras. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Acceso a TICs en hogares. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.hogares_con_acceso_a_internet_ind069 IS 'Indicador IND069: Hogares con acceso a internet. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Acceso a TICs en hogares. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.red_de_banda_ancha_educativa_ind070 IS 'Indicador IND070: Red de banda ancha educativa. Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Acceso a TICs en el sistema educativo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_por_computadora_primaria_ind071 IS 'Indicador IND071: Estudiantes por computadora (primaria). Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Acceso a TICs en el sistema educativo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Estudiantes por computadora (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_por_computadora_secundaria_ind072 IS 'Indicador IND072: Estudiantes por computadora (secundaria). Pilar: Adopcion de las tecnologias de informacion y comunicacion. Dimensión: Acceso a TICs en el sistema educativo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Estudiantes por computadora (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.esperanza_de_vida_ind073 IS 'Indicador IND073: Esperanza de vida. Pilar: Salud. Dimensión: Salud. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_mortalidad_infantil_ind074 IS 'Indicador IND074: Tasa de mortalidad infantil. Pilar: Salud. Dimensión: Salud. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: por cada 1000 nacimientos (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.porcentaje_de_nacimientos_de_madres_menores_de_20_anhos_ind075 IS 'Indicador IND075: Porcentaje de nacimientos de madres menores de 20 años. Pilar: Salud. Dimensión: Salud. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.escolaridad_de_la_poblacion_de_25_a_34_anhos_ind076 IS 'Indicador IND076: Escolaridad de la población de 25 a 34 años. Pilar: Habilidades y competencias. Dimensión: Escolaridad media de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.escolaridad_de_la_poblacion_de_35_a_44_anhos_ind077 IS 'Indicador IND077: Escolaridad de la población de 35 a 44 años. Pilar: Habilidades y competencias. Dimensión: Escolaridad media de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.escolaridad_de_la_poblacion_de_45_a_65_anhos_ind078 IS 'Indicador IND078: Escolaridad de la población de 45 a 65 años. Pilar: Habilidades y competencias. Dimensión: Escolaridad media de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.poblacion_de_25_a_34_anhos_con_secundaria_concluida_ind079 IS 'Indicador IND079: Población de 25 a 34 años con secundaria concluida. Pilar: Habilidades y competencias. Dimensión: Escolaridad media de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.poblacion_de_35_a_44_anhos_con_secundaria_concluida_ind080 IS 'Indicador IND080: Población de 35 a 44 años con secundaria concluida. Pilar: Habilidades y competencias. Dimensión: Escolaridad media de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.poblacion_de_45_a_65_anhos_con_secundaria_concluida_ind081 IS 'Indicador IND081: Población de 45 a 65 años con secundaria concluida. Pilar: Habilidades y competencias. Dimensión: Escolaridad media de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_tecnicos_graduados_tic_ind082 IS 'Indicador IND082: Tasa de técnicos graduados en Tecnologías de Información y Comunicación. Pilar: Habilidades y competencias. Dimensión: Habilidades técnicas de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_tecnicos_graduados_en_turismo_ind083 IS 'Indicador IND083: Tasa de técnicos graduados en Turismo. Pilar: Habilidades y competencias. Dimensión: Habilidades técnicas de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_tecnicos_graduados_en_ingles_ind084 IS 'Indicador IND084: Tasa de técnicos graduados en Inglés. Pilar: Habilidades y competencias. Dimensión: Habilidades técnicas de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_tecnicos_graduados_en_otros_campos_ind085 IS 'Indicador IND085: Tasa de técnicos graduados en otros campos. Pilar: Habilidades y competencias. Dimensión: Habilidades técnicas de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.brecha_genero_tecnicos_tic_ind086 IS 'Indicador IND086: Brecha de género en técnicos de Tecnologías de Información y Comunicación. Pilar: Habilidades y competencias. Dimensión: Habilidades técnicas de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Mujeres por cada 10 hombres (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_graduados_en_ingenieria_y_tecnologia_ind087 IS 'Indicador IND087: Tasa de graduados en Ingeniería y Tecnología. Pilar: Habilidades y competencias. Dimensión: Habilidades en ciencia y tecnología de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_graduados_en_ciencias_medicas_ind088 IS 'Indicador IND088: Tasa de graduados en Ciencias Médicas. Pilar: Habilidades y competencias. Dimensión: Habilidades en ciencia y tecnología de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_graduados_en_ciencias_exactas_y_naturales_ind089 IS 'Indicador IND089: Tasa de graduados en Ciencias Exactas y Naturales. Pilar: Habilidades y competencias. Dimensión: Habilidades en ciencia y tecnología de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_de_graduados_en_ciencias_agricolas_ind090 IS 'Indicador IND090: Tasa de graduados en Ciencias Agrícolas. Pilar: Habilidades y competencias. Dimensión: Habilidades en ciencia y tecnología de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Graduados por cada 1.000 habitantes de 25 a 45 años (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.brecha_genero_profesionales_ingenieria_ind091 IS 'Indicador IND091: Brecha de género en profesionales de ingeniería y tecnología. Pilar: Habilidades y competencias. Dimensión: Habilidades en ciencia y tecnología de la fuerza laboral actual. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Mujeres por cada 10 hombres (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_bruta_de_escolaridad_en_educacion_preescolar_ind092 IS 'Indicador IND092: Tasa bruta de escolaridad en educación preescolar. Pilar: Habilidades y competencias. Dimensión: Cobertura educativa. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.tasa_bruta_de_escolaridad_en_educacion_secundaria_ind093 IS 'Indicador IND093: Tasa bruta de escolaridad en educación secundaria. Pilar: Habilidades y competencias. Dimensión: Cobertura educativa. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_preescolar_lecciones_ingles_ind094 IS 'Indicador IND094: Estudiantes de educación preescolar que reciben lecciones de inglés. Pilar: Habilidades y competencias. Dimensión: Currículo completo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_preescolar_lecciones_informatica_ind095 IS 'Indicador IND095: Estudiantes de educación preescolar que reciben lecciones de informática. Pilar: Habilidades y competencias. Dimensión: Currículo completo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_primaria_lecciones_ingles_ind096 IS 'Indicador IND096: Estudiantes de educación primaria que reciben lecciones de inglés. Pilar: Habilidades y competencias. Dimensión: Currículo completo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_primaria_lecciones_informatica_ind097 IS 'Indicador IND097: Estudiantes de educación primaria que reciben lecciones de informática. Pilar: Habilidades y competencias. Dimensión: Currículo completo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_primaria_curriculo_completo_ind098 IS 'Indicador IND098: Estudiantes de educación primaria que reciben el currículo completo. Pilar: Habilidades y competencias. Dimensión: Currículo completo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estudiantes_que_asisten_a_educacion_tecnica_ind099 IS 'Indicador IND099: Estudiantes que asisten a educación técnica. Pilar: Habilidades y competencias. Dimensión: Educación técnica. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.brecha_genero_especialidades_tic_ind100 IS 'Indicador IND100: Brecha de género en estudiantes que cursan especialidades TIC. Pilar: Habilidades y competencias. Dimensión: Educación técnica. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Mujeres por cada 10 hombres (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_por_estudiante_en_programas_de_equidad_ind101 IS 'Indicador IND101: Inversión por estudiante en programas de equidad. Pilar: Habilidades y competencias. Dimensión: Inversión educativa. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Colones por estudiante (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_estudiante_operativos_mantenimiento_ind102 IS 'Indicador IND102: Inversión por estudiante gastos operativos y mantenimiento. Pilar: Habilidades y competencias. Dimensión: Inversión educativa. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Colones por estudiante (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.inversion_por_estudiante_en_infraestructura_escolar_ind103 IS 'Indicador IND103: Inversión por estudiante en infraestructura escolar. Pilar: Habilidades y competencias. Dimensión: Inversión educativa. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Colones por estudiante (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.pib_per_capita_ind104 IS 'Indicador IND104: PIB per cápita. Pilar: Dinamismo de mercados. Dimensión: Producción. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Millones de colones por habitante (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.valor_agregado_de_las_actividades_de_servicios_ind105 IS 'Indicador IND105: Valor agregado de las actividades de servicios. Pilar: Dinamismo de mercados. Dimensión: Producción. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Millones de colones (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.valor_agregado_de_otras_actividades_economicas_ind106 IS 'Indicador IND106: Valor agregado de otras actividades económicas. Pilar: Dinamismo de mercados. Dimensión: Producción. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Millones de colones (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.exportaciones_per_capita_ind107 IS 'Indicador IND107: Exportaciones per cápita. Pilar: Dinamismo de mercados. Dimensión: Exportación de bienes. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Dólares corrientes por habitante (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.exportaciones_de_contenido_tecnologico_ind108 IS 'Indicador IND108: Exportaciones de contenido tecnológico. Pilar: Dinamismo de mercados. Dimensión: Exportación de bienes. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Millones de dólares (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.exportaciones_de_otras_manufacturas_ind109 IS 'Indicador IND109: Exportaciones de otras manufacturas. Pilar: Dinamismo de mercados. Dimensión: Exportación de bienes. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Millones de dólares (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.exportaciones_de_productos_primarios_ind110 IS 'Indicador IND110: Exportaciones de productos primarios. Pilar: Dinamismo de mercados. Dimensión: Exportación de bienes. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Millones de dólares (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.crecimiento_del_area_de_construccion_de_viviendas_ind111 IS 'Indicador IND111: Crecimiento del área de construcción de viviendas. Pilar: Dinamismo de mercados. Dimensión: Sector constructivo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.crecimiento_del_area_de_construccion_de_comercio_ind112 IS 'Indicador IND112: Crecimiento del área de construcción de comercio. Pilar: Dinamismo de mercados. Dimensión: Sector constructivo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.crecimiento_del_area_de_construccion_de_industria_ind113 IS 'Indicador IND113: Crecimiento del área de construcción de industria. Pilar: Dinamismo de mercados. Dimensión: Sector constructivo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.crecimiento_del_area_de_construccion_de_servicios_ind114 IS 'Indicador IND114: Crecimiento del área de construcción de servicios. Pilar: Dinamismo de mercados. Dimensión: Sector constructivo. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.frecuencia_promedio_de_interrupciones_ind115 IS 'Indicador IND115: Frecuencia promedio de interrupciones. Pilar: Dinamismo de mercados. Dimensión: Sector eléctrico. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Número de interrupciones por abonado (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.duracion_media_de_interrupciones_ind116 IS 'Indicador IND116: Duración media de interrupciones. Pilar: Dinamismo de mercados. Dimensión: Sector eléctrico. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Horas de interrupción por abonado (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.costo_electrico_residencial_ind117 IS 'Indicador IND117: Costo eléctrico residencial. Pilar: Dinamismo de mercados. Dimensión: Sector eléctrico. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: colones por kWh (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.costo_electrico_industrial_ind118 IS 'Indicador IND118: Costo eléctrico industrial. Pilar: Dinamismo de mercados. Dimensión: Sector eléctrico. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: colones por kWh (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.costo_electrico_comercial_y_servicios_ind119 IS 'Indicador IND119: Costo eléctrico comercial y servicios. Pilar: Dinamismo de mercados. Dimensión: Sector eléctrico. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: colones por kWh (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.desempleo_ind120 IS 'Indicador IND120: Desempleo. Pilar: Dinamismo de mercados. Dimensión: Sector laboral. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.desempleo_de_larga_duracion_ind121 IS 'Indicador IND121: Desempleo de larga duración. Pilar: Dinamismo de mercados. Dimensión: Sector laboral. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.estabilidad_en_el_empleo_ind122 IS 'Indicador IND122: Estabilidad en el empleo. Pilar: Dinamismo de mercados. Dimensión: Sector laboral. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.brecha_de_genero_en_empleo_ind123 IS 'Indicador IND123: Brecha de género en empleo. Pilar: Dinamismo de mercados. Dimensión: Sector laboral. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: Razón de tasas de empleo de mujeres/hombres multiplicada por 10 (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.aseguramiento_asalariado_ind124 IS 'Indicador IND124: Aseguramiento asalariado. Pilar: Dinamismo de mercados. Dimensión: Sector laboral. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
COMMENT ON COLUMN tabulados.icn_cantones.aseguramiento_independiente_ind125 IS 'Indicador IND125: Aseguramiento independiente. Pilar: Dinamismo de mercados. Dimensión: Sector laboral. Puntaje de 0 a 100, más es mejor. Se calcula de un dato original en: % (el dato original no está en esta tabla).';
--rollback SELECT 1;
