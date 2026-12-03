-- migrate:up
-- Production Scheduling (docs/04): plan del día por línea, en secuencia, y su bitácora de cambios. Dueño: la PC de
-- Operations (central temporal). Eventos de despacho de las estaciones: se crean en todas las bases; cada estación
-- escribe los suyos y Operations recibe los de todas (master.ingest_dispatch_events) para el avance.
-- Mismas convenciones que 005: una función = una transacción; errores 'EPS_<CÓDIGO>: mensaje'; JSON en snake_case.

-- ─── Tablas ──────────────────────────────────────────────────────────────────
CREATE TABLE master.production_plan (
  plan_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_date   date NOT NULL,
  line_id     text NOT NULL REFERENCES master.line,
  status      text NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT', 'RELEASED', 'CLOSED')),
  revision    integer NOT NULL DEFAULT 0,          -- +1 en cada liberación o cambio de un plan liberado
  released_at timestamptz,
  closed_at   timestamptz,
  note        text,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (plan_date, line_id),
  CHECK (status = 'DRAFT' OR released_at IS NOT NULL)
);

CREATE TABLE master.plan_order (
  plan_id      uuid NOT NULL REFERENCES master.production_plan ON DELETE CASCADE,
  work_order   text NOT NULL CHECK (btrim(work_order) <> ''),
  part_number  text NOT NULL CHECK (btrim(part_number) <> ''),   -- item number del ERP
  sequence     smallint NOT NULL,
  qty_planned  integer NOT NULL CHECK (qty_planned > 0),
  priority     text NOT NULL DEFAULT 'NORMAL' CHECK (priority IN ('NORMAL', 'HIGH', 'URGENT')),
  due_date     date,                                -- fecha compromiso del ERP al programarla
  removed      boolean NOT NULL DEFAULT false,      -- en un plan liberado se marca, no se borra
  moved_to     text REFERENCES master.line,         -- se movió a otra línea (con nota en la bitácora)
  carried_from uuid REFERENCES master.production_plan,  -- arrastrada de un plan cerrado
  note         text,
  version      integer NOT NULL DEFAULT 1,
  updated_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (plan_id, work_order)
);
CREATE UNIQUE INDEX plan_order_sequence_idx ON master.plan_order (plan_id, sequence) WHERE NOT removed;
CREATE INDEX plan_order_work_order_idx ON master.plan_order (work_order);

CREATE TRIGGER production_plan_touch BEFORE UPDATE ON master.production_plan
  FOR EACH ROW EXECUTE FUNCTION master.touch_row();
CREATE TRIGGER plan_order_touch BEFORE UPDATE ON master.plan_order
  FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- Bitácora de cambios del plan (solo inserción): se muestra en Scheduling y alimenta los avisos a las estaciones
CREATE TABLE event.plan_change (
  event_id    uuid NOT NULL DEFAULT gen_random_uuid(),
  ts          timestamptz NOT NULL DEFAULT now(),
  plan_id     uuid NOT NULL,
  line_id     text NOT NULL,
  revision    integer NOT NULL,
  change_type text NOT NULL CHECK (change_type IN ('RELEASE', 'REORDER', 'ADD', 'REMOVE', 'MOVE_LINE', 'EDIT', 'CARRY_OVER')),
  work_order  text,                                 -- NULL en RELEASE
  detail      jsonb,                                -- p. ej. {"from": 4, "to": 1}
  note        text,
  hostname    text NOT NULL,
  changed_by  text,                                 -- usuario de la sesión (hoy, el admin)
  PRIMARY KEY (event_id, ts)
);
CREATE INDEX plan_change_plan_idx ON event.plan_change (plan_id, revision, ts DESC);

-- Estatus de una orden en una estación (solo inserción; lo escribe la estación y sube a Operations)
CREATE TABLE event.dispatch_status (
  event_id       uuid NOT NULL DEFAULT gen_random_uuid(),
  ts             timestamptz NOT NULL DEFAULT now(),
  recorded_at    timestamptz NOT NULL DEFAULT clock_timestamp(),  -- cursor de envío: distinto aun en la misma transacción
  station_id     text NOT NULL,
  hostname       text NOT NULL,
  plan_id        uuid,                              -- NULL: fuera de plan
  work_order     text NOT NULL,
  part_number    text,
  status         text NOT NULL CHECK (status IN ('IN_PROGRESS', 'PAUSED', 'CLOSED', 'CLOSED_PARTIAL')),
  off_plan       boolean NOT NULL DEFAULT false,
  qty_good       integer CHECK (qty_good >= 0),     -- al cerrar: reportadas por el operador
  qty_scrap      integer CHECK (qty_scrap >= 0),
  qty_counted    integer,                           -- al cerrar: contadas por Andon (NULL si la estación no cuenta)
  close_reason   text CHECK (close_reason IN ('MANUAL', 'NEW_ORDER')),
  count_mismatch boolean NOT NULL DEFAULT false,
  note           text,                              -- motivo del cierre parcial u observaciones
  PRIMARY KEY (event_id, ts),
  CHECK ((status IN ('CLOSED', 'CLOSED_PARTIAL')) = (qty_good IS NOT NULL)),
  CHECK (status <> 'CLOSED_PARTIAL' OR btrim(coalesce(note, '')) <> '')
);
CREATE INDEX dispatch_status_wo_idx ON event.dispatch_status (work_order, station_id, ts DESC);

-- Avance de la orden activa en una estación (lo registra Node-RED cada 60 s)
CREATE TABLE event.dispatch_progress (
  event_id    uuid NOT NULL DEFAULT gen_random_uuid(),
  ts          timestamptz NOT NULL DEFAULT now(),
  recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
  station_id  text NOT NULL,
  hostname    text NOT NULL,
  work_order  text NOT NULL,
  qty_good    integer NOT NULL,
  qty_scrap   integer NOT NULL,
  PRIMARY KEY (event_id, ts)
);
CREATE INDEX dispatch_progress_wo_idx ON event.dispatch_progress (work_order, station_id, ts DESC);

SELECT create_hypertable('event.plan_change',       by_range('ts', INTERVAL '30 days'));
SELECT create_hypertable('event.dispatch_status',   by_range('ts', INTERVAL '7 days'));
SELECT create_hypertable('event.dispatch_progress', by_range('ts', INTERVAL '7 days'));

-- ─── Auxiliares ──────────────────────────────────────────────────────────────
-- Plan completo en JSON (lo que reciben el frontend y las estaciones)
CREATE FUNCTION master.plan_json(p_plan_id uuid) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT jsonb_build_object(
    'plan_id', p.plan_id, 'plan_date', p.plan_date, 'line_id', p.line_id, 'status', p.status,
    'revision', p.revision, 'released_at', p.released_at, 'closed_at', p.closed_at, 'note', p.note,
    'updated_at', p.updated_at,
    'orders', coalesce((
      SELECT jsonb_agg(jsonb_build_object(
        'work_order', o.work_order, 'part_number', o.part_number, 'sequence', o.sequence,
        'qty_planned', o.qty_planned, 'priority', o.priority, 'due_date', o.due_date, 'removed', o.removed,
        'moved_to', o.moved_to, 'carried_from', o.carried_from, 'note', o.note) ORDER BY o.removed, o.sequence)
      FROM master.plan_order o WHERE o.plan_id = p.plan_id), '[]'::jsonb))
  FROM master.production_plan p WHERE p.plan_id = p_plan_id
$$;

-- Estatus más reciente de una orden en cada estación de una línea
CREATE FUNCTION master.latest_dispatch_status(p_line_id text, p_work_order text)
RETURNS SETOF event.dispatch_status
LANGUAGE sql STABLE AS $$
  SELECT DISTINCT ON (ds.station_id) ds.*
  FROM event.dispatch_status ds
  JOIN master.station st ON st.station_id = ds.station_id
  JOIN master.cell c ON c.cell_id = st.cell_id
  WHERE c.line_id = p_line_id AND ds.work_order = p_work_order
  ORDER BY ds.station_id, ds.ts DESC, ds.recorded_at DESC
$$;

-- Alguna estación de la línea ya abrió la orden
CREATE FUNCTION master.order_started(p_line_id text, p_work_order text) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT EXISTS (SELECT 1 FROM master.latest_dispatch_status(p_line_id, p_work_order))
$$;

-- Completada: la cerró (CLOSED) una estación de la operación final de la línea (empaque final)
CREATE FUNCTION master.order_completed(p_line_id text, p_work_order text) RETURNS boolean
LANGUAGE sql STABLE AS $$
  SELECT EXISTS (
    SELECT 1 FROM master.latest_dispatch_status(p_line_id, p_work_order) ds
    JOIN master.station st ON st.station_id = ds.station_id
    WHERE ds.status = 'CLOSED' AND st.operation_id = master.final_operation(p_line_id))
$$;

-- Órdenes que se movieron de verdad al reordenar: las que quedan fuera de la subsecuencia más larga que conserva su
-- orden relativo (LIS). Así, subir una orden al inicio registra solo esa, no todas las que se recorrieron.
-- p_old y p_new: las mismas órdenes, en el orden anterior y en el nuevo.
CREATE FUNCTION master.moved_items(p_old text[], p_new text[]) RETURNS text[]
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
  n      integer := coalesce(array_length(p_new, 1), 0);
  pos    integer[];
  len    integer[];
  prev   integer[];
  best   integer := 0;
  i      integer;
  j      integer;
  keep   text[] := '{}';
BEGIN
  IF n = 0 THEN
    RETURN '{}';
  END IF;
  FOR i IN 1..n LOOP
    pos[i] := array_position(p_old, p_new[i]);
    len[i] := 1;
    prev[i] := 0;
    FOR j IN 1..i - 1 LOOP
      IF pos[j] < pos[i] AND len[j] + 1 > len[i] THEN
        len[i] := len[j] + 1;
        prev[i] := j;
      END IF;
    END LOOP;
    IF best = 0 OR len[i] > len[best] THEN
      best := i;
    END IF;
  END LOOP;
  i := best;
  WHILE i > 0 LOOP
    keep := keep || p_new[i];
    i := prev[i];
  END LOOP;
  RETURN ARRAY(SELECT x FROM unnest(p_new) AS x WHERE NOT x = ANY (keep));
END;
$$;

-- Plan del día de una línea; lo crea en DRAFT si no existe. Bloquea la fila.
CREATE FUNCTION master.lock_plan(p_plan_date date, p_line_id text) RETURNS master.production_plan
LANGUAGE plpgsql AS $$
DECLARE
  p master.production_plan;
BEGIN
  IF p_plan_date IS NULL THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta la fecha del plan' USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM master.line WHERE line_id = p_line_id AND enabled) THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_LINE: la línea % no existe o está deshabilitada', p_line_id USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO master.production_plan (plan_date, line_id) VALUES (p_plan_date, p_line_id)
  ON CONFLICT (plan_date, line_id) DO NOTHING;
  SELECT * INTO p FROM master.production_plan WHERE plan_date = p_plan_date AND line_id = p_line_id FOR UPDATE;
  RETURN p;
END;
$$;

CREATE FUNCTION master.lock_plan_by_id(p_plan_id uuid) RETURNS master.production_plan
LANGUAGE plpgsql AS $$
DECLARE
  p master.production_plan;
BEGIN
  SELECT * INTO p FROM master.production_plan WHERE plan_id = p_plan_id FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_PLAN: el plan % no existe', p_plan_id USING ERRCODE = 'P0001';
  END IF;
  RETURN p;
END;
$$;

-- ─── Funciones de escritura (las llama Node-RED de Operations) ───────────────
-- Guarda el plan del día de una línea con la lista completa en el orden deseado (lo que deja el arrastrar y soltar).
-- p_orders: [{ "work_order", "part_number", "qty_planned", "priority"?, "due_date"?, "note"?, "carried_from"? }, ...]
-- En DRAFT reemplaza la lista. En RELEASED calcula las diferencias, sube la revisión y registra un evento por cambio
-- (ADD, REMOVE, REORDER, EDIT); una orden que ya abrió alguna estación no se puede quitar.
CREATE FUNCTION master.save_plan(
  p_plan_date  date,
  p_line_id    text,
  p_orders     jsonb,
  p_hostname   text,
  p_changed_by text DEFAULT NULL,
  p_note       text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  p         master.production_plan;
  v_new     jsonb := '[]'::jsonb;
  v_item    jsonb;
  v_seq     integer := 0;
  v_wo      text;
  v_old     master.plan_order;
  v_changes integer := 0;
  v_rev     integer;
  v_old_rank text[];
  v_new_rank text[];
  v_moved    text[];
BEGIN
  IF p_hostname IS NULL OR btrim(p_hostname) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el hostname' USING ERRCODE = 'P0001';
  END IF;
  IF p_orders IS NULL OR jsonb_typeof(p_orders) <> 'array' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la lista de órdenes debe ser un arreglo JSON' USING ERRCODE = 'P0001';
  END IF;

  -- Validar y normalizar la lista nueva (secuencia = posición, desde 1)
  FOR v_item IN SELECT value FROM jsonb_array_elements(p_orders) LOOP
    v_seq := v_seq + 1;
    v_wo := btrim(coalesce(v_item->>'work_order', ''));
    IF v_wo = '' OR btrim(coalesce(v_item->>'part_number', '')) = '' THEN
      RAISE EXCEPTION 'EPS_INVALID_INPUT: cada orden requiere work_order y part_number' USING ERRCODE = 'P0001';
    END IF;
    IF coalesce((v_item->>'qty_planned')::integer, 0) <= 0 THEN
      RAISE EXCEPTION 'EPS_INVALID_INPUT: la cantidad de la orden % debe ser mayor que cero', v_wo USING ERRCODE = 'P0001';
    END IF;
    IF coalesce(v_item->>'priority', 'NORMAL') NOT IN ('NORMAL', 'HIGH', 'URGENT') THEN
      RAISE EXCEPTION 'EPS_INVALID_INPUT: prioridad inválida en la orden %', v_wo USING ERRCODE = 'P0001';
    END IF;
    IF v_new @> jsonb_build_array(jsonb_build_object('work_order', v_wo)) THEN
      RAISE EXCEPTION 'EPS_DUPLICATE_ORDER: la orden % aparece dos veces en el plan', v_wo USING ERRCODE = 'P0001';
    END IF;
    v_new := v_new || jsonb_build_array(jsonb_build_object(
      'work_order', v_wo, 'part_number', btrim(v_item->>'part_number'), 'sequence', v_seq,
      'qty_planned', (v_item->>'qty_planned')::integer, 'priority', coalesce(v_item->>'priority', 'NORMAL'),
      'due_date', v_item->>'due_date', 'note', v_item->>'note', 'carried_from', v_item->>'carried_from'));
  END LOOP;

  p := master.lock_plan(p_plan_date, p_line_id);
  IF p.status = 'CLOSED' THEN
    RAISE EXCEPTION 'EPS_PLAN_CLOSED: el plan del % de la línea % ya está cerrado', p_plan_date, p_line_id
      USING ERRCODE = 'P0001';
  END IF;
  v_rev := p.revision + 1;

  -- Orden relativo anterior y nuevo de las órdenes que siguen en el plan (REORDER solo para las que se movieron,
  -- no las que se recorren por una alta, una baja u otra orden movida)
  SELECT coalesce(array_agg(o.work_order ORDER BY o.sequence), '{}') INTO v_old_rank
  FROM master.plan_order o
  WHERE o.plan_id = p.plan_id AND NOT o.removed AND v_new @> jsonb_build_array(jsonb_build_object('work_order', o.work_order));
  SELECT coalesce(array_agg(n->>'work_order' ORDER BY (n->>'sequence')::integer), '{}') INTO v_new_rank
  FROM jsonb_array_elements(v_new) n
  WHERE EXISTS (SELECT 1 FROM master.plan_order o WHERE o.plan_id = p.plan_id AND NOT o.removed AND o.work_order = n->>'work_order');

  v_moved := master.moved_items(v_old_rank, v_new_rank);

  -- Bajas
  FOR v_old IN SELECT * FROM master.plan_order o
               WHERE o.plan_id = p.plan_id AND NOT o.removed
                 AND NOT v_new @> jsonb_build_array(jsonb_build_object('work_order', o.work_order)) LOOP
    IF p.status = 'DRAFT' THEN
      DELETE FROM master.plan_order WHERE plan_id = p.plan_id AND work_order = v_old.work_order;
    ELSE
      IF master.order_started(p.line_id, v_old.work_order) THEN
        RAISE EXCEPTION 'EPS_ORDER_STARTED: la orden % ya se abrió en una estación; no se puede quitar', v_old.work_order
          USING ERRCODE = 'P0001';
      END IF;
      UPDATE master.plan_order SET removed = true WHERE plan_id = p.plan_id AND work_order = v_old.work_order;
      INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, work_order, note, hostname, changed_by)
      VALUES (p.plan_id, p.line_id, v_rev, 'REMOVE', v_old.work_order, p_note, p_hostname, p_changed_by);
      v_changes := v_changes + 1;
    END IF;
  END LOOP;

  -- Secuencias fuera de rango mientras se reescriben (índice único de secuencia)
  UPDATE master.plan_order SET sequence = -sequence - 1 WHERE plan_id = p.plan_id AND NOT removed;

  -- Altas, cambios y nueva secuencia
  FOR v_item IN SELECT value FROM jsonb_array_elements(v_new) LOOP
    v_wo := v_item->>'work_order';
    SELECT * INTO v_old FROM master.plan_order WHERE plan_id = p.plan_id AND work_order = v_wo;
    IF NOT FOUND OR v_old.removed THEN
      INSERT INTO master.plan_order (plan_id, work_order, part_number, sequence, qty_planned, priority, due_date, note, carried_from)
      VALUES (p.plan_id, v_wo, v_item->>'part_number', (v_item->>'sequence')::smallint, (v_item->>'qty_planned')::integer,
              v_item->>'priority', (v_item->>'due_date')::date, v_item->>'note', (v_item->>'carried_from')::uuid)
      ON CONFLICT (plan_id, work_order) DO UPDATE
        SET part_number = EXCLUDED.part_number, sequence = EXCLUDED.sequence, qty_planned = EXCLUDED.qty_planned,
            priority = EXCLUDED.priority, due_date = EXCLUDED.due_date, note = EXCLUDED.note,
            carried_from = EXCLUDED.carried_from, removed = false, moved_to = NULL;
      IF p.status = 'RELEASED' THEN
        INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, work_order, detail, note, hostname, changed_by)
        VALUES (p.plan_id, p.line_id, v_rev, 'ADD', v_wo, jsonb_build_object('to', (v_item->>'sequence')::integer),
                p_note, p_hostname, p_changed_by);
        v_changes := v_changes + 1;
      END IF;
    ELSE
      UPDATE master.plan_order
      SET sequence = (v_item->>'sequence')::smallint, part_number = v_item->>'part_number',
          qty_planned = (v_item->>'qty_planned')::integer, priority = v_item->>'priority',
          due_date = (v_item->>'due_date')::date, note = v_item->>'note'
      WHERE plan_id = p.plan_id AND work_order = v_wo;
      IF p.status = 'RELEASED' THEN
        IF v_wo = ANY (v_moved) THEN
          INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, work_order, detail, note, hostname, changed_by)
          VALUES (p.plan_id, p.line_id, v_rev, 'REORDER', v_wo,
                  jsonb_build_object('from', -v_old.sequence - 1, 'to', (v_item->>'sequence')::integer),
                  p_note, p_hostname, p_changed_by);
          v_changes := v_changes + 1;
        END IF;
        IF v_old.qty_planned <> (v_item->>'qty_planned')::integer OR v_old.priority <> v_item->>'priority'
           OR v_old.part_number <> v_item->>'part_number' OR v_old.note IS DISTINCT FROM v_item->>'note' THEN
          INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, work_order, detail, note, hostname, changed_by)
          VALUES (p.plan_id, p.line_id, v_rev, 'EDIT', v_wo, jsonb_strip_nulls(jsonb_build_object(
                    'qty_planned', CASE WHEN v_old.qty_planned <> (v_item->>'qty_planned')::integer
                                        THEN jsonb_build_array(v_old.qty_planned, (v_item->>'qty_planned')::integer) END,
                    'priority', CASE WHEN v_old.priority <> v_item->>'priority'
                                     THEN jsonb_build_array(v_old.priority, v_item->>'priority') END)),
                  p_note, p_hostname, p_changed_by);
          v_changes := v_changes + 1;
        END IF;
      END IF;
    END IF;
  END LOOP;

  IF p.status = 'RELEASED' AND v_changes > 0 THEN
    UPDATE master.production_plan SET revision = v_rev WHERE plan_id = p.plan_id;
  END IF;
  IF p_note IS NOT NULL AND p.status = 'DRAFT' THEN
    UPDATE master.production_plan SET note = p_note WHERE plan_id = p.plan_id;
  END IF;

  RETURN master.plan_json(p.plan_id) || jsonb_build_object('changes', v_changes);
END;
$$;

-- Libera el plan: llega a las estaciones de la línea
CREATE FUNCTION master.release_plan(
  p_plan_id    uuid,
  p_hostname   text,
  p_changed_by text DEFAULT NULL,
  p_note       text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  p master.production_plan;
BEGIN
  IF p_hostname IS NULL OR btrim(p_hostname) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el hostname' USING ERRCODE = 'P0001';
  END IF;
  p := master.lock_plan_by_id(p_plan_id);
  IF p.status <> 'DRAFT' THEN
    RAISE EXCEPTION 'EPS_PLAN_NOT_DRAFT: el plan ya está %', p.status USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM master.plan_order WHERE plan_id = p.plan_id AND NOT removed) THEN
    RAISE EXCEPTION 'EPS_PLAN_EMPTY: el plan no tiene órdenes' USING ERRCODE = 'P0001';
  END IF;

  UPDATE master.production_plan SET status = 'RELEASED', released_at = now(), revision = p.revision + 1
  WHERE plan_id = p.plan_id;
  INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, note, hostname, changed_by)
  VALUES (p.plan_id, p.line_id, p.revision + 1, 'RELEASE', p_note, p_hostname, p_changed_by);

  RETURN master.plan_json(p.plan_id);
END;
$$;

-- Mueve una orden no iniciada a otra línea (caso especial; nota obligatoria). Queda al final del plan del mismo día
-- de la línea destino (se crea en DRAFT si no existe).
CREATE FUNCTION master.move_plan_order(
  p_plan_id    uuid,
  p_work_order text,
  p_to_line    text,
  p_note       text,
  p_hostname   text,
  p_changed_by text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  p     master.production_plan;
  t     master.production_plan;
  o     master.plan_order;
  v_seq integer;
BEGIN
  IF p_hostname IS NULL OR btrim(p_hostname) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el hostname' USING ERRCODE = 'P0001';
  END IF;
  IF p_note IS NULL OR btrim(p_note) = '' THEN
    RAISE EXCEPTION 'EPS_NOTE_REQUIRED: mover una orden a otra línea requiere una nota' USING ERRCODE = 'P0001';
  END IF;
  p := master.lock_plan_by_id(p_plan_id);
  IF p.status = 'CLOSED' THEN
    RAISE EXCEPTION 'EPS_PLAN_CLOSED: el plan ya está cerrado' USING ERRCODE = 'P0001';
  END IF;
  IF p_to_line = p.line_id THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la línea destino es la misma' USING ERRCODE = 'P0001';
  END IF;
  SELECT * INTO o FROM master.plan_order WHERE plan_id = p.plan_id AND work_order = p_work_order AND NOT removed;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_ORDER: la orden % no está en el plan', p_work_order USING ERRCODE = 'P0001';
  END IF;
  IF master.order_started(p.line_id, p_work_order) THEN
    RAISE EXCEPTION 'EPS_ORDER_STARTED: la orden % ya se abrió en una estación; no se puede mover', p_work_order
      USING ERRCODE = 'P0001';
  END IF;

  t := master.lock_plan(p.plan_date, p_to_line);
  IF t.status = 'CLOSED' THEN
    RAISE EXCEPTION 'EPS_PLAN_CLOSED: el plan destino ya está cerrado' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM master.plan_order WHERE plan_id = t.plan_id AND work_order = p_work_order AND NOT removed) THEN
    RAISE EXCEPTION 'EPS_DUPLICATE_ORDER: la orden % ya está en el plan destino', p_work_order USING ERRCODE = 'P0001';
  END IF;
  SELECT coalesce(max(sequence), 0) + 1 INTO v_seq FROM master.plan_order WHERE plan_id = t.plan_id AND NOT removed;

  UPDATE master.plan_order SET removed = true, moved_to = p_to_line WHERE plan_id = p.plan_id AND work_order = p_work_order;
  INSERT INTO master.plan_order (plan_id, work_order, part_number, sequence, qty_planned, priority, due_date, note, carried_from)
  VALUES (t.plan_id, o.work_order, o.part_number, v_seq, o.qty_planned, o.priority, o.due_date, o.note, o.carried_from)
  ON CONFLICT (plan_id, work_order) DO UPDATE
    SET sequence = EXCLUDED.sequence, removed = false, moved_to = NULL, qty_planned = EXCLUDED.qty_planned,
        priority = EXCLUDED.priority;

  IF p.status = 'RELEASED' THEN
    UPDATE master.production_plan SET revision = p.revision + 1 WHERE plan_id = p.plan_id;
    INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, work_order, detail, note, hostname, changed_by)
    VALUES (p.plan_id, p.line_id, p.revision + 1, 'MOVE_LINE', p_work_order, jsonb_build_object('to_line', p_to_line),
            p_note, p_hostname, p_changed_by);
  END IF;
  IF t.status = 'RELEASED' THEN
    UPDATE master.production_plan SET revision = t.revision + 1 WHERE plan_id = t.plan_id;
    INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, work_order, detail, note, hostname, changed_by)
    VALUES (t.plan_id, t.line_id, t.revision + 1, 'ADD', p_work_order,
            jsonb_build_object('to', v_seq, 'from_line', p.line_id), p_note, p_hostname, p_changed_by);
  END IF;

  RETURN jsonb_build_object('source', master.plan_json(p.plan_id), 'target', master.plan_json(t.plan_id));
END;
$$;

-- Cierra el plan del día. Las órdenes no completadas quedan como arrastre (evento CARRY_OVER) para el día siguiente.
CREATE FUNCTION master.close_plan(
  p_plan_id    uuid,
  p_hostname   text,
  p_changed_by text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  p         master.production_plan;
  v_carried text[];
BEGIN
  IF p_hostname IS NULL OR btrim(p_hostname) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el hostname' USING ERRCODE = 'P0001';
  END IF;
  p := master.lock_plan_by_id(p_plan_id);
  IF p.status <> 'RELEASED' THEN
    RAISE EXCEPTION 'EPS_PLAN_NOT_RELEASED: solo se cierra un plan liberado (está %)', p.status USING ERRCODE = 'P0001';
  END IF;

  SELECT coalesce(array_agg(o.work_order ORDER BY o.sequence), '{}') INTO v_carried
  FROM master.plan_order o
  WHERE o.plan_id = p.plan_id AND NOT o.removed AND NOT master.order_completed(p.line_id, o.work_order);

  UPDATE master.production_plan SET status = 'CLOSED', closed_at = now(), revision = p.revision + 1
  WHERE plan_id = p.plan_id;
  INSERT INTO event.plan_change (plan_id, line_id, revision, change_type, work_order, hostname, changed_by)
  SELECT p.plan_id, p.line_id, p.revision + 1, 'CARRY_OVER', wo, p_hostname, p_changed_by FROM unnest(v_carried) AS wo;

  RETURN master.plan_json(p.plan_id) || jsonb_build_object('carried_over', to_jsonb(v_carried));
END;
$$;

-- Agrega al plan de otro día (misma línea) las órdenes arrastradas de un plan cerrado, al inicio y como URGENT.
-- p_work_orders NULL = todas las no completadas. Las que ya están en el plan destino no se duplican.
CREATE FUNCTION master.carry_over(
  p_from_plan   uuid,
  p_to_date     date,
  p_hostname    text,
  p_changed_by  text DEFAULT NULL,
  p_work_orders text[] DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  f      master.production_plan;
  t      master.production_plan;
  v_list jsonb;
BEGIN
  SELECT * INTO f FROM master.production_plan WHERE plan_id = p_from_plan;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_PLAN: el plan % no existe', p_from_plan USING ERRCODE = 'P0001';
  END IF;
  IF f.status <> 'CLOSED' THEN
    RAISE EXCEPTION 'EPS_PLAN_NOT_CLOSED: primero se cierra el plan de origen' USING ERRCODE = 'P0001';
  END IF;
  t := master.lock_plan(p_to_date, f.line_id);
  IF t.plan_id = f.plan_id THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: el plan destino es el mismo' USING ERRCODE = 'P0001';
  END IF;

  -- Arrastradas primero (en su secuencia original), luego el plan destino tal como estaba
  SELECT coalesce(jsonb_agg(x.item ORDER BY x.grp, x.seq), '[]'::jsonb) INTO v_list FROM (
    SELECT 0 AS grp, o.sequence AS seq, jsonb_build_object(
      'work_order', o.work_order, 'part_number', o.part_number, 'qty_planned', o.qty_planned, 'priority', 'URGENT',
      'due_date', o.due_date, 'note', o.note, 'carried_from', f.plan_id) AS item
    FROM master.plan_order o
    WHERE o.plan_id = f.plan_id AND NOT o.removed
      AND (p_work_orders IS NULL OR o.work_order = ANY (p_work_orders))
      AND NOT master.order_completed(f.line_id, o.work_order)
      AND NOT EXISTS (SELECT 1 FROM master.plan_order d WHERE d.plan_id = t.plan_id AND d.work_order = o.work_order AND NOT d.removed)
    UNION ALL
    SELECT 1, o.sequence, jsonb_build_object(
      'work_order', o.work_order, 'part_number', o.part_number, 'qty_planned', o.qty_planned, 'priority', o.priority,
      'due_date', o.due_date, 'note', o.note, 'carried_from', o.carried_from)
    FROM master.plan_order o WHERE o.plan_id = t.plan_id AND NOT o.removed
  ) AS x;

  RETURN master.save_plan(p_to_date, f.line_id, v_list, p_hostname, p_changed_by, NULL);
END;
$$;

-- Reajuste de la secuencia por reglas: reservado (el algoritmo se define después, docs/04 §3). Hoy devuelve la
-- secuencia actual sin cambios, con la misma forma que recibirá save_plan.
CREATE FUNCTION master.suggest_sequence(p_plan_id uuid) RETURNS jsonb
LANGUAGE sql STABLE AS $$
  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'work_order', o.work_order, 'part_number', o.part_number, 'qty_planned', o.qty_planned, 'priority', o.priority,
    'due_date', o.due_date, 'note', o.note, 'carried_from', o.carried_from) ORDER BY o.sequence), '[]'::jsonb)
  FROM master.plan_order o WHERE o.plan_id = p_plan_id AND NOT o.removed
$$;

-- Recibe en Operations los eventos de despacho que suben las estaciones. Idempotente (event_id + ts).
-- p_status / p_progress: arreglos de filas en snake_case con las columnas de cada tabla.
CREATE FUNCTION master.ingest_dispatch_events(p_status jsonb DEFAULT '[]', p_progress jsonb DEFAULT '[]')
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_status   integer;
  v_progress integer;
BEGIN
  INSERT INTO event.dispatch_status
  SELECT * FROM jsonb_populate_recordset(NULL::event.dispatch_status, coalesce(p_status, '[]'))
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS v_status = ROW_COUNT;
  INSERT INTO event.dispatch_progress
  SELECT * FROM jsonb_populate_recordset(NULL::event.dispatch_progress, coalesce(p_progress, '[]'))
  ON CONFLICT DO NOTHING;
  GET DIAGNOSTICS v_progress = ROW_COUNT;
  RETURN jsonb_build_object('status_inserted', v_status, 'progress_inserted', v_progress);
END;
$$;

-- ─── Vistas ──────────────────────────────────────────────────────────────────
-- Avance de cada orden del plan en cada estación de la línea (matriz orden × estación de Scheduling).
-- order_status: COMPLETED (empaque final la cerró), CARRIED_OVER (plan cerrado sin completarla), IN_PROGRESS
-- (alguna estación la abrió) o PENDING. delivery: contra la fecha compromiso del ERP.
CREATE VIEW master.v_plan_progress AS
SELECT
  p.plan_id, p.plan_date, p.line_id, p.status AS plan_status, p.revision,
  o.work_order, o.part_number, o.sequence, o.qty_planned, o.priority, o.due_date, o.carried_from, o.note,
  CASE
    WHEN master.order_completed(p.line_id, o.work_order) THEN 'COMPLETED'
    WHEN p.status = 'CLOSED' THEN 'CARRIED_OVER'
    WHEN master.order_started(p.line_id, o.work_order) THEN 'IN_PROGRESS'
    ELSE 'PENDING'
  END AS order_status,
  CASE
    WHEN o.due_date IS NULL THEN NULL
    WHEN master.order_completed(p.line_id, o.work_order) THEN 'ON_TIME'
    WHEN o.due_date < current_date THEN 'PAST_DUE'
    WHEN o.due_date = current_date THEN 'AT_RISK'
    ELSE 'ON_TIME'
  END AS delivery,
  (SELECT coalesce(jsonb_agg(jsonb_build_object(
      'station_id', st.station_id, 'station_name', st.name, 'operation_id', st.operation_id,
      'is_final', st.operation_id = master.final_operation(p.line_id),
      'status', ds.status, 'off_plan', ds.off_plan, 'count_mismatch', coalesce(ds.count_mismatch, false),
      'qty_good', coalesce(ds.qty_good, pr.qty_good), 'qty_scrap', coalesce(ds.qty_scrap, pr.qty_scrap),
      'updated_at', greatest(ds.ts, pr.ts))
    ORDER BY lo.sequence NULLS LAST, st.station_id), '[]'::jsonb)
   FROM master.station st
   JOIN master.cell c ON c.cell_id = st.cell_id AND c.line_id = p.line_id
   LEFT JOIN master.line_operation lo ON lo.line_id = p.line_id AND lo.operation_id = st.operation_id
   LEFT JOIN LATERAL (
     SELECT * FROM event.dispatch_status d
     WHERE d.station_id = st.station_id AND d.work_order = o.work_order ORDER BY d.ts DESC, d.recorded_at DESC LIMIT 1) ds ON true
   LEFT JOIN LATERAL (
     SELECT * FROM event.dispatch_progress g
     WHERE g.station_id = st.station_id AND g.work_order = o.work_order ORDER BY g.ts DESC, g.recorded_at DESC LIMIT 1) pr ON true
   WHERE st.enabled) AS stations
FROM master.production_plan p
JOIN master.plan_order o ON o.plan_id = p.plan_id AND NOT o.removed;

-- migrate:down
DROP VIEW master.v_plan_progress;
DROP FUNCTION master.ingest_dispatch_events(jsonb, jsonb);
DROP FUNCTION master.suggest_sequence(uuid);
DROP FUNCTION master.carry_over(uuid, date, text, text, text[]);
DROP FUNCTION master.close_plan(uuid, text, text);
DROP FUNCTION master.move_plan_order(uuid, text, text, text, text, text);
DROP FUNCTION master.release_plan(uuid, text, text, text);
DROP FUNCTION master.save_plan(date, text, jsonb, text, text, text);
DROP FUNCTION master.lock_plan_by_id(uuid);
DROP FUNCTION master.lock_plan(date, text);
DROP FUNCTION master.moved_items(text[], text[]);
DROP FUNCTION master.order_completed(text, text);
DROP FUNCTION master.order_started(text, text);
DROP FUNCTION master.latest_dispatch_status(text, text);
DROP FUNCTION master.plan_json(uuid);
DROP TABLE event.dispatch_progress;
DROP TABLE event.dispatch_status;
DROP TABLE event.plan_change;
DROP TABLE master.plan_order;
DROP TABLE master.production_plan;
