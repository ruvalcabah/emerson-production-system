# 02 · Esquema de base de datos (PROPUESTA — no implementar hasta aprobación)

La semántica la definen los flujos. Esto es un punto de partida para discutir; nada de esto se escribe como
migración hasta que lo apruebes (Fase 2). En la Fase 1 solo se crea la migración que habilita la extensión.

## 1. Roles

| Rol | Tipo | Uso |
|---|---|---|
| `POSTGRES_USER` (superusuario) | LOGIN | dbmate, `pg_dump`, administración. Nunca lo usa Node-RED. |
| `app_owner` | NOLOGIN | Dueño del esquema `app`, tablas y funciones. |
| `nodered_app` | LOGIN (contraseña por `db-roles`) | Node-RED. `NOSUPERUSER NOCREATEDB NOCREATEROLE`, sin DDL. |

**Propuesta de privilegios (opción A, recomendada):** `nodered_app` tiene `USAGE` en `app`, `SELECT` en las tablas y
`EXECUTE` en las funciones. **Toda escritura pasa por funciones** `SECURITY DEFINER` (dueño `app_owner`,
`SET search_path = app, pg_temp`). Ventaja: un flujo no puede dejar el estado a medias ni saltarse una regla.
Costo: cada caso de escritura nuevo requiere una función/migración.

Opción B: además `INSERT` directo en `scan_event` para eventos simples. Más flexible, menos garantías.

## 2. Tablas

```sql
-- Catálogo de estaciones
CREATE TABLE app.station (
  station_id   text PRIMARY KEY,              -- p. ej. 'EPX-01'
  name         text NOT NULL,
  line         text,
  enabled      boolean NOT NULL DEFAULT true,
  created_at   timestamptz NOT NULL DEFAULT now(),
  updated_at   timestamptz NOT NULL DEFAULT now()
);

-- BOM usado en una verificación (inmutable una vez creado)
CREATE TABLE app.bom_snapshot (
  bom_snapshot_id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  work_order      text NOT NULL,
  end_item        text NOT NULL,
  content_hash    text NOT NULL,              -- sha256 de las líneas normalizadas (dedupe)
  line_count      integer NOT NULL,
  fetched_at      timestamptz NOT NULL DEFAULT now(),
  source          text NOT NULL DEFAULT 'mssql',
  UNIQUE (work_order, content_hash)           -- misma WO + mismo BOM ⇒ se reutiliza
);

CREATE TABLE app.bom_snapshot_line (
  bom_snapshot_id bigint NOT NULL REFERENCES app.bom_snapshot ON DELETE CASCADE,
  line_no         integer NOT NULL,
  bom_level       smallint NOT NULL,
  parent_item     text NOT NULL,
  component_item  text NOT NULL,
  qty_per         numeric(18,6),
  uom             text,
  attrs           jsonb,                      -- columnas extra del ERP sin fijar aún
  PRIMARY KEY (bom_snapshot_id, line_no)
);
CREATE INDEX ON app.bom_snapshot_line (bom_snapshot_id, component_item);

-- Estado actual por estación (una fila por estación; upsert)
CREATE TABLE app.station_session (
  station_id      text PRIMARY KEY REFERENCES app.station,
  state           text NOT NULL CHECK (state IN ('IDLE','WO_ACTIVE')),   -- a definir por los flujos
  work_order      text,
  end_item        text,
  bom_snapshot_id bigint REFERENCES app.bom_snapshot,
  started_at      timestamptz,
  updated_at      timestamptz NOT NULL DEFAULT now(),
  CHECK (state = 'IDLE' OR (work_order IS NOT NULL AND bom_snapshot_id IS NOT NULL))
);

-- Eventos de escaneo, incluidos rechazos (hypertable)
CREATE TABLE app.scan_event (
  ts              timestamptz NOT NULL DEFAULT now(),
  event_id        uuid NOT NULL DEFAULT gen_random_uuid(),
  station_id      text NOT NULL REFERENCES app.station,
  step            text NOT NULL CHECK (step IN ('WORK_ORDER','MATERIAL')),
  raw_payload     text NOT NULL,              -- lectura tal cual llegó del escáner
  scanned_value   text,                       -- valor ya parseado
  work_order      text,
  bom_snapshot_id bigint REFERENCES app.bom_snapshot,
  result          text NOT NULL CHECK (result IN ('ACCEPTED','REJECTED','ERROR')),
  reason_code     text,                       -- p. ej. 'WO_NOT_FOUND','PART_NOT_IN_BOM','NO_ACTIVE_WO'
  detail          jsonb,
  PRIMARY KEY (event_id, ts)                  -- la clave única debe incluir la columna de partición
);
SELECT create_hypertable('app.scan_event', by_range('ts', INTERVAL '7 days'));
CREATE INDEX ON app.scan_event (station_id, ts DESC);
CREATE INDEX ON app.scan_event (work_order, ts DESC);
```

Notas:
- `scan_event` → `bom_snapshot`: FK desde hypertable hacia tabla normal está soportado. No hay FK hacia la hypertable.
- Chunk de 7 días: volumen esperado bajo (escaneos manuales); se ajusta si cambia.
- `event_id` uuid lo puede generar el flujo para idempotencia ante reintentos (opcional).

## 3. Funciones PL/pgSQL (una llamada = una transacción)

| Función | Efecto atómico | Devuelve |
|---|---|---|
| `app.start_work_order(p_station, p_work_order, p_end_item, p_bom jsonb, p_raw text)` | Inserta/reutiliza `bom_snapshot` (+ líneas) por hash, upsert de `station_session` a `WO_ACTIVE`, inserta `scan_event` ACCEPTED. | `jsonb` con `bom_snapshot_id`, `line_count`. |
| `app.record_scan_rejection(p_station, p_step, p_raw, p_reason, p_detail jsonb)` | Inserta `scan_event` REJECTED/ERROR con la WO/snapshot activos si existen. | `event_id` |
| `app.verify_material(p_station, p_part_number, p_raw)` *(Paso 2, futuro)* | Lee la sesión activa, busca el componente en el snapshot, inserta evento ACCEPTED/REJECTED. | `jsonb` con resultado y motivo. |
| `app.end_session(p_station, p_reason)` | Pasa la estación a `IDLE`, inserta evento. | `void` |

Pregunta de diseño para ti: ¿la regla de verificación del Paso 2 vive en el flujo (la función solo registra) o en la BD
(`verify_material` decide)? Recomiendo **en la BD**: garantiza que se compara contra el mismo snapshot que quedó registrado.

## 4. Retención y compresión

**Diferido (decisión del 2026-11-27):** se define más adelante y se agrega como una migración nueva cuando se decida.
No hay políticas en la Fase 2. Sin política, `scan_event` crece sin límite (volumen bajo esperado).

## 5. Migraciones previstas

| Fase | Archivo | Contenido |
|---|---|---|
| 1 | `..._enable_timescaledb.sql` | `CREATE EXTENSION IF NOT EXISTS timescaledb;` |
| 2 | `..._roles_and_schema.sql` | `app_owner`, `nodered_app` (NOLOGIN), esquema `app`, `GRANT`/`ALTER DEFAULT PRIVILEGES` |
| 2 | `..._core_tables.sql` | Tablas aprobadas + hypertable + índices |
| 2 | `..._session_functions.sql` | Funciones aprobadas + `GRANT EXECUTE` |
| Futuro | `..._scan_event_policies.sql` | Compresión/retención, cuando se definan |

Cada migración con `-- migrate:up` y `-- migrate:down`.
