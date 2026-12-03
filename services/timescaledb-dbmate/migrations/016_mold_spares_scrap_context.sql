-- migrate:up
-- Plan de refaccionamiento de moldes (docs/07) y contexto automático del scrap (docs/06).
-- 1. Moldes: modelo de producto, prensas de transferencia compatibles, necesidad de reemplazo y comentarios.
-- 2. Refacciones y consumibles por molde (levantamiento en proceso: campos opcionales).
-- 3. Costo estándar del end item: Node-RED lo consulta en el ERP al iniciar la orden (p_std_cost).
-- 4. event.scrap: Mold Counter, ciclos del molde, costo y valor del scrap (los pone el sistema, no se capturan) y
--    aviso del procedimiento (≥ 100 USD: la captura en Oracle la decide el ingeniero de calidad).

ALTER TABLE master.mold
  ADD COLUMN product_model     text,                                  -- familia que moldea, p. ej. 'M6 Leads RHII'
  ADD COLUMN presses           text[],                                -- prensas compatibles ('P1'…'P8')
  ADD COLUMN needs_replacement boolean NOT NULL DEFAULT false,        -- el molde debe reemplazarse
  ADD COLUMN notes             text;                                  -- comentarios del levantamiento

-- Refacciones (SPARE, número T…) y consumibles (CONSUMABLE, # de control MRO) por molde
CREATE TABLE master.mold_spare_part (
  mold_id        text NOT NULL REFERENCES master.mold ON DELETE CASCADE,
  kind           text NOT NULL CHECK (kind IN ('SPARE', 'CONSUMABLE')),
  sort           smallint NOT NULL CHECK (sort > 0),                  -- orden del levantamiento
  name           text NOT NULL CHECK (btrim(name) <> ''),
  part_number    text,                                                -- puede faltar (levantamiento incompleto)
  qty_per_mold   smallint CHECK (qty_per_mold > 0),                   -- piezas instaladas en el molde
  life_cycles    integer CHECK (life_cycles > 0),                     -- vida útil en ciclos (100K, 10K)
  stock_min      integer CHECK (stock_min >= 0),
  stock_max      integer CHECK (stock_max >= 0),
  lead_time_days smallint CHECK (lead_time_days >= 0),
  unit_cost      numeric(12,2) CHECK (unit_cost >= 0),                -- USD
  supplier       text,
  has_drawing    boolean,
  version        integer NOT NULL DEFAULT 1,
  updated_at     timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (mold_id, kind, sort),
  CHECK (stock_min IS NULL OR stock_max IS NULL OR stock_min <= stock_max)
);
CREATE INDEX mold_spare_part_pn_idx ON master.mold_spare_part (part_number) WHERE part_number IS NOT NULL;
CREATE TRIGGER mold_spare_part_touch BEFORE UPDATE ON master.mold_spare_part FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- Costo estándar (USD por pieza) del end item de la orden
ALTER TABLE event.work_order ADD COLUMN unit_std_cost numeric(14,4) CHECK (unit_std_cost >= 0);
ALTER TABLE local.station_context ADD COLUMN unit_std_cost numeric(14,4);
-- Al cerrar la orden (end_work_order deja work_order en nulo) el costo se limpia también
CREATE FUNCTION local.clear_context_cost() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.work_order IS NULL THEN
    NEW.unit_std_cost := NULL;
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER station_context_clear_cost BEFORE UPDATE ON local.station_context
  FOR EACH ROW EXECUTE FUNCTION local.clear_context_cost();

ALTER TABLE event.scrap
  ADD COLUMN mold_counter   bigint,                                   -- Mold Counter (totalizador de Node-RED) al registrar
  ADD COLUMN mold_cycles    bigint,                                   -- ciclos del molde en la estación desde el montaje
  ADD COLUMN unit_std_cost  numeric(14,4),                            -- costo estándar del end item
  ADD COLUMN scrap_value    numeric(14,2),                            -- qty × costo estándar
  ADD COLUMN quality_review boolean NOT NULL DEFAULT false;           -- valor ≥ umbral del procedimiento

-- Costo de la orden activa cuando no llegó al iniciarla (órdenes abiertas desde Dispatch con local.open_dispatch, o
-- el ERP respondió tarde). Solo aplica si la orden sigue activa en la estación.
CREATE FUNCTION local.set_work_order_cost(p_station text, p_hostname text, p_work_order text, p_std_cost numeric)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx local.station_context;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF p_std_cost IS NULL OR p_std_cost < 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: el costo estándar debe ser cero o mayor' USING ERRCODE = 'P0001';
  END IF;
  ctx := local.lock_context(p_station);
  IF ctx.work_order IS DISTINCT FROM p_work_order THEN
    RAISE EXCEPTION 'EPS_NO_ACTIVE_WO: la orden % no está activa en la estación', p_work_order USING ERRCODE = 'P0001';
  END IF;
  UPDATE local.station_context SET unit_std_cost = p_std_cost, updated_at = now() WHERE station_id = p_station;
  RETURN jsonb_build_object('work_order', p_work_order, 'unit_std_cost', p_std_cost);
END;
$$;

-- Umbral de ICC-8.7-03 (USD): desde aquí la captura en Oracle la decide el ingeniero de calidad
CREATE FUNCTION local.scrap_quality_threshold() RETURNS numeric
LANGUAGE sql IMMUTABLE AS $$ SELECT 100::numeric $$;

DROP FUNCTION local.start_work_order(text, text, text, text, integer, jsonb, timestamptz, uuid, timestamptz);
CREATE FUNCTION local.start_work_order(p_station text, p_hostname text, p_work_order text, p_part_number text, p_qty integer DEFAULT NULL::integer, p_bom jsonb DEFAULT NULL::jsonb, p_bom_fetched_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_event_id uuid DEFAULT NULL::uuid, p_ts timestamp with time zone DEFAULT NULL::timestamp with time zone,
  p_std_cost numeric DEFAULT NULL)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $$
DECLARE
  ctx      local.station_context;
  v_id     uuid := coalesce(p_event_id, gen_random_uuid());
  v_ts     timestamptz := coalesce(p_ts, now());
  v_snap   uuid;
  v_hash   text;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF p_work_order IS NULL OR btrim(p_work_order) = '' OR p_part_number IS NULL OR btrim(p_part_number) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: faltan orden o número de parte' USING ERRCODE = 'P0001';
  END IF;
  IF p_std_cost IS NOT NULL AND p_std_cost < 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: el costo estándar no puede ser negativo' USING ERRCODE = 'P0001';
  END IF;
  IF p_qty IS NOT NULL AND p_qty <= 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la cantidad debe ser mayor que cero' USING ERRCODE = 'P0001';
  END IF;

  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NOT NULL THEN
    RAISE EXCEPTION 'EPS_WO_ALREADY_ACTIVE: ya hay una orden activa (%); ciérrela primero', ctx.work_order
      USING ERRCODE = 'P0001';
  END IF;
  IF ctx.mold_id IS NOT NULL AND NOT local.mold_runs_part(ctx.mold_id, p_part_number) THEN
    RAISE EXCEPTION 'EPS_PART_NOT_IN_MOLD: el molde montado % no corre la parte %', ctx.mold_id, p_part_number
      USING ERRCODE = 'P0001';
  END IF;

  IF p_bom IS NOT NULL THEN
    IF jsonb_typeof(p_bom) NOT IN ('object', 'array') OR p_bom IN ('{}'::jsonb, '[]'::jsonb) THEN
      RAISE EXCEPTION 'EPS_INVALID_BOM: el BOM debe ser un objeto o arreglo JSON no vacío' USING ERRCODE = 'P0001';
    END IF;
    -- jsonb se guarda normalizado: el mismo BOM produce el mismo texto y el mismo hash
    v_hash := encode(sha256(convert_to(p_bom::text, 'UTF8')), 'hex');
    INSERT INTO event.bom_snapshot (work_order, end_item, payload, content_hash, fetched_at, station_id, hostname)
    VALUES (p_work_order, p_part_number, p_bom, v_hash, coalesce(p_bom_fetched_at, v_ts), p_station, p_hostname)
    ON CONFLICT (work_order, content_hash) DO NOTHING
    RETURNING bom_snapshot_id INTO v_snap;
    IF v_snap IS NULL THEN
      -- Misma orden y mismo BOM: se reutiliza la copia existente
      SELECT bom_snapshot_id INTO v_snap FROM event.bom_snapshot WHERE work_order = p_work_order AND content_hash = v_hash;
    END IF;
  END IF;

  INSERT INTO event.work_order (event_id, ts, station_id, hostname, action, work_order, part_number, qty_ordered, bom_snapshot_id,
                                unit_std_cost)
  VALUES (v_id, v_ts, p_station, p_hostname, 'START', p_work_order, p_part_number, p_qty, v_snap, p_std_cost);

  UPDATE local.station_context
  SET work_order = p_work_order, part_number = p_part_number, qty_ordered = p_qty, bom_snapshot_id = v_snap,
      wo_started_at = v_ts, unit_std_cost = p_std_cost, updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'bom_snapshot_id', v_snap);
END;
$$;

CREATE OR REPLACE FUNCTION local.station_scrap_context(p_station text) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'catalog', sl.catalog, 'area_code', sl.area_code, 'line_letter', sl.line_letter, 'line_id', c.line_id,
    'categories', o.scrap_categories, 'oracle_operation', o.oracle_scrap_operation,
    -- Costo estándar del end item de la orden activa y umbral del procedimiento (aviso al ingeniero de calidad)
    'unit_std_cost', (SELECT sc.unit_std_cost FROM local.station_context sc
                      WHERE sc.station_id = st.station_id AND sc.work_order IS NOT NULL),
    'quality_threshold', local.scrap_quality_threshold(),
    'codes', coalesce((
      SELECT jsonb_agg(jsonb_build_object('code', sc.code, 'description', sc.description, 'category', sc.category)
                       ORDER BY sc.sort, sc.code)
      FROM master.scrap_code sc WHERE sc.catalog = sl.catalog AND sc.enabled), '[]'::jsonb))
  FROM master.station st
  JOIN master.cell c ON c.cell_id = st.cell_id
  JOIN master.operation o ON o.operation_id = st.operation_id
  LEFT JOIN master.scrap_line sl ON sl.line_id = c.line_id
  WHERE st.station_id = p_station
$$;

CREATE OR REPLACE FUNCTION local.record_scrap(
  p_station     text,
  p_hostname    text,
  p_qty         integer,
  p_reason_code text DEFAULT NULL,
  p_note        text DEFAULT NULL,
  p_event_id    uuid DEFAULT NULL,
  p_ts          timestamptz DEFAULT NULL,
  p_scrap_code  text DEFAULT NULL,
  p_cause_code  text DEFAULT NULL,
  p_card_folio  text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx    local.station_context;
  v_id   uuid := coalesce(p_event_id, gen_random_uuid());
  v_rows integer;
  sl     master.scrap_line;
  v_ref  text;
  ms     record;
  v_val  numeric;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la cantidad de scrap debe ser mayor que cero' USING ERRCODE = 'P0001';
  END IF;
  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_ACTIVE_WO: no hay orden activa para registrar scrap' USING ERRCODE = 'P0001';
  END IF;

  -- Código del procedimiento: debe existir en el catálogo del área de la línea de la estación
  SELECT s.* INTO sl FROM master.scrap_line s WHERE s.line_id = local.station_line(p_station);
  IF p_scrap_code IS NOT NULL THEN
    IF sl.line_id IS NULL THEN
      RAISE EXCEPTION 'EPS_NO_SCRAP_CATALOG: la línea de la estación no tiene catálogo de scrap asignado' USING ERRCODE = 'P0001';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM master.scrap_code WHERE catalog = sl.catalog AND code = p_scrap_code AND enabled) THEN
      RAISE EXCEPTION 'EPS_INVALID_SCRAP_CODE: el código % no existe en el catálogo %', p_scrap_code, sl.catalog USING ERRCODE = 'P0001';
    END IF;
    v_ref := local.scrap_oracle_reference(sl.area_code, p_card_folio, p_scrap_code, sl.line_letter);
  END IF;

  -- Contexto que el sistema ya conoce (no se captura): Mold Counter y ciclos del molde montado, costo del end item
  SELECT s.counter_now, s.cycles_since_mount INTO ms FROM local.v_mold_status s WHERE s.station_id = p_station;
  v_val := round(p_qty * ctx.unit_std_cost, 2);

  INSERT INTO event.scrap (event_id, ts, station_id, hostname, work_order, part_number, mold_id, qty, reason_code, note,
                           scrap_catalog, scrap_code, cause_code, area_code, line_letter, card_folio, oracle_reference,
                           mold_counter, mold_cycles, unit_std_cost, scrap_value, quality_review)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, ctx.work_order, ctx.part_number, ctx.mold_id, p_qty,
          coalesce(p_reason_code, p_scrap_code), nullif(btrim(p_note), ''),
          CASE WHEN p_scrap_code IS NOT NULL THEN sl.catalog END, p_scrap_code, nullif(btrim(p_cause_code), ''),
          CASE WHEN p_scrap_code IS NOT NULL THEN sl.area_code END,
          CASE WHEN p_scrap_code IS NOT NULL THEN sl.line_letter END, nullif(btrim(p_card_folio), ''), v_ref,
          ms.counter_now, ms.cycles_since_mount, ctx.unit_std_cost, v_val,
          coalesce(v_val >= local.scrap_quality_threshold(), false))
  ON CONFLICT (event_id, ts) DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;

  RETURN jsonb_build_object('event_id', v_id, 'duplicate', v_rows = 0, 'work_order', ctx.work_order,
                            'oracle_reference', v_ref, 'scrap_value', v_val,
                            'quality_review', coalesce(v_val >= local.scrap_quality_threshold(), false));
END;
$$;

-- migrate:down
CREATE OR REPLACE FUNCTION local.record_scrap(
  p_station     text,
  p_hostname    text,
  p_qty         integer,
  p_reason_code text DEFAULT NULL,
  p_note        text DEFAULT NULL,
  p_event_id    uuid DEFAULT NULL,
  p_ts          timestamptz DEFAULT NULL,
  p_scrap_code  text DEFAULT NULL,
  p_cause_code  text DEFAULT NULL,
  p_card_folio  text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx    local.station_context;
  v_id   uuid := coalesce(p_event_id, gen_random_uuid());
  v_rows integer;
  sl     master.scrap_line;
  v_ref  text;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la cantidad de scrap debe ser mayor que cero' USING ERRCODE = 'P0001';
  END IF;
  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_ACTIVE_WO: no hay orden activa para registrar scrap' USING ERRCODE = 'P0001';
  END IF;

  -- Código del procedimiento: debe existir en el catálogo del área de la línea de la estación
  SELECT s.* INTO sl FROM master.scrap_line s WHERE s.line_id = local.station_line(p_station);
  IF p_scrap_code IS NOT NULL THEN
    IF sl.line_id IS NULL THEN
      RAISE EXCEPTION 'EPS_NO_SCRAP_CATALOG: la línea de la estación no tiene catálogo de scrap asignado' USING ERRCODE = 'P0001';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM master.scrap_code WHERE catalog = sl.catalog AND code = p_scrap_code AND enabled) THEN
      RAISE EXCEPTION 'EPS_INVALID_SCRAP_CODE: el código % no existe en el catálogo %', p_scrap_code, sl.catalog USING ERRCODE = 'P0001';
    END IF;
    v_ref := local.scrap_oracle_reference(sl.area_code, p_card_folio, p_scrap_code, sl.line_letter);
  END IF;

  INSERT INTO event.scrap (event_id, ts, station_id, hostname, work_order, part_number, mold_id, qty, reason_code, note,
                           scrap_catalog, scrap_code, cause_code, area_code, line_letter, card_folio, oracle_reference)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, ctx.work_order, ctx.part_number, ctx.mold_id, p_qty,
          coalesce(p_reason_code, p_scrap_code), nullif(btrim(p_note), ''),
          CASE WHEN p_scrap_code IS NOT NULL THEN sl.catalog END, p_scrap_code, nullif(btrim(p_cause_code), ''),
          CASE WHEN p_scrap_code IS NOT NULL THEN sl.area_code END,
          CASE WHEN p_scrap_code IS NOT NULL THEN sl.line_letter END, nullif(btrim(p_card_folio), ''), v_ref)
  ON CONFLICT (event_id, ts) DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;

  RETURN jsonb_build_object('event_id', v_id, 'duplicate', v_rows = 0, 'work_order', ctx.work_order,
                            'oracle_reference', v_ref);
END;
$$;

CREATE OR REPLACE FUNCTION local.station_scrap_context(p_station text) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'catalog', sl.catalog, 'area_code', sl.area_code, 'line_letter', sl.line_letter, 'line_id', c.line_id,
    'categories', o.scrap_categories, 'oracle_operation', o.oracle_scrap_operation,
    'codes', coalesce((
      SELECT jsonb_agg(jsonb_build_object('code', sc.code, 'description', sc.description, 'category', sc.category)
                       ORDER BY sc.sort, sc.code)
      FROM master.scrap_code sc WHERE sc.catalog = sl.catalog AND sc.enabled), '[]'::jsonb))
  FROM master.station st
  JOIN master.cell c ON c.cell_id = st.cell_id
  JOIN master.operation o ON o.operation_id = st.operation_id
  LEFT JOIN master.scrap_line sl ON sl.line_id = c.line_id
  WHERE st.station_id = p_station
$$;

DROP FUNCTION local.start_work_order(text, text, text, text, integer, jsonb, timestamptz, uuid, timestamptz, numeric);
CREATE FUNCTION local.start_work_order(p_station text, p_hostname text, p_work_order text, p_part_number text, p_qty integer DEFAULT NULL::integer, p_bom jsonb DEFAULT NULL::jsonb, p_bom_fetched_at timestamp with time zone DEFAULT NULL::timestamp with time zone, p_event_id uuid DEFAULT NULL::uuid, p_ts timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS jsonb
 LANGUAGE plpgsql
AS $$
DECLARE
  ctx      local.station_context;
  v_id     uuid := coalesce(p_event_id, gen_random_uuid());
  v_ts     timestamptz := coalesce(p_ts, now());
  v_snap   uuid;
  v_hash   text;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF p_work_order IS NULL OR btrim(p_work_order) = '' OR p_part_number IS NULL OR btrim(p_part_number) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: faltan orden o número de parte' USING ERRCODE = 'P0001';
  END IF;
  IF p_qty IS NOT NULL AND p_qty <= 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la cantidad debe ser mayor que cero' USING ERRCODE = 'P0001';
  END IF;

  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NOT NULL THEN
    RAISE EXCEPTION 'EPS_WO_ALREADY_ACTIVE: ya hay una orden activa (%); ciérrela primero', ctx.work_order
      USING ERRCODE = 'P0001';
  END IF;
  IF ctx.mold_id IS NOT NULL AND NOT local.mold_runs_part(ctx.mold_id, p_part_number) THEN
    RAISE EXCEPTION 'EPS_PART_NOT_IN_MOLD: el molde montado % no corre la parte %', ctx.mold_id, p_part_number
      USING ERRCODE = 'P0001';
  END IF;

  IF p_bom IS NOT NULL THEN
    IF jsonb_typeof(p_bom) NOT IN ('object', 'array') OR p_bom IN ('{}'::jsonb, '[]'::jsonb) THEN
      RAISE EXCEPTION 'EPS_INVALID_BOM: el BOM debe ser un objeto o arreglo JSON no vacío' USING ERRCODE = 'P0001';
    END IF;
    -- jsonb se guarda normalizado: el mismo BOM produce el mismo texto y el mismo hash
    v_hash := encode(sha256(convert_to(p_bom::text, 'UTF8')), 'hex');
    INSERT INTO event.bom_snapshot (work_order, end_item, payload, content_hash, fetched_at, station_id, hostname)
    VALUES (p_work_order, p_part_number, p_bom, v_hash, coalesce(p_bom_fetched_at, v_ts), p_station, p_hostname)
    ON CONFLICT (work_order, content_hash) DO NOTHING
    RETURNING bom_snapshot_id INTO v_snap;
    IF v_snap IS NULL THEN
      -- Misma orden y mismo BOM: se reutiliza la copia existente
      SELECT bom_snapshot_id INTO v_snap FROM event.bom_snapshot WHERE work_order = p_work_order AND content_hash = v_hash;
    END IF;
  END IF;

  INSERT INTO event.work_order (event_id, ts, station_id, hostname, action, work_order, part_number, qty_ordered, bom_snapshot_id)
  VALUES (v_id, v_ts, p_station, p_hostname, 'START', p_work_order, p_part_number, p_qty, v_snap);

  UPDATE local.station_context
  SET work_order = p_work_order, part_number = p_part_number, qty_ordered = p_qty, bom_snapshot_id = v_snap,
      wo_started_at = v_ts, updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'bom_snapshot_id', v_snap);
END;
$$;

DROP FUNCTION local.set_work_order_cost(text, text, text, numeric);
DROP FUNCTION local.scrap_quality_threshold();
ALTER TABLE event.scrap
  DROP COLUMN quality_review, DROP COLUMN scrap_value, DROP COLUMN unit_std_cost, DROP COLUMN mold_cycles,
  DROP COLUMN mold_counter;
DROP TRIGGER station_context_clear_cost ON local.station_context;
DROP FUNCTION local.clear_context_cost();
ALTER TABLE local.station_context DROP COLUMN unit_std_cost;
ALTER TABLE event.work_order DROP COLUMN unit_std_cost;
DROP TABLE master.mold_spare_part;
ALTER TABLE master.mold
  DROP COLUMN notes, DROP COLUMN needs_replacement, DROP COLUMN presses, DROP COLUMN product_model;
