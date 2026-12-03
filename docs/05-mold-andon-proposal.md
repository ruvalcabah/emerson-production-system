# 05 · Mold Inventory Control — andon de moldes (APROBADA el 2026-12-02)

Revisión 4 del 2026-12-02, con las respuestas del usuario a la revisión 1 (§8), la aclaración del totalizador y la
ubicación de los moldes.

En la interfaz el totalizador se llama **Mold Counter** (decisión del usuario). Andon muestra su estado del montaje en
curso (migración 014: al montar → actual, y si cuadra con los ciclos registrados) y elige el molde del catálogo.

**Implementación:** migración 012; contrato en `/help/api` (etiqueta *Mold Inventory*); flujos 15–17 en `docs/03` §7;
contexto persistente de Node-RED en `settings.js` (respaldado por `backup.ps1`); módulo `mold-inventory` y aviso al
montar en Andon (simulados con el selector *Dev*). Además de `MOUNTED`, se deriva `UNMOUNTED` (desmontado en la
prensa y aún sin almacenar); la conciliación agrega `NO_COUNTER` (montaje sin lectura del totalizador).

Módulo **`mold-inventory`** (*Mold Inventory Control*) en la estación de supervisión de Coils/Operations
(`COILS-OPERATIONS-SUPERVISION-1`, operación `supervision`), la misma donde corre Production Scheduling.
*Mold Inventory Control* y *Shifts Management* son módulos de esa estación, no operaciones (catálogo corregido).

Qué hace: inventario de moldes en los racks (vista gráfica), prensa donde está montado cada uno, ciclos acumulados,
estatus, alertas de mantenimiento y los movimientos de inventario (almacén, mantenimiento, reparación, baja).

## 1. Qué existe hoy y qué falta

| Ya existe (Fase 2) | Falta |
|---|---|
| `master.mold` (cavidades, `base_cycle_count`, `attrs`) y `master.mold_part` | Racks y posiciones, estatus del molde, intervalo de mantenimiento |
| En cada prensa: montaje/desmontaje (`event.mold_mount`), cavidades (`event.mold_cavity`), ciclos del PLC (`event.mold_cycle`, contador oficial = filas, `docs/02`) | Que el acumulado de cada molde **llegue a Supervisión**: hoy solo vive en la base de cada prensa |
| Node-RED guarda su contexto solo en memoria | Un totalizador que sobreviva reinicios de Node-RED |
| `local.v_mold_status`: ciclos **en esa prensa** desde el montaje | Ciclos **totales** del molde (se mueve entre prensas), desde el último mantenimiento, y su conciliación con el totalizador del PLC |
| Cavidades desactivadas guardadas por prensa | Aviso al montar: qué cavidades venían desactivadas de otra prensa |

## 2. Flujo

```mermaid
flowchart LR
  subgraph P["Prensas (cada PC)"]
    M["Montar / desmontar (con el totalizador de Node-RED)"]
    C["Acumulado del molde cada 60 s"]
  end
  subgraph SUP["Supervisión (central temporal)"]
    I["Recibe eventos (idempotente)"]
    V["Mold Inventory Control: racks, prensas, ciclos, alertas"]
    A["Movimientos de inventario"]
  end
  M --> I
  C -- "mismo ciclo de 60 s que Dispatch" --> I
  I --> V
  A --> V
  SUP -- "al montar: cavidades desactivadas en otra prensa (aviso)" --> P
```

1. **Señal y totalizador**: el PLC solo da la señal de **ciclo completado** (on/off). Node-RED la detecta (flanco
   de subida), suma 1 a su **totalizador** de la prensa y llama `local.record_cycle` con ese valor en `p_plc_counter`
   (la columna ya existe en `event.mold_cycle`; se documenta como "totalizador de Node-RED").
   El totalizador vive en el contexto **persistente** de Node-RED (`contextStorage` en archivo, `settings.js`):
   sobrevive reinicios y se respalda con `backup.ps1`.
2. **Ciclos por acumulado** (respuesta 7): la prensa no sube cada ciclo. Sube:
   - al **montar** y **desmontar**, el valor del totalizador (columna nueva `plc_counter` en `event.mold_mount`);
   - cada 60 s, un **acumulado** del molde montado: totalizador actual y ciclos registrados por EPS desde el montaje.
3. **Conciliación**: en cada montaje, *totalizador al desmontar − totalizador al montar* debe coincidir con los ciclos
   registrados en la base de la prensa. Una diferencia indica ciclos que Node-RED contó pero no pudo guardar (base
   caída) o un reinicio del totalizador; el montaje queda marcado (`CYCLE_MISMATCH`) para revisión. Los ciclos
   oficiales siguen siendo los registrados por EPS (`docs/02`).
4. **Ciclos totales** del molde = `base_cycle_count` + ciclos de todos sus montajes (los abiertos, con el último
   acumulado recibido).
5. **Movimientos de inventario** (respuesta 3): desde el mismo módulo: almacenar en rack, mandar a mantenimiento o
   reparación, regresar a servicio (con tipo de mantenimiento y si reinicia el contador) y dar de baja.
6. **Ubicación** (revisión 3): cada molde tiene su **lugar habitual** (rack, nivel, posición). Al **almacenar**, ese
   lugar viene propuesto; si por una situación específica va a otro, se elige otra posición libre y se anota el
   motivo, y el molde queda marcado **fuera de su lugar** hasta que regrese al suyo. Al **retirar para montar**, se
   muestra dónde está: en Supervisión, resaltado en el plano; en la prensa, en el diálogo de montar.
7. **Al montar en la prensa** (respuesta 5): la prensa consulta a Supervisión la **ubicación** del molde y qué
   cavidades venían desactivadas (con motivo, prensa y fecha), y lo muestra como **aviso**; el operador decide cuáles
   desactivar. Sin respuesta de Supervisión, monta igual sin aviso.

## 3. Valores (en inglés, regla del proyecto)

| Campo | Valores |
|---|---|
| Estatus del molde | `IN_STORAGE`, `MOUNTED`, `IN_MAINTENANCE`, `IN_REPAIR`, `OUT_OF_SERVICE` |
| Alerta de mantenimiento | `OK`, `DUE_SOON` (≥ 90 % del intervalo), `OVERDUE` (≥ 100 %) |
| Tipo de mantenimiento | `PREVENTIVE`, `CORRECTIVE` |
| Conciliación del montaje | `OK`, `CYCLE_MISMATCH`, `OPEN` (montaje en curso) |

`MOUNTED` se deriva de los montajes de las prensas; los demás, de los movimientos de inventario.

## 4. Esquema propuesto

**Catálogo:**

```sql
-- Racks del almacén de moldes, con su lugar en el plano (para la vista gráfica)
CREATE TABLE master.mold_rack (
  rack_id     text PRIMARY KEY,                 -- 'R01'
  name        text NOT NULL,
  levels      smallint NOT NULL CHECK (levels > 0),      -- niveles (filas)
  positions   smallint NOT NULL CHECK (positions > 0),   -- posiciones por nivel (columnas)
  x           numeric, y numeric, rotation numeric DEFAULT 0,  -- ubicación en el plano 2D del almacén (metros)
  enabled     boolean NOT NULL DEFAULT true,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);

ALTER TABLE master.mold
  ADD COLUMN pm_interval_cycles bigint CHECK (pm_interval_cycles > 0),  -- ciclos entre mantenimientos preventivos
  ADD COLUMN home_rack     text REFERENCES master.mold_rack,            -- lugar habitual (opcional)
  ADD COLUMN home_level    smallint,
  ADD COLUMN home_position smallint;
```

**Prensas** (eventos que suben a Supervisión):

```sql
ALTER TABLE event.mold_mount ADD COLUMN plc_counter bigint;   -- totalizador de Node-RED al montar / desmontar

-- Acumulado del molde montado (Node-RED cada 60 s con el sondeo de Dispatch)
CREATE TABLE event.mold_counter (
  event_id         uuid NOT NULL DEFAULT gen_random_uuid(),
  ts               timestamptz NOT NULL DEFAULT now(),
  recorded_at      timestamptz NOT NULL DEFAULT clock_timestamp(),
  station_id       text NOT NULL,
  hostname         text NOT NULL,
  mold_id          text NOT NULL,
  mounted_at       timestamptz NOT NULL,           -- identifica el montaje
  plc_counter      bigint,                         -- totalizador de Node-RED actual
  cycles_counted   bigint NOT NULL,                -- ciclos contados por EPS desde el montaje
  PRIMARY KEY (event_id, ts)
);
```

`local.mount_mold` / `local.unmount_mold` reciben `p_plc_counter`; `local.record_mold_counter(...)` registra el
acumulado. Suben `event.mold_mount`, `event.mold_cavity` y `event.mold_counter` con el mismo cursor e inserción
idempotente que Dispatch (`local.pending_dispatch_events` se generaliza a varios flujos).

**Supervisión:**

```sql
-- Movimientos de inventario (solo inserción)
CREATE TABLE event.mold_status (
  event_id     uuid NOT NULL DEFAULT gen_random_uuid(),
  ts           timestamptz NOT NULL DEFAULT now(),
  recorded_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
  hostname     text NOT NULL,
  mold_id      text NOT NULL,
  status       text NOT NULL CHECK (status IN ('IN_STORAGE','IN_MAINTENANCE','IN_REPAIR','OUT_OF_SERVICE')),
  rack_id      text, level smallint, position smallint,   -- IN_STORAGE: dónde quedó
  maintenance  text CHECK (maintenance IN ('PREVENTIVE','CORRECTIVE')),
  resets_pm    boolean NOT NULL DEFAULT false,            -- reinicia el contador desde el último mantenimiento
  note         text,
  changed_by   text,
  PRIMARY KEY (event_id, ts)
);
```

Vistas:

| Vista | Qué da |
|---|---|
| `master.v_mold_runs` | Un renglón por montaje: prensa, inicio/fin, totalizador al montar/desmontar, ciclos registrados, conciliación |
| `master.v_mold_inventory` | Un renglón por molde: estatus, prensa o rack/nivel/posición, ciclos totales y desde el último mantenimiento, alerta, cavidades activas, última actividad, montajes con `CYCLE_MISMATCH` |

Funciones: `master.set_mold_status(...)` (un movimiento = una transacción; al almacenar propone el lugar habitual,
valida que la posición exista y esté libre, y exige nota si no es el habitual), `master.mold_mount_notice(mold_id)`
(lo que consulta la prensa al montar: ubicación y cavidades desactivadas). `master.v_mold_inventory` agrega
`out_of_place` (almacenado fuera de su lugar habitual).

## 5. Pantallas

- **Racks** (vista principal): plano 2D del almacén con cada rack como cuadrícula de niveles × posiciones; cada
  posición muestra el molde y su color de estatus/alerta; las posiciones habituales vacías (molde montado o en
  mantenimiento) se ven reservadas y los moldes fuera de su lugar, señalados. Buscar un molde lo resalta en el plano.
  Clic en un molde abre su detalle. La versión 3D (TresJS) se hace junto con el mapa del sitio, sobre el mismo
  catálogo de racks.
- **Almacenar** (diálogo): molde, lugar habitual propuesto y resaltado; para otro lugar, elegir una posición libre en
  el plano o en las listas (rack, nivel, posición) y anotar el motivo.
- **Tablero**: alertas arriba (mantenimiento vencido y por vencer, conciliaciones con diferencia); lista de moldes
  con filtros por estatus, alerta y prensa: dónde está, ciclos totales, barra al próximo mantenimiento, cavidades
  activas.
- **Detalle del molde** (panel lateral): montajes (con su conciliación), mantenimientos, cavidades, ciclos por día;
  acciones de inventario.
- **En la prensa** (Andon): al montar, ubicación del molde y aviso de cavidades (el operador elige cuáles desactivar). El totalizador lo
  pone Node-RED al montar/desmontar; el operador no captura nada.

## 6. Comunicación (además de la de `docs/04` §5)

| Dirección | Mecanismo |
|---|---|
| Prensa → Supervisión | Eventos `mold_mount`, `mold_cavity`, `mold_counter` en el mismo `POST` de 60 s (`/api/dispatch/events` pasa a `/api/events`, con un arreglo por flujo) |
| Prensa → Supervisión (al montar) | `GET http://${EPS_OPERATIONS_HOST}:1880/api/molds/{moldId}/mount-notice` (ubicación y cavidades; tiempo de espera corto; sin respuesta, sin aviso) |

## 7. Pendientes del usuario (no bloquean el arranque)

1. Lista de moldes: número, cavidades, ciclos previos a EPS, intervalo de mantenimiento, lugar habitual.
2. Racks: cuántos, niveles y posiciones de cada uno, y su acomodo en el almacén (un croquis basta).
3. Señal de ciclo completado: en qué PLC y dirección está, por prensa (para el flujo de Node-RED).

## 8. Revisión 1: preguntas y respuestas

| # | Pregunta | Respuesta |
|---|---|---|
| — | Estación | No es *Mold Inventory Control*: es la estación de supervisión de Coils/Operations, donde corre Scheduling; Mold Inventory Control es un módulo |
| 1 | Estatus | La lista cubre por ahora |
| 2 | Mantenimiento por ciclos, aviso al 90 % | Sí |
| 3 | Quién registra los movimientos | Desde el mismo módulo (Inventory Control) |
| 4 | Ubicación | Vista gráfica 2D o 3D de los racks con los moldes |
| 5 | Cavidades entre prensas | Llegan como aviso al montar; el operador decide si las desactiva |
| 6 | Lista de moldes | La da el usuario más adelante |
| 7 | Ciclos | Acumulado sobre el totalizador; la diferencia inicio–fin debe coincidir con los ciclos de la prensa. Aclaración: el PLC da una señal de ciclo completado (on/off) y Node-RED lleva el totalizador |

## 9. Revisión 3: respuesta

| Pregunta | Respuesta |
|---|---|
| Mover moldes en el plano (arrastrar o desde el detalle) | Cada molde tiene su ubicación definida; debe poder ir a otra en una situación específica. Al almacenar o retirar para montar debe mostrarse dónde está. Se resuelve con el diálogo de almacenar (lugar habitual propuesto) y sin arrastrar en el plano |

Sin preguntas abiertas: lista para aprobar.
