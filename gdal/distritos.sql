-- Pasa a capas.distritos lo que "make gdal distritos" descargó en
-- capas.distritos_carga, cuyas columnas conservan los nombres del servicio.
-- Los textos quedan en minúsculas y sin tildes (la ñ se conserva), como en el
-- esquema tabulados. Todo en una transacción: si falla, la tabla no cambia.
SET client_encoding = 'UTF8';
BEGIN;

CREATE FUNCTION pg_temp.limpiar(valor text) RETURNS text LANGUAGE sql AS $$
    SELECT translate(lower(regexp_replace(btrim(valor), '\s+', ' ', 'g')),
                     'áéíóúàèìòùäëïöü', 'aeiouaeiouaeiou')
$$;

TRUNCATE capas.distritos;

INSERT INTO capas.distritos (codigo, provincia, canton, distrito, region, geometria)
SELECT "CÓDIGO_DTA",
       pg_temp.limpiar("PROVINCIA"),
       pg_temp.limpiar("CANTÓN"),
       -- Dos distritos se escriben distinto que en el IDS 2023, que es la referencia
       CASE "CÓDIGO_DTA"
           WHEN 30403 THEN 'pejibaye'    -- el servicio dice "Pejivalle"
           WHEN 40105 THEN 'varablanca'  -- el servicio dice "Vara Blanca"
           ELSE pg_temp.limpiar("DISTRITO")
       END,
       pg_temp.limpiar("REGIÓN"),
       geometria
FROM capas.distritos_carga;

DROP TABLE capas.distritos_carga;
COMMIT;
