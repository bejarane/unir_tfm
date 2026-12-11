--liquibase formatted sql

--changeset emmanuel.rodriguez:patch-009-edictos-hipotecaria
-- Marca los edictos que dicen "ejecución hipotecaria", "ejecución prendaria
-- hipotecaria" o "proceso hipotecario". Queda vacío (NULL) en las filas ya extraídas
-- hasta volver a correr "make python extract".
ALTER TABLE datos.edictos ADD COLUMN hipotecaria boolean;
ALTER TABLE datos.edictos_fallidos ADD COLUMN hipotecaria boolean;
COMMENT ON COLUMN datos.edictos.hipotecaria IS 'true si el texto del edicto contiene "ejecución hipotecaria", "ejecución prendaria hipotecaria" o "proceso hipotecario" (sin distinguir mayúsculas ni tildes; las dos primeras también con las palabras pegadas o unidas por "_", "/" o "-"); false si no contiene ninguna. Un false no descarta que el remate sea hipotecario con otra redacción. NULL: fila extraída antes de existir el campo.';
COMMENT ON COLUMN datos.edictos_fallidos.hipotecaria IS 'Igual que datos.edictos.hipotecaria.';
--rollback ALTER TABLE datos.edictos DROP COLUMN hipotecaria;
--rollback ALTER TABLE datos.edictos_fallidos DROP COLUMN hipotecaria;
