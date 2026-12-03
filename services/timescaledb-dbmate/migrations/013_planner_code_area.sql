-- migrate:up
-- Planner codes reales del ERP (docs/04 §8.2): cada código pertenece a un área (asignada por el usuario) y trae una
-- descripción de familia/producto; la línea es opcional (solo cuando se conoce). Scheduling ofrece en una línea las
-- órdenes de los códigos asignados a ella.
ALTER TABLE master.planner_code
  ADD COLUMN description text,
  ADD COLUMN area_id     text REFERENCES master.area,
  ALTER COLUMN line_id DROP NOT NULL;

-- Si hay línea, debe ser del área del código
CREATE FUNCTION master.planner_code_check() RETURNS trigger
LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.line_id IS NOT NULL AND NEW.area_id IS NOT NULL
     AND NOT EXISTS (SELECT 1 FROM master.line WHERE line_id = NEW.line_id AND area_id = NEW.area_id) THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: la línea % no es del área %', NEW.line_id, NEW.area_id USING ERRCODE = 'P0001';
  END IF;
  RETURN NEW;
END;
$$;
CREATE TRIGGER planner_code_check BEFORE INSERT OR UPDATE ON master.planner_code
  FOR EACH ROW EXECUTE FUNCTION master.planner_code_check();

CREATE INDEX planner_code_area_id_idx ON master.planner_code (area_id);

-- migrate:down
DROP INDEX master.planner_code_area_id_idx;
DROP TRIGGER planner_code_check ON master.planner_code;
DROP FUNCTION master.planner_code_check();
DELETE FROM master.planner_code WHERE line_id IS NULL;
ALTER TABLE master.planner_code
  ALTER COLUMN line_id SET NOT NULL,
  DROP COLUMN area_id,
  DROP COLUMN description;
