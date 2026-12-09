"""Descarga del catastro del SNIT los predios de las fincas rematadas.

Uso:
    python descargar_fincas.py <anho> <inicio> <fin> [--limite N]

Ejemplo:
    python descargar_fincas.py 2023 1 250
    python descargar_fincas.py 2023 123 123 --limite 3

Toma las fincas de datos.edictos de los boletines del año <anho>, del número
<inicio> al <fin>, sin repetir matrícula y referencia, y para cada una:

1. Si ya se procesó (en datos.fincas_procesadas, sin error), la omite.
2. Si la misma provincia y matrícula ya se descargó para otro edicto, reutiliza
   ese resultado sin volver a llamar al SNIT.
3. Si no, consulta el buscador del visor del SNIT por provincia y matrícula y
   guarda cada predio devuelto en datos.fincas (geometría y todos sus campos).
4. Registra el resultado en datos.fincas_procesadas: zona, no encontrada o error.

Si una descarga falla tras agotar los reintentos, se registra el error y la
ejecución se detiene.

Variables de entorno:
    POSTGISPASS  contraseña del usuario postgres de la base de datos

Los mensajes se muestran en consola y se guardan en tmp/logs/<timestamp>.log
"""

import argparse
import json
import logging
import re
import sys
import time
from dataclasses import dataclass

import psycopg
import requests
from psycopg.types.json import Jsonb

from comun import ErrorConfiguracion, conectar, configurar_logs

# Buscador que usa por dentro el visor público del SNIT (no es una API publicada)
URL_BUSQUEDA = "https://www.snitcr.go.cr/Visor/services/siri"

# Pausa fija entre llamadas al SNIT, en segundos
PAUSA_SEGUNDOS = 2

# Reintentos, igual que el plugin SIRI CR (wms.py): el servicio responde de forma
# intermitente. Espera creciente entre intentos: 1,5 s, 2,25 s, 3,4 s, 4 s, 4 s.
INTENTOS = 6
ESPERA_ENTRE_INTENTOS = 1.0
ESPERA_MAXIMA = 4.0
TIEMPO_ESPERA = 60  # segundos por petición; con el servicio degradado tarda 24-25 s

# CRS de la tabla datos.fincas y del buscador cuando no declara el suyo
SRID = 8908  # CR-SIRGAS / CRTM05

# Código de provincia que espera el buscador, a partir del nombre normalizado
# (en minúsculas y sin tildes) que guarda extraer_edictos.py
PROVINCIAS = {
    "san jose": 1,
    "alajuela": 2,
    "cartago": 3,
    "heredia": 4,
    "guanacaste": 5,
    "puntarenas": 6,
    "limon": 7,
}

log = logging.getLogger("descargar_fincas")


@dataclass
class FincaEdicto:
    matricula: int
    referencia: int
    provincia: int | None


@dataclass
class Predio:
    zona: str
    id_predio: str | None
    identificador: str | None
    plano: str | None
    atributos: dict
    geometria: str  # GeoJSON
    srid: int


class ErrorDescarga(Exception):
    """El SNIT no respondió bien tras agotar los reintentos."""


class EjecucionDetenida(Exception):
    """Una finca falló: se registró el error y la ejecución se detiene."""


# --------------------------------------------------------------------------
# SNIT
# --------------------------------------------------------------------------

def espera(intento: int) -> float:
    """Espera antes del reintento número `intento` (1, 2, ...), como en el plugin."""
    return min(ESPERA_ENTRE_INTENTOS * (1.5 ** intento), ESPERA_MAXIMA)


def pedir(sesion: requests.Session, provincia: int, matricula: int) -> dict:
    """Consulta el buscador por finca y devuelve la respuesta JSON.

    Solo se reintentan los fallos del servidor:
    - tiempo de espera agotado o conexión caída;
    - error HTTP 5xx;
    - página HTML de error en vez de JSON: así responde el SNIT cuando falla de
      forma intermitente (redirige a /Geoservicios/error).

    No se reintenta una respuesta válida sin resultados (finca no encontrada):
    quien llama la registra como tal. Tampoco un error HTTP 4xx, porque repetir
    la misma petición no lo arregla: se lanza ErrorDescarga de inmediato.
    """
    params = {"tipoquery": "finca", "finca": str(matricula).zfill(7), "provincia": str(provincia)}
    error = None
    for intento in range(INTENTOS):
        if intento:
            pausa = espera(intento)
            log.warning("intento %d de %d fallido (%s); se reintenta en %.2f s", intento, INTENTOS, error, pausa)
            time.sleep(pausa)
        try:
            resp = sesion.get(URL_BUSQUEDA, params=params, timeout=TIEMPO_ESPERA)
        except (requests.Timeout, requests.ConnectionError) as e:
            error = f"sin respuesta del servidor: {e}"
            continue
        except requests.RequestException as e:
            raise ErrorDescarga(f"no se pudo hacer la petición: {e}") from e

        if resp.status_code >= 500:
            error = f"error del servidor HTTP {resp.status_code}"
            continue
        if resp.status_code >= 400:
            raise ErrorDescarga(f"el SNIT rechazó la petición con HTTP {resp.status_code}: {resp.url}")
        try:
            return resp.json()
        except ValueError:
            error = "página de error en vez de JSON: " + resp.text[:200]
    raise ErrorDescarga(f"el SNIT no respondió tras {INTENTOS} intentos: {error}")


def srid_coleccion(coleccion: dict) -> int:
    """SRID que declara el FeatureCollection ("urn:ogc:def:crs:EPSG::8908")."""
    try:
        nombre = coleccion["crs"]["properties"]["name"]
    except (KeyError, TypeError):
        return SRID
    m = re.search(r"EPSG:+(\d+)", str(nombre))
    return int(m.group(1)) if m else SRID


def extraer_predios(respuesta: dict) -> list[Predio]:
    """Predios con geometría de zona_1 y zona_2; [] si el SNIT no encontró la finca."""
    if not isinstance(respuesta, dict) or not respuesta.get("result"):
        return []
    predios = []
    datos = respuesta.get("data") or {}
    for zona in ("zona_1", "zona_2"):
        coleccion = datos.get(zona)
        if not isinstance(coleccion, dict):
            continue
        srid = srid_coleccion(coleccion)
        for feature in coleccion.get("features") or []:
            if not feature.get("geometry"):
                continue
            atributos = feature.get("properties") or {}
            predios.append(Predio(
                zona=zona,
                id_predio=feature.get("id"),
                identificador=atributos.get("identifica"),
                plano=atributos.get("plano"),
                atributos=atributos,
                geometria=json.dumps(feature["geometry"]),
                srid=srid,
            ))
    return predios


# --------------------------------------------------------------------------
# Base de datos
# --------------------------------------------------------------------------

def codigo_provincia(partido: str | None, provincia: str | None) -> int | None:
    """La matrícula se numera por partido; si falta, se usa la provincia de ubicación."""
    return PROVINCIAS.get(partido) or PROVINCIAS.get(provincia)


def fincas_a_procesar(conn: psycopg.Connection, anho: int, inicio: int, fin: int) -> list[FincaEdicto]:
    """Fincas de los edictos del rango, sin repetir matrícula y referencia."""
    filas = conn.execute(
        """
        SELECT matricula, referencia, partido, provincia
        FROM (
            SELECT DISTINCT ON (matricula, referencia)
                   matricula, referencia, partido, provincia, numero_publicacion, id
            FROM datos.edictos
            WHERE anho = %s
              AND numero_publicacion BETWEEN %s AND %s
            ORDER BY matricula, referencia, numero_publicacion, id
        ) e
        ORDER BY numero_publicacion, id
        """,
        (anho, inicio, fin),
    ).fetchall()
    return [FincaEdicto(m, r, codigo_provincia(p, pv)) for m, r, p, pv in filas]


def ya_procesada(conn: psycopg.Connection, finca: FincaEdicto) -> bool:
    fila = conn.execute(
        "SELECT 1 FROM datos.fincas_procesadas WHERE matricula = %s AND referencia = %s AND estado <> 'error'",
        (finca.matricula, finca.referencia),
    ).fetchone()
    return fila is not None


def resultado_previo(conn: psycopg.Connection, finca: FincaEdicto) -> tuple | None:
    """(estado, zona, predios) si la provincia y matrícula ya se consultaron para otro edicto."""
    return conn.execute(
        """
        SELECT estado, zona, predios
        FROM datos.fincas_procesadas
        WHERE provincia = %s AND matricula = %s AND estado IN ('descargada', 'no_encontrada')
        LIMIT 1
        """,
        (finca.provincia, finca.matricula),
    ).fetchone()


def registrar(conn: psycopg.Connection, finca: FincaEdicto, estado: str,
              zona: str | None = None, predios: int = 0, error: str | None = None) -> None:
    conn.execute(
        """
        INSERT INTO datos.fincas_procesadas (matricula, referencia, provincia, estado, zona, predios, error)
        VALUES (%s, %s, %s, %s, %s, %s, %s)
        ON CONFLICT (matricula, referencia) DO UPDATE SET
            provincia     = EXCLUDED.provincia,
            estado        = EXCLUDED.estado,
            zona          = EXCLUDED.zona,
            predios       = EXCLUDED.predios,
            error         = EXCLUDED.error,
            fecha_proceso = now()
        """,
        (finca.matricula, finca.referencia, finca.provincia, estado, zona, predios, error),
    )


def guardar_predios(conn: psycopg.Connection, finca: FincaEdicto, predios: list[Predio]) -> None:
    """Sustituye los predios de la finca y registra el resultado, en una transacción."""
    with conn.transaction():
        conn.execute(
            "DELETE FROM datos.fincas WHERE provincia = %s AND matricula = %s",
            (finca.provincia, finca.matricula),
        )
        with conn.cursor() as cur:
            cur.executemany(
                """
                INSERT INTO datos.fincas
                    (provincia, matricula, zona, id_predio, identificador, plano, atributos, geometria)
                VALUES (%s, %s, %s, %s, %s, %s, %s,
                        ST_Multi(ST_Transform(ST_SetSRID(ST_GeomFromGeoJSON(%s), %s), %s)))
                """,
                [
                    (finca.provincia, finca.matricula, p.zona, p.id_predio, p.identificador, p.plano,
                     Jsonb(p.atributos), p.geometria, p.srid, SRID)
                    for p in predios
                ],
            )
        if predios:
            zonas = ",".join(sorted({p.zona for p in predios}))
            registrar(conn, finca, "descargada", zonas, len(predios))
        else:
            registrar(conn, finca, "no_encontrada")


# --------------------------------------------------------------------------
# Proceso
# --------------------------------------------------------------------------

def descargar(anho: int, inicio: int, fin: int, limite: int | None) -> None:
    sesion = requests.Session()
    sesion.headers.update({"Accept": "application/json"})

    with conectar() as conn:
        fincas = fincas_a_procesar(conn, anho, inicio, fin)
        if limite is not None:
            fincas = fincas[:limite]
        log.info("%d fincas a procesar (sin repetir matrícula y referencia)", len(fincas))

        hubo_llamada = False
        for i, finca in enumerate(fincas, 1):
            prefijo = f"[{i}/{len(fincas)}] matrícula {finca.matricula} referencia {finca.referencia}:"
            if ya_procesada(conn, finca):
                log.info("%s ya procesada, se omite", prefijo)
                continue
            if finca.provincia is None:
                log.warning("%s el edicto no tiene partido ni provincia, no se puede consultar", prefijo)
                registrar(conn, finca, "sin_provincia")
                continue
            if previo := resultado_previo(conn, finca):
                estado, zona, predios = previo
                registrar(conn, finca, estado, zona, predios)
                log.info("%s ya descargada para otro edicto (%s), se reutiliza", prefijo, estado)
                continue

            # La pausa va entre llamadas al SNIT: las fincas omitidas no la provocan
            if hubo_llamada:
                time.sleep(PAUSA_SEGUNDOS)
            hubo_llamada = True

            try:
                predios = extraer_predios(pedir(sesion, finca.provincia, finca.matricula))
                guardar_predios(conn, finca, predios)
            except (ErrorDescarga, psycopg.Error) as e:
                log.error("%s %s; se registra el error", prefijo, e)
                try:
                    registrar(conn, finca, "error", error=str(e))
                except psycopg.Error as e2:
                    log.error("%s no se pudo registrar el error: %s", prefijo, e2)
                raise EjecucionDetenida(
                    f"ejecución detenida por el error en la matrícula {finca.matricula} "
                    f"(referencia {finca.referencia})"
                ) from e

            if predios:
                zonas = ", ".join(sorted({p.zona for p in predios}))
                log.info("%s %d predio(s) guardado(s) en %s", prefijo, len(predios), zonas)
            else:
                log.warning("%s el SNIT no encontró la finca en la provincia %d", prefijo, finca.provincia)


def leer_argumentos() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Descarga del SNIT los predios de las fincas rematadas.")
    parser.add_argument("anho", type=int, help="año de los boletines")
    parser.add_argument("inicio", type=int, help="número del primer boletín")
    parser.add_argument("fin", type=int, help="número del último boletín (incluido)")
    parser.add_argument("--limite", type=int, help="procesar como máximo N fincas (para pruebas)")

    # argparse escribe sus errores directamente en consola; se redirigen al log
    def error(mensaje: str):
        raise ErrorConfiguracion(f"{mensaje}. {parser.format_usage().strip()}")

    parser.error = error
    args = parser.parse_args()

    if args.fin < args.inicio:
        parser.error("el número final debe ser mayor o igual que el inicial")
    if args.limite is not None and args.limite < 1:
        parser.error("el límite debe ser mayor que cero")
    return args


def main() -> None:
    configurar_logs()
    try:
        args = leer_argumentos()
        log.info("inicio: año %d, boletines del %d al %d%s", args.anho, args.inicio, args.fin,
                 f", límite {args.limite} fincas" if args.limite else "")
        descargar(args.anho, args.inicio, args.fin, args.limite)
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
