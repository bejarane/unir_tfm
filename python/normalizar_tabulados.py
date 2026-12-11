"""Convierte las hojas de los tabulados en tablas listas para cargar a PostgreSQL.

Cada tabla queda con una sola fila de encabezados y únicamente filas de datos al
nivel más detallado (distrito; cantón en el ICN): los totales, títulos, notas y
filas en blanco se descartan, y la provincia y el cantón pasan a ser columnas.

Al final se unifican todas: textos en minúsculas y sin tildes, división
territorial del IDS 2023 y encabezados utilizables como columnas de PostgreSQL.

Las hojas llegan como listas de filas con las celdas vacías como "". Los números
de fila de este módulo son los de la hoja original.
"""

import re
import unicodedata
from collections import Counter
from dataclasses import dataclass

POBLACION_11 = "poblacion_vivienda_cuadro_11.csv"
POBLACION_12 = "poblacion_vivienda_cuadro_12.csv"
SOCIALES = ("sociales_vivienda_cuadro_5.csv", "sociales_vivienda_cuadro_7.csv")

# km2; las áreas vienen redondeadas y las sumas del cuadro 12 difieren hasta 0.03
TOLERANCIA_AREA = 0.05

# Se sigue la división territorial del IDS 2023. Las claves van ya normalizadas.
CANTONES_IDS = {
    "canas": "cañas",  # el ICN lo escribe sin ñ
    "leon cortes": "leon cortes castro",
    "vasquez de coronado": "vazquez de coronado",
}
# (cantón, distrito) en el INEC 2022 -> (cantón, distrito) en el IDS 2023
DISTRITOS_IDS = {
    ("puntarenas", "monteverde"): ("monteverde", "monteverde"),
    ("golfito", "puerto jimenez"): ("puerto jimenez", "puerto jimenez"),
    ("zarcero", "tapezco"): ("zarcero", "tapesco"),
}

# En el orden de su código (1 a 7), que es el primer dígito del código de distrito
PROVINCIAS = ("san jose", "alajuela", "cartago", "heredia", "guanacaste", "puntarenas", "limon")

TABLA_IDS_DISTRITAL = "ids_tabla_4.csv"
TABLAS_IDS_REGIONALES = [f"ids_tabla_{n}.csv" for n in range(15, 21)]

# PostgreSQL trunca los identificadores a 63 bytes. Los encabezados más largos se
# sustituyen por sus 4 palabras clave (más el código del ICN, si lo tienen).
MAX_BYTES_COLUMNA = 63
NOMBRES_CORTOS = {
    # Económicos, cuadro 2
    "porcentaje_de_poblacion_con_ocupacion_en_nivel_directivo_publico_y_privado":
        "porcentaje_ocupacion_nivel_directivo",
    "porcentaje_de_poblacion_con_ocupacion_en_nivel_profesional_y_cientifico":
        "porcentaje_ocupacion_nivel_profesional",
    "porcentaje_de_poblacion_con_ocupacion_en_nivel_tecnico_y_profesional_medio":
        "porcentaje_ocupacion_nivel_tecnico",
    "porcentaje_de_poblacion_con_ocupacion_en_ventas_en_locales_y_servicios_directos":
        "porcentaje_ocupacion_ventas_servicios",
    "porcentaje_de_poblacion_con_ocupacion_en_agropecuario_y_pesca_calificada":
        "porcentaje_ocupacion_agropecuario_pesca",
    "porcentaje_de_poblacion_con_ocupacion_en_produccion_artesanal_y_otros_oficios_calificados":
        "porcentaje_ocupacion_produccion_artesanal",
    "porcentaje_de_poblacion_con_ocupacion_en_operacion_de_maquinaria_y_ensamblaje":
        "porcentaje_ocupacion_operacion_maquinaria",
    # Económicos, cuadro 3
    "porcentaje_de_hogares_con_carencia_de_acceso_a_otros_bienes_y_servicios":
        "porcentaje_hogares_carencia_bienes",
    # ICN
    "habilidades_en_ciencia_y_tecnologia_de_la_fuerza_laboral_actual_dim20":
        "habilidades_ciencia_tecnologia_laboral_dim20",
    "cobertura_del_servicio_de_recoleccion_de_residuos_ordinario_ind030":
        "cobertura_recoleccion_residuos_ordinario_ind030",
    "cobertura_del_servicio_de_recoleccion_de_residuos_selectivo_ind031":
        "cobertura_recoleccion_residuos_selectivo_ind031",
    "inversion_media_por_km_en_mantenimiento_de_caminos_y_calles_ind036":
        "inversion_mantenimiento_caminos_calles_ind036",
    "inversion_en_servicios_educativos_culturales_y_deportivos_ind050":
        "inversion_educativos_culturales_deportivos_ind050",
    "inversion_en_el_servicio_de_aseo_de_vias_y_sitios_publicos_ind052":
        "inversion_aseo_vias_sitios_ind052",
    "tasa_de_tecnicos_graduados_en_tecnologias_de_informacion_y_comunicacion_ind082":
        "tasa_tecnicos_graduados_tic_ind082",
    "brecha_de_genero_en_tecnicos_de_tecnologias_de_informacion_y_comunicacion_ind086":
        "brecha_genero_tecnicos_tic_ind086",
    "brecha_de_genero_en_profesionales_de_ingenieria_y_tecnologia_ind091":
        "brecha_genero_profesionales_ingenieria_ind091",
    "estudiantes_de_educacion_preescolar_que_reciben_lecciones_de_ingles_ind094":
        "estudiantes_preescolar_lecciones_ingles_ind094",
    "estudiantes_de_educacion_preescolar_que_reciben_lecciones_de_informatica_ind095":
        "estudiantes_preescolar_lecciones_informatica_ind095",
    "estudiantes_de_educacion_primaria_que_reciben_lecciones_de_ingles_ind096":
        "estudiantes_primaria_lecciones_ingles_ind096",
    "estudiantes_de_educacion_primaria_que_reciben_lecciones_de_informatica_ind097":
        "estudiantes_primaria_lecciones_informatica_ind097",
    "estudiantes_de_educacion_primaria_que_reciben_el_curriculo_completo_ind098":
        "estudiantes_primaria_curriculo_completo_ind098",
    "brecha_de_genero_en_estudiantes_que_cursan_especialidades_tic_ind100":
        "brecha_genero_especialidades_tic_ind100",
    "inversion_por_estudiante_gastos_operativos_y_mantenimiento_ind102":
        "inversion_estudiante_operativos_mantenimiento_ind102",
}


class ErrorFormato(Exception):
    """La hoja no tiene la estructura esperada."""


@dataclass
class Tabla:
    columnas: list[str]
    filas: list[list]


def exigir(condicion, mensaje: str) -> None:
    if not condicion:
        raise ErrorFormato(mensaje)


def texto(valor) -> str:
    """El valor en una sola línea y sin espacios sobrantes."""
    return " ".join(str(valor).split())


def nombre_columna(valor) -> str:
    """Encabezado sin la llamada a nota al pie del final ("ocupantes1/")."""
    return re.sub(r"\s*\d+/$", "", texto(valor))


def tiene_valores(fila: list) -> bool:
    """True si hay datos además del nombre de la primera columna."""
    return any(v != "" for v in fila[1:])


# --- Cuadros del INEC en los que provincia, cantón y distrito comparten columna ---


def filas_de_datos(filas: list[list], primera: int) -> list[list]:
    return [f for f in filas[primera - 1:] if f[0] != "" and tiene_valores(f)]


def clasificar_por_sumas(datos: list[list], tolerancia: float) -> list[tuple[str, str] | None]:
    """Deduce la jerarquía sumando la segunda columna (población o área).

    El orden es: total de provincia, total de cantón y sus distritos. Un cantón
    termina cuando la suma de sus distritos alcanza su total, y una provincia
    cuando la suma de sus cantones alcanza el suyo.

    Devuelve, para cada fila, (provincia, cantón) si es un distrito o None si es
    un total.
    """
    territorio = []
    pendientes = iter(datos)

    def siguiente() -> tuple[str, float]:
        fila = next(pendientes, None)
        exigir(fila is not None, "las sumas no cierran: se acabaron las filas")
        exigir(isinstance(fila[1], (int, float)), f"{fila[0]}: el valor a sumar no es un número: {fila[1]!r}")
        return texto(fila[0]), fila[1]

    while len(territorio) < len(datos):
        provincia, total_provincia = siguiente()
        territorio.append(None)
        suma_provincia = 0
        while abs(suma_provincia - total_provincia) > tolerancia:
            canton, total_canton = siguiente()
            territorio.append(None)
            suma_canton = 0
            while abs(suma_canton - total_canton) > tolerancia:
                _, valor = siguiente()
                territorio.append((provincia, canton))
                suma_canton += valor
                exigir(suma_canton <= total_canton + tolerancia,
                       f"cantón {canton}: sus distritos suman más que su total")
            suma_provincia += total_canton
            exigir(suma_provincia <= total_provincia + tolerancia,
                   f"provincia {provincia}: sus cantones suman más que su total")
    return territorio


def solo_distritos(columnas: list[str], datos: list[list], territorio: list) -> Tabla:
    """Antepone provincia y cantón a cada distrito y descarta las filas de totales."""
    return Tabla(
        ["provincia", "canton", "distrito", *columnas],
        [[*lugar, texto(fila[0]), *fila[1:]] for fila, lugar in zip(datos, territorio) if lugar],
    )


def encabezado_poblacion(filas: list[list]) -> tuple[list[int], list[str]]:
    """Posiciones y nombres de las columnas de datos; el encabezado ocupa las filas 4 y 5.

    La fila 4 agrupa columnas y la 5 las detalla. Si un nombre se repite ("Total")
    se le antepone su grupo.
    """
    encontradas = []
    grupo = ""
    for i in range(1, len(filas[3])):
        grupo = filas[3][i] or grupo
        nombre = filas[4][i] or filas[3][i]
        if nombre:  # las columnas separadoras no tienen encabezado
            encontradas.append((i, nombre_columna(nombre), nombre_columna(grupo)))

    veces = Counter(nombre for _, nombre, _ in encontradas)
    return (
        [i for i, _, _ in encontradas],
        [f"{grupo} {nombre}" if veces[nombre] > 1 else nombre for _, nombre, grupo in encontradas],
    )


def normalizar_inec(hojas: dict[str, list[list]]) -> dict[str, Tabla]:
    """Cuadros de población (11 y 12) y de indicadores sociales (5 y 7).

    Los cuatro listan los mismos territorios en el mismo orden. En población la
    jerarquía se deduce de las sumas; los sociales (casi todo porcentajes) usan
    la del cuadro 11, comprobando que los nombres coincidan fila a fila.
    """
    tablas = {}
    jerarquias = {}
    for archivo, tolerancia in ((POBLACION_11, 0), (POBLACION_12, TOLERANCIA_AREA)):
        indices, columnas = encabezado_poblacion(hojas[archivo])
        datos = [[f[0], *(f[i] for i in indices)] for f in filas_de_datos(hojas[archivo], 9)]
        try:
            territorio = clasificar_por_sumas(datos, tolerancia)
        except ErrorFormato as e:
            raise ErrorFormato(f"{archivo}: {e}") from None
        tablas[archivo] = solo_distritos(columnas, datos, territorio)
        jerarquias[archivo] = ([texto(f[0]) for f in datos], territorio)

    exigir(jerarquias[POBLACION_11] == jerarquias[POBLACION_12],
           "los cuadros 11 y 12 de población dan jerarquías distintas")
    nombres, territorio = jerarquias[POBLACION_11]

    for archivo in SOCIALES:
        encabezado = hojas[archivo][2]  # fila 3
        datos = filas_de_datos(hojas[archivo], 7)
        exigir([texto(f[0]) for f in datos] == nombres,
               f"{archivo}: las filas no coinciden con las del cuadro 11 de población")
        tablas[archivo] = solo_distritos([nombre_columna(v) for v in encabezado[1:]], datos, territorio)
    return tablas


# --- Resto de cuadros ---


def economico(filas: list[list]) -> Tabla:
    """Las filas de total de provincia y de cantón dan nombre a los distritos que siguen."""
    encabezado = filas[2]  # fila 3
    exigir(texto(encabezado[0]).startswith("Provincia"), "no está el encabezado en la fila 3")

    datos = []
    provincia = canton = None
    for numero, fila in enumerate(filas[3:], 4):
        if not tiene_valores(fila):  # filas en blanco y nota de la fuente
            continue
        nombre = texto(fila[0])
        if nombre == "Total Costa Rica":
            continue
        if nombre.startswith("Total provincia "):
            provincia, canton = nombre.removeprefix("Total provincia "), None
        elif nombre.startswith("Total cantón "):
            canton = nombre.removeprefix("Total cantón ")
        else:
            exigir("total" not in nombre.lower(), f"fila {numero}: total no reconocido: {nombre!r}")
            exigir(provincia and canton, f"fila {numero}: distrito {nombre!r} sin provincia o cantón")
            datos.append([provincia, canton, nombre, *fila[1:]])

    return Tabla(["provincia", "canton", "distrito", *map(nombre_columna, encabezado[1:])], datos)


def competitividad(filas: list[list]) -> Tabla:
    """ICN por cantón: encabezado en la fila 6; provincia y cantón pasan al principio."""
    encabezado = [nombre_columna(v) for v in filas[5]]
    exigir("provincia" in encabezado and "canton" in encabezado, "no está el encabezado en la fila 6")

    primeras = [encabezado.index("provincia"), encabezado.index("canton")]
    orden = primeras + [i for i in range(len(encabezado)) if i not in primeras]
    return Tabla(
        [encabezado[i] for i in orden],
        [[fila[i] for i in orden] for fila in filas[6:] if tiene_valores(fila)],
    )


def desarrollo_distrital(filas: list[list]) -> Tabla:
    """Tabla 4 del IDS: encabezado en la fila 5; el distrito pasa antes que su código."""
    encabezado = [nombre_columna(v) for v in filas[4]]
    exigir(encabezado == ["Código PCD", "Distrito", "Valor", "Posición"], f"encabezado inesperado: {encabezado}")

    datos = [[texto(distrito), codigo, valor, posicion]
             for codigo, distrito, valor, posicion in filas[5:]
             if distrito != ""]  # descarta la nota de la fuente
    return Tabla(["distrito", "Código PCD", "Valor", "Posición"], datos)


def desarrollo_regional(filas: list[list]) -> Tabla:
    """Tablas 15 a 20 del IDS: una fila con solo el nombre del cantón precede a sus distritos."""
    # El encabezado ocupa las filas 5 y 6; la 6 nombra las cinco dimensiones
    encabezado = [nombre_columna(abajo or arriba) for arriba, abajo in zip(filas[4], filas[5])]
    exigir(encabezado[0] == "DISTRITO", f"encabezado inesperado: {encabezado}")

    datos = []
    canton = None
    for numero, fila in enumerate(filas[6:], 7):
        nombre = texto(fila[0])
        if tiene_valores(fila):
            exigir(canton and all(v != "" for v in fila), f"fila {numero}: fila de distrito incompleta o sin cantón")
            datos.append([canton, nombre, *fila[1:]])
        elif nombre:
            canton = nombre

    return Tabla(["canton", "distrito", *encabezado[1:]], datos)


# --- Unificación de textos, territorios y encabezados ---


def sin_acentos(valor: str) -> str:
    """En minúsculas y con las vocales sin tilde ni diéresis; la ñ se conserva."""
    descompuesto = unicodedata.normalize("NFD", valor.lower())
    # Tildes (aguda y grave) y diéresis; la virgulilla de la ñ no está en la lista
    sin_marcas = "".join(c for c in descompuesto if c not in "́̀̈")
    return unicodedata.normalize("NFC", sin_marcas)


def nombre_sql(columna: str) -> str:
    """Encabezado como identificador: "Área km2" -> "area_km2".

    La ñ se escribe "nh" ("desempeño" -> "desempenho"), como en las demás columnas
    del proyecto ("anho"). En los valores de las celdas se conserva.
    """
    nombre = re.sub(r"[^a-z0-9]+", "_", sin_acentos(columna).replace("ñ", "nh")).strip("_")
    nombre = NOMBRES_CORTOS.get(nombre, nombre)
    exigir(len(nombre.encode()) <= MAX_BYTES_COLUMNA,
           f"encabezado de más de {MAX_BYTES_COLUMNA} bytes sin nombre en NOMBRES_CORTOS: {nombre}")
    return nombre


def unificar(tabla: Tabla) -> Tabla:
    columnas = [nombre_sql(c) for c in tabla.columnas]
    exigir(len(set(columnas)) == len(columnas), "quedan columnas con el mismo nombre")
    filas = [[sin_acentos(v) if isinstance(v, str) else v for v in fila] for fila in tabla.filas]

    if "canton" in columnas:
        c = columnas.index("canton")
        d = columnas.index("distrito") if "distrito" in columnas else None
        for fila in filas:
            fila[c] = CANTONES_IDS.get(fila[c], fila[c])
            if d is not None:
                fila[c], fila[d] = DISTRITOS_IDS.get((fila[c], fila[d]), (fila[c], fila[d]))

    return Tabla(columnas, filas)


def completar_ids(tablas: dict[str, Tabla]) -> None:
    """Agrega provincia y cantón a las tablas del IDS (ya unificadas).

    La tabla 4 trae el código de distrito (provincia 1 dígito, cantón 2, distrito 2)
    pero no el cantón, y las tablas 15 a 20 al revés. Se cruzan por distrito y valor
    del índice para saber qué cantón corresponde a cada código; así lo obtiene
    también un distrito cuyo valor no coincida entre ambas.
    """
    distrital = tablas[TABLA_IDS_DISTRITAL]
    codigos = {(distrito, round(valor, 6)): codigo for distrito, codigo, valor, _ in distrital.filas}

    cantones = {}  # código de cantón (3 dígitos) -> nombre
    for archivo in TABLAS_IDS_REGIONALES:
        indice = tablas[archivo].columnas.index("ids_2023")
        for fila in tablas[archivo].filas:
            canton, distrito = fila[0], fila[1]
            codigo = codigos.get((distrito, round(fila[indice], 6)))
            if codigo is None:
                continue
            anterior = cantones.setdefault(codigo // 100, canton)
            exigir(anterior == canton,
                   f"{archivo}: el código de cantón {codigo // 100} aparece como {anterior!r} y {canton!r}")
    provincias = {nombre: PROVINCIAS[codigo // 100 - 1] for codigo, nombre in cantones.items()}

    filas = []
    for distrito, codigo, valor, posicion in distrital.filas:
        canton = cantones.get(codigo // 100)
        exigir(canton, f"{TABLA_IDS_DISTRITAL}: no se conoce el cantón del distrito {codigo} ({distrito})")
        filas.append([provincias[canton], canton, distrito, codigo, valor, posicion])
    tablas[TABLA_IDS_DISTRITAL] = Tabla(["provincia", "canton", *distrital.columnas], filas)

    for archivo in TABLAS_IDS_REGIONALES:
        tabla = tablas[archivo]
        for fila in tabla.filas:
            exigir(fila[0] in provincias, f"{archivo}: no se conoce la provincia del cantón {fila[0]!r}")
        tablas[archivo] = Tabla(["provincia", *tabla.columnas], [[provincias[f[0]], *f] for f in tabla.filas])


NORMALIZADORES = {
    "economicos_cuadro_2.csv": economico,
    "economicos_cuadro_3.csv": economico,
    "icn_cantones.csv": competitividad,
    TABLA_IDS_DISTRITAL: desarrollo_distrital,
    **{archivo: desarrollo_regional for archivo in TABLAS_IDS_REGIONALES},
}


def normalizar(hojas: dict[str, list[list]]) -> dict[str, Tabla]:
    """Recibe las filas de cada hoja por nombre de CSV y devuelve la tabla de cada uno."""
    tablas = normalizar_inec(hojas)
    for archivo, funcion in NORMALIZADORES.items():
        try:
            tablas[archivo] = funcion(hojas[archivo])
        except ErrorFormato as e:
            raise ErrorFormato(f"{archivo}: {e}") from None

    for archivo, tabla in tablas.items():
        exigir(tabla.filas, f"{archivo}: no se obtuvo ninguna fila de datos")
        try:
            tablas[archivo] = unificar(tabla)
        except ErrorFormato as e:
            raise ErrorFormato(f"{archivo}: {e}") from None
    completar_ids(tablas)
    return tablas
