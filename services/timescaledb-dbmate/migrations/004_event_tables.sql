-- migrate:up
-- Eventos de la estación (docs/02 §2, §3.4–3.5): el "bucket" local que sube a la base central.
-- Reglas:
--   * Solo inserción: una corrección es un evento nuevo, nunca UPDATE/DELETE.
--   * event_id lo puede mandar Node-RED (idempotencia ante reintentos); si no, lo genera la base.
--   * ts = cuándo ocurrió; recorded_at = cuándo se guardó (el pouring copia por recorded_at).
--   * station_id y hostname en cada fila.
--   * Sin FK hacia master.*: el evento se guarda aunque el catálogo local esté desactualizado; las funciones
--     de 005 validan antes de insertar.
--   * PK (event_id, ts): en una hypertable la clave única debe incluir la columna de partición.
CREATE SCHEMA event;

-- ─── BOM copiado al activar una orden (tabla normal: volumen bajo) ───────────
-- Se guarda el JSON completo tal como lo entrega Node-RED (estructura aún por definir). Cuando se conozca,
-- una migración nueva agregará event.bom_snapshot_line extrayendo las líneas desde payload.
CREATE TABLE event.bom_snapshot (
  bom_snapshot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order      text NOT NULL CHECK (btrim(work_order) <> ''),
  end_item        text NOT NULL CHECK (btrim(end_item) <> ''),
  payload         jsonb NOT NULL,                    -- BOM completo recibido
  content_hash    text NOT NULL,                     -- sha256 del payload (jsonb normalizado)
  fetched_at      timestamptz NOT NULL,
  station_id      text NOT NULL,
  hostname        text NOT NULL,
  recorded_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (work_order, content_hash)                  -- misma orden + mismo BOM ⇒ se reutiliza
);
CREATE INDEX bom_snapshot_recorded_at_idx ON event.bom_snapshot (recorded_at);

-- ─── Hypertables ─────────────────────────────────────────────────────────────
-- Arranque de Node-RED en la estación (bitácora de hostname y versiones)
CREATE TABLE event.station_boot (
  event_id      uuid NOT NULL DEFAULT gen_random_uuid(),
  ts            timestamptz NOT NULL DEFAULT now(),
  recorded_at   timestamptz NOT NULL DEFAULT now(),
  station_id    text NOT NULL,
  hostname      text NOT NULL,
  area_id       text,
  line_id       text,
  operation_id  text,
  app_versions  jsonb,
  PRIMARY KEY (event_id, ts)
);

-- Inicio o cierre de una orden en la estación
CREATE TABLE event.work_order (
  event_id        uuid NOT NULL DEFAULT gen_random_uuid(),
  ts              timestamptz NOT NULL DEFAULT now(),
  recorded_at     timestamptz NOT NULL DEFAULT now(),
  station_id      text NOT NULL,
  hostname        text NOT NULL,
  action          text NOT NULL CHECK (action IN ('START', 'END')),
  work_order      text NOT NULL CHECK (btrim(work_order) <> ''),
  part_number     text,
  qty_ordered     integer CHECK (qty_ordered > 0),
  bom_snapshot_id uuid REFERENCES event.bom_snapshot,
  reason          text,
  PRIMARY KEY (event_id, ts),
  CHECK (action = 'END' OR part_number IS NOT NULL)
);

-- Montaje o desmontaje de molde
CREATE TABLE event.mold_mount (
  event_id     uuid NOT NULL DEFAULT gen_random_uuid(),
  ts           timestamptz NOT NULL DEFAULT now(),
  recorded_at  timestamptz NOT NULL DEFAULT now(),
  station_id   text NOT NULL,
  hostname     text NOT NULL,
  action       text NOT NULL CHECK (action IN ('MOUNT', 'UNMOUNT')),
  mold_id      text NOT NULL,
  reason       text,
  PRIMARY KEY (event_id, ts)
);

-- Activar o desactivar una cavidad
CREATE TABLE event.mold_cavity (
  event_id     uuid NOT NULL DEFAULT gen_random_uuid(),
  ts           timestamptz NOT NULL DEFAULT now(),
  recorded_at  timestamptz NOT NULL DEFAULT now(),
  station_id   text NOT NULL,
  hostname     text NOT NULL,
  mold_id      text NOT NULL,
  cavity_no    smallint NOT NULL CHECK (cavity_no > 0),
  active       boolean NOT NULL,
  reason       text CHECK (reason IN ('QUALITY', 'MAINTENANCE', 'OTHER')),
  note         text,
  PRIMARY KEY (event_id, ts),
  CHECK (active OR reason IS NOT NULL)               -- desactivar exige motivo
);

-- Ciclo de moldeo leído del PLC. El contador oficial es el número de filas; plc_counter es para auditar.
-- active_cavities = piezas del ciclo (se copia del estado al momento del ciclo).
CREATE TABLE event.mold_cycle (
  event_id         uuid NOT NULL DEFAULT gen_random_uuid(),
  ts               timestamptz NOT NULL DEFAULT now(),
  recorded_at      timestamptz NOT NULL DEFAULT now(),
  station_id       text NOT NULL,
  hostname         text NOT NULL,
  mold_id          text NOT NULL,
  work_order       text,                             -- nulo: ciclo sin orden activa (prueba, purga)
  part_number      text,
  plc_counter      bigint,
  active_cavities  smallint NOT NULL CHECK (active_cavities >= 0),
  PRIMARY KEY (event_id, ts)
);

-- Scrap capturado por el operador (entre ciclos o al final de la orden)
CREATE TABLE event.scrap (
  event_id     uuid NOT NULL DEFAULT gen_random_uuid(),
  ts           timestamptz NOT NULL DEFAULT now(),
  recorded_at  timestamptz NOT NULL DEFAULT now(),
  station_id   text NOT NULL,
  hostname     text NOT NULL,
  work_order   text NOT NULL,
  part_number  text,
  mold_id      text,
  qty          integer NOT NULL CHECK (qty > 0),
  reason_code  text,                                 -- texto libre por ahora (sin catálogo)
  note         text,
  PRIMARY KEY (event_id, ts)
);

-- Datalogging de variables críticas del proceso (Node-RED inserta directo)
CREATE TABLE event.process_sample (
  event_id     uuid NOT NULL DEFAULT gen_random_uuid(),
  ts           timestamptz NOT NULL DEFAULT now(),
  recorded_at  timestamptz NOT NULL DEFAULT now(),
  station_id   text NOT NULL,
  hostname     text NOT NULL,
  tag          text NOT NULL CHECK (btrim(tag) <> ''),
  value        double precision,
  quality      smallint,                             -- calidad de la lectura (convención por definir en los flujos)
  PRIMARY KEY (event_id, ts)
);

-- Chunks de 7 días (volumen bajo); process_sample de 1 día (muestreo frecuente).
-- Sin políticas de retención ni compresión (diferidas): las tablas crecen sin límite.
SELECT create_hypertable('event.station_boot',   by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.work_order',     by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.mold_mount',     by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.mold_cavity',    by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.mold_cycle',     by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.scrap',          by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.process_sample', by_range('ts', INTERVAL '1 day'));

-- Consultas por estación y tiempo (todas); por orden, molde y tag donde aplica; por recorded_at para el pouring
CREATE INDEX station_boot_station_ts_idx   ON event.station_boot (station_id, ts DESC);
CREATE INDEX work_order_station_ts_idx     ON event.work_order (station_id, ts DESC);
CREATE INDEX work_order_wo_ts_idx          ON event.work_order (work_order, ts DESC);
CREATE INDEX mold_mount_station_ts_idx     ON event.mold_mount (station_id, ts DESC);
CREATE INDEX mold_mount_mold_ts_idx        ON event.mold_mount (mold_id, ts DESC);
CREATE INDEX mold_cavity_station_ts_idx    ON event.mold_cavity (station_id, ts DESC);
CREATE INDEX mold_cavity_mold_ts_idx       ON event.mold_cavity (mold_id, ts DESC);
CREATE INDEX mold_cycle_station_ts_idx     ON event.mold_cycle (station_id, ts DESC);
CREATE INDEX mold_cycle_wo_ts_idx          ON event.mold_cycle (work_order, ts DESC);
CREATE INDEX mold_cycle_mold_ts_idx        ON event.mold_cycle (mold_id, ts DESC);
CREATE INDEX scrap_station_ts_idx          ON event.scrap (station_id, ts DESC);
CREATE INDEX scrap_wo_ts_idx               ON event.scrap (work_order, ts DESC);
CREATE INDEX process_sample_station_ts_idx ON event.process_sample (station_id, ts DESC);
CREATE INDEX process_sample_tag_ts_idx     ON event.process_sample (tag, ts DESC);

-- migrate:down
DROP SCHEMA event CASCADE;
