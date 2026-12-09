--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-005-crear-schema-capas
-- Capas externas que se cruzan con las fincas (no son datos propios del proyecto)
CREATE SCHEMA capas;
--rollback DROP SCHEMA capas;

--changeset emmanuel.rodriguez:patch-005-crear-tabla-zonas-homogeneas-ont
-- Zonas homogéneas del Órgano de Normalización Técnica (Ministerio de Hacienda), del
-- WFS https://sig.hacienda.go.cr/server/services/Zonas_Homogeneas_ONT/MapServer/WFSServer
-- Se carga con "make gdal hacienda". Los largos son los que declara el servicio.
CREATE TABLE capas.zonas_homogeneas_ont (
    id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    cod_zonah       varchar(10),
    nombre_zonah    varchar(255),
    valor           numeric(15,2),
    tipo_de_uso     varchar(5),
    geometria       geometry(MultiPolygon, 8908) NOT NULL
);
CREATE INDEX ix_zonas_homogeneas_ont_geometria ON capas.zonas_homogeneas_ont USING gist (geometria);
--rollback DROP TABLE capas.zonas_homogeneas_ont;
