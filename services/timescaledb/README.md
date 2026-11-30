# timescaledb

PostgreSQL 17 + TimescaleDB `2.32.1` (variante community, no `-oss`). Datos en el volumen `wo-pokayoke_pgdata`.

- Publicado solo en `127.0.0.1:${PG_HOST_PORT}`; Node-RED usa la red interna (`timescaledb:5432`).
- Un solo usuario (`POSTGRES_USER`, superusuario): lo usan Node-RED, `timescaledb-dbmate` y los respaldos.
  Se crea con la contraseña de `.env` la primera vez que se crea el volumen.
- Los cambios de estructura (tablas, funciones) van como migraciones en `services/timescaledb-dbmate/migrations/`.
- Healthcheck: `pg_isready`.

## Respaldo y restauración

`scripts\backup.ps1` (`pg_dump -Fc`) y `scripts\restore.ps1 <nombre> -Target Db`. La restauración exige la
**misma versión** de la extensión que registró el respaldo (`manifest.json`).

## Actualizar versión

1. `scripts\backup.ps1 -Label pre-upgrade`
2. Cambiar el tag en `compose.yaml` y registrar en `docs/versions.md`.
3. `docker compose up -d timescaledb` y luego `ALTER EXTENSION timescaledb UPDATE;`.

Retención/compresión de `scan_event`: pendiente de definir (se agregará como migración).
