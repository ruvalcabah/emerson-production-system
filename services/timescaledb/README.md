# timescaledb

PostgreSQL 17 + TimescaleDB `2.32.1` (variante community, no `-oss`). Datos en el volumen `wo-pokayoke_pgdata`.

- Publicado solo en `127.0.0.1:${PG_HOST_PORT}`; Node-RED usa la red interna (`timescaledb:5432`).
- Superusuario (`POSTGRES_USER`): solo migraciones, respaldo y administración.
- `nodered_app`: rol de Node-RED, sin superusuario ni DDL (lo crea la migración `..._app_roles_and_schema.sql`).
- Healthcheck: `pg_isready`.
- `/docker-entrypoint-initdb.d` no se usa: todo cambio de esquema va por `db-migrate`.

## Respaldo y restauración

`scripts\backup.ps1` (`pg_dump -Fc`) y `scripts\restore.ps1 <nombre> -Target Db`. La restauración exige la
**misma versión** de la extensión que registró el respaldo (`manifest.json`).

## Actualizar versión

1. `scripts\backup.ps1 -Label pre-upgrade`
2. Cambiar el tag en `compose.yaml` (y en `db-roles`) y registrar en `docs/versions.md`.
3. `docker compose up -d timescaledb` y luego `ALTER EXTENSION timescaledb UPDATE;` con el superusuario.

Retención/compresión de `scan_event`: pendiente de definir (se agregará como migración).
