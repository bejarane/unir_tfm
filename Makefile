COMPOSE := docker compose -f docker_env/docker-compose.yml
LIQUIBASE := docker compose -f liquibase/docker-compose.yml

.PHONY: up down logs ps migrate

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
