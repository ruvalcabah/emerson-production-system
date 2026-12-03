-- migrate:up
-- Mold Inventory Control (docs/05): racks, lugar habitual y mantenimiento por ciclos de cada molde; totalizador de
-- Node-RED al montar/desmontar y acumulado periódico; movimientos de inventario en Supervisión; vistas de montajes
-- (con conciliación) e inventario; envío genérico de eventos de la estación a Supervisión.

-- ─── Catálogo ────────────────────────────────────────────────────────────────
CREATE TABLE master.mold_rack (
  rack_id     text PRIMARY KEY CHECK (btrim(rack_id) <> ''),
  name        text NOT NULL CHECK (btrim(name) <> ''),
  levels      smallint NOT NULL CHECK (levels > 0),        -- niveles (filas, 1 = abajo)
  positions   smallint NOT NULL CHECK (positions > 0),     -- posiciones por nivel (columnas, 1 = izquierda)
  x           numeric,                                     -- lugar en el plano 2D del almacén (m)
  y           numeric,
  rotation    numeric NOT NULL DEFAULT 0,                  -- grados
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER mold_rack_touch BEFORE UPDATE ON master.mold_rack FOR EACH ROW EXECUTE FUNCTION master.touch_row();

ALTER TABLE master.mold
  ADD COLUMN pm_interval_cycles bigint CHECK (pm_interval_cycles > 0),  -- ciclos entre mantenimientos preventivos
  ADD COLUMN home_rack          text REFERENCES master.mold_rack,       -- lugar habitual en el almacén
  ADD COLUMN home_level         smallint CHECK (home_level > 0),
  ADD COLUMN home_position      smallint CHECK (home_position > 0),
  ADD CONSTRAINT mold_home_complete CHECK (
    (home_rack IS NULL AND home_level IS NULL AND home_position IS NULL)
    OR (home_rack IS NOT NULL AND home_level IS NOT NULL AND home_position IS NOT NULL));
-- Un lugar habitual por posición
CREATE UNIQUE INDEX mold_home_idx ON master.mold (home_rack, home_level, home_position) WHERE home_rack IS NOT NULL;

-- ─── Eventos de la prensa ────────────────────────────────────────────────────
-- Totalizador de Node-RED (cuenta la señal de ciclo completado del PLC) al montar y al desmontar
ALTER TABLE event.mold_mount ADD COLUMN plc_counter bigint;
COMMENT ON COLUMN event.mold_cycle.plc_counter IS 'Totalizador de Node-RED de la prensa en este ciclo (señal de ciclo completado del PLC)';
-- Cursor de envío: distinto aun en la misma transacción
ALTER TABLE event.mold_mount  ALTER COLUMN recorded_at SET DEFAULT clock_timestamp();
ALTER TABLE event.mold_cavity ALTER COLUMN recorded_at SET DEFAULT clock_timestamp();

-- Acumulado del molde montado (Node-RED cada 60 s y uno final al desmontar)
CREATE TABLE event.mold_counter (
  event_id       uuid NOT NULL DEFAULT gen_random_uuid(),
  ts             timestamptz NOT NULL DEFAULT now(),
  recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),
  station_id     text NOT NULL,
  hostname       text NOT NULL,
  mold_id        text NOT NULL,
  mounted_at     timestamptz NOT NULL,              -- identifica el montaje (ts del MOUNT)
  plc_counter    bigint,                            -- totalizador de Node-RED actual
  cycles_counted bigint NOT NULL,                   -- ciclos registrados por EPS desde el montaje
  final          boolean NOT NULL DEFAULT false,    -- el del desmontaje
  PRIMARY KEY (event_id, ts)
);
CREATE INDEX mold_counter_run_idx ON event.mold_counter (mold_id, station_id, mounted_at, ts DESC);

-- ─── Eventos de Supervisión ──────────────────────────────────────────────────
-- Movimientos de inventario (solo inserción)
CREATE TABLE event.mold_status (
  event_id     uuid NOT NULL DEFAULT gen_random_uuid(),
  ts           timestamptz NOT NULL DEFAULT now(),
  recorded_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
  hostname     text NOT NULL,
  mold_id      text NOT NULL,
  status       text NOT NULL CHECK (status IN ('IN_STORAGE', 'IN_MAINTENANCE', 'IN_REPAIR', 'OUT_OF_SERVICE')),
  rack_id      text,
  level        smallint,
  position     smallint,
  maintenance  text CHECK (maintenance IN ('PREVENTIVE', 'CORRECTIVE')),
  resets_pm    boolean NOT NULL DEFAULT false,      -- reinicia el contador desde el último mantenimiento
  note         text,
  changed_by   text,
  PRIMARY KEY (event_id, ts),
  CHECK ((status = 'IN_STORAGE') = (rack_id IS NOT NULL AND level IS NOT NULL AND position IS NOT NULL))
);
CREATE INDEX mold_status_mold_idx ON event.mold_status (mold_id, ts DESC);

SELECT create_hypertable('event.mold_counter', by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.mold_status',  by_range('ts', INTERVAL '30 days'));

-- ─── Prensa: montar / desmontar con totalizador y acumulado ──────────────────
DROP FUNCTION local.mount_mold(text, text, text, text, uuid, timestamptz);
DROP FUNCTION local.unmount_mold(text, text, text, uuid, timestamptz);

-- Ciclos registrados en esta estación desde el montaje del molde montado
CREATE FUNCTION local.cycles_since_mount(p_station text) RETURNS bigint
LANGUAGE sql STABLE AS $$
  SELECT count(*) FROM local.station_context c
  JOIN event.mold_cycle mc ON mc.station_id = c.station_id AND mc.mold_id = c.mold_id AND mc.ts >= c.mold_mounted_at
  WHERE c.station_id = p_station
$$;

CREATE FUNCTION local.mount_mold(
  p_station     text,
  p_hostname    text,
  p_mold_id     text,
  p_reason      text DEFAULT NULL,
  p_event_id    uuid DEFAULT NULL,
  p_ts          timestamptz DEFAULT NULL,
  p_plc_counter bigint DEFAULT NULL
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

  INSERT INTO event.mold_mount (event_id, ts, station_id, hostname, action, mold_id, reason, plc_counter)
  VALUES (v_id, v_ts, p_station, p_hostname, 'MOUNT', p_mold_id, p_reason, p_plc_counter);

  UPDATE local.station_context SET mold_id = p_mold_id, mold_mounted_at = v_ts, updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'mold_id', p_mold_id, 'active_cavities', local.active_cavities(p_mold_id));
END;
$$;

CREATE FUNCTION local.unmount_mold(
  p_station     text,
  p_hostname    text,
  p_reason      text DEFAULT NULL,
  p_event_id    uuid DEFAULT NULL,
  p_ts          timestamptz DEFAULT NULL,
  p_plc_counter bigint DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx      local.station_context;
  v_id     uuid := coalesce(p_event_id, gen_random_uuid());
  v_ts     timestamptz := coalesce(p_ts, now());
  v_cycles bigint;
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

  -- Acumulado final del montaje (para la conciliación en Supervisión)
  v_cycles := local.cycles_since_mount(p_station);
  INSERT INTO event.mold_counter (ts, station_id, hostname, mold_id, mounted_at, plc_counter, cycles_counted, final)
  VALUES (v_ts, p_station, p_hostname, ctx.mold_id, ctx.mold_mounted_at, p_plc_counter, v_cycles, true);

  INSERT INTO event.mold_mount (event_id, ts, station_id, hostname, action, mold_id, reason, plc_counter)
  VALUES (v_id, v_ts, p_station, p_hostname, 'UNMOUNT', ctx.mold_id, p_reason, p_plc_counter);

  UPDATE local.station_context SET mold_id = NULL, mold_mounted_at = NULL, updated_at = now()
  WHERE station_id = p_station;

  RETURN jsonb_build_object('event_id', v_id, 'mold_id', ctx.mold_id, 'cycles_counted', v_cycles);
END;
$$;

-- Acumulado del molde montado (Node-RED cada 60 s). Sin molde montado no registra nada.
CREATE FUNCTION local.record_mold_counter(p_station text, p_hostname text, p_plc_counter bigint DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx      local.station_context;
  v_cycles bigint;
BEGIN
  SELECT * INTO ctx FROM local.station_context WHERE station_id = p_station;
  IF ctx.mold_id IS NULL THEN
    RETURN jsonb_build_object('recorded', false);
  END IF;
  v_cycles := local.cycles_since_mount(p_station);
  INSERT INTO event.mold_counter (station_id, hostname, mold_id, mounted_at, plc_counter, cycles_counted)
  VALUES (p_station, p_hostname, ctx.mold_id, ctx.mold_mounted_at, p_plc_counter, v_cycles);
  RETURN jsonb_build_object('recorded', true, 'mold_id', ctx.mold_id, 'cycles_counted', v_cycles);
END;
$$;

-- ─── Envío genérico Estación → Supervisión ───────────────────────────────────
-- Eventos pendientes por flujo (desde local.sync_cursor). Node-RED los manda en un POST /api/events y, si
-- Supervisión responde bien, avanza el cursor de cada flujo con local.advance_sync_cursor.
-- (local.pending_dispatch_events queda como subconjunto; los flujos nuevos usan esta.)
CREATE FUNCTION local.pending_events(p_limit integer DEFAULT 500) RETURNS jsonb
LANGUAGE plpgsql STABLE AS $$
DECLARE
  v_stream text;
  v_rows   jsonb;
  v_out    jsonb := '{}'::jsonb;
BEGIN
  FOREACH v_stream IN ARRAY ARRAY['dispatch_status', 'dispatch_progress', 'mold_mount', 'mold_cavity', 'mold_counter'] LOOP
    EXECUTE format(
      'SELECT coalesce(jsonb_agg(to_jsonb(e) ORDER BY e.recorded_at), ''[]''::jsonb) FROM (
         SELECT * FROM event.%I WHERE recorded_at > coalesce(
           (SELECT last_recorded_at FROM local.sync_cursor WHERE stream = %L), ''-infinity'')
         ORDER BY recorded_at LIMIT %s) e', v_stream, v_stream, p_limit)
    INTO v_rows;
    v_out := v_out || jsonb_build_object(v_stream, v_rows);
  END LOOP;
  RETURN v_out;
END;
$$;

-- Supervisión recibe los eventos de una estación. Idempotente (event_id + ts). p_events: lo que devolvió
-- local.pending_events en la estación (un arreglo por flujo; los flujos ausentes se ignoran).
CREATE FUNCTION master.ingest_events(p_events jsonb) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_stream text;
  v_count  integer;
  v_out    jsonb := '{}'::jsonb;
BEGIN
  FOREACH v_stream IN ARRAY ARRAY['dispatch_status', 'dispatch_progress', 'mold_mount', 'mold_cavity', 'mold_counter'] LOOP
    IF jsonb_typeof(p_events->v_stream) = 'array' THEN
      EXECUTE format(
        'INSERT INTO event.%I SELECT * FROM jsonb_populate_recordset(NULL::event.%I, $1) ON CONFLICT DO NOTHING',
        v_stream, v_stream)
      USING p_events->v_stream;
      GET DIAGNOSTICS v_count = ROW_COUNT;
      v_out := v_out || jsonb_build_object(v_stream, v_count);
    END IF;
  END LOOP;
  RETURN v_out;
END;
$$;

-- ─── Supervisión: montajes, inventario y movimientos ─────────────────────────
-- Un renglón por montaje (de todas las prensas que ya subieron sus eventos). reconciliation:
-- OPEN (montado), OK, CYCLE_MISMATCH (totalizador final − inicial ≠ ciclos registrados) o NO_COUNTER (sin totalizador).
CREATE VIEW master.v_mold_runs AS
SELECT
  m.mold_id, m.station_id, m.ts AS mounted_at, u.ts AS unmounted_at,
  m.plc_counter AS counter_start, u.plc_counter AS counter_end,
  coalesce(c.cycles_counted, 0) AS cycles, c.ts AS last_counter_at,
  CASE
    WHEN u.ts IS NULL THEN 'OPEN'
    WHEN m.plc_counter IS NULL OR u.plc_counter IS NULL THEN 'NO_COUNTER'
    WHEN u.plc_counter - m.plc_counter = coalesce(c.cycles_counted, 0) THEN 'OK'
    ELSE 'CYCLE_MISMATCH'
  END AS reconciliation
FROM event.mold_mount m
LEFT JOIN LATERAL (
  SELECT x.ts, x.plc_counter FROM event.mold_mount x
  WHERE x.mold_id = m.mold_id AND x.station_id = m.station_id AND x.action = 'UNMOUNT' AND x.ts >= m.ts
  ORDER BY x.ts, x.recorded_at LIMIT 1) u ON true
LEFT JOIN LATERAL (
  SELECT k.ts, k.cycles_counted FROM event.mold_counter k
  WHERE k.mold_id = m.mold_id AND k.station_id = m.station_id AND k.mounted_at = m.ts
  ORDER BY k.final DESC, k.ts DESC, k.recorded_at DESC LIMIT 1) c ON true
WHERE m.action = 'MOUNT';

-- Un renglón por molde. status: MOUNTED / UNMOUNTED (desmontado, sin almacenar) se derivan de las prensas; los demás,
-- del último movimiento de inventario. Sin ningún evento: IN_STORAGE en su lugar habitual.
CREATE VIEW master.v_mold_inventory AS
WITH last_mount AS (
  SELECT DISTINCT ON (mold_id) mold_id, action, station_id, ts
  FROM event.mold_mount ORDER BY mold_id, ts DESC, recorded_at DESC
), last_status AS (
  SELECT DISTINCT ON (mold_id) * FROM event.mold_status ORDER BY mold_id, ts DESC, recorded_at DESC
), last_reset AS (
  SELECT mold_id, max(ts) AS ts FROM event.mold_status WHERE resets_pm GROUP BY mold_id
), runs AS (
  SELECT r.mold_id, sum(r.cycles) AS cycles,
         sum(r.cycles) FILTER (WHERE r.mounted_at > coalesce(lr.ts, '-infinity')) AS cycles_since_pm,
         count(*) FILTER (WHERE r.reconciliation = 'CYCLE_MISMATCH') AS mismatches,
         max(coalesce(r.last_counter_at, r.mounted_at)) AS last_run_activity
  FROM master.v_mold_runs r LEFT JOIN last_reset lr USING (mold_id)
  GROUP BY r.mold_id
), cavities AS (
  SELECT mold_id, jsonb_agg(jsonb_build_object(
           'cavity_no', cavity_no, 'active', active, 'reason', reason, 'note', note,
           'station_id', station_id, 'changed_at', ts) ORDER BY cavity_no) AS changes
  FROM (SELECT DISTINCT ON (mold_id, cavity_no) * FROM event.mold_cavity
        ORDER BY mold_id, cavity_no, ts DESC, recorded_at DESC) c
  GROUP BY mold_id
), base AS (
  SELECT
    mo.mold_id, mo.description, mo.cavity_count, mo.enabled, mo.base_cycle_count, mo.pm_interval_cycles,
    mo.home_rack, mo.home_level, mo.home_position,
    CASE
      WHEN lm.action = 'MOUNT' AND (ls.ts IS NULL OR lm.ts > ls.ts) THEN 'MOUNTED'
      WHEN lm.action = 'UNMOUNT' AND (ls.ts IS NULL OR lm.ts > ls.ts) THEN 'UNMOUNTED'
      WHEN ls.status IS NOT NULL THEN ls.status
      ELSE 'IN_STORAGE'
    END AS status,
    lm.station_id AS mount_station, lm.ts AS mount_ts, ls, cv.changes AS cavity_changes,
    coalesce(rn.cycles, 0) AS run_cycles, coalesce(rn.cycles_since_pm, 0) AS cycles_since_pm,
    coalesce(rn.mismatches, 0) AS mismatches,
    greatest(rn.last_run_activity, ls.ts, lm.ts) AS last_activity
  FROM master.mold mo
  LEFT JOIN last_mount lm ON lm.mold_id = mo.mold_id
  LEFT JOIN last_status ls ON ls.mold_id = mo.mold_id
  LEFT JOIN runs rn ON rn.mold_id = mo.mold_id
  LEFT JOIN cavities cv ON cv.mold_id = mo.mold_id
)
SELECT
  b.mold_id, b.description, b.cavity_count, b.enabled, b.status,
  CASE WHEN b.status = 'MOUNTED' THEN b.mount_station END AS station_id,
  CASE WHEN b.status = 'MOUNTED' THEN b.mount_ts END AS mounted_at,
  CASE WHEN b.status = 'IN_STORAGE' THEN coalesce((b.ls).rack_id, b.home_rack) END AS rack_id,
  CASE WHEN b.status = 'IN_STORAGE' THEN coalesce((b.ls).level, b.home_level) END AS level,
  CASE WHEN b.status = 'IN_STORAGE' THEN coalesce((b.ls).position, b.home_position) END AS position,
  b.home_rack, b.home_level, b.home_position,
  b.status = 'IN_STORAGE' AND (b.ls).rack_id IS NOT NULL AND b.home_rack IS NOT NULL
    AND ((b.ls).rack_id, (b.ls).level, (b.ls).position) IS DISTINCT FROM (b.home_rack, b.home_level, b.home_position)
    AS out_of_place,
  b.base_cycle_count + b.run_cycles AS total_cycles,
  b.cycles_since_pm, b.pm_interval_cycles,
  CASE
    WHEN b.pm_interval_cycles IS NULL THEN 'OK'
    WHEN b.cycles_since_pm >= b.pm_interval_cycles THEN 'OVERDUE'
    WHEN b.cycles_since_pm >= b.pm_interval_cycles * 0.9 THEN 'DUE_SOON'
    ELSE 'OK'
  END AS pm_alert,
  b.cavity_count - coalesce((SELECT count(*) FROM jsonb_array_elements(b.cavity_changes) e
                             WHERE NOT (e->>'active')::boolean AND (e->>'cavity_no')::integer <= b.cavity_count), 0)
    AS active_cavities,
  coalesce((SELECT jsonb_agg(e) FROM jsonb_array_elements(b.cavity_changes) e WHERE NOT (e->>'active')::boolean),
           '[]'::jsonb) AS disabled_cavities,
  b.mismatches, b.last_activity,
  (b.ls).note AS status_note, (b.ls).ts AS status_at, (b.ls).changed_by AS status_by
FROM base b;

-- Registra un movimiento de inventario. IN_STORAGE: sin posición se usa el lugar habitual; otra posición exige nota;
-- la posición debe existir y estar libre. Un molde montado se desmonta primero en su prensa.
CREATE FUNCTION master.set_mold_status(
  p_mold_id     text,
  p_status      text,
  p_hostname    text,
  p_rack_id     text DEFAULT NULL,
  p_level       integer DEFAULT NULL,
  p_position    integer DEFAULT NULL,
  p_maintenance text DEFAULT NULL,
  p_resets_pm   boolean DEFAULT false,
  p_note        text DEFAULT NULL,
  p_changed_by  text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  mo      master.mold;
  rk      master.mold_rack;
  v_cur   text;
  v_rack  text := p_rack_id;
  v_level integer := p_level;
  v_pos   integer := p_position;
  v_owner text;
  v_id    uuid := gen_random_uuid();
BEGIN
  IF p_hostname IS NULL OR btrim(p_hostname) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el hostname' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO mo FROM master.mold WHERE mold_id = p_mold_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_MOLD: el molde % no existe en el catálogo', p_mold_id USING ERRCODE = 'P0001';
  END IF;
  IF p_status NOT IN ('IN_STORAGE', 'IN_MAINTENANCE', 'IN_REPAIR', 'OUT_OF_SERVICE') THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: estatus inválido (%)', p_status USING ERRCODE = 'P0001';
  END IF;
  IF p_maintenance IS NOT NULL AND p_maintenance NOT IN ('PREVENTIVE', 'CORRECTIVE') THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: tipo de mantenimiento inválido (%)', p_maintenance USING ERRCODE = 'P0001';
  END IF;
  SELECT status INTO v_cur FROM master.v_mold_inventory WHERE mold_id = p_mold_id;
  IF v_cur = 'MOUNTED' THEN
    RAISE EXCEPTION 'EPS_MOLD_MOUNTED: el molde % está montado; desmóntelo primero en su prensa', p_mold_id
      USING ERRCODE = 'P0001';
  END IF;

  IF p_status = 'IN_STORAGE' THEN
    IF v_rack IS NULL THEN
      v_rack := mo.home_rack; v_level := mo.home_level; v_pos := mo.home_position;
    END IF;
    IF v_rack IS NULL OR v_level IS NULL OR v_pos IS NULL THEN
      RAISE EXCEPTION 'EPS_LOCATION_REQUIRED: el molde % no tiene lugar habitual; indique rack, nivel y posición', p_mold_id
        USING ERRCODE = 'P0001';
    END IF;
    SELECT * INTO rk FROM master.mold_rack WHERE rack_id = v_rack AND enabled;
    IF NOT FOUND OR v_level < 1 OR v_level > rk.levels OR v_pos < 1 OR v_pos > rk.positions THEN
      RAISE EXCEPTION 'EPS_INVALID_LOCATION: la posición %-%-% no existe', v_rack, v_level, v_pos USING ERRCODE = 'P0001';
    END IF;
    IF (v_rack, v_level, v_pos) IS DISTINCT FROM (mo.home_rack, mo.home_level::integer, mo.home_position::integer)
       AND btrim(coalesce(p_note, '')) = '' THEN
      RAISE EXCEPTION 'EPS_NOTE_REQUIRED: el molde no va a su lugar habitual; indique el motivo' USING ERRCODE = 'P0001';
    END IF;
    SELECT mold_id INTO v_owner FROM master.v_mold_inventory
    WHERE rack_id = v_rack AND level = v_level AND position = v_pos AND mold_id <> p_mold_id LIMIT 1;
    IF v_owner IS NOT NULL THEN
      RAISE EXCEPTION 'EPS_POSITION_TAKEN: en %-%-% está el molde %', v_rack, v_level, v_pos, v_owner USING ERRCODE = 'P0001';
    END IF;
  ELSE
    v_rack := NULL; v_level := NULL; v_pos := NULL;
  END IF;

  INSERT INTO event.mold_status (event_id, hostname, mold_id, status, rack_id, level, position, maintenance, resets_pm,
                                 note, changed_by)
  VALUES (v_id, p_hostname, p_mold_id, p_status, v_rack, v_level, v_pos, p_maintenance, coalesce(p_resets_pm, false),
          nullif(btrim(p_note), ''), p_changed_by);

  RETURN (SELECT to_jsonb(i) FROM master.v_mold_inventory i WHERE i.mold_id = p_mold_id)
         || jsonb_build_object('event_id', v_id);
END;
$$;

-- Lo que consulta la prensa al montar: dónde estaba el molde y qué cavidades venían desactivadas (aviso)
CREATE FUNCTION master.mold_mount_notice(p_mold_id text) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'mold_id', i.mold_id, 'status', i.status, 'station_id', i.station_id,
    'rack_id', i.rack_id, 'level', i.level, 'position', i.position, 'out_of_place', i.out_of_place,
    'home_rack', i.home_rack, 'home_level', i.home_level, 'home_position', i.home_position,
    'total_cycles', i.total_cycles, 'pm_alert', i.pm_alert, 'disabled_cavities', i.disabled_cavities)
  FROM master.v_mold_inventory i WHERE i.mold_id = p_mold_id
$$;

-- Historial de un molde (detalle): montajes, movimientos y cambios de cavidades, del más reciente al más antiguo
CREATE FUNCTION master.mold_history(p_mold_id text, p_limit integer DEFAULT 100) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT coalesce(jsonb_agg(h ORDER BY h.ts DESC), '[]'::jsonb) FROM (
    SELECT * FROM (
      SELECT 'RUN' AS kind, r.mounted_at AS ts, jsonb_build_object(
               'station_id', r.station_id, 'mounted_at', r.mounted_at, 'unmounted_at', r.unmounted_at,
               'counter_start', r.counter_start, 'counter_end', r.counter_end, 'cycles', r.cycles,
               'reconciliation', r.reconciliation) AS data
      FROM master.v_mold_runs r WHERE r.mold_id = p_mold_id
      UNION ALL
      SELECT 'STATUS', s.ts, jsonb_build_object(
               'status', s.status, 'rack_id', s.rack_id, 'level', s.level, 'position', s.position,
               'maintenance', s.maintenance, 'resets_pm', s.resets_pm, 'note', s.note, 'changed_by', s.changed_by)
      FROM event.mold_status s WHERE s.mold_id = p_mold_id
      UNION ALL
      SELECT 'CAVITY', c.ts, jsonb_build_object(
               'station_id', c.station_id, 'cavity_no', c.cavity_no, 'active', c.active, 'reason', c.reason, 'note', c.note)
      FROM event.mold_cavity c WHERE c.mold_id = p_mold_id
    ) x ORDER BY ts DESC LIMIT p_limit
  ) h
$$;

-- migrate:down
DROP FUNCTION master.mold_history(text, integer);
DROP FUNCTION master.mold_mount_notice(text);
DROP FUNCTION master.set_mold_status(text, text, text, text, integer, integer, text, boolean, text, text);
DROP VIEW master.v_mold_inventory;
DROP VIEW master.v_mold_runs;
DROP FUNCTION master.ingest_events(jsonb);
DROP FUNCTION local.pending_events(integer);
DROP FUNCTION local.record_mold_counter(text, text, bigint);
DROP FUNCTION local.unmount_mold(text, text, text, uuid, timestamptz, bigint);
DROP FUNCTION local.mount_mold(text, text, text, text, uuid, timestamptz, bigint);
DROP FUNCTION local.cycles_since_mount(text);

-- Montar / desmontar como estaban (007 y 005)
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

DROP TABLE event.mold_status;
DROP TABLE event.mold_counter;
ALTER TABLE event.mold_cavity ALTER COLUMN recorded_at SET DEFAULT now();
ALTER TABLE event.mold_mount  ALTER COLUMN recorded_at SET DEFAULT now();
COMMENT ON COLUMN event.mold_cycle.plc_counter IS NULL;
ALTER TABLE event.mold_mount DROP COLUMN plc_counter;
DROP INDEX master.mold_home_idx;
ALTER TABLE master.mold
  DROP CONSTRAINT mold_home_complete,
  DROP COLUMN home_position,
  DROP COLUMN home_level,
  DROP COLUMN home_rack,
  DROP COLUMN pm_interval_cycles;
DROP TABLE master.mold_rack;
