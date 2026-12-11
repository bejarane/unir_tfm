--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-006-crear-schema-tabulados
-- Tabulados descargados con "make python tabulados" y cargados con
-- "make python cargaTabulados". Cada tabla se llama como su CSV y sus columnas son
-- los encabezados del archivo. Sin índices: son muy pocos datos.
CREATE SCHEMA tabulados;
--rollback DROP SCHEMA tabulados;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-poblacion-vivienda-cuadro-11
-- INEC 2022: población por sexo y viviendas individuales, por distrito.
CREATE TABLE tabulados.poblacion_vivienda_cuadro_11 (
    provincia                     text NOT NULL,
    canton                        text NOT NULL,
    distrito                      text NOT NULL,
    poblacion_total               integer,
    hombres                       integer,
    mujeres                       integer,
    viviendas_individuales_total  numeric,
    ocupadas                      integer,
    desocupadas                   integer,
    promedio_de_ocupantes         numeric
);
--rollback DROP TABLE tabulados.poblacion_vivienda_cuadro_11;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-poblacion-vivienda-cuadro-12
-- INEC 2022: área, densidad de población, tasas de crecimiento y relación hombre-mujer.
CREATE TABLE tabulados.poblacion_vivienda_cuadro_12 (
    provincia                      text NOT NULL,
    canton                         text NOT NULL,
    distrito                       text NOT NULL,
    area_km2                       numeric,
    densidad_de_poblacion          numeric,
    tasa_crecimiento_poblacional   numeric,
    tasa_crecimiento_de_viviendas  numeric,
    relacion_hombre_mujer          numeric
);
--rollback DROP TABLE tabulados.poblacion_vivienda_cuadro_12;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-sociales-vivienda-cuadro-5
-- INEC 2022: indicadores económicos (ocupación y sectores).
CREATE TABLE tabulados.sociales_vivienda_cuadro_5 (
    provincia                                           text NOT NULL,
    canton                                              text NOT NULL,
    distrito                                            text NOT NULL,
    porcentaje_poblacion_ocupada                        numeric,
    porcentaje_poblacion_desocupada                     numeric,
    porcentaje_poblacion_fuera_de_la_fuerza_de_trabajo  numeric,
    porcentaje_poblacion_ocupada_en_sector_primario     numeric,
    porcentaje_poblacion_ocupada_en_sector_secundario   numeric,
    porcentaje_poblacion_ocupada_en_sector_terciario    numeric
);
--rollback DROP TABLE tabulados.sociales_vivienda_cuadro_5;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-sociales-vivienda-cuadro-7
-- INEC 2022: características de las viviendas.
CREATE TABLE tabulados.sociales_vivienda_cuadro_7 (
    provincia                                              text NOT NULL,
    canton                                                 text NOT NULL,
    distrito                                               text NOT NULL,
    total_de_viviendas_individuales_ocupadas               integer,
    promedio_de_ocupantes_por_vivienda_individual_ocupada  numeric,
    porcentaje_de_viviendas_propias                        numeric,
    porcentaje_de_viviendas_alquiladas                     numeric,
    porcentaje_de_viviendas_en_buen_estado                 numeric,
    porcentaje_de_viviendas_en_estado_regular              numeric,
    porcentaje_de_viviendas_en_mal_estado                  numeric
);
--rollback DROP TABLE tabulados.sociales_vivienda_cuadro_7;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-economicos-cuadro-2
-- INEC 2022: ocupación por grandes grupos.
CREATE TABLE tabulados.economicos_cuadro_2 (
    provincia                                                      text NOT NULL,
    canton                                                         text NOT NULL,
    distrito                                                       text NOT NULL,
    porcentaje_ocupacion_nivel_directivo                           numeric,
    porcentaje_ocupacion_nivel_profesional                         numeric,
    porcentaje_ocupacion_nivel_tecnico                             numeric,
    porcentaje_de_poblacion_con_ocupacion_en_apoyo_administrativo  numeric,
    porcentaje_ocupacion_ventas_servicios                          numeric,
    porcentaje_ocupacion_agropecuario_pesca                        numeric,
    porcentaje_ocupacion_produccion_artesanal                      numeric,
    porcentaje_ocupacion_operacion_maquinaria                      numeric,
    porcentaje_de_poblacion_con_ocupaciones_elementales            numeric
);
--rollback DROP TABLE tabulados.economicos_cuadro_2;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-economicos-cuadro-3
-- INEC 2022: condiciones de vida (porcentaje de hogares con carencias).
CREATE TABLE tabulados.economicos_cuadro_3 (
    provincia                                                     text NOT NULL,
    canton                                                        text NOT NULL,
    distrito                                                      text NOT NULL,
    porcentaje_de_hogares_con_al_menos_una_carencia               numeric,
    porcentaje_de_hogares_con_una_carencia                        numeric,
    porcentaje_de_hogares_con_dos_o_mas_carencias                 numeric,
    porcentaje_de_hogares_con_carencia_de_albergue_digno          numeric,
    porcentaje_de_hogares_con_carencia_de_vida_saludable          numeric,
    porcentaje_de_hogares_con_carencia_de_acceso_al_conocimiento  numeric,
    porcentaje_hogares_carencia_bienes                            numeric
);
--rollback DROP TABLE tabulados.economicos_cuadro_3;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-ids-tabla-4
-- MIDEPLAN: Índice de Desarrollo Social 2023 por distrito.
CREATE TABLE tabulados.ids_tabla_4 (
    provincia   text NOT NULL,
    canton      text NOT NULL,
    distrito    text NOT NULL,
    codigo_pcd  integer,
    valor       numeric,
    posicion    integer
);
--rollback DROP TABLE tabulados.ids_tabla_4;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-ids-tabla-15
-- MIDEPLAN: IDS 2023 por dimensiones, región Central.
CREATE TABLE tabulados.ids_tabla_15 (
    provincia          text NOT NULL,
    canton             text NOT NULL,
    distrito           text NOT NULL,
    salud              numeric,
    participa          numeric,
    seguridad          numeric,
    educacion          numeric,
    economico          numeric,
    ids_2023           numeric,
    quintil            text,
    posicion_nacional  integer,
    posicion_regional  integer
);
--rollback DROP TABLE tabulados.ids_tabla_15;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-ids-tabla-16
-- MIDEPLAN: IDS 2023 por dimensiones, región Pacífico Central.
CREATE TABLE tabulados.ids_tabla_16 (
    provincia          text NOT NULL,
    canton             text NOT NULL,
    distrito           text NOT NULL,
    salud              numeric,
    participa          numeric,
    seguridad          numeric,
    educacion          numeric,
    economico          numeric,
    ids_2023           numeric,
    quintil            text,
    posicion_nacional  integer,
    posicion_regional  integer
);
--rollback DROP TABLE tabulados.ids_tabla_16;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-ids-tabla-17
-- MIDEPLAN: IDS 2023 por dimensiones, región Chorotega.
CREATE TABLE tabulados.ids_tabla_17 (
    provincia          text NOT NULL,
    canton             text NOT NULL,
    distrito           text NOT NULL,
    salud              numeric,
    participa          numeric,
    seguridad          numeric,
    educacion          numeric,
    economico          numeric,
    ids_2023           numeric,
    quintil            text,
    posicion_nacional  integer,
    posicion_regional  integer
);
--rollback DROP TABLE tabulados.ids_tabla_17;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-ids-tabla-18
-- MIDEPLAN: IDS 2023 por dimensiones, región Brunca.
CREATE TABLE tabulados.ids_tabla_18 (
    provincia          text NOT NULL,
    canton             text NOT NULL,
    distrito           text NOT NULL,
    salud              numeric,
    participa          numeric,
    seguridad          numeric,
    educacion          numeric,
    economico          numeric,
    ids_2023           numeric,
    quintil            text,
    posicion_nacional  integer,
    posicion_regional  integer
);
--rollback DROP TABLE tabulados.ids_tabla_18;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-ids-tabla-19
-- MIDEPLAN: IDS 2023 por dimensiones, región Huetar Caribe.
CREATE TABLE tabulados.ids_tabla_19 (
    provincia          text NOT NULL,
    canton             text NOT NULL,
    distrito           text NOT NULL,
    salud              numeric,
    participa          numeric,
    seguridad          numeric,
    educacion          numeric,
    economico          numeric,
    ids_2023           numeric,
    quintil            text,
    posicion_nacional  integer,
    posicion_regional  integer
);
--rollback DROP TABLE tabulados.ids_tabla_19;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-ids-tabla-20
-- MIDEPLAN: IDS 2023 por dimensiones, región Huetar Norte.
CREATE TABLE tabulados.ids_tabla_20 (
    provincia          text NOT NULL,
    canton             text NOT NULL,
    distrito           text NOT NULL,
    salud              numeric,
    participa          numeric,
    seguridad          numeric,
    educacion          numeric,
    economico          numeric,
    ids_2023           numeric,
    quintil            text,
    posicion_nacional  integer,
    posicion_regional  integer
);
--rollback DROP TABLE tabulados.ids_tabla_20;

--changeset emmanuel.rodriguez:patch-006-crear-tabla-icn-cantones
-- ICN 2021-2026 por cantón (una fila por cantón y año). pc es el código de cantón;
-- las columnas terminan con el código del pilar, dimensión o indicador (pil, dim, ind).
CREATE TABLE tabulados.icn_cantones (
    provincia                                                        text NOT NULL,
    canton                                                           text NOT NULL,
    ano_icn                                                          integer,
    pc                                                               integer,
    ano_icn_pc                                                       integer,
    region_mideplan                                                  text,
    gam                                                              text,
    region_icn                                                       text,
    desempenho                                                       text,
    icn                                                              numeric,
    instituciones_pil01                                              numeric,
    infraestructura_pil02                                            numeric,
    adopcion_de_las_tecnologias_de_informacion_y_comunicacion_pil03  numeric,
    salud_pil04                                                      numeric,
    habilidades_y_competencias_pil05                                 numeric,
    dinamismo_de_mercados_pil06                                      numeric,
    seguridad_dim01                                                  numeric,
    capital_social_dim02                                             numeric,
    transformacion_digital_dim03                                     numeric,
    tramites_agiles_dim04                                            numeric,
    transparencia_municipal_dim05                                    numeric,
    administracion_presupuestaria_dim06                              numeric,
    compromiso_con_la_sostenibilidad_dim07                           numeric,
    infraestructura_de_transporte_dim08                              numeric,
    conectividad_vial_dim09                                          numeric,
    acceso_a_servicios_publicos_dim10                                numeric,
    servicios_publicos_municipales_dim11                             numeric,
    redes_de_datos_moviles_internet_dim12                            numeric,
    redes_de_voz_movil_telefonia_dim13                               numeric,
    redes_de_datos_fijas_internet_dim14                              numeric,
    acceso_a_tics_en_hogares_dim15                                   numeric,
    acceso_a_tics_en_el_sistema_educativo_dim16                      numeric,
    salud_dim17                                                      numeric,
    escolaridad_media_de_la_fuerza_laboral_actual_dim18              numeric,
    habilidades_tecnicas_de_la_fuerza_laboral_actual_dim19           numeric,
    habilidades_ciencia_tecnologia_laboral_dim20                     numeric,
    cobertura_educativa_dim21                                        numeric,
    curriculo_completo_dim22                                         numeric,
    educacion_tecnica_dim23                                          numeric,
    inversion_educativa_dim24                                        numeric,
    produccion_dim25                                                 numeric,
    exportacion_de_bienes_dim26                                      numeric,
    sector_constructivo_dim27                                        numeric,
    sector_electrico_dim28                                           numeric,
    sector_laboral_dim29                                             numeric,
    tasa_de_homicidio_ind001                                         numeric,
    tasa_de_asaltos_ind002                                           numeric,
    tasa_de_hurto_ind003                                             numeric,
    tasa_de_robos_ind004                                             numeric,
    tasa_de_robo_de_vehiculos_ind005                                 numeric,
    tasa_de_tacha_de_vehiculos_ind006                                numeric,
    participacion_estructural_en_elecciones_nacionales_ind007        numeric,
    participacion_actual_en_elecciones_nacionales_ind008             numeric,
    participacion_estructural_en_elecciones_municipales_ind009       numeric,
    participacion_actual_en_elecciones_municipales_ind010            numeric,
    infraestructura_digital_ind011                                   numeric,
    modelo_de_negocio_digital_ind012                                 numeric,
    cultura_y_habilidades_digitales_ind013                           numeric,
    alineacion_estrategica_de_ti_con_el_negocio_ind014               numeric,
    enfoque_en_la_persona_usuaria_ind015                             numeric,
    adopcion_de_principios_y_practicas_por_conviccion_ind016         numeric,
    capacidad_de_respuesta_ind017                                    numeric,
    e_municipalidad_ind018                                           numeric,
    regulacion_municipal_ind019                                      numeric,
    permisos_de_construccion_ind020                                  numeric,
    uso_de_suelo_ind021                                              numeric,
    licencias_comerciales_ind022                                     numeric,
    etica_y_probidad_publica_ind023                                  numeric,
    compras_y_contrataciones_publicas_ind024                         numeric,
    capacidad_de_gestion_y_desempenho_institucional_ind025           numeric,
    ejecucion_de_recursos_ind026                                     numeric,
    tasa_de_morosidad_ind027                                         numeric,
    dependencia_financiera_de_transferencias_ind028                  numeric,
    aprovechamiento_de_residuos_recolectados_ind029                  numeric,
    cobertura_recoleccion_residuos_ordinario_ind030                  numeric,
    cobertura_recoleccion_residuos_selectivo_ind031                  numeric,
    inversion_en_el_servicio_de_recoleccion_de_residuos_ind032       numeric,
    estado_de_la_red_vial_cantonal_ind033                            numeric,
    estado_de_los_puentes_de_la_red_vial_cantonal_ind034             numeric,
    calidad_de_obras_ind035                                          numeric,
    inversion_mantenimiento_caminos_calles_ind036                    numeric,
    traslado_a_aeropuerto_juan_santa_maria_ind037                    numeric,
    traslado_a_aeropuerto_daniel_oduber_ind038                       numeric,
    traslado_a_puerto_limon_moin_ind039                              numeric,
    traslado_a_puerto_caldera_ind040                                 numeric,
    atraso_promedio_en_carretera_ind041                              numeric,
    carreteras_con_atascos_ind042                                    numeric,
    intensidad_de_atascos_ind043                                     numeric,
    hogares_con_acceso_a_agua_potable_ind044                         numeric,
    hogares_con_acceso_a_agua_por_tuberia_ind045                     numeric,
    hogares_con_acceso_a_electricidad_ind046                         numeric,
    hogares_con_acceso_a_eliminacion_de_excretas_ind047              numeric,
    hogares_con_acceso_a_eliminacion_de_basura_ind048                numeric,
    inversion_en_servicios_sociales_y_complementarios_ind049         numeric,
    inversion_educativos_culturales_deportivos_ind050                numeric,
    cobertura_del_servicio_de_aseo_de_vias_y_sitios_publicos_ind051  numeric,
    inversion_aseo_vias_sitios_ind052                                numeric,
    desempenho_de_velocidad_de_descarga_3g_ind053                    numeric,
    desempenho_de_velocidad_de_subida_3g_ind054                      numeric,
    desempenho_de_velocidad_de_descarga_4g_ind055                    numeric,
    desempenho_de_velocidad_de_subida_4g_ind056                      numeric,
    llamadas_no_interrumpidas_3g_ind057                              numeric,
    llamadas_exitosas_3g_ind058                                      numeric,
    calidad_de_voz_3g_ind059                                         numeric,
    tiempo_establecimiento_llamadas_3g_ind060                        numeric,
    suscripciones_a_internet_de_banda_ancha_fija_ind061              numeric,
    crecimiento_suscripciones_a_internet_de_banda_ancha_fija_ind062  numeric,
    velocidad_de_descarga_empresarial_ind063                         numeric,
    velocidad_de_envio_empresarial_ind064                            numeric,
    velocidad_de_descarga_residencial_ind065                         numeric,
    velocidad_de_envio_residencial_ind066                            numeric,
    hogares_con_acceso_telefonos_celulares_ind067                    numeric,
    hogares_con_acceso_a_computadoras_ind068                         numeric,
    hogares_con_acceso_a_internet_ind069                             numeric,
    red_de_banda_ancha_educativa_ind070                              numeric,
    estudiantes_por_computadora_primaria_ind071                      numeric,
    estudiantes_por_computadora_secundaria_ind072                    numeric,
    esperanza_de_vida_ind073                                         numeric,
    tasa_de_mortalidad_infantil_ind074                               numeric,
    porcentaje_de_nacimientos_de_madres_menores_de_20_anhos_ind075   numeric,
    escolaridad_de_la_poblacion_de_25_a_34_anhos_ind076              numeric,
    escolaridad_de_la_poblacion_de_35_a_44_anhos_ind077              numeric,
    escolaridad_de_la_poblacion_de_45_a_65_anhos_ind078              numeric,
    poblacion_de_25_a_34_anhos_con_secundaria_concluida_ind079       numeric,
    poblacion_de_35_a_44_anhos_con_secundaria_concluida_ind080       numeric,
    poblacion_de_45_a_65_anhos_con_secundaria_concluida_ind081       numeric,
    tasa_tecnicos_graduados_tic_ind082                               numeric,
    tasa_de_tecnicos_graduados_en_turismo_ind083                     numeric,
    tasa_de_tecnicos_graduados_en_ingles_ind084                      numeric,
    tasa_de_tecnicos_graduados_en_otros_campos_ind085                numeric,
    brecha_genero_tecnicos_tic_ind086                                numeric,
    tasa_de_graduados_en_ingenieria_y_tecnologia_ind087              numeric,
    tasa_de_graduados_en_ciencias_medicas_ind088                     numeric,
    tasa_de_graduados_en_ciencias_exactas_y_naturales_ind089         numeric,
    tasa_de_graduados_en_ciencias_agricolas_ind090                   numeric,
    brecha_genero_profesionales_ingenieria_ind091                    numeric,
    tasa_bruta_de_escolaridad_en_educacion_preescolar_ind092         numeric,
    tasa_bruta_de_escolaridad_en_educacion_secundaria_ind093         numeric,
    estudiantes_preescolar_lecciones_ingles_ind094                   numeric,
    estudiantes_preescolar_lecciones_informatica_ind095              numeric,
    estudiantes_primaria_lecciones_ingles_ind096                     numeric,
    estudiantes_primaria_lecciones_informatica_ind097                numeric,
    estudiantes_primaria_curriculo_completo_ind098                   numeric,
    estudiantes_que_asisten_a_educacion_tecnica_ind099               numeric,
    brecha_genero_especialidades_tic_ind100                          numeric,
    inversion_por_estudiante_en_programas_de_equidad_ind101          numeric,
    inversion_estudiante_operativos_mantenimiento_ind102             numeric,
    inversion_por_estudiante_en_infraestructura_escolar_ind103       numeric,
    pib_per_capita_ind104                                            numeric,
    valor_agregado_de_las_actividades_de_servicios_ind105            numeric,
    valor_agregado_de_otras_actividades_economicas_ind106            numeric,
    exportaciones_per_capita_ind107                                  numeric,
    exportaciones_de_contenido_tecnologico_ind108                    numeric,
    exportaciones_de_otras_manufacturas_ind109                       numeric,
    exportaciones_de_productos_primarios_ind110                      numeric,
    crecimiento_del_area_de_construccion_de_viviendas_ind111         numeric,
    crecimiento_del_area_de_construccion_de_comercio_ind112          numeric,
    crecimiento_del_area_de_construccion_de_industria_ind113         numeric,
    crecimiento_del_area_de_construccion_de_servicios_ind114         numeric,
    frecuencia_promedio_de_interrupciones_ind115                     numeric,
    duracion_media_de_interrupciones_ind116                          numeric,
    costo_electrico_residencial_ind117                               numeric,
    costo_electrico_industrial_ind118                                numeric,
    costo_electrico_comercial_y_servicios_ind119                     numeric,
    desempleo_ind120                                                 numeric,
    desempleo_de_larga_duracion_ind121                               numeric,
    estabilidad_en_el_empleo_ind122                                  numeric,
    brecha_de_genero_en_empleo_ind123                                numeric,
    aseguramiento_asalariado_ind124                                  numeric,
    aseguramiento_independiente_ind125                               numeric
);
--rollback DROP TABLE tabulados.icn_cantones;
