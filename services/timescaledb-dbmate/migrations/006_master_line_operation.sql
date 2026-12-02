-- migrate:up
-- Operaciones que tiene cada línea (docs/Operations Mapping.xlsx). Sirve para ofrecer y validar la estación
-- en el despliegue (área → línea → operación) y para la visualización del site.
CREATE TABLE master.line_operation (
  line_id       text NOT NULL REFERENCES master.line ON DELETE CASCADE,
  operation_id  text NOT NULL REFERENCES master.operation,
  sequence      smallint,                       -- orden en el proceso de la línea (opcional)
  version       integer NOT NULL DEFAULT 1,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (line_id, operation_id)
);
-- "¿Qué líneas tienen esta operación?"
CREATE INDEX line_operation_operation_id_idx ON master.line_operation (operation_id);

CREATE TRIGGER line_operation_touch BEFORE UPDATE ON master.line_operation
  FOR EACH ROW EXECUTE FUNCTION master.touch_row();

-- migrate:down
DROP TABLE master.line_operation;
