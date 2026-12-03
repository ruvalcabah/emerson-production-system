# 02 · Esquema de base de datos — Fase 2 (APROBADO el 2026-12-01)

Revisión del 2026-12-01. Reemplaza la propuesta anterior (centrada en Pokayoke). Aprobado con las decisiones de la
sección 8; implementado en las migraciones 002–005. La semántica de captura la definen los flujos; la base garantiza
consistencia.

## 0. Alcance

| En la Fase 2 | Diferido (con su propia propuesta) |
|---|---|
| Catálogo de planta (área, línea, celda, operación, estación) | Módulo de administración (altas y cambios desde la app) |
| Turnos base (solo lectura en esta fase) | Extensión de turnos desde *Coils/Operations/Shifts Management* |
| Moldes, cavidades y montajes | Andon de moldes (*Coils/Operations/Mold Inventory Control*) |
| **BOM**: consulta vía Node-RED; copia solo al activar una orden | Pokayoke (escaneo, interlock con el PLC) |
| **Andon de producción**: orden activa, ciclos del PLC, scrap capturado | Visualización del site con TresJS, reportes PDF |
| Bitácora de arranque por estación (hostname) | Job de sincronización con la base central, retención y compresión |
| | Monitoreo de conexiones: Node-RED ↔ frontend, Node-RED ↔ dispositivos, Node-RED ↔ bases (TimescaleDB, MSSQL), servidor de Nuxt ↔ TimescaleDB |
| | Líneas del BOM en tabla (`event.bom_snapshot_line`), cuando se defina la estructura del JSON |

AMPER (sistema de terceros) convive con EPS; no hay integración con él.

## 1. Usuario

Un solo usuario, `POSTGRES_USER` (superusuario), decisión del 2026-11-30. Desde Node-RED solo DML y consultas; la
estructura cambia solo con migraciones.

## 2. Modelo de datos distribuido ("bucket" local → base central)

Cada estación tiene su TimescaleDB y **opera sola**: si la estación central está fuera de línea, sigue registrando en
su base local y entrega lo pendiente al reconectar ("pouring"). La base central (hoy: la PC de *Coils/Operations*
como central temporal; después, el servidor corporativo) es la fuente única de verdad.

```mermaid
flowchart LR
  subgraph ST["Estación (cada PC)"]
    M1["master.* (copia)"]
    E1["event.* (bucket)"]
    L1["local.* (estado actual)"]
  end
  subgraph C["Central (Operations hoy, servidor después)"]
    M0["master.* (dueño)"]
    E0["event.* (todas las estaciones)"]
  end
  M0 -- "baja: datos maestros" --> M1
  E1 -- "sube: pouring" --> E0
```

| Esquema | Contenido | Dirección | Regla |
|---|---|---|---|
| `master` | Catálogo, turnos base, moldes, partes por molde | Baja del central | En la estación solo se lee (excepto la carga inicial). Cada fila con `updated_at` y `version`. |
| `event` | Todo lo que ocurre en la estación | Sube al central | **Solo inserción**: una corrección es un evento nuevo, nunca `UPDATE`/`DELETE`. |
| `local` | Estado actual de la estación (orden activa, molde montado) | No se sincroniza | Se recalcula desde `event` si se pierde; lo actualizan las funciones junto con su evento. |

Convenciones de toda tabla `event.*`:
- `event_id uuid` (por defecto `gen_random_uuid()`; Node-RED puede mandarlo para idempotencia ante reintentos).
  PostgreSQL 17 no trae `uuidv7()`; el orden temporal lo da `ts`.
- `ts timestamptz` (cuándo ocurrió), `recorded_at timestamptz DEFAULT now()` (cuándo se guardó).
- `station_id` y `hostname` en cada fila (el hostname queda registrado en todo evento, no solo en el catálogo).
- Clave primaria `(event_id, ts)` en hypertables (la clave única debe incluir la columna de partición).
- El job de pouring copiará por `recorded_at` con una marca por tabla (`local.pour_watermark`, se crea cuando exista
  el job). Al ser solo inserción, copiar dos veces el mismo `event_id` es idempotente en el central.

## 3. Tablas

### 3.1 `master` — catálogo de planta

```sql
CREATE SCHEMA master;

CREATE TABLE master.area (
  area_id     text PRIMARY KEY,                 -- 'COILS'
  name        text NOT NULL,
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE master.line (
  line_id     text PRIMARY KEY,                 -- 'COILS-RHII-M6'
  area_id     text NOT NULL REFERENCES master.area,
  name        text NOT NULL,                    -- 'RH-II M6'
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);

CREATE TABLE master.cell (
  cell_id     text PRIMARY KEY,
  line_id     text NOT NULL REFERENCES master.line,
  name        text NOT NULL,
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);

-- Operación = tipo de estación; define flujos (flows-<operation_id>.json) y pantalla de captura
CREATE TABLE master.operation (
  operation_id   text PRIMARY KEY,              -- 'molding-press', 'supervision'
  name           text NOT NULL,
  operation_type text NOT NULL CHECK (operation_type IN ('PRODUCTION','SUPPORT')),
  modules        text[] NOT NULL DEFAULT '{}',  -- módulos por defecto (EPS_MODULES los puede acotar)
  version        integer NOT NULL DEFAULT 1,
  updated_at     timestamptz NOT NULL DEFAULT now()
);

-- EPS_STATION: único en toda la planta; se ubica por área/línea/celda/operación
CREATE TABLE master.station (
  station_id    text PRIMARY KEY,               -- = EPS_STATION
  cell_id       text NOT NULL REFERENCES master.cell,
  operation_id  text NOT NULL REFERENCES master.operation,
  name          text NOT NULL,
  hostname      text,                           -- PC asignada (EPS_HOSTNAME); la real se registra en event.station_boot
  enabled       boolean NOT NULL DEFAULT true,
  version       integer NOT NULL DEFAULT 1,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (cell_id, operation_id, name)
);
CREATE INDEX ON master.line (area_id);
CREATE INDEX ON master.cell (line_id);
CREATE INDEX ON master.station (cell_id);
CREATE INDEX ON master.station (operation_id);
```

El área de una estación se obtiene por la cadena celda → línea → área (no se duplica en `station`).

### 3.2 `master` — turnos base

```sql
CREATE TABLE master.shift_template (
  shift_id    text PRIMARY KEY,                 -- 'COILS-T1'
  area_id     text NOT NULL REFERENCES master.area,
  name        text NOT NULL,                    -- 'Primer turno'
  start_time  time NOT NULL,
  end_time    time NOT NULL,                    -- si end_time < start_time, cruza medianoche
  weekdays    smallint[] NOT NULL,              -- ISO: 1 = lunes … 7 = domingo
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
```

Las extensiones por tiempo extra (dinámicas, desde *Shifts Management*) serán eventos `event.shift_adjustment` en la
propuesta del módulo de administración; el turno real = base + ajustes del día.

### 3.3 `master` — moldes

Un molde corre **un solo número de parte por ciclo**; puede cambiar de parte entre órdenes.

```sql
CREATE TABLE master.mold (
  mold_id          text PRIMARY KEY,            -- número/serie del dado
  description      text,
  cavity_count     smallint NOT NULL CHECK (cavity_count > 0),
  base_cycle_count bigint NOT NULL DEFAULT 0,   -- ciclos acumulados al darlo de alta (historial previo a EPS)
  enabled          boolean NOT NULL DEFAULT true,
  attrs            jsonb,                       -- características adicionales aún no fijas
  version          integer NOT NULL DEFAULT 1,
  updated_at       timestamptz NOT NULL DEFAULT now()
);

-- Partes que un molde puede correr
CREATE TABLE master.mold_part (
  mold_id          text NOT NULL REFERENCES master.mold,
  part_number      text NOT NULL,
  std_cycle_sec    numeric(8,2),                -- tiempo de ciclo estándar (desempeño/OEE futuro)
  version          integer NOT NULL DEFAULT 1,
  updated_at       timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (mold_id, part_number)
);
```

### 3.4 `event` — hypertables (el "bucket")

Columnas comunes en todas: `event_id`, `ts`, `recorded_at`, `station_id`, `hostname` (se omiten abajo).
Sin FK de `event.*` hacia `master.*`: un evento debe guardarse aunque el catálogo local esté desactualizado; la
validación la hacen las funciones (sección 4).

| Tabla | Una fila por | Columnas propias |
|---|---|---|
| `event.station_boot` | Arranque de Node-RED en la estación | `area_id`, `line_id`, `operation_id`, `app_versions jsonb` |
| `event.work_order` | Inicio o cierre de una orden en la estación | `action` (`START`/`END`), `work_order`, `part_number`, `qty_ordered`, `bom_snapshot_id`, `reason` |
| `event.mold_mount` | Montaje o desmontaje de molde | `action` (`MOUNT`/`UNMOUNT`), `mold_id`, `reason` |
| `event.mold_cavity` | Activar o desactivar una cavidad | `mold_id`, `cavity_no`, `active boolean`, `reason` (`QUALITY`/`MAINTENANCE`/`OTHER`), `note` |
| `event.mold_cycle` | Ciclo de moldeo leído del PLC | `mold_id`, `work_order`, `part_number`, `plc_counter bigint`, `active_cavities smallint` (= piezas del ciclo) |
| `event.scrap` | Captura del operador (entre ciclos o al final de la orden) | `work_order`, `part_number`, `mold_id`, `qty integer CHECK (qty > 0)`, `reason_code`, `note` |
| `event.process_sample` | Lectura de una variable crítica (datalogging) | `tag text`, `value double precision`, `quality smallint` |

- `mold_cycle.plc_counter` guarda el contador crudo del PLC para auditar; el contador oficial de ciclos es la
  **cantidad de filas** en EPS (decisión: el contador vive en esta aplicación).
- `active_cavities` se copia en cada ciclo desde el estado local: así las piezas producidas no cambian si después se
  reactiva una cavidad. Piezas buenas = Σ `active_cavities` − Σ `scrap.qty`.
- Chunk de 7 días para todas (volumen bajo), excepto `process_sample`: 1 día (depende del periodo de muestreo; se
  ajusta al definir los tags). Retención y compresión: diferidas (sin política, crecen sin límite).
- Índices: `(station_id, ts DESC)` en todas; `(work_order, ts DESC)` en `work_order`, `mold_cycle`, `scrap`;
  `(mold_id, ts DESC)` en `mold_*`; `(tag, ts DESC)` en `process_sample`.

### 3.5 `event` — BOM copiado al activar una orden

El módulo BOM **no guarda nada** al consultar: Node-RED consulta el MSSQL y lo entrega por API. Solo cuando una
orden se activa en Andon se guarda la copia usada (inmutable), para saber qué BOM tenía la orden en ese momento y
reutilizarla en Pokayoke.

El BOM llega en JSON, más extenso que unas cuantas columnas y con estructura aún por definir. Por eso se guarda
**completo** en `payload`; cuando se conozca la estructura, una migración nueva agrega `event.bom_snapshot_line`
extrayendo las líneas desde `payload` (también de las copias ya guardadas).

```sql
CREATE TABLE event.bom_snapshot (
  bom_snapshot_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  work_order      text NOT NULL,
  end_item        text NOT NULL,
  payload         jsonb NOT NULL,             -- BOM completo recibido
  content_hash    text NOT NULL,              -- sha256 del payload normalizado
  fetched_at      timestamptz NOT NULL,
  station_id      text NOT NULL,
  hostname        text NOT NULL,
  recorded_at     timestamptz NOT NULL DEFAULT now(),
  UNIQUE (work_order, content_hash)           -- misma orden + mismo BOM ⇒ se reutiliza
);
```

Tabla normal (no hypertable): volumen bajo y se referencia desde `event.work_order`.

### 3.6 `local` — estado actual de la estación

```sql
CREATE SCHEMA local;

-- Una fila por estación (en la práctica, una por base local)
CREATE TABLE local.station_context (
  station_id       text PRIMARY KEY,
  work_order       text,
  part_number      text,
  qty_ordered      integer,
  bom_snapshot_id  uuid REFERENCES event.bom_snapshot,
  wo_started_at    timestamptz,
  mold_id          text,
  mold_mounted_at  timestamptz,
  updated_at       timestamptz NOT NULL DEFAULT now()
);

-- Cavidades desactivadas del molde montado (ausente = activa)
CREATE TABLE local.mold_cavity_state (
  mold_id    text NOT NULL,
  cavity_no  smallint NOT NULL,
  active     boolean NOT NULL,
  reason     text,
  changed_at timestamptz NOT NULL,
  PRIMARY KEY (mold_id, cavity_no)
);
```

Ciclos acumulados de un molde: `base_cycle_count` + ciclos en `event.mold_cycle`. **En la estación solo se ven los
ciclos registrados ahí**; el total real (el molde se mueve entre prensas) solo existe en el central. El andon de
moldes leerá del central.

## 4. Funciones PL/pgSQL (una llamada = una transacción)

Todas reciben `p_station`, `p_hostname` y opcionalmente `p_event_id`/`p_ts`; devuelven `jsonb`. Validan contra
`master.*` y fallan con un error explícito (`RAISE EXCEPTION` con código), que Node-RED muestra al operador.

| Función | Efecto atómico |
|---|---|
| `local.log_station_boot(...)` | Inserta `event.station_boot`. Node-RED la llama al iniciar. |
| `local.start_work_order(p_work_order, p_part_number, p_qty, p_bom jsonb, …)` | Reutiliza o crea `bom_snapshot` (JSON completo) por hash; falla si ya hay orden activa o si el molde montado no corre esa parte (`master.mold_part`); inserta `event.work_order` START; actualiza `local.station_context`. |
| `local.end_work_order(p_reason, …)` | Inserta `event.work_order` END; limpia la orden de `local.station_context`. |
| `local.mount_mold(p_mold_id, …)` / `local.unmount_mold(p_reason, …)` | Montar: falla si hay orden activa con otra parte o si ya hay molde montado. Desmontar con orden activa se permite solo con motivo (`EPS_REASON_REQUIRED`). Inserta `event.mold_mount`; actualiza el contexto. |
| `local.set_cavity_state(p_cavity_no, p_active, p_reason, p_note, …)` | Valida `cavity_no` ≤ `cavity_count`; inserta `event.mold_cavity`; actualiza `local.mold_cavity_state`. |
| `local.record_cycle(p_plc_counter, …)` | Falla si no hay molde montado; calcula `active_cavities`; inserta `event.mold_cycle` con orden, parte y molde del contexto (sin orden activa se registra igual, con `work_order` nulo). |
| `local.record_scrap(p_qty, p_reason_code, p_note, …)` | Falla si no hay orden activa; inserta `event.scrap`. |

`event.process_sample` se inserta directo desde Node-RED (una sola sentencia, sin estado).

## 5. Vistas para el frontend

| Vista | Uso |
|---|---|
| `local.v_station_overview` | Orden activa, molde, cavidades activas, ciclos, piezas producidas, scrap y buenas de la orden actual y del turno actual (por `master.shift_template`). Reemplaza los datos de ejemplo de `useStationOverview`. |
| `local.v_mold_status` | Molde montado: cavidades (activas/inactivas con motivo), ciclos en esta estación desde el montaje. |

## 6. Carga inicial del catálogo

Mientras no exista el módulo de administración ni la sincronización, `master.*` se llena con `secrets/catalog.sql`
(idempotente con `ON CONFLICT … DO UPDATE`; no borra), versionado cifrado como `secrets/catalog.sql.enc` y cargado
con `scripts/load-catalog.ps1`. No es migración: los datos cambian, la estructura no.

Contenido inicial (2026-12-02), generado desde `docs/Operations Mapping.xlsx` (evolucionará):
- 3 áreas (`VALVE-ASSEMBLY`, `TESCOM`, `COILS`), 23 líneas (`<ÁREA>-<LÍNEA>`, p. ej. `COILS-M6`), 34 celdas.
  Línea sin celdas en el Mapping ⇒ una celda `<LÍNEA>-GENERAL`.
- 13 operaciones: 12 de producción del Mapping + `supervision` (soporte) en la línea `COILS-OPERATIONS`, estación
  `COILS-OPERATIONS-SUPERVISION-1`. *Production Scheduling*, *Mold Inventory Control* y *Shifts Management* son
  módulos de esa estación, no operaciones (corrección del 2026-12-02). `master.line_operation` (migración 006) guarda qué operaciones tiene cada línea y su orden.
- Estaciones: `station_id` = `EPS_STATION` = `<LÍNEA>-<OPERACIÓN>-<N>` (p. ej. `COILS-M6-MOLDING-PRESS-1`); `name` es el
  texto para mostrar. Los nombres de línea son los del Mapping (`M6`, no `RH-II M6`).
- **Pendientes:** demás estaciones, moldes y turnos base de Coils. Las partes por molde requieren un análisis del
  item master (no se hará por ahora): mientras un molde no tenga partes registradas, no se valida la compatibilidad
  molde-parte (migración 007).

## 7. Migraciones previstas

| Archivo | Contenido |
|---|---|
| `001_enable_timescaledb.sql` (hecha) | Extensión |
| `002_master_catalog.sql` | Esquema `master`: área, línea, celda, operación, estación, turnos base |
| `003_master_molds.sql` | `master.mold`, `master.mold_part` |
| `004_event_tables.sql` | Esquema `event`: hypertables, BOM copiado, índices |
| `005_local_state.sql` | Esquema `local`: contexto, cavidades, funciones y vistas |
| `006_master_line_operation.sql` | `master.line_operation`: operaciones de cada línea |
| `007_mold_part_optional.sql` | `local.mold_runs_part`: sin partes registradas para un molde, no se valida molde-parte |
| `008_master_bom_watch.sql` | `master.bom_watch` y `master.set_bom_watch`: componentes del visor de BOM (§9) |

Cada una con `-- migrate:up` y `-- migrate:down`. Las funciones van en su propia migración si crecen.

## 8. Decisiones (2026-12-01)

1. **IDs del catálogo:** códigos legibles en mayúsculas con guiones (`COILS`, `COILS-RHII-M6`); `operation_id` en
   minúsculas con guiones, igual que `EPS_OPERATION`.
2. **Scrap:** `reason_code` en texto libre por ahora (sin catálogo).
3. **Cavidades:** se desactivan individualmente por número (1…N), por operador o supervisor; desactivar exige
   motivo (`QUALITY`/`MAINTENANCE`/`OTHER`). El estado se conserva al desmontar el molde en esa estación.
4. **Ciclos sin orden activa:** se registran (`work_order` nulo); exigen molde montado.
5. **Semillas del catálogo:** fuera del repo en claro; se versionarán cifradas como `secrets/site.env.enc`
   (entrega aparte, con la carga inicial).
6. **`process_sample`:** chunk de 1 día; se ajusta al definir periodo de muestreo y tags.

Detalles de implementación:
- Parámetros enteros de las funciones como `integer` (Node-RED manda enteros; `int4 → int2` no es implícito).
- `record_cycle` y `record_scrap` son idempotentes con `p_event_id` + `p_ts` (devuelven `duplicate`).
- `start_work_order` acepta `p_bom` nulo: si el ERP no responde, la orden se activa sin BOM (operación sin conexión).
- Las horas de turno se interpretan en la zona horaria de la sesión de la base (`TZ` del contenedor al crear el volumen).
- `master.touch_row()` sube `version`/`updated_at` en cada `UPDATE`, salvo que el `UPDATE` traiga su propia versión
  (copia desde el central).

## 9. Visor de BOM: componentes relevantes (aprobado el 2026-12-02)

- El admin marca, por **número de parte final**, qué **números de parte de componente** muestra el visor
  (`master.bom_watch`: `end_item`, `component_item`, `label`, `sequence`). Coincidencia exacta; las familias de
  material, si se confirman, irán en una tabla de reglas aparte.
- `master.set_bom_watch(p_end_item, p_items jsonb)` reemplaza la lista completa en una transacción (valida
  `componentItem` y repetidos; solo sube `version` de lo que cambió) y devuelve la lista guardada.
- Visor consolidado: filtra las líneas normalizadas del BOM (`lines`, las arma Node-RED) por la lista y **suma** las
  apariciones de cada componente (`qtyExtended`, o `qtyPer` si el ERP no la trae) × cantidad de la orden.
- Datos maestros: hoy se guardan en la base de la PC donde edita el admin; la base central los distribuirá.
- Permisos: sin sesión se trabaja como **operador**; el **admin** inicia sesión (mismo usuario y hash que el editor de
  Node-RED) en el servidor de Nuxt (cookie sellada, 4 h de inactividad). El permiso lo aplica la interfaz; las
  rutas de Node-RED no llevan protección adicional (decisión del usuario).
