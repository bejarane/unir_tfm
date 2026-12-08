--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-003-edictos-moneda
-- Moneda de las bases del remate: CRC (colones) o USD (dólares)
ALTER TABLE datos.edictos
    ADD COLUMN moneda varchar(3),
    ADD CONSTRAINT ck_edictos_moneda CHECK (moneda IN ('CRC', 'USD'));
--rollback ALTER TABLE datos.edictos DROP COLUMN moneda;

--changeset emmanuel.rodriguez:patch-003-edictos-bases-numeric
-- Las bases traen céntimos: se pasan de integer a numeric(15,2)
ALTER TABLE datos.edictos
    ALTER COLUMN primera_base TYPE numeric(15,2),
    ALTER COLUMN segunda_base TYPE numeric(15,2),
    ALTER COLUMN tercera_base TYPE numeric(15,2);
--rollback ALTER TABLE datos.edictos ALTER COLUMN primera_base TYPE integer, ALTER COLUMN segunda_base TYPE integer, ALTER COLUMN tercera_base TYPE integer;

--changeset emmanuel.rodriguez:patch-003-edictos-textos-50
-- Hay nombres de distrito más largos que 20 caracteres ("san isidro de el general")
ALTER TABLE datos.edictos
    ALTER COLUMN partido  TYPE varchar(50),
    ALTER COLUMN distrito TYPE varchar(50),
    ALTER COLUMN canton   TYPE varchar(50);
--rollback ALTER TABLE datos.edictos ALTER COLUMN partido TYPE varchar(20), ALTER COLUMN distrito TYPE varchar(20), ALTER COLUMN canton TYPE varchar(20);

--changeset emmanuel.rodriguez:patch-003-crear-tabla-edictos-fallidos
-- Edictos que no se pudieron extraer completos, para revisarlos y ajustar el algoritmo.
-- Mismas columnas que datos.edictos, salvo que matricula puede quedar vacía,
-- más el motivo del fallo y el texto del edicto.
CREATE TABLE datos.edictos_fallidos (
    id                 bigint        GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    numero_publicacion integer       NOT NULL,
    anho               smallint      NOT NULL,
    partido            varchar(50),
    matricula          integer,
    distrito           varchar(50),
    canton             varchar(50),
    provincia          varchar(20),
    area               numeric(14,2),
    primera_base       numeric(15,2),
    segunda_base       numeric(15,2),
    tercera_base       numeric(15,2),
    moneda             varchar(3),
    expediente         varchar(50),
    juzgado            varchar(100),
    referencia         integer       NOT NULL,
    -- sin_identificar: no se reconoce como terreno ni como vehículo
    -- sin_matricula:   es un terreno, pero no se encontró la matrícula de la finca
    motivo             varchar(20)   NOT NULL,
    texto              text          NOT NULL,
    CONSTRAINT ck_edictos_fallidos_moneda CHECK (moneda IN ('CRC', 'USD')),
    CONSTRAINT ck_edictos_fallidos_motivo CHECK (motivo IN ('sin_identificar', 'sin_matricula')),
    CONSTRAINT fk_edictos_fallidos_boletines
        FOREIGN KEY (numero_publicacion, anho)
        REFERENCES datos.boletines (numero_publicacion, anho)
);
CREATE INDEX ix_edictos_fallidos_anho_numero_publicacion
    ON datos.edictos_fallidos (anho, numero_publicacion);
--rollback DROP TABLE datos.edictos_fallidos;

--changeset emmanuel.rodriguez:patch-003-crear-tabla-boletines-procesados
-- Una fila por boletín procesado por extraer_edictos.py, con las métricas del resultado.
-- Los porcentajes (0-100) indican en qué parte de las fincas guardadas se rellenó cada campo;
-- quedan vacíos si el boletín no tiene fincas.
CREATE TABLE datos.boletines_procesados (
    numero_publicacion      integer       NOT NULL,
    anho                    smallint      NOT NULL,
    fecha_proceso           timestamptz   NOT NULL DEFAULT now(),
    edictos_totales         integer       NOT NULL,
    edictos_vehiculos       integer       NOT NULL,
    edictos_fincas          integer       NOT NULL,
    edictos_sin_identificar integer       NOT NULL,
    fincas_guardadas        integer       NOT NULL,
    fincas_sin_matricula    integer       NOT NULL,
    pct_partido             numeric(5,2),
    pct_distrito            numeric(5,2),
    pct_canton              numeric(5,2),
    pct_provincia           numeric(5,2),
    pct_area                numeric(5,2),
    pct_primera_base        numeric(5,2),
    pct_segunda_base        numeric(5,2),
    pct_tercera_base        numeric(5,2),
    pct_moneda              numeric(5,2),
    pct_expediente          numeric(5,2),
    pct_juzgado             numeric(5,2),
    CONSTRAINT pk_boletines_procesados PRIMARY KEY (numero_publicacion, anho),
    CONSTRAINT fk_boletines_procesados_boletines
        FOREIGN KEY (numero_publicacion, anho)
        REFERENCES datos.boletines (numero_publicacion, anho)
);
--rollback DROP TABLE datos.boletines_procesados;
