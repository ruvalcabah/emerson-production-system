-- migrate:up
-- Órdenes en hold (detenidas): liberadas en el ERP pero sin poder correr por una causa (falta de material, calidad…).
-- La asigna el supervisor en Scheduling; es de EPS (el ERP no se modifica). Una orden en hold no se agrega al plan.
-- master.order_hold guarda el hold vigente por orden; event.order_hold_log, cada alta y liberación (solo inserción).

CREATE TABLE master.order_hold (
  work_order text PRIMARY KEY CHECK (btrim(work_order) <> ''),
  reason     text NOT NULL CHECK (reason IN ('MATERIAL', 'QUALITY', 'ENGINEERING', 'EQUIPMENT', 'CUSTOMER', 'OTHER')),
  note       text,
  held_at    timestamptz NOT NULL DEFAULT now(),
  held_by    text,
  hostname   text NOT NULL,
  CHECK (reason <> 'OTHER' OR nullif(btrim(note), '') IS NOT NULL)   -- "otro" exige explicar
);

CREATE TABLE event.order_hold_log (
  event_id   uuid NOT NULL DEFAULT gen_random_uuid(),
  ts         timestamptz NOT NULL DEFAULT now(),
  work_order text NOT NULL,
  action     text NOT NULL CHECK (action IN ('HOLD', 'RELEASE')),
  reason     text,
  note       text,
  hostname   text NOT NULL,
  changed_by text,
  PRIMARY KEY (event_id, ts)
);
CREATE INDEX order_hold_log_wo_idx ON event.order_hold_log (work_order, ts DESC);

-- Pone en hold varias órdenes (o cambia el motivo de las que ya estaban). Devuelve las órdenes afectadas.
CREATE FUNCTION master.set_order_hold(
  p_work_orders text[],
  p_reason      text,
  p_note        text,
  p_hostname    text,
  p_changed_by  text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_wo text;
BEGIN
  IF p_work_orders IS NULL OR cardinality(p_work_orders) = 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: no se indicaron órdenes' USING ERRCODE = 'P0001';
  END IF;
  IF p_reason IS NULL OR p_reason NOT IN ('MATERIAL', 'QUALITY', 'ENGINEERING', 'EQUIPMENT', 'CUSTOMER', 'OTHER') THEN
    RAISE EXCEPTION 'EPS_INVALID_HOLD_REASON: motivo de hold no válido (%)', p_reason USING ERRCODE = 'P0001';
  END IF;
  IF p_reason = 'OTHER' AND nullif(btrim(p_note), '') IS NULL THEN
    RAISE EXCEPTION 'EPS_NOTE_REQUIRED: el motivo "otro" requiere una nota' USING ERRCODE = 'P0001';
  END IF;
  FOREACH v_wo IN ARRAY p_work_orders LOOP
    INSERT INTO master.order_hold (work_order, reason, note, held_by, hostname)
    VALUES (v_wo, p_reason, nullif(btrim(p_note), ''), p_changed_by, p_hostname)
    ON CONFLICT (work_order) DO UPDATE
      SET reason = EXCLUDED.reason, note = EXCLUDED.note, held_by = EXCLUDED.held_by, hostname = EXCLUDED.hostname,
          held_at = now();
    INSERT INTO event.order_hold_log (work_order, action, reason, note, hostname, changed_by)
    VALUES (v_wo, 'HOLD', p_reason, nullif(btrim(p_note), ''), p_hostname, p_changed_by);
  END LOOP;
  RETURN jsonb_build_object('work_orders', to_jsonb(p_work_orders), 'reason', p_reason);
END;
$$;

-- Libera el hold (las órdenes sin hold se ignoran). Devuelve las que se liberaron.
CREATE FUNCTION master.clear_order_hold(
  p_work_orders text[],
  p_note        text,
  p_hostname    text,
  p_changed_by  text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_done text[];
BEGIN
  IF p_work_orders IS NULL OR cardinality(p_work_orders) = 0 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: no se indicaron órdenes' USING ERRCODE = 'P0001';
  END IF;
  WITH gone AS (
    DELETE FROM master.order_hold WHERE work_order = ANY (p_work_orders) RETURNING work_order, reason
  ), logged AS (
    INSERT INTO event.order_hold_log (work_order, action, reason, note, hostname, changed_by)
    SELECT work_order, 'RELEASE', reason, nullif(btrim(p_note), ''), p_hostname, p_changed_by FROM gone
    RETURNING work_order
  )
  SELECT coalesce(array_agg(work_order), '{}') INTO v_done FROM logged;
  RETURN jsonb_build_object('work_orders', to_jsonb(v_done));
END;
$$;

-- migrate:down
DROP FUNCTION master.clear_order_hold(text[], text, text, text);
DROP FUNCTION master.set_order_hold(text[], text, text, text, text);
DROP TABLE event.order_hold_log;
DROP TABLE master.order_hold;
