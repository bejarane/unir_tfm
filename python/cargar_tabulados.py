"""Carga en PostgreSQL los CSV de ./tabulados (esquema tabulados, patch 006).

Uso:
    python cargar_tabulados.py

Las columnas de destino se toman del encabezado de cada archivo, así que para cargar
otro CSV basta con crear su tabla y añadirlo a TABLAS. Cada tabla se vacía y se
vuelve a llenar, todo en una sola transacción: si algo falla, no cambia ninguna.

Variables de entorno:
    POSTGISPASS  contraseña del usuario postgres de la base de datos

Los mensajes se muestran en consola y se guardan en tmp/logs/<timestamp>.log
"""

import csv
import logging
import sys
from pathlib import Path

import psycopg
from psycopg import sql

from comun import ErrorConfiguracion, conectar, configurar_logs

# <raíz del repositorio>/tabulados
TABULADOS_DIR = Path(__file__).resolve().parent.parent / "tabulados"

# archivo CSV en ./tabulados -> tabla de destino
TABLAS = {
    "economicos_cuadro_2.csv": "tabulados.economicos_cuadro_2",
    "economicos_cuadro_3.csv": "tabulados.economicos_cuadro_3",
    "icn_cantones.csv": "tabulados.icn_cantones",
    "ids_tabla_4.csv": "tabulados.ids_tabla_4",
    "ids_tabla_15.csv": "tabulados.ids_tabla_15",
    "ids_tabla_16.csv": "tabulados.ids_tabla_16",
    "ids_tabla_17.csv": "tabulados.ids_tabla_17",
    "ids_tabla_18.csv": "tabulados.ids_tabla_18",
    "ids_tabla_19.csv": "tabulados.ids_tabla_19",
    "ids_tabla_20.csv": "tabulados.ids_tabla_20",
    "poblacion_vivienda_cuadro_11.csv": "tabulados.poblacion_vivienda_cuadro_11",
    "poblacion_vivienda_cuadro_12.csv": "tabulados.poblacion_vivienda_cuadro_12",
    "sociales_vivienda_cuadro_5.csv": "tabulados.sociales_vivienda_cuadro_5",
    "sociales_vivienda_cuadro_7.csv": "tabulados.sociales_vivienda_cuadro_7",
}

log = logging.getLogger("cargar_tabulados")


class ErrorCarga(Exception):
    """Un archivo no se pudo leer o cargar."""


def leer_csv(ruta: Path) -> tuple[list[str], list[list[str | None]]]:
    """Encabezado y filas del archivo; las celdas vacías se cargan como NULL."""
    try:
        # utf-8-sig descarta la marca BOM que antepone make python tabulados
        with ruta.open(newline="", encoding="utf-8-sig") as archivo:
            lector = csv.reader(archivo)
            columnas = next(lector, None)
            filas = [[valor if valor != "" else None for valor in fila] for fila in lector]
    except FileNotFoundError:
        raise ErrorCarga(f"no existe {ruta}: ejecute antes make python tabulados") from None
    except PermissionError:
        raise ErrorCarga(f"no se puede leer {ruta.name}: ciérrelo en Excel u otro programa") from None
    except UnicodeDecodeError:
        raise ErrorCarga(f"{ruta.name} no está en UTF-8 (¿se volvió a guardar desde Excel?)") from None
    if not columnas or not filas:
        raise ErrorCarga(f"{ruta.name} no tiene datos")
    return columnas, filas


def cargar_tabla(conn: psycopg.Connection, tabla: str, columnas: list[str], filas: list) -> None:
    destino = sql.Identifier(*tabla.split("."))
    copiar = sql.SQL("COPY {} ({}) FROM STDIN").format(destino, sql.SQL(", ").join(map(sql.Identifier, columnas)))

    conn.execute(sql.SQL("TRUNCATE {}").format(destino))
    with conn.cursor() as cursor, cursor.copy(copiar) as copia:
        for fila in filas:
            copia.write_row(fila)


def cargar() -> None:
    # Se leen todos los archivos antes de tocar la base
    contenidos = {archivo: leer_csv(TABULADOS_DIR / archivo) for archivo in TABLAS}

    with conectar() as conn, conn.transaction():
        for archivo, tabla in TABLAS.items():
            columnas, filas = contenidos[archivo]
            try:
                cargar_tabla(conn, tabla, columnas, filas)
            except psycopg.errors.UndefinedTable:
                raise ErrorCarga(f"no existe la tabla {tabla}: ejecute antes make migrate") from None
            except psycopg.Error as e:
                raise ErrorCarga(f"{archivo} -> {tabla}: {e}") from e
            log.info("%s -> %s (%d filas)", archivo, tabla, len(filas))
    log.info("cambios confirmados")


def main() -> None:
    configurar_logs()
    try:
        cargar()
        log.info("fin de la ejecución")
    except ErrorConfiguracion as e:
        log.error("%s", e)
        sys.exit(2)
    except ErrorCarga as e:
        log.error("%s; no se modificó ninguna tabla", e)
        sys.exit(1)
    except KeyboardInterrupt:
        log.error("ejecución interrumpida por el usuario")
        sys.exit(130)
    except Exception:
        log.exception("la ejecución terminó por un error inesperado")
        sys.exit(1)


if __name__ == "__main__":
    main()
