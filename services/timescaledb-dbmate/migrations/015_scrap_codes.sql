-- migrate:up
-- Códigos de scrap según la instrucción ICC-8.7-03 (docs/06): catálogo de códigos por área del procedimiento, área /
-- letra de línea por línea de EPS, categorías sugeridas y operación de Oracle por operación de la estación, y los
-- campos de la tarjeta azul en event.scrap. Los datos (códigos, letras) se cargan con el catálogo cifrado.

CREATE TABLE master.scrap_code (
  catalog     text NOT NULL CHECK (catalog IN ('AM', 'FABRICATION', 'VALVES', 'COILS', 'TESCOM_ASSY', 'TESCOM_FAB')),
  code        text NOT NULL CHECK (btrim(code) <> ''),     -- '34', 'SL12', 'HT3'
  description text NOT NULL,                               -- tal como el procedimiento
  category    text,                                        -- 'ASSEMBLY', 'MOLDING', 'FINALS', 'ADDITIONAL', 'SLEEVES'…
  sort        integer NOT NULL DEFAULT 0,
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (catalog, code)
);
CREATE TRIGGER scrap_code_touch BEFORE UPDATE ON master.scrap_code FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- Por línea de EPS: código de área de Oracle, catálogo de códigos y letra de línea (Válvulas, Coils y RHNG)
CREATE TABLE master.scrap_line (
  line_id     text PRIMARY KEY REFERENCES master.line,
  area_code   text NOT NULL CHECK (area_code IN ('AMT', 'CO', 'NU', 'FAAS', 'EN', 'ACT', 'TESA', 'TESF')),
  catalog     text NOT NULL CHECK (catalog IN ('AM', 'FABRICATION', 'VALVES', 'COILS', 'TESCOM_ASSY', 'TESCOM_FAB')),
  line_letter text CHECK (line_letter ~ '^[A-Z]$'),
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER scrap_line_touch BEFORE UPDATE ON master.scrap_line FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- Por operación: categorías de código que se ofrecen primero y operación de Oracle para la baja (Coils: 30 / 200)
ALTER TABLE master.operation
  ADD COLUMN scrap_categories       text[] NOT NULL DEFAULT '{}',
  ADD COLUMN oracle_scrap_operation integer;

-- Campos de la tarjeta azul (reason_code queda para compatibilidad)
ALTER TABLE event.scrap
  ADD COLUMN scrap_catalog    text,
  ADD COLUMN scrap_code       text,             -- código de falla (tablas del procedimiento)
  ADD COLUMN cause_code       text,             -- código de causa de la tarjeta (sin catálogo en el procedimiento)
  ADD COLUMN area_code        text,
  ADD COLUMN line_letter      text,
  ADD COLUMN card_folio       text,             -- folio de la tarjeta azul
  ADD COLUMN oracle_reference text;             -- <área><folio>-<código>[-<línea>]

-- Contexto de scrap de la estación: catálogo, área, letra, categorías sugeridas, operación de Oracle y códigos
CREATE FUNCTION local.station_scrap_context(p_station text) RETURNS jsonb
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

-- Referencia de Oracle: <área><folio>-<código>[-<letra>] (sin folio: sin referencia)
CREATE FUNCTION local.scrap_oracle_reference(p_area text, p_folio text, p_code text, p_letter text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN nullif(btrim(p_folio), '') IS NULL OR p_area IS NULL OR p_code IS NULL THEN NULL
              ELSE p_area || btrim(p_folio) || '-' || p_code || coalesce('-' || p_letter, '') END
$$;

DROP FUNCTION local.record_scrap(text, text, integer, text, text, uuid, timestamptz);
CREATE FUNCTION local.record_scrap(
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

-- migrate:down
DROP FUNCTION local.record_scrap(text, text, integer, text, text, uuid, timestamptz, text, text, text);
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
DROP FUNCTION local.scrap_oracle_reference(text, text, text, text);
DROP FUNCTION local.station_scrap_context(text);
ALTER TABLE event.scrap
  DROP COLUMN oracle_reference, DROP COLUMN card_folio, DROP COLUMN line_letter, DROP COLUMN area_code,
  DROP COLUMN cause_code, DROP COLUMN scrap_code, DROP COLUMN scrap_catalog;
ALTER TABLE master.operation DROP COLUMN oracle_scrap_operation, DROP COLUMN scrap_categories;
DROP TABLE master.scrap_line;
DROP TABLE master.scrap_code;
