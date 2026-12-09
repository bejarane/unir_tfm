--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-004-extension-postgis
CREATE EXTENSION IF NOT EXISTS postgis;
--rollback DROP EXTENSION IF EXISTS postgis;

--changeset emmanuel.rodriguez:patch-004-crear-tabla-fincas
-- Predios del catastro (SNIT), una fila por cada predio que devuelve el buscador
-- para una provincia y matrícula. Cada finca se descarga una sola vez aunque
-- aparezca en varios edictos; la relación con los edictos está en fincas_procesadas.
CREATE TABLE datos.fincas (
    id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    provincia       smallint NOT NULL,
    matricula       integer NOT NULL,
    zona            varchar(10) NOT NULL,
    id_predio       varchar(50),
    identificador   varchar(20),
    plano           varchar(20),
    atributos       jsonb NOT NULL,
    geometria       geometry(MultiPolygon, 8908) NOT NULL,
    -- ST_Centroid puede caer fuera de un polígono cóncavo; ST_PointOnSurface siempre cae dentro
    centroide       geometry(Point, 8908) GENERATED ALWAYS AS (ST_Centroid(geometria)) STORED,
    punto_interior  geometry(Point, 8908) GENERATED ALWAYS AS (ST_PointOnSurface(geometria)) STORED,
    fecha_captura   timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ck_fincas_provincia CHECK (provincia BETWEEN 1 AND 7),
    CONSTRAINT ck_fincas_zona CHECK (zona IN ('zona_1', 'zona_2'))
);
CREATE INDEX ix_fincas_provincia_matricula ON datos.fincas (provincia, matricula);
CREATE INDEX ix_fincas_geometria ON datos.fincas USING gist (geometria);
--rollback DROP TABLE datos.fincas;

--changeset emmanuel.rodriguez:patch-004-crear-tabla-fincas-procesadas
-- Resultado de la consulta al SNIT por cada matrícula de cada edicto
CREATE TABLE datos.fincas_procesadas (
    matricula       integer NOT NULL,
    referencia      integer NOT NULL,
    provincia       smallint,
    estado          varchar(20) NOT NULL,
    zona            varchar(20),
    predios         integer NOT NULL DEFAULT 0,
    error           text,
    fecha_proceso   timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT pk_fincas_procesadas PRIMARY KEY (matricula, referencia),
    CONSTRAINT ck_fincas_procesadas_provincia CHECK (provincia BETWEEN 1 AND 7),
    CONSTRAINT ck_fincas_procesadas_estado
        CHECK (estado IN ('descargada', 'no_encontrada', 'sin_provincia', 'error'))
);
CREATE INDEX ix_fincas_procesadas_provincia_matricula ON datos.fincas_procesadas (provincia, matricula);
--rollback DROP TABLE datos.fincas_procesadas;
