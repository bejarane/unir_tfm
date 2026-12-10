"""Descarga boletines judiciales de Nexus PJ y los guarda en datos.boletines.

Uso:
    python download_boletines.py <anho> <numero_inicial> <numero_final>

Ejemplo:
    python download_boletines.py 2023 1 250

Los boletines del rango se descargan en orden aleatorio.

Variables de entorno:
    PJCOOKIE     valor de la cabecera Cookie para la API de Nexus PJ
    POSTGISPASS  contraseña del usuario postgres de la base de datos

Los mensajes se muestran en consola y se guardan en tmp/logs/<timestamp>.log
"""

import argparse
import logging
import random
import sys
import time
from dataclasses import dataclass
from datetime import date

import psycopg
import requests

from comun import ErrorConfiguracion, conectar, configurar_logs, variable_entorno

API_URL = "https://nexuspj.poder-judicial.go.cr/api/search"

# Pausa aleatoria entre llamadas a la API, en segundos, para no saturar el servidor
PAUSA_MIN_SEGUNDOS = 60
PAUSA_MAX_SEGUNDOS = 300

# Reintentos cuando falla la descarga de un boletín por un problema del servidor
INTENTOS = 3  # intentos en total, contando el primero
ESPERA_ENTRE_INTENTOS = 15  # segundos

# Valores que se guardan cuando un boletín no se puede descargar
CONTENIDO_ERROR = "ERROR"
FECHA_ERROR = date(1970, 1, 1)  # epoch 0

# Meses abreviados en español, tal como aparecen en el campo date ("21-Dic-2023")
MESES = {
    "ene": 1, "feb": 2, "mar": 3, "abr": 4, "may": 5, "jun": 6,
    "jul": 7, "ago": 8, "sep": 9, "set": 9, "oct": 10, "nov": 11, "dic": 12,
}

log = logging.getLogger("download_boletines")


@dataclass
class Boletin:
    content: str
    numeroDocumento: str
    anno: str
    idDocument: str
    date: str


class ErrorDescarga(Exception):
    """El boletín no se pudo obtener o sus datos no son válidos."""


class EjecucionDetenida(Exception):
    """Un boletín falló: se marcó como ERROR y la ejecución se detiene."""


def buscar(sesion: requests.Session, numero: int, anno: int, size: int = 10, page: int = 1) -> dict:
    """Envía la búsqueda y devuelve la respuesta JSON completa."""
    payload = {
        "q": f'tipoInformacion:"Boletín Judicial" AND numeroDocumento:[{numero} TO {numero}] AND anno:({anno})',
        "advanced": False,
        "facets": "",
        "size": size,
        "page": page,
        "exp": "",
        "isFav": False,
        "isCart": False,
    }
    resp = sesion.post(API_URL, json=payload, timeout=30)
    resp.raise_for_status()
    return resp.json()


def extraer_boletines(respuesta: dict) -> list[Boletin]:
    """Convierte cada hit de la respuesta en un objeto Boletin."""
    return [
        Boletin(
            content=hit.get("content", ""),
            numeroDocumento=hit.get("numeroDocumento", ""),
            anno=hit.get("anno", ""),
            idDocument=hit.get("idDocument", ""),
            date=hit.get("date", ""),
        )
        for hit in respuesta.get("hits", [])
    ]


def convertir_fecha(valor: str) -> date:
    """Convierte una fecha con formato "21-Dic-2023" en un objeto date."""
    try:
        dia, mes, anho = str(valor).strip().split("-")
        return date(int(anho), MESES[mes.lower()], int(dia))
    except (ValueError, KeyError):
        raise ErrorDescarga(f"formato de fecha no reconocido: {valor!r}") from None


def es_reintentable(error: Exception) -> bool:
    """Fallos del servidor: sin respuesta, respuesta cortada, HTTP 5xx o que no es JSON."""
    if isinstance(error, requests.HTTPError):
        return error.response.status_code >= 500
    return isinstance(error, (requests.Timeout, requests.ConnectionError,
                              requests.exceptions.ChunkedEncodingError, requests.JSONDecodeError))


def buscar_con_reintentos(sesion: requests.Session, anho: int, numero: int) -> dict:
    """Como buscar(), repitiendo la petición hasta INTENTOS veces si falla el servidor.

    Un error HTTP 4xx (p. ej. cookie rechazada) no se reintenta: repetir la misma
    petición no lo arregla.
    """
    for intento in range(1, INTENTOS + 1):
        try:
            return buscar(sesion, numero, anho)
        except requests.RequestException as e:
            if not es_reintentable(e):
                raise ErrorDescarga(f"fallo en la petición: {e}") from e
            if intento == INTENTOS:
                raise ErrorDescarga(f"fallo en la petición tras {INTENTOS} intentos: {e}") from e
            log.warning("[%d/%d] intento %d de %d fallido (%s); se reintenta en %d s",
                        anho, numero, intento, INTENTOS, e, ESPERA_ENTRE_INTENTOS)
            time.sleep(ESPERA_ENTRE_INTENTOS)


def obtener_boletin(sesion: requests.Session, anho: int, numero: int) -> Boletin:
    """Descarga el boletín y comprueba que la API devuelva exactamente un resultado.

    Una respuesta sin resultados o duplicada no se reintenta.
    """
    boletines = extraer_boletines(buscar_con_reintentos(sesion, anho, numero))

    if not boletines:
        raise ErrorDescarga("la API no devolvió resultados")
    if len(boletines) > 1:
        documentos = ", ".join(f"{b.numeroDocumento} ({b.idDocument})" for b in boletines)
        raise ErrorDescarga(f"duplicado: la API devolvió {len(boletines)} resultados, documentos: {documentos}")
    return boletines[0]


def ya_descargado(conn: psycopg.Connection, anho: int, numero: int) -> bool:
    """True si el boletín ya está en la tabla con un contenido distinto de ERROR."""
    fila = conn.execute(
        """
        SELECT 1
        FROM datos.boletines
        WHERE anho = %s
          AND numero_publicacion = %s
          AND contenido <> %s
        """,
        (anho, numero, CONTENIDO_ERROR),
    ).fetchone()
    return fila is not None


def guardar(
    conn: psycopg.Connection,
    numero: int,
    anho: int,
    fecha_publicacion: date,
    id_publicacion: str | None,
    contenido: str,
) -> None:
    """Inserta el boletín. Si ya existía (con contenido ERROR), lo sustituye."""
    conn.execute(
        """
        INSERT INTO datos.boletines
            (numero_publicacion, anho, fecha_publicacion, id_publicacion, contenido)
        VALUES (%s, %s, %s, %s, %s)
        ON CONFLICT (numero_publicacion, anho) DO UPDATE SET
            fecha_publicacion = EXCLUDED.fecha_publicacion,
            fecha_captura     = now(),
            id_publicacion    = EXCLUDED.id_publicacion,
            contenido         = EXCLUDED.contenido
        """,
        (numero, anho, fecha_publicacion, id_publicacion, contenido),
    )


def guardar_boletin(conn: psycopg.Connection, boletin: Boletin) -> None:
    try:
        numero = int(boletin.numeroDocumento)
        anho = int(boletin.anno)
    except ValueError:
        raise ErrorDescarga(
            f"número o año no numérico: numeroDocumento={boletin.numeroDocumento!r}, anno={boletin.anno!r}"
        ) from None
    fecha = convertir_fecha(boletin.date)
    guardar(conn, numero, anho, fecha, boletin.idDocument, boletin.content)


def guardar_error(conn: psycopg.Connection, anho: int, numero: int) -> None:
    guardar(conn, numero, anho, FECHA_ERROR, None, CONTENIDO_ERROR)


def descargar(anho: int, inicio: int, fin: int) -> None:
    sesion = requests.Session()
    sesion.headers.update(
        {
            "Content-Type": "application/json",
            "Accept": "application/json",
            "Cookie": variable_entorno("PJCOOKIE"),
        }
    )

    # Todos los números del rango, cada uno una vez, en orden aleatorio
    numeros = random.sample(range(inicio, fin + 1), fin - inicio + 1)

    with conectar() as conn:
        hubo_llamada = False
        for numero in numeros:
            if ya_descargado(conn, anho, numero):
                log.info("[%d/%d] ya descargado, se omite", anho, numero)
                continue

            # La pausa va entre llamadas: no antes de la primera ni tras la última,
            # y los boletines omitidos no la provocan porque no llaman a la API.
            if hubo_llamada:
                pausa = random.uniform(PAUSA_MIN_SEGUNDOS, PAUSA_MAX_SEGUNDOS)
                log.info("[%d/%d] esperando %.1f s antes de la siguiente llamada", anho, numero, pausa)
                time.sleep(pausa)
            hubo_llamada = True

            try:
                boletin = obtener_boletin(sesion, anho, numero)
                guardar_boletin(conn, boletin)
                log.info("[%d/%d] guardado %s (%d caracteres)", anho, numero, boletin.idDocument, len(boletin.content))
            except (ErrorDescarga, psycopg.Error) as e:
                log.error("[%d/%d] %s; se marca como ERROR", anho, numero, e)
                try:
                    guardar_error(conn, anho, numero)
                except psycopg.Error as e2:
                    log.error("[%d/%d] no se pudo marcar como ERROR: %s", anho, numero, e2)
                raise EjecucionDetenida(f"ejecución detenida por el error en el boletín {anho}/{numero}") from e


def leer_argumentos() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Descarga boletines judiciales de Nexus PJ a la base de datos.")
    parser.add_argument("anho", type=int, help="año de los boletines")
    parser.add_argument("inicio", type=int, help="número del primer boletín a descargar")
    parser.add_argument("fin", type=int, help="número del último boletín a descargar (incluido)")

    # argparse escribe sus errores directamente en consola; se redirigen al log
    def error(mensaje: str):
        raise ErrorConfiguracion(f"{mensaje}. {parser.format_usage().strip()}")

    parser.error = error
    args = parser.parse_args()

    if args.fin < args.inicio:
        parser.error("el número final debe ser mayor o igual que el inicial")
    return args


def main() -> None:
    # Los logs se configuran antes que nada para que todos los mensajes,
    # incluidos los errores de argumentos, salgan en consola y en el archivo.
    configurar_logs()
    try:
        args = leer_argumentos()
        log.info("inicio: año %d, boletines del %d al %d", args.anho, args.inicio, args.fin)
        descargar(args.anho, args.inicio, args.fin)
        log.info("fin de la ejecución")
    except ErrorConfiguracion as e:
        log.error("%s", e)
        sys.exit(2)
    except EjecucionDetenida as e:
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
