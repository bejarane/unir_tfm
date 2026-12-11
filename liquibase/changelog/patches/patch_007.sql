--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-007-crear-tabla-distritos
-- Límite distrital de la División Territorial Administrativa (IGN), del WFS
-- https://geos.snitcr.go.cr/be/IGN_5_CO/wfs, capa IGN_5_CO:limitedistrital_5k
-- Se carga con "make gdal distritos". Textos en minúsculas y sin tildes.
-- codigo es el atributo CÓDIGO_DTA del servicio (provincia, cantón y distrito), el
-- mismo codigo_pcd de tabulados.ids_tabla_4. El atributo CÓDIGO no sirve: vale lo
-- mismo en todas las filas.
CREATE TABLE capas.distritos (
    codigo      integer PRIMARY KEY,
    provincia   text NOT NULL,
    canton      text NOT NULL,
    distrito    text NOT NULL,
    region      text NOT NULL,
    geometria   geometry(MultiPolygon, 8908) NOT NULL
);
CREATE INDEX ix_distritos_geometria ON capas.distritos USING gist (geometria);
--rollback DROP TABLE capas.distritos;
