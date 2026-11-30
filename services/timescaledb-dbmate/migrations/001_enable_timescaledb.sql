-- migrate:up
-- TimescaleDB es una extensión de PostgreSQL; requiere superusuario (dbmate corre como POSTGRES_USER)
CREATE EXTENSION IF NOT EXISTS timescaledb;

-- migrate:down
DROP EXTENSION IF EXISTS timescaledb;
