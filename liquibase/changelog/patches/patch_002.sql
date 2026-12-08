--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-002-crear-tabla-edictos
CREATE TABLE datos.edictos (
    id                 bigint        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    numero_publicacion integer       NOT NULL,
    anho               smallint      NOT NULL,
    partido            varchar(20),
    matricula          integer       NOT NULL,
    distrito           varchar(20),
    canton             varchar(20),
    provincia          varchar(20),
    -- Área en metros cuadrados, con hasta dos decimales
    area               numeric(14,2),
    primera_base       integer,
    segunda_base       integer,
    tercera_base       integer,
    expediente         varchar(50),
    juzgado            varchar(100),
    referencia         integer       NOT NULL,
    -- Cada edicto pertenece a un boletín existente (mismo número y año)
    CONSTRAINT fk_edictos_boletines
        FOREIGN KEY (numero_publicacion, anho)
        REFERENCES datos.boletines (numero_publicacion, anho)
);
--rollback DROP TABLE datos.edictos;

--changeset emmanuel.rodriguez:patch-002-indice-edictos
-- anho y numero_publicacion van primero para que el índice sirva también
-- en las búsquedas que solo filtran por año y número de publicación.
CREATE INDEX ix_edictos_anho_numero_publicacion_referencia
    ON datos.edictos (anho, numero_publicacion, referencia);
--rollback DROP INDEX datos.ix_edictos_anho_numero_publicacion_referencia;
