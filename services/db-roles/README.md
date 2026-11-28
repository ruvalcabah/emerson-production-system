# db-roles

One-shot que usa `psql` de la imagen de TimescaleDB para dar `LOGIN` y contraseña a `nodered_app`
desde `PG_APP_PASSWORD` (`.env`). Las migraciones son SQL estático y no deben contener secretos.

- Corre en cada `docker compose up` (idempotente) después de `db-migrate`.
- Falla (y bloquea a `nodered`) si el rol no existe o `PG_APP_USER` no es `nodered_app`.
- Rotar la contraseña: cambiar `PG_APP_PASSWORD` en `.env`, `docker compose run --rm db-roles` y reiniciar `nodered`.
