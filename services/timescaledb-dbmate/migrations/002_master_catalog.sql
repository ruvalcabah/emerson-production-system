-- migrate:up
-- Datos maestros (docs/02 §3.1–3.2): catálogo de planta y turnos base.
-- Dueño: la base central; en cada estación es una copia que solo se lee (excepto la carga inicial).
-- Cada fila lleva version + updated_at para sincronizar hacia abajo sin conflictos.
CREATE SCHEMA master;

-- Sube version y updated_at en cada UPDATE (lo usa la sincronización para saber qué cambió).
-- Si el UPDATE trae su propia version (copia desde el central), se respeta tal cual.
CREATE FUNCTION master.touch_row() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.version IS NOT DISTINCT FROM OLD.version THEN
    NEW.version := OLD.version + 1;
    NEW.updated_at := now();
  END IF;
  RETURN NEW;
END;
$$;

CREATE TABLE master.area (
  area_id     text PRIMARY KEY CHECK (area_id ~ '^[A-Z0-9]+(-[A-Z0-9]+)*$'),   -- 'COILS'
  name        text NOT NULL CHECK (btrim(name) <> ''),
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE master.line (
  line_id     text PRIMARY KEY CHECK (line_id ~ '^[A-Z0-9]+(-[A-Z0-9]+)*$'),   -- 'COILS-RHII-M6'
  area_id     text NOT NULL REFERENCES master.area,
  name        text NOT NULL CHECK (btrim(name) <> ''),                          -- 'RH-II M6'
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX line_area_id_idx ON master.line (area_id);

CREATE TABLE master.cell (
  cell_id     text PRIMARY KEY CHECK (cell_id ~ '^[A-Z0-9]+(-[A-Z0-9]+)*$'),
  line_id     text NOT NULL REFERENCES master.line,
  name        text NOT NULL CHECK (btrim(name) <> ''),
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX cell_line_id_idx ON master.cell (line_id);

-- Operación = tipo de estación. operation_id es el mismo valor que EPS_OPERATION (flows-<operation_id>.json).
CREATE TABLE master.operation (
  operation_id   text PRIMARY KEY CHECK (operation_id ~ '^[a-z0-9]+(-[a-z0-9]+)*$'),  -- 'molding-press'
  name           text NOT NULL CHECK (btrim(name) <> ''),
  operation_type text NOT NULL CHECK (operation_type IN ('PRODUCTION', 'SUPPORT')),
  modules        text[] NOT NULL DEFAULT '{}',          -- módulos por defecto (EPS_MODULES los puede acotar)
  version        integer NOT NULL DEFAULT 1,
  updated_at     timestamptz NOT NULL DEFAULT now()
);

-- station_id = EPS_STATION, único en toda la planta. El área se obtiene por celda → línea → área.
CREATE TABLE master.station (
  station_id    text PRIMARY KEY CHECK (station_id ~ '^[A-Z0-9]+(-[A-Z0-9]+)*$'),
  cell_id       text NOT NULL REFERENCES master.cell,
  operation_id  text NOT NULL REFERENCES master.operation,
  name          text NOT NULL CHECK (btrim(name) <> ''),
  hostname      text,                                   -- PC asignada; la real queda en event.station_boot
  enabled       boolean NOT NULL DEFAULT true,
  version       integer NOT NULL DEFAULT 1,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (cell_id, operation_id, name)
);
CREATE INDEX station_operation_id_idx ON master.station (operation_id);

-- Turnos base por área. Las horas son locales (zona horaria de la base = TZ de .env).
-- Si end_time <= start_time el turno cruza medianoche; weekdays es el día en que el turno INICIA.
CREATE TABLE master.shift_template (
  shift_id    text PRIMARY KEY CHECK (shift_id ~ '^[A-Z0-9]+(-[A-Z0-9]+)*$'),  -- 'COILS-T1'
  area_id     text NOT NULL REFERENCES master.area,
  name        text NOT NULL CHECK (btrim(name) <> ''),
  start_time  time NOT NULL,
  end_time    time NOT NULL CHECK (end_time <> start_time),
  weekdays    smallint[] NOT NULL
              CHECK (cardinality(weekdays) > 0 AND weekdays <@ ARRAY[1, 2, 3, 4, 5, 6, 7]::smallint[]),  -- ISO: 1 = lunes
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX shift_template_area_id_idx ON master.shift_template (area_id);

CREATE TRIGGER area_touch BEFORE UPDATE ON master.area FOR EACH ROW EXECUTE FUNCTION master.touch_row();
CREATE TRIGGER line_touch BEFORE UPDATE ON master.line FOR EACH ROW EXECUTE FUNCTION master.touch_row();
CREATE TRIGGER cell_touch BEFORE UPDATE ON master.cell FOR EACH ROW EXECUTE FUNCTION master.touch_row();
CREATE TRIGGER operation_touch BEFORE UPDATE ON master.operation FOR EACH ROW EXECUTE FUNCTION master.touch_row();
CREATE TRIGGER station_touch BEFORE UPDATE ON master.station FOR EACH ROW EXECUTE FUNCTION master.touch_row();
CREATE TRIGGER shift_template_touch BEFORE UPDATE ON master.shift_template FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- migrate:down
DROP SCHEMA master CASCADE;
