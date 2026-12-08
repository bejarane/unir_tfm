# Desde Liquibase 5 la imagen ya no incluye los drivers JDBC:
# se añade el de PostgreSQL con el gestor de paquetes de Liquibase (lpm).
FROM liquibase/liquibase:5.0.4

RUN lpm add postgresql --global
