# 04 · Production Scheduling y Production Dispatch (PROPUESTA — no implementar hasta aprobación)

Revisión 2 del 2026-12-02, con las respuestas del usuario a las preguntas de la revisión 1 (§7). Dos módulos:

| Módulo | Dónde | Quién | Qué hace |
|---|---|---|---|
| **Production Scheduling** (`scheduling`) | Estación de *Coils/Operations* | Supervisor (admin) | Toma las órdenes liberadas del ERP para cada línea, arma el plan del día en secuencia (menos setups), lo libera, lo ajusta durante el turno y ve el avance de cada orden en cada estación |
| **Production Dispatch** (`dispatch`) | Estaciones de operación | Operador | Recibe el plan de su línea, abre las órdenes en secuencia, reporta piezas al cerrarlas y recibe los avisos de cambio |

Hoy ambos están registrados en el frontend como páginas provisionales (sin datos). Términos de ISA-95: el plan es
el *production schedule*; cada orden en una estación es un *job* con su avance propio.

## 1. Cómo se trabaja

```mermaid
flowchart LR
  ERP["ERP (MSSQL): órdenes liberadas, planner code = línea"]
  subgraph OPS["Operations (central temporal)"]
    S["Scheduling: plan del día por línea, en secuencia"]
    V["Avance: orden × estación"]
  end
  subgraph LINE["Estaciones de la línea (cada PC)"]
    Q["Dispatch: plan local de la línea"]
    A["Andon: orden activa de la estación"]
  end
  ERP -- "consulta" --> S
  S -- "baja: plan liberado o cambiado (aviso + sondeo 60 s)" --> Q
  Q -- "abrir orden" --> A
  A -- "sube: estatus y piezas por orden" --> V
```

1. **Órdenes de origen.** Cada orden del ERP trae su item number y su *planner code*, que indica la línea asignada.
   Por línea ya existe la lista de órdenes liberadas a producción. EPS la consulta; no la copia ni la modifica.
2. **Plan del día.** El supervisor (con el planner) elige de esa lista las órdenes del *plan de adherencia* del día
   para una línea y las ordena para reducir setups. Puede ajustar la cantidad a correr y agregar una nota.
3. **Liberar.** Al liberar, el plan llega a **todas las estaciones de la línea**: todas ven la misma secuencia.
4. **Flujo de piezas.** Las piezas fluyen en lotes chicos o *one-piece flow*: una orden puede estar abierta a la vez
   en todas las estaciones de la línea. Cada estación tiene su propio avance y estatus de la orden.
5. **Avance.** El supervisor ve una matriz orden × estación (p. ej. Moldeo 450/500, Ensamble 120/500) y en qué
   estación va cada orden durante la transición.

## 2. Decisiones (respuestas del usuario)

| # | Tema | Decisión |
|---|---|---|
| 1 | Origen de las órdenes | Órdenes liberadas del ERP por planner code (= línea); el supervisor arma el plan a mano sobre esa lista |
| 2 | Granularidad | Plan **por día y por línea**, en secuencia para reducir setups; avance de cada orden por estación |
| 3 | Orden fuera del plan | Permitida; queda marcada como **fuera de plan** y el supervisor la ve |
| 4 | Cierre de la orden | Manual por el operador con **reporte de piezas** (puede seguir corriendo por scrap o para terminar consumibles). Al llegar a la cantidad planeada, la pantalla **sugiere** cerrarla. Abrir otra orden con una activa obliga a cerrar la anterior capturando sus piezas |
| 5 | Cambios después de liberar | Reordenar la secuencia sí, durante el turno; cada cambio llega a las estaciones como **aviso de cambio**. Agregar o quitar órdenes también. Mover una orden a otra línea: caso muy especial, solo con nota obligatoria |
| 6 | Sincronización | Sondeo cada **60 s** y, además, aviso inmediato cuando el supervisor libera o cambia el plan |
| 7 | Flujo entre estaciones | Una orden puede abrirse en todas las estaciones a la vez |

## 3. Valores (en inglés, regla del proyecto)

| Campo | Valores |
|---|---|
| Estatus del plan | `DRAFT`, `RELEASED`, `CLOSED` |
| Estatus de una orden en una estación | `PENDING`, `IN_PROGRESS`, `PAUSED`, `COMPLETED` |
| Estatus de una orden en el plan | `PENDING`, `IN_PROGRESS`, `COMPLETED`, `REMOVED`, `MOVED` |
| Prioridad | `NORMAL`, `HIGH`, `URGENT` |
| Tipo de cambio del plan | `RELEASE`, `REORDER`, `ADD`, `REMOVE`, `MOVE_LINE`, `EDIT` |
| Origen del cierre | `MANUAL`, `NEW_ORDER` (se cerró al abrir otra) |

La interfaz los traduce con i18n. Notas capturadas a mano: texto libre.

El estatus de una orden en el plan se deriva del de sus estaciones: `IN_PROGRESS` si alguna la abrió; `COMPLETED`
cuando la cierra la última operación de la línea (`master.line_operation.sequence`; si no hay secuencia, cuando la
cierran todas).

## 4. Esquema propuesto

**Catálogo:** planner code → línea (una línea puede tener varios códigos).

```sql
CREATE TABLE master.planner_code (
  planner_code text PRIMARY KEY,
  line_id      text NOT NULL REFERENCES master.line,
  version      integer NOT NULL DEFAULT 1,
  updated_at   timestamptz NOT NULL DEFAULT now()
);
```

**En Operations (dueño del plan; después, la base central):**

```sql
-- Plan del día por línea
CREATE TABLE master.production_plan (
  plan_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_date   date NOT NULL,
  line_id     text NOT NULL REFERENCES master.line,
  status      text NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','RELEASED','CLOSED')),
  revision    integer NOT NULL DEFAULT 0,          -- +1 en cada liberación o cambio; las estaciones lo comparan
  released_at timestamptz,
  note        text,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now(),
  UNIQUE (plan_date, line_id)
);

-- Órdenes del plan, en secuencia (sin estación: todas las de la línea la corren)
CREATE TABLE master.plan_order (
  plan_id      uuid NOT NULL REFERENCES master.production_plan ON DELETE CASCADE,
  work_order   text NOT NULL,
  part_number  text NOT NULL,                      -- item number del ERP
  sequence     smallint NOT NULL,
  qty_planned  integer NOT NULL CHECK (qty_planned > 0),
  priority     text NOT NULL DEFAULT 'NORMAL' CHECK (priority IN ('NORMAL','HIGH','URGENT')),
  removed      boolean NOT NULL DEFAULT false,     -- se marca, no se borra (una estación pudo abrirla)
  moved_to     text REFERENCES master.line,        -- MOVE_LINE: solo con nota
  note         text,
  version      integer NOT NULL DEFAULT 1,
  updated_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (plan_id, work_order)
);
CREATE UNIQUE INDEX plan_order_sequence_idx ON master.plan_order (plan_id, sequence) WHERE NOT removed;

-- Bitácora de cambios del plan (insert-only): de aquí salen los avisos a las estaciones
CREATE TABLE event.plan_change (
  event_id    uuid NOT NULL DEFAULT gen_random_uuid(),
  ts          timestamptz NOT NULL DEFAULT now(),
  plan_id     uuid NOT NULL,
  revision    integer NOT NULL,
  change_type text NOT NULL CHECK (change_type IN ('RELEASE','REORDER','ADD','REMOVE','MOVE_LINE','EDIT')),
  work_order  text,                                -- NULL en RELEASE
  detail      jsonb,                               -- p. ej. {"from": 4, "to": 1}
  note        text,
  hostname    text NOT NULL,
  PRIMARY KEY (event_id, ts)
);
```

**En cada estación:**

```sql
-- Copia local del plan de su línea (la descarga Node-RED; sirve sin conexión)
CREATE TABLE local.plan_queue (
  plan_id uuid, plan_date date, revision integer, work_order text, part_number text, sequence smallint,
  qty_planned integer, priority text, removed boolean, note text, synced_at timestamptz,
  PRIMARY KEY (plan_id, work_order)
);

-- Estatus de cada orden en esta estación (insert-only; sube a Operations)
CREATE TABLE event.dispatch_status (
  event_id      uuid NOT NULL DEFAULT gen_random_uuid(),
  ts            timestamptz NOT NULL DEFAULT now(),
  recorded_at   timestamptz NOT NULL DEFAULT now(),
  station_id    text NOT NULL,
  hostname      text NOT NULL,
  plan_id       uuid,                              -- NULL si es fuera de plan
  work_order    text NOT NULL,
  status        text NOT NULL CHECK (status IN ('IN_PROGRESS','PAUSED','COMPLETED')),
  off_plan      boolean NOT NULL DEFAULT false,
  qty_good      integer,                           -- al cerrar: piezas reportadas por el operador
  qty_scrap     integer,
  qty_counted   integer,                           -- al cerrar: lo que contó Andon (ciclos × cavidades)
  close_reason  text CHECK (close_reason IN ('MANUAL','NEW_ORDER')),
  note          text,
  PRIMARY KEY (event_id, ts)
);

-- Avance periódico de la orden activa (cada 60 s, junto con el sondeo): lo que ve la matriz en vivo
CREATE TABLE event.dispatch_progress (
  event_id    uuid NOT NULL DEFAULT gen_random_uuid(),
  ts          timestamptz NOT NULL DEFAULT now(),
  station_id  text NOT NULL,
  hostname    text NOT NULL,
  work_order  text NOT NULL,
  qty_good    integer NOT NULL,
  qty_scrap   integer NOT NULL,
  PRIMARY KEY (event_id, ts)
);
```

Funciones (una llamada = una transacción):

| Función | Dónde | Qué hace |
|---|---|---|
| `master.save_plan` | Operations | Crea o edita el plan en `DRAFT` (órdenes, secuencia, cantidades) |
| `master.release_plan` | Operations | `DRAFT` → `RELEASED`, `revision + 1`, evento `RELEASE` |
| `master.change_plan` | Operations | Reordenar, agregar, quitar, editar o mover de línea un plan liberado; `revision + 1` y un evento por cambio. Solo órdenes no iniciadas en ninguna estación para quitar o mover; `MOVE_LINE` exige nota |
| `local.sync_plan_queue` | Estación | Reemplaza la copia local; devuelve los cambios desde la revisión anterior (para el aviso) |
| `local.open_dispatch` | Estación | Abre una orden (del plan o fuera de plan) en Andon (`local.start_work_order`) + `IN_PROGRESS`. Si hay otra activa, exige sus piezas y la cierra con `NEW_ORDER` en la misma transacción |
| `local.close_dispatch` | Estación | Cierre manual con piezas buenas y scrap (`MANUAL`); llama a `local.end_work_order` |
| `local.pause_dispatch` | Estación | `PAUSED` / reanudar |

Se agrega a `local.end_work_order` el reporte de piezas (parámetros opcionales: la firma actual sigue funcionando).

## 5. Comunicación entre Operations y las estaciones

Es la primera pieza de la sincronización con la central (`docs/02` §2). Mientras no exista la base central, la PC de
Operations hace de central temporal.

| Dirección | Mecanismo |
|---|---|
| ERP → Scheduling | Node-RED de Operations consulta MSSQL: órdenes liberadas por planner code (consulta que define el usuario) |
| Plan → estación (sondeo) | Cada 60 s Node-RED de la estación pide `GET http://<EPS_OPERATIONS_HOST>:1880/api/plan/<línea>?since=<revisión>`; si cambió, `local.sync_plan_queue`. Sin respuesta, sigue con la última copia |
| Plan → estación (aviso) | Al liberar o cambiar, Node-RED de Operations hace `POST http://<hostname de cada estación de la línea>:1880/api/plan/notify`; la estación sondea al instante. Si una estación no responde, la alcanza el sondeo de 60 s |
| Estación → Operations | Con el mismo ciclo de 60 s, la estación envía sus `dispatch_status` y `dispatch_progress` pendientes; Operations los inserta de forma idempotente (`event_id`) |

- Variable nueva en `.env` de las estaciones: `EPS_OPERATIONS_HOST` (nombre de la PC de Operations).
- El aviso usa `master.station.hostname`: hay que llenarlo en el catálogo para cada estación.
- En la estación, el aviso de cambio llega a la pantalla por el WebSocket local (`/ws/andon`) y queda visible hasta
  que el operador lo confirma.

## 6. Pantallas

- **Scheduling (Operations):**
  - Selector de fecha y línea.
  - Izquierda: órdenes liberadas del ERP para esa línea (filtro por número de parte, para agrupar y reducir setups).
  - Derecha: el plan en secuencia (arrastrar para ordenar, cantidad, prioridad, nota); botón **Liberar**.
  - Con el plan liberado: los cambios piden confirmación y una nota opcional (obligatoria al mover de línea).
  - **Avance:** matriz orden × estación con piezas/planeadas y estatus, y última actualización de cada estación.
- **Dispatch (estación):**
  - Plan de la línea en secuencia; la orden siguiente destacada; las órdenes fuera de plan, marcadas.
  - **Abrir**, **Pausar** y **Cerrar** (diálogo de piezas buenas y scrap, con lo contado por Andon como referencia).
  - Sugerencia de cierre al llegar a la cantidad planeada.
  - Aviso de cambio del plan (qué cambió) hasta confirmarlo.
  - Indicador de sincronización: último plan recibido y eventos pendientes de enviar.

## 7. Revisión 1: preguntas y respuestas

1. Origen: órdenes liberadas del ERP por planner code; el supervisor las programa a mano en el plan de adherencia.
2. Granularidad: por día y por línea, en secuencia para reducir setups; avance por estación.
3. Fuera de plan: aceptada la propuesta (permitida y marcada).
4. Completar: manual con reporte de piezas; también al abrir una orden nueva (capturando piezas); sugerencia al
   llegar a la cantidad planeada.
5. Reasignar (replanteada): reordenar durante el turno sí, con aviso a la estación; mover de línea, caso muy especial.
6. Frecuencia: sondeo de 1 minuto y aviso cuando el supervisor libera o cambia el plan.
7. Flujo (nueva): una orden puede abrirse en todas las estaciones (lotes chicos o one-piece flow).

## 8. Supuestos a confirmar antes de construir

1. **Consulta del ERP:** los nombres reales de tabla y columnas (orden, item number, planner code, cantidad, estatus
   de liberada) los define el usuario en el flujo de Node-RED; el contrato de EPS usa
   `{ workOrder, partNumber, plannerCode, qtyOrdered, qtyOpen, dueDate }`.
2. **Planner codes por línea:** se cargan con el catálogo (`secrets/catalog.sql`). Hace falta la lista.
3. **Cantidad reportada vs. contada:** al cerrar, el operador captura piezas buenas y scrap; EPS guarda también lo
   que contó Andon, sin bloquear si difieren.
4. **Plan sin cerrar al terminar el día:** las órdenes no completadas no pasan solas al plan siguiente; el supervisor
   las vuelve a agregar (siguen en la lista del ERP).
