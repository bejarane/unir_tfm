"""Extrae los edictos de remate de fincas de datos.boletines y los guarda en datos.edictos.

Uso:
    python extraer_edictos.py <anho> <numero_inicial> <numero_final> [--simular]

Ejemplo:
    python extraer_edictos.py 2023 1 250

Por cada boletín:
  1. Normaliza el contenido: un único string en minúsculas, sin tildes ni eñes.
  2. Separa los edictos de las secciones de remates (cada edicto termina con su referencia).
  3. Clasifica cada edicto como terreno o vehículo. Los vehículos se omiten y los que
     no se pueden clasificar se registran como warning con su texto completo.
  4. Divide cada terreno en fincas (un edicto puede rematar varias matrículas) y
     extrae los campos de cada una con una función por campo.
  5. Sustituye los resultados del boletín (borra los anteriores e inserta):
     - datos.edictos: una fila por finca
     - datos.edictos_fallidos: edictos sin identificar y fincas sin matrícula, con su texto
     - datos.boletines_procesados: conteos y porcentaje de relleno de cada campo

Con --simular no se escribe en la base: las filas extraídas solo se muestran en el log.

Variables de entorno:
    POSTGISPASS  contraseña del usuario postgres de la base de datos

Los mensajes se muestran en consola y se guardan en tmp/logs/<timestamp>.log
"""

import argparse
import logging
import re
import sys
import unicodedata
from dataclasses import astuple, dataclass, fields
from decimal import Decimal

import psycopg

from comun import ErrorConfiguracion, conectar, configurar_logs

log = logging.getLogger("extraer_edictos")


# --------------------------------------------------------------------------
# Normalización
# --------------------------------------------------------------------------

def normalizar(texto: str) -> str:
    """Une las líneas en un único string, pasa a minúsculas y quita tildes y eñes."""
    texto = " ".join(texto.splitlines())
    # NFD separa cada letra de su tilde (á -> a + ´, ñ -> n + ~); luego se quitan las tildes
    texto = unicodedata.normalize("NFD", texto)
    texto = "".join(c for c in texto if not unicodedata.combining(c))
    return separar_palabras_pegadas(re.sub(r"\s+", " ", texto).lower().strip())


# --------------------------------------------------------------------------
# Números escritos en letras
# --------------------------------------------------------------------------

VALORES = {
    "cero": 0, "un": 1, "uno": 1, "una": 1, "dos": 2, "tres": 3, "cuatro": 4, "cinco": 5,
    "seis": 6, "siete": 7, "ocho": 8, "nueve": 9, "diez": 10, "once": 11, "doce": 12,
    "trece": 13, "catorce": 14, "quince": 15, "dieciseis": 16, "diecisiete": 17,
    "dieciocho": 18, "diecinueve": 19, "veinte": 20, "veintiun": 21, "veintiuno": 21,
    "veintiuna": 21, "veintidos": 22, "veintitres": 23, "veinticuatro": 24,
    "veinticinco": 25, "veintiseis": 26, "veintisiete": 27, "veintiocho": 28,
    "veintinueve": 29, "treinta": 30, "cuarenta": 40, "cincuenta": 50, "sesenta": 60,
    "setenta": 70, "ochenta": 80, "noventa": 90, "cien": 100, "ciento": 100,
    "doscientos": 200, "doscientas": 200, "trescientos": 300, "trescientas": 300,
    "cuatrocientos": 400, "cuatrocientas": 400, "quinientos": 500, "quinientas": 500,
    "seiscientos": 600, "seiscientas": 600, "setecientos": 700, "setecientas": 700,
    "ochocientos": 800, "ochocientas": 800, "novecientos": 900, "novecientas": 900,
}
MULTIPLICADORES = {"mil": 1_000, "millon": 1_000_000, "millones": 1_000_000}

_PALABRA_NUMERO = "|".join(sorted([*VALORES, *MULTIPLICADORES], key=len, reverse=True))
# Una secuencia de palabras numéricas, p. ej. "ciento cincuenta y un mil"
NUMERO_EN_LETRAS = rf"(?:{_PALABRA_NUMERO})(?:\s+(?:y\s+)?(?:{_PALABRA_NUMERO}))*\b"


_PALABRA_VALOR = "|".join(sorted(VALORES, key=len, reverse=True))
# "mil" pegado a la palabra anterior o a la siguiente: "tresmil", "milciento"
MIL_PEGADO_ANTES = re.compile(rf"\b({_PALABRA_VALOR})(?=mil(?:\b|(?:{_PALABRA_VALOR})\b))")
MIL_PEGADO_DESPUES = re.compile(rf"\bmil(?=(?:{_PALABRA_VALOR})\b)")
CERO_PEGADO = re.compile(rf"\b({_PALABRA_VALOR})(?=cero\b)")


def separar_palabras_pegadas(texto: str) -> str:
    """ "tresmil" -> "tres mil", "milciento" -> "mil ciento", "seiscero" -> "seis cero"."""
    texto = MIL_PEGADO_ANTES.sub(r"\1 ", texto)
    texto = MIL_PEGADO_DESPUES.sub("mil ", texto)
    return CERO_PEGADO.sub(r"\1 ", texto)


def palabras_a_numero(texto: str) -> int:
    """Convierte un número escrito en letras en un entero.

    "cuatro millones trescientos un mil novecientos siete" -> 4301907
    """
    total = 0
    actual = 0
    for palabra in texto.split():
        if palabra == "y":
            continue
        if palabra in VALORES:
            actual += VALORES[palabra]
        elif palabra == "mil":
            actual = (actual or 1) * 1_000
        elif palabra in ("millon", "millones"):
            total += (actual or 1) * 1_000_000
            actual = 0
        else:
            raise ValueError(f"palabra no numérica: {palabra!r}")
    return total + actual


# --------------------------------------------------------------------------
# Separación de edictos
# --------------------------------------------------------------------------

# Cabeceras de las secciones de remates
CABECERA_REMATES = re.compile(
    r"remates poder judicial \(\d ve(?:z|ces)\)"
    r"|edictos en remates"
    r"|remates judiciales en proceso de ejecucion"
)
# Cabecera corta "EN REMATE": solo cuenta si abre el trozo de texto
CABECERA_EN_REMATE = re.compile(r"\s*en remate\b")

# Fin de cada edicto: "Referencia N°: 2026209790, publicación número: 1 de 2"
# (en algunos boletines aparece como "Número de referencia: ...")
REFERENCIA = re.compile(
    r"(?:referencia n\s*[°o.]*|numero de referencia)\s*:?\s*(?P<referencia>\d+)\s*,?\s*"
    r"publicacion numero\s*:?\s*\d+\s*de\s*\d+\.?"
)

# Un trozo más corto que esto es solo una referencia suelta, no un edicto
LONGITUD_MINIMA_EDICTO = 40


@dataclass
class Edicto:
    texto: str
    referencia: int
    seccion: str


def parece_remate(texto: str) -> bool:
    return bool(re.search(r"remat|subast", texto)) and "base" in texto


def separar_edictos(texto: str) -> list[Edicto]:
    """Devuelve los edictos de las secciones de remates de un boletín normalizado.

    El texto se corta tras cada referencia. Una sección de remates empieza en su
    cabecera y termina en el primer edicto que no parece un remate (otra sección).
    """
    edictos = []
    inicio = 0
    seccion = None  # None: fuera de una sección de remates
    for ref in REFERENCIA.finditer(texto):
        trozo = texto[inicio:ref.end()]
        inicio = ref.end()

        cabeceras = list(CABECERA_REMATES.finditer(trozo))
        if cabeceras:
            seccion = cabeceras[-1].group(0)
            trozo = trozo[cabeceras[-1].end():]
        elif (m := CABECERA_EN_REMATE.match(trozo)) and seccion is None:
            seccion = "en remate"
            trozo = trozo[m.end():]

        if seccion is None:
            continue
        if len(trozo) - len(ref.group(0)) < LONGITUD_MINIMA_EDICTO:
            continue
        if not parece_remate(trozo):
            seccion = None
            continue
        edictos.append(Edicto(trozo.strip(), int(ref.group("referencia")), seccion))
    return edictos


def clasificar(edicto: Edicto) -> str | None:
    """Devuelve "terreno", "vehiculo" o None si no se puede identificar."""
    texto = edicto.texto
    if "mide" in texto and ("matricula" in texto or "finca" in texto):
        return "terreno"
    if "vehiculo" in texto:
        return "vehiculo"
    return None


# --------------------------------------------------------------------------
# Extracción de campos (cada función recibe el texto de una finca)
# --------------------------------------------------------------------------

# Número de finca en cifras. Puede traer delante la provincia (1 a 7), que no es
# parte de la matrícula: "1-103215-f-000" -> 103215
CIFRAS = (
    r"(?:[1-7]\s*-\)\s*)?"                      # numeración de lista: "1-) "
    r"(?:0?[1-7]\s*[-–]+\s*(?=\d{4}))?"         # provincia
    r"(?P<digitos>\d{1,3} \d{3}(?=\s*-\s*\d{3}|\s*,?\s*derecho)"  # "274 100-003"
    r"|\d[\d.,]*\d|\d)"
)

# "matricula numero 118040", "matricula de folio real n° 145,202",
# "matricula folio real ciento noventa y siete mil ochocientos diecinueve"
MATRICULA = re.compile(
    r"matricula(?:\s+de)?(?:\s+folio real)?(?:\s+(?:numero|n\s*[°o.]+))?\s*:?\s*"
    r"(?:(?:uno|dos|tres|cuatro|cinco|seis|siete)\s*-\s*(?=[a-z]))?"  # provincia en letras
    rf"(?:{CIFRAS}|(?P<letras>{NUMERO_EN_LETRAS}))"
)
# Variantes sin la palabra matrícula
MATRICULA_SIN_PALABRA = [
    re.compile(rf"partido de [a-z ]+? numero {CIFRAS}"),  # "partido de cartago numero 168565"
    re.compile(rf"\bfinca\s*:\s*{CIFRAS}"),                # "finca: 501233"
]

# Las matrículas tienen como máximo 7 cifras
MATRICULA_MAXIMA = 9_999_999


def numero_matricula(m: re.Match) -> int | None:
    """Convierte una coincidencia de MATRICULA en el número de finca, sin provincia ni derecho.

    Devuelve None si el resultado no puede ser una matrícula (cero o más de 7 cifras).
    """
    cifras = m.group("digitos")
    if cifras is None:
        palabras = m.group("letras").split()
        # Dictada cifra a cifra: "cinco uno seis cuatro cinco" -> 51645
        if len(palabras) >= 4 and all(VALORES.get(p, 10) < 10 for p in palabras):
            numero = int("".join(str(VALORES[p]) for p in palabras))
        else:
            numero = palabras_a_numero(m.group("letras"))
    else:
        grupos = re.split(r"[.,]", cifras.replace(" ", ""))
        # Tras más de tres cifras, el punto o la coma no separa miles sino el derecho
        numero = int(grupos[0] if len(grupos[0]) > 3 else "".join(grupos))

    if numero > MATRICULA_MAXIMA:
        texto = str(numero)
        if len(texto) == 9 and re.match(r"[1-7]00", texto) and int(texto[-3:]) >= 100:
            numero = int(texto[1:])  # provincia y finca juntas: "100298157" -> 298157
        elif len(texto) in (8, 9):
            numero //= 1000          # finca y derecho juntos: "111343000" -> 111343
    return numero if 0 < numero <= MATRICULA_MAXIMA else None


def extraer_matricula(texto: str) -> int | None:
    for patron in (MATRICULA, *MATRICULA_SIN_PALABRA):
        if m := patron.search(texto):
            return numero_matricula(m)
    return None


# El partido y la provincia siempre son una de las siete provincias
PROVINCIAS = r"(san jose|alajuela|cartago|heredia|guanacaste|puntarenas|limon)\b"


def extraer_partido(texto: str) -> str | None:
    """Provincia que sigue a "partido de" (admite "partido de: x" y "partido de la provincia: x")."""
    m = re.search(rf"partido de\s*:?\s*(?:(?:partido|la provincia)(?: de)?\s*:?\s*)?{PROVINCIAS}", texto)
    return m.group(1) if m else None


def _lugar(texto: str, palabra: str) -> str | None:
    """Texto que sigue a "distrito" o "canton", sin el número de prefijo (p. ej. "1-")."""
    m = re.search(
        rf"\b{palabra}\s*:?\s*(?:\(?\d+\)?\s*-?\s*)?([a-z][a-z ]*?)\s*"
        r"(?:,|\.|;|\(|\bcanton\b|\bdistrito\b|\bde la provincia\b|\bprovincia\b|$)",
        texto,
    )
    return m.group(1) if m else None


def extraer_distrito(texto: str) -> str | None:
    return _lugar(texto, "distrito")


def extraer_canton(texto: str) -> str | None:
    return _lugar(texto, "canton")


def extraer_provincia(texto: str) -> str | None:
    """Provincia que sigue a "provincia de" (admite "provincia de: x", "provincia x", "provincia dos x")."""
    m = re.search(rf"provincia\s*(?:de)?\s*:?\s*(?:\w+\s+)?{PROVINCIAS}", texto)
    return m.group(1) if m else None


AREA = re.compile(
    rf"mide[\s:]*(?P<metros>{NUMERO_EN_LETRAS})\s+metros?"
    rf"(?:\s+cuadrados)?(?:\s*(?:con|y)\s+(?P<decimetros>{NUMERO_EN_LETRAS})\s+decimetros?)?"
)


def extraer_area(texto: str) -> Decimal | None:
    """Metros cuadrados: los metros son la parte entera y los decímetros los dos decimales."""
    m = AREA.search(texto)
    if not m:
        return None
    area = Decimal(palabras_a_numero(m.group("metros")))
    if m.group("decimetros"):
        area += Decimal(palabras_a_numero(m.group("decimetros"))) / 100
    return area


BASE = re.compile(
    r"base(?:\s+de)?\s*:?\s*(?:"
    # En letras: "cuatro millones ... colones con veinticuatro centimos"
    rf"(?P<entero>{NUMERO_EN_LETRAS})\s+(?:de\s+)?(?P<moneda>colones|dolares)"
    rf"(?:\s*,?\s*(?:con|y)\s+(?P<decimales>{NUMERO_EN_LETRAS})\s+(?:centimos?|centavos?))?"
    # En cifras: "¢7.500.000,00" o "$86876.15"
    r"|(?P<simbolo>[¢$])\s*(?P<cifra>\d[\d.,]*\d|\d)"
    r")"
)
MONEDAS = {"colones": "CRC", "dolares": "USD", "¢": "CRC", "$": "USD"}


def cifra_a_decimal(cifra: str) -> Decimal:
    """Convierte "7.500.000,00", "86876.15" o "1,500,000" en Decimal.

    El separador decimal es el último punto o coma si le siguen exactamente dos cifras.
    """
    m = re.fullmatch(r"(.*)[.,](\d{2})", cifra)
    entero, decimales = (m.group(1), m.group(2)) if m else (cifra, "00")
    return Decimal(re.sub(r"[.,]", "", entero) + "." + decimales)


def importe_base(m: re.Match) -> tuple[Decimal, str]:
    """Convierte una coincidencia de BASE en (importe, moneda)."""
    if m.group("cifra"):
        return cifra_a_decimal(m.group("cifra")), MONEDAS[m.group("simbolo")]
    importe = Decimal(palabras_a_numero(m.group("entero")))
    if m.group("decimales"):
        importe += Decimal(palabras_a_numero(m.group("decimales"))) / 100
    return importe, MONEDAS[m.group("moneda")]


def extraer_bases(texto: str) -> list[tuple[Decimal, str]]:
    """Todas las bases del texto, en orden, con su moneda: [(importe, "CRC"), ...]."""
    return [importe_base(m) for m in BASE.finditer(texto)]


# "ejecucion hipotecaria", "ejecucion prendaria hipotecaria" y "proceso hipotecario".
# Entre las palabras de las dos primeras admite espacio, "_", "/", "-" o nada, porque
# vienen escritas "ejecucion_prendaria_hipotecaria" o "ejecucionhipotecaria"
HIPOTECARIA = re.compile(r"ejecucion[ _/-]*(?:prendaria[ _/-]*)?hipotecaria|proceso hipotecario")


def extraer_hipotecaria(texto: str) -> bool:
    return bool(HIPOTECARIA.search(texto))


EXPEDIENTE = re.compile(r"\bexp(?:ediente)?\s*(?:n\s*[°o.]+)?\s*:?\s*(\d[\d\s-]*?-\s*cj)\b")


def extraer_expediente(texto: str) -> str | None:
    m = EXPEDIENTE.search(texto)
    return re.sub(r"\s", "", m.group(1)) if m else None


def extraer_juzgado(texto: str) -> str | None:
    """Texto desde "juzgado" hasta el punto (o dos puntos); se busca primero tras el expediente."""
    exp = EXPEDIENTE.search(texto)
    if exp and (m := re.search(r"\bjuzgado\b[^.:]*", texto[exp.end():])):
        return m.group(0).strip()
    coincidencias = re.findall(r"\bjuzgado\b[^.:]*", texto)
    return coincidencias[-1].strip() if coincidencias else None


# --------------------------------------------------------------------------
# Fincas de un edicto
# --------------------------------------------------------------------------

@dataclass
class Finca:
    numero_publicacion: int
    anho: int
    partido: str | None
    matricula: int | None  # solo puede faltar en edictos_fallidos
    distrito: str | None
    canton: str | None
    provincia: str | None
    area: Decimal | None
    primera_base: Decimal | None
    segunda_base: Decimal | None
    tercera_base: Decimal | None
    moneda: str | None
    expediente: str | None
    juzgado: str | None
    referencia: int
    hipotecaria: bool  # el edicto dice que es una ejecución o proceso hipotecario


@dataclass
class Fallido:
    """Edicto o finca que se guarda en datos.edictos_fallidos para revisarlo."""
    finca: Finca
    motivo: str  # "sin_identificar" o "sin_matricula"
    texto: str


# Longitud máxima de las columnas de texto de datos.edictos
LONGITUDES = {"partido": 50, "distrito": 50, "canton": 50, "provincia": 20, "expediente": 50, "juzgado": 100}


# Distancia máxima (en caracteres) entre la mención de una finca y la base que le
# corresponde: "1) finca 502805-000: con una base de ..."
DISTANCIA_FINCA_BASE = 40


def repartir_bases_por_mencion(texto: str, matriculas: list[str]) -> list[list[tuple[Decimal, str]]] | None:
    """Asigna cada base a la finca mencionada justo antes de ella.

    Sirve para los edictos que ordenan las bases por remate y no por finca:
    "primer remate: 1) finca 502805-000: con una base de X 2) finca 502804-000: con
    una base de Y; segundo remate: 1) finca 502805-000: ...". Devuelve una lista de
    bases por matrícula, o None si alguna base no va precedida de cerca por una de
    las matrículas o si alguna finca se queda sin bases.
    """
    if not all(valor.replace(".", "").replace(",", "").isdigit() for valor in matriculas):
        return None  # matrículas en letras: no se buscan sus menciones
    menciones = sorted(
        (m.end(), i)
        for i, valor in enumerate(matriculas)
        for m in re.finditer(rf"(?<![\d.,]){re.escape(valor)}(?![\d.,]\d)", texto)
    )
    reparto = [[] for _ in matriculas]
    for base in BASE.finditer(texto):
        anteriores = [(fin, i) for fin, i in menciones if fin <= base.start()]
        if not anteriores or base.start() - anteriores[-1][0] > DISTANCIA_FINCA_BASE:
            return None
        reparto[anteriores[-1][1]].append(importe_base(base))
    return reparto if all(reparto) else None


def separar_fincas(texto: str) -> list[tuple[str, list[tuple[Decimal, str]] | None]]:
    """Divide el texto de un terreno en un trozo por cada matrícula distinta.

    Devuelve pares (trozo, bases). Las bases son None cuando deben buscarse en el
    propio trozo, y una lista cuando ya se asignaron a la finca por su mención.

    - Si cada base va precedida por la mención de su finca, se asignan así y el
      texto se corta antes de cada matrícula.
    - Si no, se supone que cada finca trae sus propias bases (normalmente tres) y
      se corta antes de la primera base de cada finca. Si las bases no se reparten
      por igual, o algún trozo se queda sin su finca, se corta justo antes de cada
      matrícula.
    """
    matriculas = {}  # número de finca -> (posición, texto) de su primera mención
    for m in MATRICULA.finditer(texto):
        if numero := numero_matricula(m):
            matriculas.setdefault(numero, (m.start(), m.group("digitos") or m.group("letras")))
    menciones = sorted(matriculas.values())
    posiciones = [posicion for posicion, _ in menciones]
    if len(posiciones) <= 1:
        return [(texto, None)]

    def cortar(cortes: list[int]) -> list[str]:
        limites = [0, *cortes, len(texto)]
        return [texto[a:b] for a, b in zip(limites, limites[1:])]

    reparto = repartir_bases_por_mencion(texto, [valor for _, valor in menciones])
    bases = [m.start() for m in BASE.finditer(texto)]
    trozos = None
    if reparto is None and bases and len(bases) % len(posiciones) == 0:
        por_finca = len(bases) // len(posiciones)
        candidatos = cortar([bases[i * por_finca] for i in range(1, len(posiciones))])
        if [extraer_matricula(t) for t in candidatos] == list(matriculas):
            trozos = candidatos
    trozos = trozos or cortar(posiciones[1:])
    return list(zip(trozos, reparto or [None] * len(trozos)))


def construir_finca(trozo: str, edicto: Edicto, numero: int, anho: int, prefijo: str,
                    bases: list[tuple[Decimal, str]] | None = None) -> Finca:
    """Extrae los campos de una finca. La matrícula queda vacía si no se encuentra.

    Las bases se buscan en el trozo (o en todo el edicto) salvo que vengan dadas.
    """

    def campo(funcion):
        # Si el trozo de la finca no tiene el dato, se busca en todo el edicto
        return funcion(trozo) or funcion(edicto.texto)

    matricula = extraer_matricula(trozo)
    if bases is None:
        bases = extraer_bases(trozo) or extraer_bases(edicto.texto)
    monedas = {moneda for _, moneda in bases}
    if len(monedas) > 1:
        log.warning("%s referencia %d matrícula %s: bases en varias monedas %s",
                    prefijo, edicto.referencia, matricula, sorted(monedas))
    importes = [importe for importe, _ in bases[:3]] + [None] * (3 - len(bases[:3]))

    finca = Finca(
        numero_publicacion=numero,
        anho=anho,
        partido=campo(extraer_partido),
        matricula=matricula,
        distrito=campo(extraer_distrito),
        canton=campo(extraer_canton),
        provincia=campo(extraer_provincia),
        area=extraer_area(trozo),
        primera_base=importes[0],
        segunda_base=importes[1],
        tercera_base=importes[2],
        moneda=bases[0][1] if bases else None,
        expediente=extraer_expediente(edicto.texto),
        juzgado=extraer_juzgado(edicto.texto),
        referencia=edicto.referencia,
        hipotecaria=extraer_hipotecaria(edicto.texto),
    )
    for nombre, maximo in LONGITUDES.items():
        valor = getattr(finca, nombre)
        if valor is not None and len(valor) > maximo:
            log.warning("%s referencia %d matrícula %s: %s demasiado largo, se deja vacío: %r",
                        prefijo, edicto.referencia, matricula, nombre, valor)
            setattr(finca, nombre, None)
    return finca


def extraer_fincas(edicto: Edicto, numero: int, anho: int, prefijo: str) -> tuple[list[Finca], list[Fallido]]:
    """Extrae una fila por cada finca del edicto; las fincas sin matrícula van a fallidos."""
    fincas, fallidos = [], []
    for trozo, bases in separar_fincas(edicto.texto):
        finca = construir_finca(trozo, edicto, numero, anho, prefijo, bases)
        if finca.matricula is None:
            log.warning("%s referencia %d: no se encontró la matrícula, se guarda en edictos_fallidos:\n%s",
                        prefijo, edicto.referencia, trozo)
            fallidos.append(Fallido(finca, "sin_matricula", trozo))
        else:
            fincas.append(finca)
    return fincas, fallidos


# --------------------------------------------------------------------------
# Métricas del boletín
# --------------------------------------------------------------------------

# Campos cuyo porcentaje de relleno se guarda en datos.boletines_procesados
# (matrícula y referencia no se incluyen: en las fincas guardadas siempre están)
CAMPOS_METRICAS = [
    "partido", "distrito", "canton", "provincia", "area", "primera_base",
    "segunda_base", "tercera_base", "moneda", "expediente", "juzgado",
]


@dataclass
class Resumen:
    edictos_totales: int = 0
    edictos_vehiculos: int = 0
    edictos_fincas: int = 0
    edictos_sin_identificar: int = 0
    fincas_guardadas: int = 0
    fincas_sin_matricula: int = 0


def porcentajes(fincas: list[Finca]) -> dict[str, Decimal | None]:
    """Porcentaje (0-100) de fincas con cada campo relleno; vacío si no hay fincas."""
    if not fincas:
        return {c: None for c in CAMPOS_METRICAS}
    return {
        c: (Decimal(100) * sum(getattr(f, c) is not None for f in fincas) / len(fincas)).quantize(Decimal("0.01"))
        for c in CAMPOS_METRICAS
    }


# --------------------------------------------------------------------------
# Base de datos
# --------------------------------------------------------------------------

COLUMNAS = [f.name for f in fields(Finca)]
INSERTAR_EDICTO = (
    f"INSERT INTO datos.edictos ({', '.join(COLUMNAS)}) "
    f"VALUES ({', '.join(['%s'] * len(COLUMNAS))})"
)
INSERTAR_FALLIDO = (
    f"INSERT INTO datos.edictos_fallidos ({', '.join(COLUMNAS)}, motivo, texto) "
    f"VALUES ({', '.join(['%s'] * (len(COLUMNAS) + 2))})"
)
COLUMNAS_PROCESADOS = [f.name for f in fields(Resumen)] + [f"pct_{c}" for c in CAMPOS_METRICAS]
GUARDAR_PROCESADO = (
    f"INSERT INTO datos.boletines_procesados (numero_publicacion, anho, {', '.join(COLUMNAS_PROCESADOS)}) "
    f"VALUES ({', '.join(['%s'] * (len(COLUMNAS_PROCESADOS) + 2))}) "
    "ON CONFLICT (numero_publicacion, anho) DO UPDATE SET fecha_proceso = now(), "
    + ", ".join(f"{c} = EXCLUDED.{c}" for c in COLUMNAS_PROCESADOS)
)


def boletines_a_procesar(conn: psycopg.Connection, anho: int, inicio: int, fin: int) -> list[int]:
    filas = conn.execute(
        """
        SELECT numero_publicacion
        FROM datos.boletines
        WHERE anho = %s
          AND numero_publicacion BETWEEN %s AND %s
          AND contenido <> 'ERROR'
        ORDER BY numero_publicacion
        """,
        (anho, inicio, fin),
    ).fetchall()
    return [numero for (numero,) in filas]


def leer_contenido(conn: psycopg.Connection, anho: int, numero: int) -> str:
    (contenido,) = conn.execute(
        "SELECT contenido FROM datos.boletines WHERE anho = %s AND numero_publicacion = %s",
        (anho, numero),
    ).fetchone()
    return contenido


def guardar_resultado(
    conn: psycopg.Connection,
    anho: int,
    numero: int,
    fincas: list[Finca],
    fallidos: list[Fallido],
    resumen: Resumen,
    pct: dict[str, Decimal | None],
) -> None:
    """Sustituye los edictos y fallidos del boletín y actualiza sus métricas, todo a la vez.

    Así se puede volver a procesar un boletín sin duplicar filas.
    """
    with conn.transaction():
        for tabla in ("datos.edictos", "datos.edictos_fallidos"):
            conn.execute(f"DELETE FROM {tabla} WHERE anho = %s AND numero_publicacion = %s", (anho, numero))
        with conn.cursor() as cur:
            cur.executemany(INSERTAR_EDICTO, [astuple(f) for f in fincas])
            cur.executemany(INSERTAR_FALLIDO, [(*astuple(f.finca), f.motivo, f.texto) for f in fallidos])
        conn.execute(GUARDAR_PROCESADO, (numero, anho, *astuple(resumen), *pct.values()))


# --------------------------------------------------------------------------
# Proceso principal
# --------------------------------------------------------------------------

def procesar_boletin(conn: psycopg.Connection, anho: int, numero: int, simular: bool) -> None:
    prefijo = f"[{anho}/{numero}]"
    texto = normalizar(leer_contenido(conn, anho, numero))
    edictos = separar_edictos(texto)

    resumen = Resumen(edictos_totales=len(edictos))
    fincas: list[Finca] = []
    fallidos: list[Fallido] = []
    for edicto in edictos:
        tipo = clasificar(edicto)
        if tipo == "vehiculo":
            resumen.edictos_vehiculos += 1
        elif tipo == "terreno":
            resumen.edictos_fincas += 1
            nuevas, sin_matricula = extraer_fincas(edicto, numero, anho, prefijo)
            fincas.extend(nuevas)
            fallidos.extend(sin_matricula)
        else:
            resumen.edictos_sin_identificar += 1
            log.warning("%s referencia %d: no se identifica como terreno ni vehículo, se guarda en edictos_fallidos:\n%s",
                        prefijo, edicto.referencia, edicto.texto)
            finca = construir_finca(edicto.texto, edicto, numero, anho, prefijo)
            fallidos.append(Fallido(finca, "sin_identificar", edicto.texto))

    resumen.fincas_guardadas = len(fincas)
    resumen.fincas_sin_matricula = sum(f.motivo == "sin_matricula" for f in fallidos)
    pct = porcentajes(fincas)

    if simular:
        for finca in fincas:
            log.info("%s %s", prefijo, finca)
    else:
        guardar_resultado(conn, anho, numero, fincas, fallidos, resumen, pct)

    log.info(
        "%s %d edictos de remate: %d terrenos (%d fincas %s, %d sin matrícula), "
        "%d vehículos omitidos, %d sin identificar",
        prefijo, resumen.edictos_totales, resumen.edictos_fincas, resumen.fincas_guardadas,
        "extraídas" if simular else "guardadas", resumen.fincas_sin_matricula,
        resumen.edictos_vehiculos, resumen.edictos_sin_identificar,
    )
    log.info("%s campos rellenos (%%): %s", prefijo,
             ", ".join(f"{c} {v}" for c, v in pct.items()) if fincas else "sin fincas")


def extraer(anho: int, inicio: int, fin: int, simular: bool) -> None:
    with conectar() as conn:
        numeros = boletines_a_procesar(conn, anho, inicio, fin)
        log.info("%d boletines descargados en el rango", len(numeros))
        for numero in numeros:
            procesar_boletin(conn, anho, numero, simular)


def leer_argumentos() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Extrae los edictos de remate de fincas de los boletines.")
    parser.add_argument("anho", type=int, help="año de los boletines")
    parser.add_argument("inicio", type=int, help="número del primer boletín a procesar")
    parser.add_argument("fin", type=int, help="número del último boletín a procesar (incluido)")
    parser.add_argument("--simular", action="store_true", help="no escribe en la base; muestra las filas en el log")

    # argparse escribe sus errores directamente en consola; se redirigen al log
    def error(mensaje: str):
        raise ErrorConfiguracion(f"{mensaje}. {parser.format_usage().strip()}")

    parser.error = error
    args = parser.parse_args()

    if args.fin < args.inicio:
        parser.error("el número final debe ser mayor o igual que el inicial")
    return args


def main() -> None:
    configurar_logs()
    try:
        args = leer_argumentos()
        log.info("inicio: año %d, boletines del %d al %d%s", args.anho, args.inicio, args.fin,
                 " (simulación)" if args.simular else "")
        extraer(args.anho, args.inicio, args.fin, args.simular)
        log.info("fin de la ejecución")
    except ErrorConfiguracion as e:
        log.error("%s", e)
        sys.exit(2)
    except KeyboardInterrupt:
        log.error("ejecución interrumpida por el usuario")
        sys.exit(130)
    except Exception:
        log.exception("la ejecución terminó por un error inesperado")
        sys.exit(1)


if __name__ == "__main__":
    main()
