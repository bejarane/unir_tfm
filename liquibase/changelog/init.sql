--liquibase formatted sql

-- CREATE DATABASE no puede ejecutarse dentro de una transacción
-- y no admite IF NOT EXISTS, de ahí runInTransaction y la precondición.

--changeset emmanuel.rodriguez:init-001-crear-base-datos-proyecto runInTransaction:false
--preconditions onFail:MARK_RAN
--precondition-sql-check expectedResult:0 SELECT count(*) FROM pg_database WHERE datname = 'proyecto'
CREATE DATABASE proyecto;
--rollback DROP DATABASE proyecto;
