"""Utilidades compartidas por los scripts: logs, variables de entorno y conexión a la base."""

import logging
import os
from datetime import datetime
from pathlib import Path

import psycopg

# Carpeta de logs: <raíz del repositorio>/tmp/logs
LOGS_DIR = Path(__file__).resolve().parent.parent / "tmp" / "logs"

# Base de datos levantada con docker_env (puerto 5432 publicado en local)
DB_HOST = "localhost"
DB_PORT = 5432
DB_NAME = "proyecto"
DB_USER = "postgres"

log = logging.getLogger(__name__)


class ErrorConfiguracion(Exception):
    """Falta algo necesario para ejecutar el script (argumentos, variables de entorno)."""


def variable_entorno(nombre: str) -> str:
    valor = os.environ.get(nombre)
    if not valor:
        raise ErrorConfiguracion(f"debe definir la variable de entorno {nombre}")
    return valor


def configurar_logs() -> None:
    """Envía los mensajes a la consola y a un archivo con el timestamp de la ejecución."""
    LOGS_DIR.mkdir(parents=True, exist_ok=True)
    archivo = LOGS_DIR / f"{datetime.now():%Y%m%d_%H%M%S}.log"
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s %(levelname)s %(message)s",
        handlers=[logging.StreamHandler(), logging.FileHandler(archivo, encoding="utf-8")],
    )
    log.info("log de esta ejecución: %s", archivo)


def conectar() -> psycopg.Connection:
    """Abre una conexión en modo autocommit; la contraseña sale de POSTGISPASS."""
    return psycopg.connect(
        host=DB_HOST,
        port=DB_PORT,
        dbname=DB_NAME,
        user=DB_USER,
        password=variable_entorno("POSTGISPASS"),
        autocommit=True,
    )
