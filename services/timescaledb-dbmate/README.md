# timescaledb-dbmate

Servicio que corre una vez en cada `docker compose up` (`amacneil/dbmate:2.38.2`): espera a TimescaleDB,
aplica las migraciones nuevas de `migrations/` y termina. Si falla, `docker compose ps` lo muestra con código ≠ 0.

- Migraciones en `migrations/`, nombre `NNN_<descripcion>.sql` (consecutivo de 3 dígitos: `003_...`), con
  `-- migrate:up` y `-- migrate:down`. Se aplican en orden del número. Crearlas a mano (`dbmate new` usaría fecha y hora).
- Corre con el usuario de la base (`POSTGRES_USER`).
- Historial en la tabla `schema_migrations`. Lock de migración activo.

| Migración | Contenido |
|---|---|
| `001_enable_timescaledb` | Extensión TimescaleDB |

## Comandos

```powershell
docker compose run --rm timescaledb-dbmate status     # aplicadas y pendientes
docker compose run --rm timescaledb-dbmate up         # aplicar pendientes
docker compose run --rm timescaledb-dbmate rollback   # revertir la última
```

Nunca editar una migración ya aplicada: crear una nueva.
