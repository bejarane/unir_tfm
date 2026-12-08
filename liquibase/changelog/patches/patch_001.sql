--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-001-crear-schema-datos
CREATE SCHEMA datos;
--rollback DROP SCHEMA datos;

--changeset emmanuel.rodriguez:patch-001-crear-tabla-boletines
CREATE TABLE datos.boletines (
    id                 bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    numero_publicacion integer     NOT NULL,
    anho               smallint    NOT NULL,
    fecha_publicacion  date        NOT NULL,
    fecha_captura      timestamptz NOT NULL DEFAULT now(),
    id_publicacion     varchar(20),
    -- text admite hasta 1 GB; los valores grandes se comprimen y se guardan
    -- fuera de la fila (TOAST). lz4 comprime y descomprime más rápido que pglz.
    contenido          text        COMPRESSION lz4 NOT NULL,
    -- SHA-256 en hexadecimal de contenido (UTF-8); lo calcula el trigger.
    hash_contenido     char(64)    NOT NULL,
    CONSTRAINT uq_boletines_numero_publicacion_anho UNIQUE (numero_publicacion, anho)
);
--rollback DROP TABLE datos.boletines;

--changeset emmanuel.rodriguez:patch-001-funcion-hash-contenido splitStatements:false
-- No puede ser una columna generada: convert_to() es STABLE, no IMMUTABLE.
CREATE FUNCTION datos.boletines_calcular_hash()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.hash_contenido := encode(sha256(convert_to(NEW.contenido, 'UTF8')), 'hex');
    RETURN NEW;
END;
$$;
--rollback DROP FUNCTION datos.boletines_calcular_hash();

--changeset emmanuel.rodriguez:patch-001-trigger-hash-contenido
CREATE TRIGGER trg_boletines_hash_contenido
BEFORE INSERT OR UPDATE OF contenido ON datos.boletines
FOR EACH ROW EXECUTE FUNCTION datos.boletines_calcular_hash();
--rollback DROP TRIGGER trg_boletines_hash_contenido ON datos.boletines;
