-- migrate:up
-- Catálogo para Production Scheduling / Dispatch (docs/04 §4): operación de empaque final por línea, tolerancia del
-- aviso de discrepancia de piezas y planner codes del ERP (código de planeación → línea).

-- La estación de esta operación es la que completa la orden; una por línea. Sin marca, se usa la operación con la
-- secuencia más alta (master.final_operation).
ALTER TABLE master.line_operation ADD COLUMN final_operation boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX line_operation_final_idx ON master.line_operation (line_id) WHERE final_operation;

-- Diferencia aceptada entre piezas reportadas por el operador y contadas por Andon, en % de lo contado
ALTER TABLE master.line ADD COLUMN count_tolerance_pct numeric(5,2) NOT NULL DEFAULT 2.0
  CHECK (count_tolerance_pct >= 0 AND count_tolerance_pct <= 100);

-- Planner code del ERP → línea (una línea puede tener varios códigos)
CREATE TABLE master.planner_code (
  planner_code text PRIMARY KEY CHECK (btrim(planner_code) <> ''),
  line_id      text NOT NULL REFERENCES master.line,
  version      integer NOT NULL DEFAULT 1,
  updated_at   timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX planner_code_line_id_idx ON master.planner_code (line_id);

CREATE TRIGGER planner_code_touch BEFORE UPDATE ON master.planner_code
  FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- Operación que completa la orden en una línea: la marcada como final o, si no hay, la de secuencia más alta.
-- NULL si la línea no tiene ninguna de las dos: ninguna orden se da por completada sola.
CREATE FUNCTION master.final_operation(p_line_id text) RETURNS text
LANGUAGE sql STABLE AS $$
  SELECT operation_id FROM master.line_operation
  WHERE line_id = p_line_id AND (final_operation OR sequence IS NOT NULL)
  ORDER BY final_operation DESC, sequence DESC NULLS LAST
  LIMIT 1
$$;

-- migrate:down
DROP FUNCTION master.final_operation(text);
DROP TABLE master.planner_code;
ALTER TABLE master.line DROP COLUMN count_tolerance_pct;
DROP INDEX master.line_operation_final_idx;
ALTER TABLE master.line_operation DROP COLUMN final_operation;
