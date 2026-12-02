-- migrate:up
-- Componentes relevantes del BOM por número de parte final (docs/02 §9): el visor de BOM consolidado solo muestra
-- estos componentes. Datos maestros: los edita el admin; la base central los distribuirá a las estaciones.
-- Por ahora coincidencia exacta del número de parte del componente; las familias irán en una tabla de reglas aparte.
CREATE TABLE master.bom_watch (
  end_item        text NOT NULL CHECK (btrim(end_item) <> ''),        -- número de parte final (lo que produce la orden)
  component_item  text NOT NULL CHECK (btrim(component_item) <> ''),  -- componente a mostrar
  label           text,                                               -- nombre corto para el operador (opcional)
  sequence        smallint NOT NULL DEFAULT 0,                        -- orden en el visor
  version         integer NOT NULL DEFAULT 1,
  updated_at      timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (end_item, component_item)
);

CREATE TRIGGER bom_watch_touch BEFORE UPDATE ON master.bom_watch FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- Reemplaza la lista completa de un número de parte final en una transacción.
-- p_items: arreglo JSON [{ "componentItem": "...", "label": "..." }, ...] en el orden del visor; [] la vacía.
-- Devuelve la lista guardada.
CREATE FUNCTION master.set_bom_watch(p_end_item text, p_items jsonb) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_count integer;
BEGIN
  IF p_end_item IS NULL OR btrim(p_end_item) = '' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el número de parte final' USING ERRCODE = 'P0001';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array' THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la lista de componentes debe ser un arreglo JSON' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) AS i(item)
             WHERE jsonb_typeof(i.item) <> 'object' OR btrim(coalesce(i.item->>'componentItem', '')) = '') THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: cada componente requiere componentItem' USING ERRCODE = 'P0001';
  END IF;
  SELECT count(DISTINCT btrim(i.item->>'componentItem')) INTO v_count FROM jsonb_array_elements(p_items) AS i(item);
  IF v_count <> jsonb_array_length(p_items) THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: hay componentes repetidos en la lista' USING ERRCODE = 'P0001';
  END IF;

  -- Quita los que ya no están; inserta o actualiza el resto (solo cambia version/updated_at si algo cambió)
  DELETE FROM master.bom_watch w
  WHERE w.end_item = p_end_item
    AND w.component_item NOT IN (SELECT btrim(i.item->>'componentItem') FROM jsonb_array_elements(p_items) AS i(item));

  INSERT INTO master.bom_watch (end_item, component_item, label, sequence)
  SELECT p_end_item, btrim(i.item->>'componentItem'), nullif(btrim(i.item->>'label'), ''), (i.ord - 1)::smallint
  FROM jsonb_array_elements(p_items) WITH ORDINALITY AS i(item, ord)
  ON CONFLICT (end_item, component_item) DO UPDATE
    SET label = EXCLUDED.label, sequence = EXCLUDED.sequence
    WHERE (master.bom_watch.label, master.bom_watch.sequence) IS DISTINCT FROM (EXCLUDED.label, EXCLUDED.sequence);

  RETURN coalesce((
    SELECT jsonb_agg(jsonb_build_object('componentItem', component_item, 'label', label) ORDER BY sequence, component_item)
    FROM master.bom_watch WHERE end_item = p_end_item), '[]'::jsonb);
END;
$$;

-- migrate:down
DROP FUNCTION master.set_bom_watch(text, jsonb);
DROP TABLE master.bom_watch;
