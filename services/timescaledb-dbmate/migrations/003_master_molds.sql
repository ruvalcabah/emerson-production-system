-- migrate:up
-- Moldes (docs/02 §3.3). Un molde corre UN solo número de parte por ciclo; puede cambiar de parte entre órdenes.
CREATE TABLE master.mold (
  mold_id          text PRIMARY KEY CHECK (btrim(mold_id) <> ''),   -- número/serie del dado
  description      text,
  cavity_count     smallint NOT NULL CHECK (cavity_count > 0),
  base_cycle_count bigint NOT NULL DEFAULT 0 CHECK (base_cycle_count >= 0),  -- ciclos previos a EPS
  enabled          boolean NOT NULL DEFAULT true,
  attrs            jsonb,                                            -- características aún no fijas
  version          integer NOT NULL DEFAULT 1,
  updated_at       timestamptz NOT NULL DEFAULT now()
);

-- Partes que un molde puede correr
CREATE TABLE master.mold_part (
  mold_id        text NOT NULL REFERENCES master.mold ON DELETE CASCADE,
  part_number    text NOT NULL CHECK (btrim(part_number) <> ''),
  std_cycle_sec  numeric(8,2) CHECK (std_cycle_sec > 0),             -- ciclo estándar (desempeño/OEE futuro)
  version        integer NOT NULL DEFAULT 1,
  updated_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (mold_id, part_number)
);
-- "¿Qué moldes corren esta parte?"
CREATE INDEX mold_part_part_number_idx ON master.mold_part (part_number);

CREATE TRIGGER mold_touch BEFORE UPDATE ON master.mold FOR EACH ROW EXECUTE FUNCTION master.touch_row();
CREATE TRIGGER mold_part_touch BEFORE UPDATE ON master.mold_part FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- migrate:down
DROP TABLE master.mold_part;
DROP TABLE master.mold;
