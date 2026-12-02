# 04 · Production Scheduling y Production Dispatch (PROPUESTA — no implementar hasta aprobación)

Revisión del 2026-12-02. Dos módulos que trabajan juntos:

| Módulo | Dónde | Quién | Qué hace |
|---|---|---|---|
| **Production Scheduling** (`scheduling`) | Estación de *Coils/Operations* | Supervisor (admin) | Arma el plan de producción (órdenes por estación, secuencia, cantidades), lo libera y ve el estatus de cada orden |
| **Production Dispatch** (`dispatch`) | Estaciones de operación | Operador | Recibe su listado de órdenes, las procesa en orden y actualiza su estatus |

Hoy ambos están registrados en el frontend como páginas provisionales (sin datos).

## 1. Flujo

```mermaid
flowchart LR
  subgraph OPS["Operations (central temporal)"]
    S["Scheduling: plan y órdenes"]
    V["Vista de estatus"]
  end
  subgraph ST["Estación de operación (cada PC)"]
    Q["Dispatch: cola local"]
    A["Andon: orden activa"]
  end
  S -- "baja: órdenes liberadas" --> Q
  Q -- "iniciar orden" --> A
  Q -- "sube: eventos de estatus" --> V
```

1. El supervisor crea un **plan** (turno o día; por línea) con sus **órdenes asignadas** a estaciones, en secuencia.
2. Al **liberar** el plan, las órdenes quedan disponibles para su estación.
3. La estación **descarga su cola** y la guarda localmente: sigue trabajando aunque Operations esté fuera de línea.
4. El operador **inicia** una orden desde Dispatch: se activa en Andon (`local.start_work_order`) y su estatus pasa a
   `IN_PROGRESS`. Pausar, completar o cerrar generan eventos de estatus.
5. Los eventos **suben** a Operations (y después a la base central); el supervisor ve el estatus por estación.

## 2. Valores (en inglés, regla del proyecto)

| Campo | Valores |
|---|---|
| Estatus del plan | `DRAFT`, `RELEASED`, `CLOSED` |
| Estatus de una orden despachada | `PENDING`, `IN_PROGRESS`, `PAUSED`, `COMPLETED`, `CANCELLED` |
| Prioridad | `NORMAL`, `HIGH`, `URGENT` |

La interfaz los traduce con i18n. Notas capturadas a mano: texto libre.

## 3. Esquema propuesto

**En Operations (dueño del plan; después, la base central):**

```sql
-- Plan de producción (lo crea el supervisor)
CREATE TABLE master.production_plan (
  plan_id     uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_date   date NOT NULL,
  shift_id    text REFERENCES master.shift_template,        -- opcional: plan por turno
  line_id     text REFERENCES master.line,                  -- opcional: plan por línea
  status      text NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT','RELEASED','CLOSED')),
  released_at timestamptz,
  released_by text,
  note        text,
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);

-- Órdenes asignadas a estaciones dentro del plan
CREATE TABLE master.dispatch_order (
  dispatch_id   uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  plan_id       uuid NOT NULL REFERENCES master.production_plan ON DELETE CASCADE,
  station_id    text NOT NULL REFERENCES master.station,
  sequence      smallint NOT NULL,                          -- orden de proceso en la estación
  work_order    text NOT NULL,
  part_number   text NOT NULL,
  qty_planned   integer NOT NULL CHECK (qty_planned > 0),
  priority      text NOT NULL DEFAULT 'NORMAL' CHECK (priority IN ('NORMAL','HIGH','URGENT')),
  planned_start timestamptz,
  note          text,
  cancelled     boolean NOT NULL DEFAULT false,             -- se cancela, no se borra (la estación pudo empezarla)
  version       integer NOT NULL DEFAULT 1,
  updated_at    timestamptz NOT NULL DEFAULT now(),
  UNIQUE (plan_id, station_id, sequence)
);
```

**En cada estación:**

```sql
-- Copia local de su cola (la descarga Node-RED; funciona sin conexión)
CREATE TABLE local.dispatch_queue ( ...mismas columnas de master.dispatch_order para su station_id..., synced_at timestamptz );

-- Eventos de estatus (solo inserción; suben a Operations)
CREATE TABLE event.dispatch_status (
  event_id    uuid NOT NULL DEFAULT gen_random_uuid(),
  ts          timestamptz NOT NULL DEFAULT now(),
  recorded_at timestamptz NOT NULL DEFAULT now(),
  station_id  text NOT NULL,
  hostname    text NOT NULL,
  dispatch_id uuid NOT NULL,
  work_order  text NOT NULL,
  status      text NOT NULL CHECK (status IN ('IN_PROGRESS','PAUSED','COMPLETED','CANCELLED')),
  qty_good    integer,                                      -- al completar: buenas registradas por Andon
  note        text,
  PRIMARY KEY (event_id, ts)
);
```

Funciones (una llamada = una transacción): `master.release_plan`, `local.sync_dispatch_queue` (reemplaza la cola
local con lo descargado), `local.start_dispatch` (activa la orden en Andon + evento `IN_PROGRESS`),
`local.set_dispatch_status` (pausar / completar). El estatus actual de una orden = su último evento.

## 4. Comunicación entre estaciones (lo nuevo)

Es la primera pieza de la sincronización con la central (`docs/02` §2). Mientras no exista la base central, la PC de
Operations hace de central temporal:

| Dirección | Mecanismo propuesto |
|---|---|
| Plan → estación | Node-RED de la estación consulta cada N s `GET http://<OPS_HOSTNAME>:1880/api/dispatch/<EPS_STATION>` y guarda la cola con `local.sync_dispatch_queue`. Si no responde, sigue con la última copia. |
| Estatus → Operations | Node-RED de la estación envía los eventos pendientes de `event.dispatch_status` (por `recorded_at`, con marca de lo ya enviado); Operations los inserta de forma idempotente (`event_id`). |

Variable nueva en `.env` de las estaciones: `EPS_OPERATIONS_HOST` (nombre de la PC de Operations).

## 5. Pantallas

- **Scheduling:** lista de planes (fecha, turno, línea, estatus); editor del plan con órdenes por estación
  (arrastrar para secuenciar, prioridad, cantidad); botón **Liberar**; tablero de estatus por estación (en vivo).
- **Dispatch:** cola de la estación en secuencia (siguiente orden destacada), botones **Iniciar / Pausar /
  Completar**, indicador de sincronización (última descarga, eventos pendientes de enviar).

## 6. Preguntas para aprobar

1. **Origen de las órdenes:** ¿el supervisor las escribe a mano, o se importan del ERP (MSSQL) por línea/fecha y él
   solo asigna y secuencia?
2. **Granularidad del plan:** ¿por turno, por día o por semana? ¿Por línea o por estación?
3. **¿Una estación puede iniciar una orden que no está en su cola?** (p. ej. urgencias). Propuesta: sí, queda
   registrada como "fuera de plan".
4. **Completar:** ¿por cantidad (al llegar a la cantidad planeada) o siempre manual por el operador?
5. **Reasignar:** ¿el supervisor puede mover una orden pendiente de una estación a otra después de liberar el plan?
6. **Frecuencia de descarga** de la cola en las estaciones (propuesta: 30 s, y al instante con un aviso por WebSocket
   cuando la red lo permita).
