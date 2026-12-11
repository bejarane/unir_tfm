COMPOSE := docker compose -f docker_env/docker-compose.yml
LIQUIBASE := docker compose -f liquibase/docker-compose.yml

PYTHON ?= python
VENV := tmp/venv
ifeq ($(OS),Windows_NT)
  VENV_PY := $(VENV)/Scripts/python
else
  VENV_PY := $(VENV)/bin/python
endif

# Contenedor de la base de datos y archivo de respaldo de "proyecto"
CONTENEDOR ?= postgis
DUMP_DIR := tmp/postgres
DUMP := $(DUMP_DIR)/proyecto.dump

# Permite la forma "make <grupo> <acción> [argumentos]", por ejemplo:
#   make python prepare
#   make python download 2023 1 250
#   make python extract 2023 1 250
#   make python fincas 2023 1 250
#   make python tabulados
#   make python cargaTabulados
#   make psql dump
#   make psql restore
#   make gdal hacienda
#   make gdal distritos
# Las palabras que siguen al grupo se convierten en objetivos que no hacen nada,
# y los argumentos se pasan a la acción.
ifneq ($(filter python psql gdal,$(firstword $(MAKECMDGOALS))),)
  ACCION := $(word 2,$(MAKECMDGOALS))
  ARGS := $(wordlist 3,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
  ifneq ($(ACCION),)
    $(eval $(ACCION) $(ARGS):;@:)
    # Sin esto, una acción que se llame como una carpeta (tabulados/) daría un aviso
    $(eval .PHONY: $(ACCION))
  endif
endif

# También se pueden pasar como variables: make python-download ANHO=2023 INICIO=1 FIN=250
ANHO ?= $(word 1,$(ARGS))
INICIO ?= $(word 2,$(ARGS))
FIN ?= $(word 3,$(ARGS))

.PHONY: up down logs ps migrate python python-prepare python-download python-extract python-fincas python-tabulados python-cargaTabulados psql psql-dump psql-restore gdal gdal-hacienda gdal-distritos

up: ## Levanta la base de datos PostGIS en segundo plano
	$(COMPOSE) up -d

down: ## Detiene y elimina el contenedor (el volumen "database" se conserva)
	$(COMPOSE) down

logs: ## Muestra los logs del contenedor
	$(COMPOSE) logs -f

ps: ## Muestra el estado del contenedor
	$(COMPOSE) ps

migrate: ## Crea la base "proyecto" y aplica los parches de Liquibase (requiere make up)
	$(LIQUIBASE) build
	$(LIQUIBASE) run --rm liquibase-init
	$(LIQUIBASE) run --rm liquibase

python: python-$(ACCION) ## Uso: make python prepare|tabulados|cargaTabulados | make python download|extract|fincas <anho> <inicio> <fin>

python-: 
	$(error Uso: make python prepare|tabulados|cargaTabulados | make python download|extract|fincas <anho> <inicio> <fin>)

python-prepare: ## Crea el venv en tmp/venv e instala las dependencias
	$(PYTHON) -m venv $(VENV)
	$(VENV_PY) -m pip install -r python/requirements.txt

python-download: ## Descarga los boletines del año ANHO, del número INICIO al FIN
	$(if $(and $(ANHO),$(INICIO),$(FIN)),,$(error Uso: make python download <anho> <inicio> <fin>))
	$(VENV_PY) python/download_boletines.py $(ANHO) $(INICIO) $(FIN)

python-extract: ## Extrae los edictos de remate de los boletines del año ANHO, del número INICIO al FIN
	$(if $(and $(ANHO),$(INICIO),$(FIN)),,$(error Uso: make python extract <anho> <inicio> <fin>))
	$(VENV_PY) python/extraer_edictos.py $(ANHO) $(INICIO) $(FIN)

python-fincas: ## Descarga del SNIT los predios de las fincas de los edictos del año ANHO, boletines INICIO a FIN
	$(if $(and $(ANHO),$(INICIO),$(FIN)),,$(error Uso: make python fincas <anho> <inicio> <fin>))
	$(VENV_PY) python/descargar_fincas.py $(ANHO) $(INICIO) $(FIN)

python-tabulados: ## Descarga los tabulados del INEC, MIDEPLAN e ICN como CSV en ./tabulados
	$(VENV_PY) python/descargar_tabulados.py

python-cargaTabulados: ## Carga los CSV de ./tabulados en el esquema tabulados de la base
	$(VENV_PY) python/cargar_tabulados.py

psql: psql-$(ACCION) ## Uso: make psql dump | make psql restore

psql-:
	$(error Uso: make psql dump | make psql restore)

# El respaldo usa el formato custom de pg_dump (-Fc): binario y comprimido.
# Se escribe primero en un archivo parcial y solo al terminar sin errores
# reemplaza al anterior, para no perder el último respaldo bueno si algo falla.
# La salida pasa por stdout de docker exec: así no hay rutas del contenedor en
# la línea de comandos, que el shell de Git Bash convertiría a rutas de Windows.
psql-dump: ## Respalda la base "proyecto" completa en tmp/postgres/proyecto.dump
	$(PYTHON) -c "import os; os.makedirs('$(DUMP_DIR)', exist_ok=True)"
	docker exec $(CONTENEDOR) pg_dump -U postgres -Fc proyecto > $(DUMP).parcial
	$(PYTHON) -c "import os; os.replace('$(DUMP).parcial', '$(DUMP)')"

# Borra la base "proyecto" y la vuelve a crear desde el respaldo (--clean --create).
# Falla si hay conexiones abiertas a "proyecto": cierra antes los scripts y clientes.
psql-restore: ## Restaura la base "proyecto" desde tmp/postgres/proyecto.dump
	$(if $(wildcard $(DUMP)),,$(error No existe $(DUMP): ejecute antes make psql dump))
	docker exec -i $(CONTENEDOR) pg_restore -U postgres -d postgres --clean --if-exists --create --exit-on-error < $(DUMP)


# GDAL se ejecuta en un contenedor (no hay que instalarlo). Se une a la red de
# docker_env, donde la base de datos responde con el nombre "postgis".
GDAL_IMAGEN ?= ghcr.io/osgeo/gdal:ubuntu-small-3.10.3
RED ?= docker_env_default
PGHOST ?= postgis
WFS_HACIENDA := https://sig.hacienda.go.cr/server/services/Zonas_Homogeneas_ONT/MapServer/WFSServer
CAPA_HACIENDA := Zonas_Homogeneas_ONT:ZONAS_HOMOGENEAS_ONT
WFS_DISTRITOS := https://geos.snitcr.go.cr/be/IGN_5_CO/wfs
CAPA_DISTRITOS := IGN_5_CO:limitedistrital_5k

# libpq (dentro del contenedor de GDAL) toma la contraseña de PGPASSWORD; se exporta
# desde POSTGISPASS y se pasa a docker sin valor (-e PGPASSWORD) para que no salga
# escrita en la línea de comandos.
export PGPASSWORD := $(POSTGISPASS)

gdal: gdal-$(ACCION) ## Uso: make gdal hacienda|distritos

gdal-:
	$(error Uso: make gdal hacienda|distritos)

# Descarga las zonas homogéneas del WFS de Hacienda en una tabla de carga
# (capas.zonas_homogeneas_ont_carga) y, solo si la descarga terminó bien, sustituye
# el contenido de capas.zonas_homogeneas_ont en una única transacción. Así, si el
# servicio falla a mitad, la tabla final conserva la carga anterior.
# El servidor entrega como máximo 3000 polígonos por petición; GDAL pagina solo.
gdal-hacienda: ## Carga en capas.zonas_homogeneas_ont las zonas homogéneas del WFS de Hacienda
	$(if $(POSTGISPASS),,$(error Debe definir la variable de entorno POSTGISPASS))
	docker run --rm --network $(RED) -e PGPASSWORD $(GDAL_IMAGEN) ogr2ogr -f PostgreSQL "PG:host=$(PGHOST) dbname=proyecto user=postgres" "WFS:$(WFS_HACIENDA)" $(CAPA_HACIENDA) -overwrite -nln capas.zonas_homogeneas_ont_carga -nlt MULTIPOLYGON -lco GEOMETRY_NAME=geometria -select NOMBRE_ZONAH,VALOR,TIPO_DE_USO,COD_ZONAH --config OGR_WFS_PAGING_ALLOWED ON --config OGR_WFS_PAGE_SIZE 3000
	docker exec $(CONTENEDOR) psql -U postgres -d proyecto -v ON_ERROR_STOP=1 -c "TRUNCATE capas.zonas_homogeneas_ont; INSERT INTO capas.zonas_homogeneas_ont (cod_zonah, nombre_zonah, valor, tipo_de_uso, geometria) SELECT cod_zonah, nombre_zonah, valor, tipo_de_uso, geometria FROM capas.zonas_homogeneas_ont_carga; DROP TABLE capas.zonas_homogeneas_ont_carga;"

# Igual que las zonas homogéneas: descarga en una tabla de carga y solo si termina
# bien sustituye el contenido. LAUNDER=NO conserva los nombres de atributo del
# servicio; la selección y la limpieza de textos están en gdal/distritos.sql, que
# entra por stdin para no escribir tildes en la línea de comandos.
gdal-distritos: ## Carga en capas.distritos el límite distrital del WFS del IGN (SNIT)
	$(if $(POSTGISPASS),,$(error Debe definir la variable de entorno POSTGISPASS))
	docker run --rm --network $(RED) -e PGPASSWORD $(GDAL_IMAGEN) ogr2ogr -f PostgreSQL "PG:host=$(PGHOST) dbname=proyecto user=postgres" "WFS:$(WFS_DISTRITOS)" $(CAPA_DISTRITOS) -overwrite -nln capas.distritos_carga -nlt MULTIPOLYGON -lco GEOMETRY_NAME=geometria -lco LAUNDER=NO
	docker exec -i $(CONTENEDOR) psql -U postgres -d proyecto -v ON_ERROR_STOP=1 < gdal/distritos.sql
