COMPOSE := docker compose -f docker_env/docker-compose.yml
LIQUIBASE := docker compose -f liquibase/docker-compose.yml

PYTHON ?= python
VENV := tmp/venv
ifeq ($(OS),Windows_NT)
  VENV_PY := $(VENV)/Scripts/python
else
  VENV_PY := $(VENV)/bin/python
endif

# Permite la forma "make python <acción> [argumentos]", por ejemplo:
#   make python prepare
#   make python download 2023 1 250
#   make python extract 2023 1 250
# Las palabras que siguen a "python" se convierten en objetivos que no hacen nada,
# y los argumentos se pasan a la acción.
ifeq (python,$(firstword $(MAKECMDGOALS)))
  PY_ACCION := $(word 2,$(MAKECMDGOALS))
  PY_ARGS := $(wordlist 3,$(words $(MAKECMDGOALS)),$(MAKECMDGOALS))
  ifneq ($(PY_ACCION),)
    $(eval $(PY_ACCION) $(PY_ARGS):;@:)
  endif
endif

# También se pueden pasar como variables: make python-download ANHO=2023 INICIO=1 FIN=250
ANHO ?= $(word 1,$(PY_ARGS))
INICIO ?= $(word 2,$(PY_ARGS))
FIN ?= $(word 3,$(PY_ARGS))

.PHONY: up down logs ps migrate python python-prepare python-download python-extract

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

python: python-$(PY_ACCION) ## Uso: make python prepare | make python download|extract <anho> <inicio> <fin>

python-: 
	$(error Uso: make python prepare | make python download|extract <anho> <inicio> <fin>)

python-prepare: ## Crea el venv en tmp/venv e instala las dependencias
	$(PYTHON) -m venv $(VENV)
	$(VENV_PY) -m pip install -r python/requirements.txt

python-download: ## Descarga los boletines del año ANHO, del número INICIO al FIN
	$(if $(and $(ANHO),$(INICIO),$(FIN)),,$(error Uso: make python download <anho> <inicio> <fin>))
	$(VENV_PY) python/download_boletines.py $(ANHO) $(INICIO) $(FIN)

python-extract: ## Extrae los edictos de remate de los boletines del año ANHO, del número INICIO al FIN
	$(if $(and $(ANHO),$(INICIO),$(FIN)),,$(error Uso: make python extract <anho> <inicio> <fin>))
	$(VENV_PY) python/extraer_edictos.py $(ANHO) $(INICIO) $(FIN)
