-- migrate:up
-- Roles sin contraseña (la contraseña de nodered_app la fija el servicio db-roles desde .env).
-- app_owner: dueño de los objetos del esquema app. nodered_app: el que usa Node-RED.
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'app_owner') THEN
        CREATE ROLE app_owner NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'nodered_app') THEN
        CREATE ROLE nodered_app NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION;
    END IF;
END
$$;

-- Nadie fuera de los roles explícitos crea objetos en public
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

CREATE SCHEMA IF NOT EXISTS app AUTHORIZATION app_owner;
REVOKE ALL ON SCHEMA app FROM PUBLIC;
GRANT USAGE ON SCHEMA app TO nodered_app;

-- Lo que cree app_owner en app: nodered_app solo lee tablas y ejecuta funciones.
-- Las escrituras irán por funciones SECURITY DEFINER (Fase 2). Las migraciones de Fase 2
-- deben hacer SET ROLE app_owner para que los objetos tengan ese dueño y apliquen estos defaults.
-- (El EXECUTE para PUBLIC es un default global; cada función hará REVOKE ... FROM PUBLIC explícito.)
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT SELECT ON TABLES TO nodered_app;
ALTER DEFAULT PRIVILEGES FOR ROLE app_owner IN SCHEMA app GRANT EXECUTE ON FUNCTIONS TO nodered_app;

-- search_path por defecto de la aplicación
ALTER ROLE nodered_app SET search_path = app, public;

-- migrate:down
DROP SCHEMA IF EXISTS app CASCADE;
GRANT CREATE ON SCHEMA public TO PUBLIC;
DROP ROLE IF EXISTS nodered_app;
DROP ROLE IF EXISTS app_owner;
