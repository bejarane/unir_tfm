"""Descarga los tabulados del INEC, MIDEPLAN e ICN y guarda cada cuadro como tabla CSV en ./tabulados.

Uso:
    python descargar_tabulados.py

Las hojas se normalizan (ver normalizar_tabulados.py) para cargarlas a PostgreSQL.
Primero se descargan y normalizan todas; los CSV solo se escriben si no hubo errores.

Los mensajes se muestran en consola y se guardan en tmp/logs/<timestamp>.log
"""

import csv
import io
import logging
import sys
import zipfile
from dataclasses import dataclass
from pathlib import Path

import openpyxl
import requests

from comun import configurar_logs
from normalizar_tabulados import ErrorFormato, Tabla, normalizar

# <raíz del repositorio>/tabulados
TABULADOS_DIR = Path(__file__).resolve().parent.parent / "tabulados"

TIEMPO_ESPERA = 60  # segundos por descarga

URL_INEC = "https://stinecdtiprod01.blob.core.windows.net/inec/admin.inec.cr"
# Hoja de cálculo de Google, exportada completa como xlsx
URL_IDS = "https://docs.google.com/spreadsheets/d/1C2oE-9FPHXF2SZxqkwwzGASlwBW5cYAlG0lXd4jl9KA/export?format=xlsx"


@dataclass(frozen=True)
class Fuente:
    descripcion: str
    url: str
    hojas: dict[str, str]  # nombre de la hoja en el libro -> archivo CSV que se genera


FUENTES = [
    Fuente(
        "Estimaciones de población y vivienda 2022",
        f"{URL_INEC}/2025-06/reResultadosEstimacionPoblacionVivienda2022.xlsx",
        {
            "11": "poblacion_vivienda_cuadro_11.csv",
            "12": "poblacion_vivienda_cuadro_12.csv",
        },
    ),
    Fuente(
        "Estimaciones de indicadores sociales y de vivienda 2022",
        f"{URL_INEC}/2025-06/reResultadosEstimacionesSocialesVivienda2022.xlsx",
        {
            "Cuadro 5": "sociales_vivienda_cuadro_5.csv",
            "Cuadro 7": "sociales_vivienda_cuadro_7.csv",
        },
    ),
    Fuente(
        "Estimaciones de indicadores económicos, condiciones de vida y habitabilidad 2022",
        f"{URL_INEC}/2026-01/reResultadosEstimacionesEcon%C3%B3micosCondicionesdeVidaHabitabilidad2022.xlsx",
        {
            "Cuadro 2": "economicos_cuadro_2.csv",
            "Cuadro 3": "economicos_cuadro_3.csv",
        },
    ),
    Fuente(
        "Índice de Desarrollo Social 2023",
        URL_IDS,
        {f"Tabla {n}": f"ids_tabla_{n}.csv" for n in (4, 15, 16, 17, 18, 19, 20)},
    ),
    Fuente(
        "Índice de Competitividad Nacional 2021-2026",
        "https://icn.cr/wp-content/uploads/2026/11/Puntajes-ICN-2021-2026-Version-Web.xlsx",
        {"Cantones": "icn_cantones.csv"},  # hoja 1 del libro
    ),
]

log = logging.getLogger("descargar_tabulados")


class ErrorDescarga(Exception):
    """El libro no se pudo descargar o no tiene el contenido esperado."""


def descargar_libro(url: str) -> openpyxl.Workbook:
    try:
        resp = requests.get(url, timeout=TIEMPO_ESPERA)
        resp.raise_for_status()
    except requests.RequestException as e:
        raise ErrorDescarga(f"fallo en la descarga: {e}") from e
    try:
        # data_only: si hay fórmulas, se lee su valor calculado
        return openpyxl.load_workbook(io.BytesIO(resp.content), data_only=True)
    except zipfile.BadZipFile:
        tipo = resp.headers.get("Content-Type", "desconocido")
        raise ErrorDescarga(f"la respuesta no es un archivo xlsx (tipo {tipo})") from None


def limpiar_valor(valor):
    """Celda vacía como "" y números enteros sin ".0" (40703.0 -> 40703)."""
    if valor is None:
        return ""
    if isinstance(valor, float) and valor.is_integer():
        return int(valor)
    return valor


def leer_filas(hoja) -> list[list]:
    """Filas de la hoja, sin las filas y columnas vacías del final."""
    filas = [[limpiar_valor(v) for v in fila] for fila in hoja.iter_rows(values_only=True)]
    while filas and all(v == "" for v in filas[-1]):
        filas.pop()
    columnas = max((i + 1 for fila in filas for i, v in enumerate(fila) if v != ""), default=0)
    return [fila[:columnas] for fila in filas]


def guardar_csv(tabla: Tabla, destino: Path) -> None:
    # utf-8-sig antepone la marca BOM; sin ella Excel muestra mal las tildes
    try:
        with destino.open("w", newline="", encoding="utf-8-sig") as archivo:
            escritor = csv.writer(archivo)
            escritor.writerow(tabla.columnas)
            escritor.writerows(tabla.filas)
    except PermissionError:
        raise ErrorDescarga(f"no se puede escribir {destino.name}: ciérrelo en Excel u otro programa") from None


def descargar_hojas(fuente: Fuente) -> dict[str, list[list]]:
    """Filas de las hojas de la fuente, por nombre del CSV que les corresponde."""
    log.info("descargando: %s", fuente.descripcion)
    libro = descargar_libro(fuente.url)

    faltan = [nombre for nombre in fuente.hojas if nombre not in libro.sheetnames]
    if faltan:
        raise ErrorDescarga(f"el libro no tiene las hojas: {', '.join(faltan)}")

    return {archivo: leer_filas(libro[nombre]) for nombre, archivo in fuente.hojas.items()}


def main() -> None:
    configurar_logs()
    try:
        TABULADOS_DIR.mkdir(exist_ok=True)
        log.info("carpeta de destino: %s", TABULADOS_DIR)
        hojas = {}
        for fuente in FUENTES:
            hojas.update(descargar_hojas(fuente))
        for archivo, tabla in sorted(normalizar(hojas).items()):
            guardar_csv(tabla, TABULADOS_DIR / archivo)
            log.info("guardado %s (%d filas, %d columnas)", archivo, len(tabla.filas), len(tabla.columnas))
        log.info("fin de la ejecución")
    except (ErrorDescarga, ErrorFormato) as e:
        log.error("%s", e)
        sys.exit(1)
    except KeyboardInterrupt:
        log.error("ejecución interrumpida por el usuario")
        sys.exit(130)
    except Exception:
        log.exception("la ejecución terminó por un error inesperado")
        sys.exit(1)


if __name__ == "__main__":
    main()
