-- migrate:up
-- Partes por molde todavía sin capturar (requiere análisis del item master): si un molde no tiene partes en
-- master.mold_part, no se valida la compatibilidad molde-parte. En cuanto se registren sus partes, se valida.
CREATE FUNCTION local.mold_runs_part(p_mold_id text, p_part_number text) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT NOT EXISTS (SELECT 1 FROM master.mold_part WHERE mold_id = p_mold_id)
      OR EXISTS (SELECT 1 FROM master.mold_part WHERE mold_id = p_mold_id AND part_number = p_part_number)
$$;

CREATE OR REPLACE FUNCTION local.start_work_order(
  p_station        text,
  p_hostname       text,
  p_work_order     text,
  p_part_number    text,
  p_qty            integer DEFAULT NULL,
  p_bom            jsonb DEFAULT NULL,
  p_bom_fetched_at timestamptz DEFAULT NULL,
  p_event_id       uuid DEFAULT NULL,
  p_ts             timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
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

CREATE OR REPLACE FUNCTION local.mount_mold(
  p_station  text,
  p_hostname text,
  p_mold_id  text,
  p_reason   text DEFAULT NULL,
  p_event_id uuid DEFAULT NULL,
  p_ts       timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx  local.station_context;
  v_id uuid := coalesce(p_event_id, gen_random_uuid());
  v_ts timestamptz := coalesce(p_ts, now());
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF NOT EXISTS (SELECT 1 FROM master.mold WHERE mold_id = p_mold_id AND enabled) THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_MOLD: el molde % no existe o está deshabilitado en el catálogo', p_mold_id
      USING ERRCODE = 'P0001';
  END IF;
  ctx := local.lock_context(p_station);
  IF ctx.mold_id IS NOT NULL THEN
    RAISE EXCEPTION 'EPS_MOLD_ALREADY_MOUNTED: ya está montado el molde %; desmóntelo primero', ctx.mold_id
      USING ERRCODE = 'P0001';
  END IF;
  IF ctx.work_order IS NOT NULL AND NOT local.mold_runs_part(p_mold_id, ctx.part_number) THEN
    RAISE EXCEPTION 'EPS_PART_NOT_IN_MOLD: el molde % no corre la parte % de la orden activa', p_mold_id, ctx.part_number
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO event.mold_mount (event_id, ts, station_id, hostname, action, mold_id, reason)
  VALUES (v_id, v_ts, p_station, p_hostname, 'MOUNT', p_mold_id, p_reason);

  UPDATE local.station_context SET mold_id = p_mold_id, mold_mounted_at = v_ts, updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'mold_id', p_mold_id, 'active_cavities', local.active_cavities(p_mold_id));
END;
$$;

-- migrate:down
-- Definiciones originales de 005 (validación estricta contra master.mold_part)
CREATE OR REPLACE FUNCTION local.start_work_order(
  p_station        text,
  p_hostname       text,
  p_work_order     text,
  p_part_number    text,
  p_qty            integer DEFAULT NULL,
  p_bom            jsonb DEFAULT NULL,
  p_bom_fetched_at timestamptz DEFAULT NULL,
  p_event_id       uuid DEFAULT NULL,
  p_ts             timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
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
  IF ctx.mold_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM master.mold_part WHERE mold_id = ctx.mold_id AND part_number = p_part_number) THEN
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

CREATE OR REPLACE FUNCTION local.mount_mold(
  p_station  text,
  p_hostname text,
  p_mold_id  text,
  p_reason   text DEFAULT NULL,
  p_event_id uuid DEFAULT NULL,
  p_ts       timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx  local.station_context;
  v_id uuid := coalesce(p_event_id, gen_random_uuid());
  v_ts timestamptz := coalesce(p_ts, now());
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF NOT EXISTS (SELECT 1 FROM master.mold WHERE mold_id = p_mold_id AND enabled) THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_MOLD: el molde % no existe o está deshabilitado en el catálogo', p_mold_id
      USING ERRCODE = 'P0001';
  END IF;
  ctx := local.lock_context(p_station);
  IF ctx.mold_id IS NOT NULL THEN
    RAISE EXCEPTION 'EPS_MOLD_ALREADY_MOUNTED: ya está montado el molde %; desmóntelo primero', ctx.mold_id
      USING ERRCODE = 'P0001';
  END IF;
  IF ctx.work_order IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM master.mold_part WHERE mold_id = p_mold_id AND part_number = ctx.part_number) THEN
    RAISE EXCEPTION 'EPS_PART_NOT_IN_MOLD: el molde % no corre la parte % de la orden activa', p_mold_id, ctx.part_number
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO event.mold_mount (event_id, ts, station_id, hostname, action, mold_id, reason)
  VALUES (v_id, v_ts, p_station, p_hostname, 'MOUNT', p_mold_id, p_reason);

  UPDATE local.station_context SET mold_id = p_mold_id, mold_mounted_at = v_ts, updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'mold_id', p_mold_id, 'active_cavities', local.active_cavities(p_mold_id));
END;
$$;

DROP FUNCTION local.mold_runs_part(text, text);
