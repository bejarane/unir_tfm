COMPOSE := docker compose -f docker_env/docker-compose.yml

.PHONY: up down logs ps

up: ## Levanta la base de datos PostGIS en segundo plano
	$(COMPOSE) up -d

down: ## Detiene y elimina el contenedor (el volumen "database" se conserva)
	$(COMPOSE) down

logs: ## Muestra los logs del contenedor
	$(COMPOSE) logs -f

ps: ## Muestra el estado del contenedor
	$(COMPOSE) ps
