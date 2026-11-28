# db-migrate

One-shot con `amacneil/dbmate:2.38.2`: ejecuta `dbmate up` y termina. `nodered` no arranca si falla.

- Migraciones en `migrations/`, nombre `YYYYMMDDHHMMSS_<descripcion>.sql`, con `-- migrate:up` y `-- migrate:down`.
- Corre como superusuario (necesario para `CREATE EXTENSION`). Los objetos de negocio se crean con
  `SET ROLE app_owner;` para que los privilegios por defecto apliquen a `nodered_app`.
- Historial en la tabla `schema_migrations`. Lock de migración activo.

| Migración | Contenido |
|---|---|
| `20261127000001_enable_timescaledb` | Extensión TimescaleDB |
| `20261127000002_app_roles_and_schema` | Roles `app_owner` / `nodered_app` (NOLOGIN), esquema `app`, privilegios |

## Comandos

```powershell
docker compose run --rm db-migrate status     # aplicadas y pendientes
docker compose run --rm db-migrate up         # aplicar pendientes
docker compose run --rm db-migrate rollback   # revertir la última
```

Nunca editar una migración ya aplicada: crear una nueva.
