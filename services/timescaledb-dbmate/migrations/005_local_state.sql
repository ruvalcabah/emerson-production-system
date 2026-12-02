-- migrate:up
-- Estado actual de la estación, funciones de escritura y vistas (docs/02 §3.6, §4, §5).
-- local.* no se sincroniza: se puede reconstruir desde event.*.
-- Cada función = una transacción: valida, inserta su evento y actualiza el estado.
-- Errores: RAISE EXCEPTION 'EPS_<CÓDIGO>: <mensaje>' (SQLSTATE P0001); Node-RED muestra el mensaje al operador.
-- Parámetros enteros como integer (no smallint): Node-RED manda enteros y int4 → int2 no es conversión implícita.
CREATE SCHEMA local;

-- Una fila por estación (en la práctica, una por base local)
CREATE TABLE local.station_context (
  station_id       text PRIMARY KEY,
  work_order       text,
  part_number      text,
  qty_ordered      integer,
  bom_snapshot_id  uuid REFERENCES event.bom_snapshot,
  wo_started_at    timestamptz,
  mold_id          text,
  mold_mounted_at  timestamptz,
  updated_at       timestamptz NOT NULL DEFAULT now(),
  CHECK ((work_order IS NULL) = (wo_started_at IS NULL)),
  CHECK ((mold_id IS NULL) = (mold_mounted_at IS NULL))
);

-- Cavidades desactivadas por molde (sin fila = activa). Se conserva al desmontar: si el molde vuelve a esta
-- estación conserva sus cavidades desactivadas. Entre estaciones lo resolverá la base central.
CREATE TABLE local.mold_cavity_state (
  mold_id    text NOT NULL,
  cavity_no  smallint NOT NULL CHECK (cavity_no > 0),
  active     boolean NOT NULL,
  reason     text,
  changed_at timestamptz NOT NULL,
  PRIMARY KEY (mold_id, cavity_no)
);

-- ─── Auxiliares ──────────────────────────────────────────────────────────────
-- La estación debe existir y estar habilitada en el catálogo; hostname obligatorio
CREATE FUNCTION local.assert_station(p_station text, p_hostname text) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  IF p_hostname IS NULL OR btrim(p_hostname) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el hostname de la estación' USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM master.station WHERE station_id = p_station AND enabled) THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_STATION: la estación % no existe o está deshabilitada en el catálogo', p_station
      USING ERRCODE = 'P0001';
  END IF;
END;
$$;

-- Crea (si falta) y bloquea la fila de contexto: serializa las escrituras de una misma estación
CREATE FUNCTION local.lock_context(p_station text) RETURNS local.station_context
LANGUAGE plpgsql AS $$
DECLARE
  ctx local.station_context;
BEGIN
  INSERT INTO local.station_context (station_id) VALUES (p_station) ON CONFLICT (station_id) DO NOTHING;
  SELECT * INTO ctx FROM local.station_context WHERE station_id = p_station FOR UPDATE;
  RETURN ctx;
END;
$$;

-- Cavidades activas del molde (total − desactivadas)
CREATE FUNCTION local.active_cavities(p_mold_id text) RETURNS integer
LANGUAGE sql STABLE AS $$
  SELECT m.cavity_count - (
    SELECT count(*)::integer FROM local.mold_cavity_state cs
    WHERE cs.mold_id = m.mold_id AND NOT cs.active AND cs.cavity_no <= m.cavity_count)
  FROM master.mold m WHERE m.mold_id = p_mold_id
$$;

-- Turno que contiene p_at para un área (horas locales: zona horaria de la sesión = TZ de la base).
-- Considera el turno que inició hoy o ayer (turnos que cruzan medianoche).
CREATE FUNCTION local.shift_at(p_area text, p_at timestamptz DEFAULT now())
RETURNS TABLE (shift_id text, shift_name text, starts_at timestamptz, ends_at timestamptz)
LANGUAGE sql STABLE AS $$
  SELECT s.shift_id, s.name, w.starts_at, w.ends_at
  FROM master.shift_template s
  CROSS JOIN LATERAL (VALUES ((p_at::timestamp)::date), ((p_at::timestamp)::date - 1)) AS d(day)
  CROSS JOIN LATERAL (
    SELECT (d.day + s.start_time)::timestamptz AS starts_at,
           (d.day + s.end_time
             + CASE WHEN s.end_time <= s.start_time THEN interval '1 day' ELSE interval '0' END)::timestamptz AS ends_at
  ) AS w
  WHERE s.area_id = p_area
    AND s.enabled
    AND extract(isodow FROM d.day)::smallint = ANY (s.weekdays)
    AND p_at >= w.starts_at AND p_at < w.ends_at
  ORDER BY w.starts_at DESC
  LIMIT 1
$$;

-- ─── Funciones de escritura (las llama Node-RED) ─────────────────────────────
-- Arranque de Node-RED: bitácora de hostname. No valida el catálogo: debe registrarse siempre.
CREATE FUNCTION local.log_station_boot(
  p_station      text,
  p_hostname     text,
  p_area_id      text DEFAULT NULL,
  p_line_id      text DEFAULT NULL,
  p_operation_id text DEFAULT NULL,
  p_app_versions jsonb DEFAULT NULL,
  p_event_id     uuid DEFAULT NULL,
  p_ts           timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_id uuid := coalesce(p_event_id, gen_random_uuid());
BEGIN
  IF p_station IS NULL OR btrim(p_station) = '' OR p_hostname IS NULL OR btrim(p_hostname) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: faltan estación u hostname' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO event.station_boot (event_id, ts, station_id, hostname, area_id, line_id, operation_id, app_versions)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, p_area_id, p_line_id, p_operation_id, p_app_versions);
  RETURN jsonb_build_object(
    'event_id', v_id,
    'station_known', EXISTS (SELECT 1 FROM master.station WHERE station_id = p_station AND enabled));
END;
$$;

-- Activa una orden. p_bom: BOM completo en JSON tal como lo entrega Node-RED (objeto o arreglo; estructura por
-- definir); si es nulo (ERP no disponible) la orden se activa sin BOM.
CREATE FUNCTION local.start_work_order(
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

CREATE FUNCTION local.end_work_order(
  p_station  text,
  p_hostname text,
  p_reason   text DEFAULT NULL,
  p_event_id uuid DEFAULT NULL,
  p_ts       timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx  local.station_context;
  v_id uuid := coalesce(p_event_id, gen_random_uuid());
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_ACTIVE_WO: no hay orden activa' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO event.work_order (event_id, ts, station_id, hostname, action, work_order, part_number, qty_ordered, bom_snapshot_id, reason)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, 'END', ctx.work_order, ctx.part_number, ctx.qty_ordered,
          ctx.bom_snapshot_id, p_reason);

  UPDATE local.station_context
  SET work_order = NULL, part_number = NULL, qty_ordered = NULL, bom_snapshot_id = NULL, wo_started_at = NULL,
      updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'work_order', ctx.work_order);
END;
$$;

CREATE FUNCTION local.mount_mold(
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

CREATE FUNCTION local.unmount_mold(
  p_station  text,
  p_hostname text,
  p_reason   text DEFAULT NULL,
  p_event_id uuid DEFAULT NULL,
  p_ts       timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx  local.station_context;
  v_id uuid := coalesce(p_event_id, gen_random_uuid());
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  ctx := local.lock_context(p_station);
  IF ctx.mold_id IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_MOLD_MOUNTED: no hay molde montado' USING ERRCODE = 'P0001';
  END IF;
  -- Con orden activa solo se permite con motivo (circunstancia especial: falla, calidad, mantenimiento…)
  IF ctx.work_order IS NOT NULL AND (p_reason IS NULL OR btrim(p_reason) = '') THEN
    RAISE EXCEPTION 'EPS_REASON_REQUIRED: la orden % está activa; indique el motivo para desmontar el molde', ctx.work_order
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO event.mold_mount (event_id, ts, station_id, hostname, action, mold_id, reason)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, 'UNMOUNT', ctx.mold_id, p_reason);

  UPDATE local.station_context SET mold_id = NULL, mold_mounted_at = NULL, updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'mold_id', ctx.mold_id);
END;
$$;

-- Activa o desactiva una cavidad del molde montado. Desactivar exige motivo QUALITY, MAINTENANCE u OTHER.
CREATE FUNCTION local.set_cavity_state(
  p_station   text,
  p_hostname  text,
  p_cavity_no integer,
  p_active    boolean,
  p_reason    text DEFAULT NULL,
  p_note      text DEFAULT NULL,
  p_event_id  uuid DEFAULT NULL,
  p_ts        timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx      local.station_context;
  v_id     uuid := coalesce(p_event_id, gen_random_uuid());
  v_ts     timestamptz := coalesce(p_ts, now());
  v_count  smallint;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF p_active IS NULL THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta indicar si la cavidad queda activa' USING ERRCODE = 'P0001';
  END IF;
  IF NOT p_active AND (p_reason IS NULL OR p_reason NOT IN ('QUALITY', 'MAINTENANCE', 'OTHER')) THEN
    RAISE EXCEPTION 'EPS_INVALID_REASON: para desactivar una cavidad el motivo debe ser QUALITY, MAINTENANCE u OTHER'
      USING ERRCODE = 'P0001';
  END IF;
  ctx := local.lock_context(p_station);
  IF ctx.mold_id IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_MOLD_MOUNTED: no hay molde montado' USING ERRCODE = 'P0001';
  END IF;
  SELECT cavity_count INTO v_count FROM master.mold WHERE mold_id = ctx.mold_id;
  IF p_cavity_no IS NULL OR p_cavity_no < 1 OR p_cavity_no > v_count THEN
    RAISE EXCEPTION 'EPS_INVALID_CAVITY: la cavidad % no existe (el molde % tiene % cavidades)', p_cavity_no, ctx.mold_id, v_count
      USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO event.mold_cavity (event_id, ts, station_id, hostname, mold_id, cavity_no, active, reason, note)
  VALUES (v_id, v_ts, p_station, p_hostname, ctx.mold_id, p_cavity_no, p_active, p_reason, p_note);

  INSERT INTO local.mold_cavity_state (mold_id, cavity_no, active, reason, changed_at)
  VALUES (ctx.mold_id, p_cavity_no, p_active, p_reason, v_ts)
  ON CONFLICT (mold_id, cavity_no) DO UPDATE
    SET active = EXCLUDED.active, reason = EXCLUDED.reason, changed_at = EXCLUDED.changed_at;

  RETURN jsonb_build_object('event_id', v_id, 'mold_id', ctx.mold_id, 'active_cavities', local.active_cavities(ctx.mold_id));
END;
$$;

-- Ciclo de moldeo (señal del PLC). Idempotente con p_event_id + p_ts: un reintento no duplica el ciclo.
CREATE FUNCTION local.record_cycle(
  p_station     text,
  p_hostname    text,
  p_plc_counter bigint DEFAULT NULL,
  p_event_id    uuid DEFAULT NULL,
  p_ts          timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx       local.station_context;
  v_id      uuid := coalesce(p_event_id, gen_random_uuid());
  v_active  integer;
  v_rows    integer;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  ctx := local.lock_context(p_station);
  IF ctx.mold_id IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_MOLD_MOUNTED: ciclo recibido sin molde montado' USING ERRCODE = 'P0001';
  END IF;
  v_active := local.active_cavities(ctx.mold_id);

  INSERT INTO event.mold_cycle (event_id, ts, station_id, hostname, mold_id, work_order, part_number, plc_counter, active_cavities)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, ctx.mold_id, ctx.work_order, ctx.part_number, p_plc_counter, v_active)
  ON CONFLICT (event_id, ts) DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;

  RETURN jsonb_build_object('event_id', v_id, 'duplicate', v_rows = 0, 'mold_id', ctx.mold_id,
    'work_order', ctx.work_order, 'active_cavities', v_active);
END;
$$;

-- Scrap capturado por el operador. Idempotente con p_event_id + p_ts.
CREATE FUNCTION local.record_scrap(
  p_station     text,
  p_hostname    text,
  p_qty         integer,
  p_reason_code text DEFAULT NULL,
  p_note        text DEFAULT NULL,
  p_event_id    uuid DEFAULT NULL,
  p_ts          timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx    local.station_context;
  v_id   uuid := coalesce(p_event_id, gen_random_uuid());
  v_rows integer;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  IF p_qty IS NULL OR p_qty <= 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la cantidad de scrap debe ser mayor que cero' USING ERRCODE = 'P0001';
  END IF;
  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_ACTIVE_WO: no hay orden activa para registrar scrap' USING ERRCODE = 'P0001';
  END IF;

  INSERT INTO event.scrap (event_id, ts, station_id, hostname, work_order, part_number, mold_id, qty, reason_code, note)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, ctx.work_order, ctx.part_number, ctx.mold_id, p_qty,
          p_reason_code, p_note)
  ON CONFLICT (event_id, ts) DO NOTHING;
  GET DIAGNOSTICS v_rows = ROW_COUNT;

  RETURN jsonb_build_object('event_id', v_id, 'duplicate', v_rows = 0, 'work_order', ctx.work_order);
END;
$$;

-- ─── Vistas para el frontend ─────────────────────────────────────────────────
-- Orden activa, molde y totales de la orden y del turno actual.
-- Piezas = Σ cavidades activas por ciclo; buenas = piezas − scrap.
CREATE VIEW local.v_station_overview AS
WITH ctx AS (
  SELECT c.*, st.name AS station_name, ce.cell_id, l.line_id, l.area_id, st.operation_id
  FROM local.station_context c
  LEFT JOIN master.station st ON st.station_id = c.station_id
  LEFT JOIN master.cell ce ON ce.cell_id = st.cell_id
  LEFT JOIN master.line l ON l.line_id = ce.line_id
)
SELECT
  ctx.station_id, ctx.station_name, ctx.area_id, ctx.line_id, ctx.cell_id, ctx.operation_id,
  ctx.work_order, ctx.part_number, ctx.qty_ordered, ctx.wo_started_at,
  ctx.mold_id, ctx.mold_mounted_at, m.cavity_count, local.active_cavities(ctx.mold_id) AS active_cavities,
  wo.cycles AS wo_cycles, wo.pieces AS wo_pieces, wo_scrap.qty AS wo_scrap, wo.pieces - wo_scrap.qty AS wo_good,
  sh.shift_id, sh.shift_name, sh.starts_at AS shift_starts_at, sh.ends_at AS shift_ends_at,
  shc.cycles AS shift_cycles, shc.pieces AS shift_pieces, sh_scrap.qty AS shift_scrap,
  shc.pieces - sh_scrap.qty AS shift_good
FROM ctx
LEFT JOIN master.mold m ON m.mold_id = ctx.mold_id
LEFT JOIN LATERAL (
  SELECT count(*) AS cycles, coalesce(sum(mc.active_cavities), 0) AS pieces
  FROM event.mold_cycle mc
  WHERE mc.station_id = ctx.station_id AND mc.work_order = ctx.work_order AND mc.ts >= ctx.wo_started_at
) AS wo ON true
LEFT JOIN LATERAL (
  SELECT coalesce(sum(s.qty), 0) AS qty
  FROM event.scrap s
  WHERE s.station_id = ctx.station_id AND s.work_order = ctx.work_order AND s.ts >= ctx.wo_started_at
) AS wo_scrap ON true
LEFT JOIN LATERAL local.shift_at(ctx.area_id, now()) AS sh ON true
LEFT JOIN LATERAL (
  SELECT count(*) AS cycles, coalesce(sum(mc.active_cavities), 0) AS pieces
  FROM event.mold_cycle mc
  WHERE mc.station_id = ctx.station_id AND mc.ts >= sh.starts_at AND mc.ts < sh.ends_at
) AS shc ON true
LEFT JOIN LATERAL (
  SELECT coalesce(sum(s.qty), 0) AS qty
  FROM event.scrap s
  WHERE s.station_id = ctx.station_id AND s.ts >= sh.starts_at AND s.ts < sh.ends_at
) AS sh_scrap ON true;

-- Molde montado: estado de cada cavidad y ciclos registrados en ESTA estación.
-- El total real del molde (se mueve entre prensas) solo existe en la base central.
CREATE VIEW local.v_mold_status AS
SELECT
  c.station_id, c.mold_id, c.mold_mounted_at, m.cavity_count, local.active_cavities(c.mold_id) AS active_cavities,
  (SELECT jsonb_agg(jsonb_build_object(
            'cavity_no', n, 'active', coalesce(cs.active, true), 'reason', cs.reason, 'changed_at', cs.changed_at)
          ORDER BY n)
   FROM generate_series(1, m.cavity_count) AS n
   LEFT JOIN local.mold_cavity_state cs ON cs.mold_id = c.mold_id AND cs.cavity_no = n) AS cavities,
  (SELECT count(*) FROM event.mold_cycle mc
   WHERE mc.station_id = c.station_id AND mc.mold_id = c.mold_id AND mc.ts >= c.mold_mounted_at) AS cycles_since_mount,
  m.base_cycle_count
FROM local.station_context c
JOIN master.mold m ON m.mold_id = c.mold_id;

-- migrate:down
DROP SCHEMA local CASCADE;
