-- Fija LOGIN y contraseña del rol de aplicación desde .env. Idempotente: se ejecuta en cada
-- "docker compose up" y sirve para rotar la contraseña (docker compose run --rm db-roles).
-- Variables psql: app_role, app_password (las pasa compose.yaml).
-- Si el rol no existe (migración no aplicada o PG_APP_USER distinto de nodered_app),
-- ALTER ROLE falla y ON_ERROR_STOP termina con código != 0: nodered no arranca.

\set QUIET on
ALTER ROLE :"app_role" WITH LOGIN PASSWORD :'app_password';
\set QUIET off

-- Verificación visible en los logs (sin la contraseña)
SELECT rolname, rolcanlogin, rolsuper, rolcreatedb, rolcreaterole
FROM pg_roles
WHERE rolname = :'app_role';
