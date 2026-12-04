# 04 · Production Scheduling y Production Dispatch (APROBADA el 2026-12-02)

Revisión 3 del 2026-12-02: respuestas del usuario a la revisión 1 (§7) y a los supuestos de la revisión 2 (§8). Lo que falta del usuario está en §10 y no bloquea el arranque.

**Implementación:** migraciones 009 (catálogo), 010 (plan, bitácora y eventos) y 011 (estación); contrato en
`/help/api`; flujos 11–14 en `docs/03` §6; pantallas `scheduling` y `dispatch` (simuladas con el selector *Dev*).
Al reordenar, solo se registran como movidas las órdenes que cambian de lugar relativo (`master.moved_items`). Dos módulos:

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
| 3 | Fuera de plan (vista) | Marcadas y con un **resaltado leve** en las listas |
| 4 | Cierre de la orden | Manual por el operador con **reporte de piezas** (puede seguir corriendo por scrap o para terminar consumibles). Al llegar a la cantidad planeada, la pantalla **sugiere** cerrarla. Abrir otra orden con una activa obliga a cerrar la anterior capturando sus piezas. El cierre en una estación **no completa la orden**: solo la completa la estación de **empaque final**. Hay **cierre parcial** (se deja inconclusa por alguna razón; no cuenta como terminada) |
| 5 | Cambios después de liberar | Reordenar la secuencia sí, durante el turno; cada cambio llega a las estaciones como **aviso de cambio**. Agregar o quitar órdenes también. Mover una orden a otra línea: caso muy especial, solo con nota obligatoria. Todo cambio queda en una **bitácora visible** |
| 6 | Sincronización | Sondeo cada **60 s** y, además, aviso inmediato cuando el supervisor libera o cambia el plan |
| 7 | Flujo entre estaciones | Una orden puede abrirse en todas las estaciones a la vez |
| 8 | Discrepancia de piezas | Si lo reportado difiere de lo que contó Andon, **aviso de discrepancia** (no bloquea) al operador y en el avance del supervisor |
| 9 | Órdenes que no se terminan en el día | Pasan a **urgentes** para el día siguiente; el supervisor las ve aparte para continuarlas o reajustarlas. El reajuste automático (algoritmo de reglas) se define más adelante |

## 3. Valores (en inglés, regla del proyecto)

| Campo | Valores |
|---|---|
| Estatus del plan | `DRAFT`, `RELEASED`, `CLOSED` |
| Estatus de una orden en una estación | `PENDING`, `IN_PROGRESS`, `PAUSED`, `CLOSED` (terminó su parte), `CLOSED_PARTIAL` (inconclusa) |
| Estatus de una orden en el plan | `PENDING`, `IN_PROGRESS`, `COMPLETED`, `REMOVED`, `MOVED`, `CARRIED_OVER` |
| Estatus general de la orden (vista del supervisor) | `RELEASED` (liberada en el ERP, sin programar), `SCHEDULED` (en un plan), `IN_PROGRESS`, `PAST_DUE` (vencida), `COMPLETED` |
| Entrega | `ON_TIME`, `AT_RISK`, `PAST_DUE` (contra la fecha compromiso del ERP) |
| Prioridad | `NORMAL`, `HIGH`, `URGENT` |
| Tipo de cambio del plan | `RELEASE`, `REORDER`, `ADD`, `REMOVE`, `MOVE_LINE`, `EDIT`, `CARRY_OVER` |
| Origen del cierre | `MANUAL`, `NEW_ORDER` (se cerró al abrir otra) |

La interfaz los traduce con i18n. Notas capturadas a mano: texto libre.

Reglas:

- **Completada** = la cerró (`CLOSED`) la estación de **empaque final** de la línea. Se marca en el catálogo
  (`master.line_operation.final_operation`). El cierre en cualquier otra estación solo termina la parte de esa estación.
- **Cierre parcial** (`CLOSED_PARTIAL`): pide motivo; la orden sigue abierta para el plan y puede reabrirse.
- **En curso** = alguna estación la abrió.
- **Entrega:** `PAST_DUE` si la fecha compromiso ya pasó sin completarse; `AT_RISK` si vence hoy y no está completa
  (regla inicial; se ajusta con el usuario).
- **Arrastre al día siguiente:** al cerrar el plan del día, sus órdenes no completadas quedan `CARRIED_OVER` y aparecen
  como **urgentes** en la lista de arrastre del día siguiente (§6). El supervisor decide si las continúa o las
  reajusta. El reajuste automático queda preparado como una función de reglas aparte (`master.suggest_sequence`),
  vacía hasta que se defina el algoritmo.

## 4. Esquema propuesto

**Catálogo:** planner code → línea (una línea puede tener varios códigos) y la operación de empaque final.

```sql
-- Operación que completa la orden (empaque final); una por línea
ALTER TABLE master.line_operation ADD COLUMN final_operation boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX line_operation_final_idx ON master.line_operation (line_id) WHERE final_operation;

-- Tolerancia del aviso de discrepancia (piezas reportadas vs. contadas por Andon), por línea
ALTER TABLE master.line ADD COLUMN count_tolerance_pct numeric(5,2) NOT NULL DEFAULT 2.0;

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
  carried_from uuid REFERENCES master.production_plan,  -- arrastrada de un plan anterior (llega como URGENT)
  due_date     date,                               -- fecha compromiso del ERP al programarla (para ON_TIME / PAST_DUE)
  moved_to     text REFERENCES master.line,        -- MOVE_LINE: solo con nota
  note         text,
  version      integer NOT NULL DEFAULT 1,
  updated_at   timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (plan_id, work_order)
);
CREATE UNIQUE INDEX plan_order_sequence_idx ON master.plan_order (plan_id, sequence) WHERE NOT removed;

-- Bitácora de cambios del plan (insert-only): se muestra en Scheduling y de aquí salen los avisos a las estaciones
CREATE TABLE event.plan_change (
  event_id    uuid NOT NULL DEFAULT gen_random_uuid(),
  ts          timestamptz NOT NULL DEFAULT now(),
  plan_id     uuid NOT NULL,
  revision    integer NOT NULL,
  change_type text NOT NULL CHECK (change_type IN ('RELEASE','REORDER','ADD','REMOVE','MOVE_LINE','EDIT','CARRY_OVER')),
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
  status        text NOT NULL CHECK (status IN ('IN_PROGRESS','PAUSED','CLOSED','CLOSED_PARTIAL')),
  off_plan      boolean NOT NULL DEFAULT false,
  qty_good      integer,                           -- al cerrar: piezas reportadas por el operador
  qty_scrap     integer,
  qty_counted   integer,                           -- al cerrar: lo que contó Andon (ciclos × cavidades)
  close_reason  text CHECK (close_reason IN ('MANUAL','NEW_ORDER')),
  count_mismatch boolean NOT NULL DEFAULT false,   -- reportado vs. contado fuera de la tolerancia de la línea
  note          text,                              -- obligatoria en CLOSED_PARTIAL (motivo)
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
| `master.close_plan` | Operations | Cierra el plan del día: las órdenes no completadas pasan a `CARRIED_OVER` (evento `CARRY_OVER`) |
| `master.carry_over` | Operations | Agrega órdenes arrastradas al plan de otro día como `URGENT` (`carried_from`) |
| `master.suggest_sequence` | Operations | Reservada para el algoritmo de reajuste por reglas (se define después); hoy devuelve la secuencia sin cambios |
| `master.change_plan` | Operations | Reordenar, agregar, quitar, editar o mover de línea un plan liberado; `revision + 1` y un evento por cambio. Solo órdenes no iniciadas en ninguna estación para quitar o mover; `MOVE_LINE` exige nota |
| `local.sync_plan_queue` | Estación | Reemplaza la copia local; devuelve los cambios desde la revisión anterior (para el aviso) |
| `local.open_dispatch` | Estación | Abre una orden (del plan o fuera de plan) en Andon (`local.start_work_order`) + `IN_PROGRESS`. Si hay otra activa, exige sus piezas y la cierra con `NEW_ORDER` en la misma transacción |
| `local.close_dispatch` | Estación | Cierre (`CLOSED`) o cierre parcial (`CLOSED_PARTIAL`, con motivo) con piezas buenas y scrap; marca `count_mismatch` y devuelve el aviso de discrepancia; llama a `local.end_work_order` |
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
  - **Arrastre:** órdenes no terminadas de días anteriores, como urgentes, para continuarlas o reajustarlas.
  - Estatus general de cada orden (liberada, programada, en curso, vencida, completada) y entrega (a tiempo, en
    riesgo, vencida).
  - **Avance:** matriz orden × estación con piezas/planeadas y estatus (cierres parciales y discrepancias
    señalados), última actualización de cada estación y la estación de empaque final como la que completa.
  - **Bitácora de cambios:** quién/cuándo/qué (liberación, reordenar, agregar, quitar, mover, arrastre), con nota.
- **Dispatch (estación):**
  - Plan de la línea en secuencia; la orden siguiente destacada; las órdenes fuera de plan, marcadas con un
    resaltado leve; las arrastradas, como urgentes.
  - **Abrir**, **Pausar**, **Cerrar** y **Cierre parcial** (con motivo). Diálogo de piezas buenas y scrap con lo
    contado por Andon como referencia y aviso de discrepancia si no coincide.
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

## 8. Revisión 2: supuestos y respuestas

| # | Supuesto | Respuesta |
|---|---|---|
| 1 | Campos de la consulta del ERP | Por ahora `{ workOrder, partNumber, plannerCode, qtyOrdered, qtyOpen, dueDate }`; el usuario da los reales después |
| 2 | Planner codes por línea | Recibidos el 2026-12-03 (`docs/Planner Codes.xlsx`, fuera de git; cargados en el catálogo cifrado). Cada código tiene **área** (asignada por el usuario) y descripción de familia; la línea es opcional (migración 013) |
| 3 | Reportado vs. contado | Se guardan ambos, sin bloquear, con **aviso de discrepancia** |
| 4 | Órdenes sin terminar en el día | Hay estatus generales (vencida, a tiempo, programada, liberada…); lo no terminado pasa a urgente al día siguiente, visible para continuarlo o reajustarlo; el algoritmo de reajuste se define después |

## 9. Datos de ejemplo (mockup) mientras llegan los reales

- **Planner codes** de ejemplo en el modo simulación del frontend (selector *Dev*) y en un archivo de ejemplo sin
  valores reales (`services/timescaledb-dbmate/seeds/planner_codes.example.sql`, p. ej. `PC-M6-A` → línea de
  desarrollo). Los reales van al catálogo cifrado.
- **Órdenes liberadas del ERP** simuladas en el modo simulación (no se simula el ERP en Node-RED: regla del
  proyecto); valores en inglés.

## 9.1 Órdenes en hold (2026-12-03, migración 017)

Una orden liberada en el ERP puede estar **detenida** (falta de material, calidad, ingeniería, equipo, cliente u otro).
El supervisor la pone en hold desde Scheduling (una orden o varias seleccionadas); es dato de EPS (el ERP no se
modifica): `master.order_hold` (hold vigente por orden) y `event.order_hold_log` (altas y liberaciones). Una orden en
hold no se agrega al plan; en el plan se marca con su badge. "Otro" exige nota. Endpoints `POST /api/scheduling/hold`
y `/api/scheduling/hold/clear`; `GET /api/scheduling/released-orders` agrega `hold` y `releasedAt` (fecha de liberación
del ERP, para ordenar y agrupar).

**Vista de las dos tarjetas** (liberadas y plan, estado independiente): búsqueda, filtros (estatus, entrega, planner
code y rango de fechas por fecha compromiso o de liberación, con atajos), campos visibles por fila en el engrane (por
omisión solo la fecha compromiso; se recuerda en el navegador), agrupar (fecha compromiso, fecha de liberación, entrega, estatus, motivo de hold, número de parte, planner code,
prioridad; hasta 3 niveles anidados, colapsables, con resumen al colapsar: partes, compromiso más próximo, vencidas y en
hold) y ordenar en hasta 3 niveles, cada uno ascendente o descendente (secuencia, fechas, work order, parte, cantidad,
estatus, prioridad). Selección múltiple, por uno o
varios grupos, y arrastre en grupo (las seleccionadas, o el grupo completo por la manija de su encabezado; un grupo
seleccionado arrastra toda la selección, en el orden en que se seleccionó, incluidas las órdenes de grupos colapsados).
En el plan: con la vista ordenada por secuencia (agrupada o no) se reordena arrastrando órdenes o grupos completos (cada
grupo es un bloque de la secuencia y los grupos se muestran en el orden de la secuencia); "Resecuenciar → Aplicar el
orden de la vista" convierte el orden y los grupos que se ven en la secuencia. Quitar del plan: ✕ en la fila, "Quitar
(n)" en la selección o arrastrando de regreso a las liberadas. En el plan, reordenar
arrastrando solo con la vista en secuencia sin agrupar.

## 10. Pendientes del usuario (no bloquean el arranque)

1. Campos reales de la consulta del ERP (§8.1).
2. Línea de los planner codes que aún no la tienen (§8.2): hoy 75 de 988 por coincidencia exacta de la descripción con el nombre de la línea; ACTUATORS, AM y FABRICATION no son áreas del catálogo.
3. Estación de empaque final de cada línea (para `final_operation`).
4. Algoritmo de reajuste por reglas (§3, arrastre).
5. Nombre de PC de cada estación en el catálogo (para los avisos).
