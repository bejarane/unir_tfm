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
#   make psql dump
#   make psql restore
# Las palabras que siguen al grupo se convierten en objetivos que no hacen nada,
# y los argumentos se pasan a la acción.
ifneq ($(filter python psql,$(firstword $(MAKECMDGOALS))),)
  ACCION := $(word 2,$(MAKECMDGOALS))
  ARGS := $(wordlist 3,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
  ifneq ($(ACCION),)
    $(eval $(ACCION) $(ARGS):;@:)
  endif
endif

# También se pueden pasar como variables: make python-download ANHO=2023 INICIO=1 FIN=250
ANHO ?= $(word 1,$(ARGS))
INICIO ?= $(word 2,$(ARGS))
FIN ?= $(word 3,$(ARGS))

.PHONY: up down logs ps migrate python python-prepare python-download python-extract python-fincas psql psql-dump psql-restore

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

python: python-$(ACCION) ## Uso: make python prepare | make python download|extract|fincas <anho> <inicio> <fin>

python-: 
	$(error Uso: make python prepare | make python download|extract|fincas <anho> <inicio> <fin>)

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
