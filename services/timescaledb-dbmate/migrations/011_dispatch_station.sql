-- migrate:up
-- Production Dispatch en la estación (docs/04): copia local del plan de su línea (funciona sin conexión), avisos de
-- cambio del plan, abrir / pausar / cerrar órdenes con reporte de piezas y avance periódico.
-- Abrir y cerrar pasan por Andon (local.start_work_order / local.end_work_order) en la misma transacción.

-- ─── Tablas ──────────────────────────────────────────────────────────────────
-- Plan de la línea tal como lo bajó Node-RED (lo reemplaza local.sync_plan_queue)
CREATE TABLE local.plan_queue (
  plan_id      uuid NOT NULL,
  plan_date    date NOT NULL,
  line_id      text NOT NULL,
  plan_status  text NOT NULL,
  revision     integer NOT NULL,
  work_order   text NOT NULL,
  part_number  text NOT NULL,
  sequence     smallint NOT NULL,
  qty_planned  integer NOT NULL,
  priority     text NOT NULL,
  due_date     date,
  carried_from uuid,
  note         text,
  synced_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (plan_id, work_order)
);

-- Avisos de cambio del plan para el operador (visibles hasta que los confirma)
CREATE TABLE local.plan_notice (
  notice_id       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_id         uuid NOT NULL,
  revision        integer NOT NULL,
  changes         jsonb NOT NULL,                    -- filas de event.plan_change (snake_case)
  received_at     timestamptz NOT NULL DEFAULT now(),
  acknowledged_at timestamptz,
  UNIQUE (plan_id, revision)
);

-- Hasta dónde se enviaron los eventos a Operations, por flujo (dispatch_status, dispatch_progress)
CREATE TABLE local.sync_cursor (
  stream           text PRIMARY KEY,
  last_recorded_at timestamptz NOT NULL,
  updated_at       timestamptz NOT NULL DEFAULT now()
);

-- ─── Auxiliares ──────────────────────────────────────────────────────────────
-- Piezas de la orden activa según Andon (ciclos × cavidades activas − scrap). qty_counted NULL si la estación no
-- registró ningún ciclo (estación sin contador): entonces no se compara con lo reportado.
CREATE FUNCTION local.active_order_counts(p_station text)
RETURNS TABLE (work_order text, cycles bigint, qty_good integer, qty_scrap integer, qty_counted integer)
LANGUAGE sql STABLE AS $$
  SELECT c.work_order, wo.cycles,
         (wo.pieces - sc.qty)::integer,
         sc.qty::integer,
         CASE WHEN wo.cycles > 0 THEN (wo.pieces - sc.qty)::integer END
  FROM local.station_context c
  CROSS JOIN LATERAL (
    SELECT count(*) AS cycles, coalesce(sum(mc.active_cavities), 0) AS pieces
    FROM event.mold_cycle mc
    WHERE mc.station_id = c.station_id AND mc.work_order = c.work_order AND mc.ts >= c.wo_started_at) wo
  CROSS JOIN LATERAL (
    SELECT coalesce(sum(s.qty), 0) AS qty
    FROM event.scrap s
    WHERE s.station_id = c.station_id AND s.work_order = c.work_order AND s.ts >= c.wo_started_at) sc
  WHERE c.station_id = p_station AND c.work_order IS NOT NULL
$$;

-- Línea de la estación (catálogo)
CREATE FUNCTION local.station_line(p_station text) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT c.line_id FROM master.station st JOIN master.cell c ON c.cell_id = st.cell_id WHERE st.station_id = p_station
$$;

-- Cierra la orden activa (CLOSED o CLOSED_PARTIAL) con el reporte de piezas. La usan close_dispatch y open_dispatch.
CREATE FUNCTION local.close_active_dispatch(
  p_station      text,
  p_hostname     text,
  p_status       text,
  p_qty_good     integer,
  p_qty_scrap    integer,
  p_close_reason text,
  p_note         text,
  p_ts           timestamptz
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx        local.station_context;
  v_counted  integer;
  v_tol      numeric;
  v_mismatch boolean := false;
  v_plan     uuid;
  v_id       uuid := gen_random_uuid();
BEGIN
  IF p_status NOT IN ('CLOSED', 'CLOSED_PARTIAL') THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: tipo de cierre inválido (%)', p_status USING ERRCODE = 'P0001';
  END IF;
  IF p_qty_good IS NULL OR p_qty_good < 0 OR coalesce(p_qty_scrap, 0) < 0 THEN
    RAISE EXCEPTION 'EPS_CLOSE_QTY_REQUIRED: capture las piezas buenas (y scrap) de la orden' USING ERRCODE = 'P0001';
  END IF;
  IF p_status = 'CLOSED_PARTIAL' AND btrim(coalesce(p_note, '')) = '' THEN
    RAISE EXCEPTION 'EPS_REASON_REQUIRED: el cierre parcial requiere un motivo' USING ERRCODE = 'P0001';
  END IF;

  SELECT * INTO ctx FROM local.station_context WHERE station_id = p_station;
  SELECT qty_counted INTO v_counted FROM local.active_order_counts(p_station);
  SELECT l.count_tolerance_pct INTO v_tol FROM master.line l WHERE l.line_id = local.station_line(p_station);
  IF v_counted IS NOT NULL THEN
    v_mismatch := abs(p_qty_good - v_counted) > greatest(v_counted, 1) * coalesce(v_tol, 0) / 100.0;
  END IF;
  SELECT q.plan_id INTO v_plan FROM local.plan_queue q WHERE q.work_order = ctx.work_order
  ORDER BY q.plan_date DESC LIMIT 1;

  INSERT INTO event.dispatch_status (event_id, ts, station_id, hostname, plan_id, work_order, part_number, status,
                                     off_plan, qty_good, qty_scrap, qty_counted, close_reason, count_mismatch, note)
  VALUES (v_id, p_ts, p_station, p_hostname, v_plan, ctx.work_order, ctx.part_number, p_status, v_plan IS NULL,
          p_qty_good, coalesce(p_qty_scrap, 0), v_counted, p_close_reason, v_mismatch, nullif(btrim(p_note), ''));

  PERFORM local.end_work_order(p_station, p_hostname, nullif(btrim(p_note), ''), NULL, p_ts);

  RETURN jsonb_build_object('event_id', v_id, 'work_order', ctx.work_order, 'status', p_status,
                            'qty_good', p_qty_good, 'qty_counted', v_counted, 'count_mismatch', v_mismatch);
END;
$$;

-- ─── Funciones de escritura (las llama Node-RED de la estación) ──────────────
-- Reemplaza la copia local con el plan bajado de Operations. p_plan: plan_json de Operations más
-- "changes" (eventos de event.plan_change posteriores a la revisión que tenía la estación). Si la revisión es nueva y
-- trae cambios, crea un aviso para el operador. Devuelve si hubo cambio y el aviso.
CREATE FUNCTION local.sync_plan_queue(p_station text, p_plan jsonb) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_plan_id uuid := (p_plan->>'plan_id')::uuid;
  v_rev     integer := (p_plan->>'revision')::integer;
  v_prev    integer;
  v_notice  uuid;
BEGIN
  IF v_plan_id IS NULL OR v_rev IS NULL OR jsonb_typeof(p_plan->'orders') <> 'array' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: plan incompleto (plan_id, revision, orders)' USING ERRCODE = 'P0001';
  END IF;
  IF p_plan->>'line_id' IS DISTINCT FROM local.station_line(p_station) THEN
    RAISE EXCEPTION 'EPS_WRONG_LINE: el plan es de la línea %, no de la de esta estación', p_plan->>'line_id'
      USING ERRCODE = 'P0001';
  END IF;

  SELECT max(revision) INTO v_prev FROM local.plan_queue WHERE plan_id = v_plan_id;
  IF v_prev IS NOT NULL AND v_prev >= v_rev THEN
    RETURN jsonb_build_object('changed', false, 'revision', v_prev);
  END IF;

  -- Un plan por línea y día: se reemplaza el de esa fecha
  DELETE FROM local.plan_queue WHERE plan_id = v_plan_id OR (line_id = p_plan->>'line_id' AND plan_date = (p_plan->>'plan_date')::date);
  INSERT INTO local.plan_queue (plan_id, plan_date, line_id, plan_status, revision, work_order, part_number, sequence,
                                qty_planned, priority, due_date, carried_from, note)
  SELECT v_plan_id, (p_plan->>'plan_date')::date, p_plan->>'line_id', p_plan->>'status', v_rev,
         o->>'work_order', o->>'part_number', (o->>'sequence')::smallint, (o->>'qty_planned')::integer,
         o->>'priority', (o->>'due_date')::date, (o->>'carried_from')::uuid, o->>'note'
  FROM jsonb_array_elements(p_plan->'orders') o
  WHERE NOT coalesce((o->>'removed')::boolean, false);

  IF jsonb_typeof(p_plan->'changes') = 'array' AND jsonb_array_length(p_plan->'changes') > 0 THEN
    INSERT INTO local.plan_notice (plan_id, revision, changes) VALUES (v_plan_id, v_rev, p_plan->'changes')
    ON CONFLICT (plan_id, revision) DO NOTHING
    RETURNING notice_id INTO v_notice;
  END IF;

  RETURN jsonb_build_object('changed', true, 'revision', v_rev, 'previous_revision', v_prev, 'notice_id', v_notice);
END;
$$;

CREATE FUNCTION local.ack_plan_notice(p_notice_id uuid) RETURNS jsonb
LANGUAGE plpgsql AS $$
BEGIN
  UPDATE local.plan_notice SET acknowledged_at = now() WHERE notice_id = p_notice_id AND acknowledged_at IS NULL;
  RETURN jsonb_build_object('notice_id', p_notice_id, 'acknowledged', FOUND);
END;
$$;

-- Abre una orden en la estación (del plan o fuera de plan): la activa en Andon y registra IN_PROGRESS.
-- Si hay otra activa, se cierra en la misma transacción con las piezas capturadas (p_prev_qty_good obligatorio;
-- close_reason NEW_ORDER; p_prev_status CLOSED o CLOSED_PARTIAL con p_prev_note).
CREATE FUNCTION local.open_dispatch(
  p_station        text,
  p_hostname       text,
  p_work_order     text,
  p_part_number    text,
  p_qty            integer DEFAULT NULL,
  p_bom            jsonb DEFAULT NULL,
  p_bom_fetched_at timestamptz DEFAULT NULL,
  p_prev_qty_good  integer DEFAULT NULL,
  p_prev_qty_scrap integer DEFAULT NULL,
  p_prev_status    text DEFAULT 'CLOSED',
  p_prev_note      text DEFAULT NULL,
  p_event_id       uuid DEFAULT NULL,
  p_ts             timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx     local.station_context;
  v_ts    timestamptz := coalesce(p_ts, now());
  v_id    uuid := coalesce(p_event_id, gen_random_uuid());
  v_q     local.plan_queue;
  v_prev  jsonb;
  v_start jsonb;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  ctx := local.lock_context(p_station);
  IF ctx.work_order = p_work_order THEN
    RAISE EXCEPTION 'EPS_WO_ALREADY_ACTIVE: la orden % ya está abierta', p_work_order USING ERRCODE = 'P0001';
  END IF;
  IF ctx.work_order IS NOT NULL THEN
    IF p_prev_qty_good IS NULL THEN
      RAISE EXCEPTION 'EPS_CLOSE_QTY_REQUIRED: capture las piezas de la orden activa % antes de abrir otra', ctx.work_order
        USING ERRCODE = 'P0001';
    END IF;
    v_prev := local.close_active_dispatch(p_station, p_hostname, coalesce(p_prev_status, 'CLOSED'), p_prev_qty_good,
                                          p_prev_qty_scrap, 'NEW_ORDER', p_prev_note, v_ts);
  END IF;

  SELECT * INTO v_q FROM local.plan_queue q WHERE q.work_order = p_work_order ORDER BY q.plan_date DESC LIMIT 1;
  v_start := local.start_work_order(p_station, p_hostname, p_work_order, p_part_number,
                                    coalesce(p_qty, v_q.qty_planned), p_bom, p_bom_fetched_at, NULL, v_ts);

  INSERT INTO event.dispatch_status (event_id, ts, station_id, hostname, plan_id, work_order, part_number, status, off_plan)
  VALUES (v_id, v_ts, p_station, p_hostname, v_q.plan_id, p_work_order, p_part_number, 'IN_PROGRESS', v_q.plan_id IS NULL);

  RETURN jsonb_build_object('event_id', v_id, 'work_order', p_work_order, 'off_plan', v_q.plan_id IS NULL,
                            'plan_id', v_q.plan_id, 'previous', v_prev, 'bom_snapshot_id', v_start->'bom_snapshot_id');
END;
$$;

-- Cierre de la orden activa por el operador: CLOSED (terminó su parte) o CLOSED_PARTIAL (inconclusa, con motivo).
-- Devuelve count_mismatch para el aviso de discrepancia (no bloquea).
CREATE FUNCTION local.close_dispatch(
  p_station   text,
  p_hostname  text,
  p_status    text,
  p_qty_good  integer,
  p_qty_scrap integer DEFAULT 0,
  p_note      text DEFAULT NULL,
  p_ts        timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx local.station_context;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_ACTIVE_WO: no hay orden activa' USING ERRCODE = 'P0001';
  END IF;
  RETURN local.close_active_dispatch(p_station, p_hostname, p_status, p_qty_good, p_qty_scrap, 'MANUAL', p_note,
                                     coalesce(p_ts, now()));
END;
$$;

-- Pausa (p_paused = true) o reanuda la orden activa; no la cierra en Andon
CREATE FUNCTION local.pause_dispatch(
  p_station  text,
  p_hostname text,
  p_paused   boolean,
  p_note     text DEFAULT NULL,
  p_ts       timestamptz DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  ctx    local.station_context;
  v_last text;
  v_plan uuid;
  v_id   uuid := gen_random_uuid();
  v_new  text := CASE WHEN p_paused THEN 'PAUSED' ELSE 'IN_PROGRESS' END;
BEGIN
  PERFORM local.assert_station(p_station, p_hostname);
  ctx := local.lock_context(p_station);
  IF ctx.work_order IS NULL THEN
    RAISE EXCEPTION 'EPS_NO_ACTIVE_WO: no hay orden activa' USING ERRCODE = 'P0001';
  END IF;
  SELECT status, plan_id INTO v_last, v_plan FROM event.dispatch_status
  WHERE station_id = p_station AND work_order = ctx.work_order ORDER BY ts DESC, recorded_at DESC LIMIT 1;
  IF v_last = v_new THEN
    RAISE EXCEPTION 'EPS_INVALID_STATE: la orden ya está %', v_new USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO event.dispatch_status (event_id, ts, station_id, hostname, plan_id, work_order, part_number, status, off_plan, note)
  VALUES (v_id, coalesce(p_ts, now()), p_station, p_hostname, v_plan, ctx.work_order, ctx.part_number, v_new,
          v_plan IS NULL, nullif(btrim(p_note), ''));
  RETURN jsonb_build_object('event_id', v_id, 'work_order', ctx.work_order, 'status', v_new);
END;
$$;

-- Avance de la orden activa (Node-RED la llama cada 60 s). Sin orden activa o sin contador, no registra nada.
CREATE FUNCTION local.record_dispatch_progress(p_station text, p_hostname text) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_c  record;
  v_id uuid := gen_random_uuid();
BEGIN
  SELECT * INTO v_c FROM local.active_order_counts(p_station);
  IF NOT FOUND OR v_c.qty_counted IS NULL THEN
    RETURN jsonb_build_object('recorded', false);
  END IF;
  INSERT INTO event.dispatch_progress (event_id, station_id, hostname, work_order, qty_good, qty_scrap)
  VALUES (v_id, p_station, p_hostname, v_c.work_order, v_c.qty_good, v_c.qty_scrap);
  RETURN jsonb_build_object('recorded', true, 'event_id', v_id, 'work_order', v_c.work_order,
                            'qty_good', v_c.qty_good, 'qty_scrap', v_c.qty_scrap);
END;
$$;

-- Eventos pendientes de subir a Operations (desde el cursor de cada flujo). Node-RED los envía y, si Operations
-- responde bien, llama a local.advance_sync_cursor con el último recorded_at enviado.
CREATE FUNCTION local.pending_dispatch_events(p_limit integer DEFAULT 500) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'status', coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.recorded_at) FROM (
      SELECT * FROM event.dispatch_status
      WHERE recorded_at > coalesce((SELECT last_recorded_at FROM local.sync_cursor WHERE stream = 'dispatch_status'), '-infinity')
      ORDER BY recorded_at LIMIT p_limit) s), '[]'::jsonb),
    'progress', coalesce((SELECT jsonb_agg(to_jsonb(g) ORDER BY g.recorded_at) FROM (
      SELECT * FROM event.dispatch_progress
      WHERE recorded_at > coalesce((SELECT last_recorded_at FROM local.sync_cursor WHERE stream = 'dispatch_progress'), '-infinity')
      ORDER BY recorded_at LIMIT p_limit) g), '[]'::jsonb))
$$;

CREATE FUNCTION local.advance_sync_cursor(p_stream text, p_last_recorded_at timestamptz) RETURNS void
LANGUAGE sql AS $$
  INSERT INTO local.sync_cursor (stream, last_recorded_at) VALUES (p_stream, p_last_recorded_at)
  ON CONFLICT (stream) DO UPDATE SET last_recorded_at = greatest(local.sync_cursor.last_recorded_at, EXCLUDED.last_recorded_at),
                                     updated_at = now()
$$;

-- ─── Vistas ──────────────────────────────────────────────────────────────────
-- Cola de la estación: plan más reciente de su línea con el estatus de cada orden EN ESTA estación, más la orden
-- activa si es fuera de plan. La consulta Node-RED filtrando por station_id.
CREATE VIEW local.v_dispatch_queue AS
WITH st AS (
  SELECT s.station_id, c.line_id FROM master.station s JOIN master.cell c ON c.cell_id = s.cell_id
), plan AS (
  SELECT DISTINCT ON (q.line_id) q.line_id, q.plan_id, q.plan_date, q.plan_status, q.revision, q.synced_at
  FROM local.plan_queue q ORDER BY q.line_id, q.plan_date DESC
)
SELECT st.station_id, plan.plan_id, plan.plan_date, plan.plan_status, plan.revision, plan.synced_at,
       q.work_order, q.part_number, q.sequence, q.qty_planned, q.priority, q.due_date, q.carried_from, q.note,
       false AS off_plan,
       ds.status AS station_status, ds.qty_good, ds.qty_scrap, ds.count_mismatch,
       (ctx.work_order = q.work_order) AS active
FROM st
JOIN plan ON plan.line_id = st.line_id
JOIN local.plan_queue q ON q.plan_id = plan.plan_id
LEFT JOIN local.station_context ctx ON ctx.station_id = st.station_id
LEFT JOIN LATERAL (
  SELECT d.status, d.qty_good, d.qty_scrap, d.count_mismatch FROM event.dispatch_status d
  WHERE d.station_id = st.station_id AND d.work_order = q.work_order ORDER BY d.ts DESC, d.recorded_at DESC LIMIT 1) ds ON true
UNION ALL
SELECT ctx.station_id, NULL, NULL, NULL, NULL, NULL,
       ctx.work_order, ctx.part_number, NULL, ctx.qty_ordered, 'NORMAL', NULL, NULL, NULL,
       true, ds.status, NULL, NULL, false, true
FROM local.station_context ctx
LEFT JOIN LATERAL (
  SELECT d.status FROM event.dispatch_status d
  WHERE d.station_id = ctx.station_id AND d.work_order = ctx.work_order ORDER BY d.ts DESC, d.recorded_at DESC LIMIT 1) ds ON true
WHERE ctx.work_order IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM local.plan_queue q WHERE q.work_order = ctx.work_order);

-- migrate:down
DROP VIEW local.v_dispatch_queue;
DROP FUNCTION local.advance_sync_cursor(text, timestamptz);
DROP FUNCTION local.pending_dispatch_events(integer);
DROP FUNCTION local.record_dispatch_progress(text, text);
DROP FUNCTION local.pause_dispatch(text, text, boolean, text, timestamptz);
DROP FUNCTION local.close_dispatch(text, text, text, integer, integer, text, timestamptz);
DROP FUNCTION local.open_dispatch(text, text, text, text, integer, jsonb, timestamptz, integer, integer, text, text, uuid, timestamptz);
DROP FUNCTION local.ack_plan_notice(uuid);
DROP FUNCTION local.sync_plan_queue(text, jsonb);
DROP FUNCTION local.close_active_dispatch(text, text, text, integer, integer, text, text, timestamptz);
DROP FUNCTION local.station_line(text);
DROP FUNCTION local.active_order_counts(text);
DROP TABLE local.sync_cursor;
DROP TABLE local.plan_notice;
DROP TABLE local.plan_queue;
