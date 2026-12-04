# 03 · Flujos de Node-RED — especificación (Fase 2)

Referencia para construir los flujos en el editor. **No son flujos listos**: el usuario los arma (a mano o con
Claude Web), los importa y hace las pruebas funcionales. El contrato HTTP completo está en
`services/nuxt-app/public/openapi/node-red.yaml` (publicado en `/help/api`); el esquema, en `docs/02`.

| # | Flujo | Disparador | Estado |
|---|---|---|---|
| — | Subflujos comunes (§1) | — | Especificado |
| 1 | Arranque de la estación | Al iniciar Node-RED | Especificado |
| 2 | Estado de la estación | `GET /api/station/overview` | Especificado |
| 3 | Consulta de BOM | `GET /api/bom/:workOrder` | Especificado |
| 3.1 | Visor de BOM | `GET`/`PUT /api/bom/watch/:endItem`, `GET /api/andon/bom` | Especificado |
| 4 | Activar orden | `POST /api/andon/work-order/start` (+ costo estándar del end item: `p_std_cost`, migración 016) | Pendiente |
| 5 | Cerrar orden | `POST /api/andon/work-order/end` | Pendiente |
| 6 | Molde y cavidades | `GET /api/andon/mold`, `POST …/mount`, `…/unmount`, `…/cavities/:n` | Pendiente |
| 7 | Scrap | `GET /api/andon/scrap-codes`, `POST /api/andon/scrap` (códigos ICC-8.7-03, `docs/06`; la base agrega orden, parte, molde, Mold Counter, ciclos y valor) | Pendiente |
| 8 | Publicador en vivo | WebSocket `/ws/andon` | Pendiente |
| 9 | Ciclos del PLC | Lectura del PLC | Pendiente |
| 10 | Datalogging | Lectura periódica | Pendiente |
| 11 | Scheduling (Operations) | `/api/scheduling/*` | Especificado (§6) |
| 12 | Aviso a estaciones (Operations) | Al liberar o cambiar el plan | Especificado (§6) |
| 13 | Plan y eventos entre PCs (Operations) | `GET /api/plan/:lineId`, `POST /api/dispatch/events` | Especificado (§6) |
| 14 | Dispatch y sondeo (estación) | `/api/dispatch/*`, cada 60 s, `POST /api/plan/notify` | Especificado (§6) |
| 15 | Mold Inventory Control (Supervisión) | `/api/molds/*` | Especificado (§7) |
| 16 | Totalizador de ciclos (prensa) | Señal de ciclo completado del PLC | Especificado (§7) |
| 17 | Aviso al montar (prensa) | `GET /api/andon/mold/notice/:moldId` | Especificado (§7) |

## 0. Convenciones

**Archivo:** todos van en `flows-<EPS_OPERATION>.json` (p. ej. `flows-molding-press.json`). Lo que cambia por
estación se lee del entorno, nunca se escribe fijo en el flujo.

**Variables de entorno** (todo `.env` llega a Node-RED; en nodos se usan como `${VAR}` o `env.get('VAR')`):

| Variable | Uso |
|---|---|
| `EPS_STATION` | `p_station` en todas las funciones (clave del catálogo, p. ej. `COILS-M6-MOLDING-PRESS-1`) |
| `EPS_HOSTNAME` | `p_hostname` en todas las funciones (queda en cada evento) |
| `EPS_AREA`, `EPS_PRODUCTION_LINE`, `EPS_OPERATION` | Bitácora de arranque |
| `MSSQL_*`, `PG_*` | Config nodes (ver `services/node-red/README.md`) |

**Config nodes:** uno de PostgreSQL (TimescaleDB local) y uno de MSSQL (ERP), configurados como indica
`services/node-red/README.md` § Config nodes. No crear más de uno de cada tipo por archivo de flujos.

**Base de datos:**
- Cada escritura es **una** llamada a una función `local.*` (una transacción). Nunca varias sentencias seguidas.
- Siempre con parámetros (`$1, $2…` y `msg.params`), nunca concatenando texto en el SQL.
- Las funciones devuelven una columna `jsonb`; las vistas, filas. El nodo `postgresql` deja las filas en `msg.payload`.

**HTTP:**
- `http in` → lógica → `http response`. Toda respuesta pasa por los subflujos de §1 (formato y errores).
- JSON de salida en camelCase (la base usa snake_case).
- El frontend llama por el proxy `/nodered/...`; las rutas aquí son las de Node-RED (`/api/...`).

## 1. Subflujos comunes

### 1.1 `eps-error` — error a respuesta HTTP

Entrada: el `msg` de un nodo `catch` (o un `msg.error` armado por el flujo). Salida: `msg.statusCode` y
`msg.payload = { error: { code, message } }` hacia `http response`.

Las funciones de la base fallan con `EPS_<CÓDIGO>: <mensaje>`. Si el error no trae ese formato, es un error de
conexión o inesperado:

```js
// Function node "eps-error": traduce el error a { error: { code, message } } y código HTTP
const HTTP = {
  EPS_INVALID_INPUT: 400, EPS_INVALID_BOM: 400, EPS_INVALID_CAVITY: 400, EPS_INVALID_REASON: 400,
  EPS_REASON_REQUIRED: 400,
  EPS_UNKNOWN_STATION: 404, EPS_UNKNOWN_MOLD: 404, EPS_WO_NOT_FOUND: 404,
  EPS_WO_ALREADY_ACTIVE: 409, EPS_NO_ACTIVE_WO: 409, EPS_MOLD_ALREADY_MOUNTED: 409, EPS_NO_MOLD_MOUNTED: 409,
  EPS_PART_NOT_IN_MOLD: 409,
  EPS_ERP_UNAVAILABLE: 503, EPS_DB_UNAVAILABLE: 503,
}
const text = String(msg.error?.message ?? msg.error ?? '')
const match = text.match(/(EPS_[A-Z_]+):\s*(.*)$/s)
let code = match ? match[1] : 'EPS_INTERNAL'
let message = match ? match[2].trim() : 'Error inesperado en Node-RED'
// Sin código EPS y con error de conexión a PostgreSQL: base no disponible
if (!match && /ECONNREFUSED|ETIMEDOUT|ENOTFOUND|terminat|connect/i.test(text)) {
  code = 'EPS_DB_UNAVAILABLE'
  message = 'La base de datos local no responde'
}
node.warn(`${code}: ${text}`)   // queda en el log de Node-RED con el texto original
msg.statusCode = HTTP[code] ?? 500
msg.payload = { error: { code, message } }
return msg
```

Para MSSQL (flujo 3) el propio flujo arma `EPS_ERP_UNAVAILABLE` / `EPS_WO_NOT_FOUND` antes de llegar aquí.

### 1.2 `to-camel` — snake_case a camelCase

```js
// Function node "to-camel": convierte las llaves de msg.payload (objeto o arreglo de objetos)
const camel = key => key.replace(/_([a-z0-9])/g, (_, c) => c.toUpperCase())
const convert = row => Object.fromEntries(Object.entries(row).map(([k, v]) => [camel(k), v]))
msg.payload = Array.isArray(msg.payload) ? msg.payload.map(convert) : convert(msg.payload)
return msg
```

Los valores `timestamptz` salen del nodo `postgresql` como `Date`; `http response` los serializa en ISO 8601,
que es lo que espera el frontend. Los `bigint` (conteos) salen como texto: convertir con `Number()` (ver flujo 2).

## 2. Flujo 1 — Arranque de la estación

**Objetivo:** registrar en `event.station_boot` cada arranque de Node-RED, con el hostname de la PC.

| | |
|---|---|
| Disparador | `inject` con "Inject once after 5 s" (da tiempo a que PostgreSQL acepte conexiones) |
| Base | `SELECT local.log_station_boot($1, $2, $3, $4, $5, $6) AS result` |
| Reintento | Si falla (base todavía arrancando), reintentar cada 10 s hasta 5 veces; después `node.error` |

`msg.params`:

```js
// Function node "boot-params"
msg.params = [
  env.get('EPS_STATION'),
  env.get('EPS_HOSTNAME'),
  env.get('EPS_AREA') || null,
  env.get('EPS_PRODUCTION_LINE') || null,
  env.get('EPS_OPERATION') || null,
  { flows: `flows-${env.get('EPS_OPERATION')}.json` },   // app_versions (jsonb, campos libres)
]
return msg
```

> `app_versions` es libre: se pueden agregar las versiones que se quieran rastrear (de Node-RED, de los nodos del
> PLC…).

**Resultado:** `msg.payload[0].result` → `{ "event_id": "…", "station_known": true }`.
Si `station_known` es `false`, la estación de `.env` no está en el catálogo: `node.warn` claro
("EPS_STATION no existe en master.station: cargar el catálogo con scripts\load-catalog.ps1"). El arranque se
registra igual; las demás funciones sí rechazarán la estación (`EPS_UNKNOWN_STATION`).

**Prueba:** reiniciar Node-RED y consultar:

```sql
SELECT ts, station_id, hostname, operation_id FROM event.station_boot ORDER BY ts DESC LIMIT 5;
```

## 3. Flujo 2 — Estado de la estación

**Objetivo:** datos del dashboard y de Andon.

| | |
|---|---|
| Disparador | `http in` `GET /api/station/overview` |
| Base | `SELECT * FROM local.v_station_overview WHERE station_id = $1` con `msg.params = [env.get('EPS_STATION')]` |
| Salida | 200 con `StationOverview` (camelCase) |

Si la estación todavía no ha operado no hay fila en la vista: responder un overview vacío (no 404), para que el
frontend muestre ceros:

```js
// Function node "overview": fila de la vista → StationOverview
const row = msg.payload[0]
const n = v => (v === null || v === undefined ? 0 : Number(v))   // bigint llega como texto
if (!row) {
  msg.payload = {
    stationId: env.get('EPS_STATION'), stationName: null, areaId: null, lineId: null, cellId: null, operationId: null,
    workOrder: null, partNumber: null, qtyOrdered: null, woStartedAt: null, moldId: null, moldMountedAt: null,
    cavityCount: null, activeCavities: null, woCycles: 0, woPieces: 0, woScrap: 0, woGood: 0,
    shiftId: null, shiftName: null, shiftStartsAt: null, shiftEndsAt: null,
    shiftCycles: 0, shiftPieces: 0, shiftScrap: 0, shiftGood: 0,
  }
  return msg
}
msg.payload = {
  stationId: row.station_id, stationName: row.station_name, areaId: row.area_id, lineId: row.line_id,
  cellId: row.cell_id, operationId: row.operation_id,
  workOrder: row.work_order, partNumber: row.part_number, qtyOrdered: row.qty_ordered, woStartedAt: row.wo_started_at,
  moldId: row.mold_id, moldMountedAt: row.mold_mounted_at, cavityCount: row.cavity_count, activeCavities: row.active_cavities,
  woCycles: n(row.wo_cycles), woPieces: n(row.wo_pieces), woScrap: n(row.wo_scrap), woGood: n(row.wo_good),
  shiftId: row.shift_id, shiftName: row.shift_name, shiftStartsAt: row.shift_starts_at, shiftEndsAt: row.shift_ends_at,
  shiftCycles: n(row.shift_cycles), shiftPieces: n(row.shift_pieces), shiftScrap: n(row.shift_scrap), shiftGood: n(row.shift_good),
}
return msg
```

> Sin fila en `local.station_context`, `stationName` llega `null` aunque la estación sí esté en el catálogo. Si se
> quiere el nombre desde el primer momento, consultar además `master.station` (opcional).

Errores: `catch` → `eps-error` → `http response`.

**Prueba:** `http://<EPS_HOSTNAME>:1880/api/station/overview` y el dashboard de `/` (las métricas dejan de mostrar
"—" y el aviso desaparece).

## 4. Flujo 3 — Consulta de BOM

**Objetivo:** el BOM extendido de una orden, tal como lo arma el ERP. Solo consulta: no guarda nada.

| | |
|---|---|
| Disparador | `http in` `GET /api/bom/:workOrder` (`msg.req.params.workOrder`) |
| Base | MSSQL (config node del ERP), con la **consulta extendida que ya usa `POST /bom/extended`, sin modificarla** (global, sin tabla de rutas) |
| Salida | 200 con `{ workOrder, endItem, fetchedAt, lines, payload }` |
| Errores | 404 `EPS_WO_NOT_FOUND`, 503 `EPS_ERP_UNAVAILABLE`, 400 `EPS_INVALID_INPUT` |

Pasos:

1. **Validar** `workOrder`: no vacío, máximo 50 caracteres, solo `[A-Za-z0-9_-]`. Si no: `EPS_INVALID_INPUT`.
2. **Consultar** el ERP con la orden **como parámetro** del nodo mssql-plus (no concatenada en el SQL).
3. **Sin filas:** `EPS_WO_NOT_FOUND` ("La orden <wo> no existe en el ERP").
4. **Error de conexión o timeout** del nodo mssql (`catch`): `EPS_ERP_UNAVAILABLE` ("El ERP no responde").
5. **Armar la respuesta:**

```js
// Function node "bom-response": filas de la consulta extendida (payload.bom de POST /bom/extended) → contrato.
const rows = msg.payload.bom ?? msg.payload
const num = v => (v === null || v === undefined || v === '' ? null : Number(v))
msg.payload = {
  workOrder: msg.req.params.workOrder,
  endItem: rows[0]?.ITEM_NUMBER ?? null,
  fetchedAt: new Date().toISOString(),
  // Líneas normalizadas: EPS calcula la cantidad por pieza final (utils/bom.ts → interpretBom)
  lines: rows.map(r => ({
    level: num(r.LEVEL) ?? 1,
    parentItem: r.ASSEMBLY_ITEM ?? null,
    parentType: r.ASSEMBLY_ITEM_TYPE ?? null,
    componentItem: String(r.COMPONENT_ITEM).trim(),
    itemType: r.COMPONENT_ITEM_TYPE ?? null,
    description: r.COMPONENT_DESCRIPTION ?? null,
    qtyPer: num(r.QTY),
    operation: num(r.OPERATION),
    uom: r.PRIMARY_UOM_CODE ?? null,
    plannerCode: r.PLANNER_CODE ?? null,
  })),
  payload: { meta: msg.payload.meta ?? null, rows },   // BOM completo tal cual ("BOM completo" en el módulo)
}
return msg
```

- **`lines` es obligatorio para el visor.** Sin `lines` el módulo BOM solo muestra el JSON y el visor queda vacío.
- **Interpretación en EPS** (`interpretBom`; la consulta no se cambia y no trae la ruta de cada fila):
  - Padre ↔ hijo por nivel: una fila de nivel L con `ASSEMBLY_ITEM = X` cuelga de las filas de nivel L−1 con
    `COMPONENT_ITEM = X`.
  - **No se baja** de artículos `PURCHASED ITEM` / `BUY ITEM` (estructura del proveedor o de costeo: llegan
    terminados) ni de `LITERATURE` (renglones de relleno), ni de padres con cantidad 0 (p. ej. un kit de reparación de
    referencia, cuyos hijos aparecen repetidos en niveles más profundos).
  - Cantidad por pieza final = `QTY` × Σ cantidades por pieza final del padre en el nivel anterior.
  - Los fantasmas (`PHANTOM ITEM`) no son material: sus hijos se consumen en la operación del padre.
  - Probado con dos respuestas reales (una bobina: 9 filas → 6 materiales; una válvula solenoide: 108 filas →
    59 consumidas, 44 materiales), guardadas como ejemplo en `docs/examples/` (fuera de git).
- **Subflujo reutilizable:** dejar los pasos 2–4 en un subflujo `erp-bom` (entrada: orden; salida: filas o error). El
  flujo 4 (activar orden) lo reutiliza para guardar la copia del BOM con `local.start_work_order`.
- Timeout del nodo mssql: 15 s (que el frontend, con 10 s, no espere de más: ajustar si el ERP es lento).

**Prueba:** módulo BOM del frontend (`/molding-press/bom`) con una orden real (requiere red de la empresa o VPN).

## 5. Flujo 3.1 — Visor de BOM

El admin marca, por **número de parte final**, qué componentes muestra el visor consolidado (`master.bom_watch`,
migración 008). El visor se usa en el módulo BOM (vista previa) y en Andon (orden activa).

### 5.1 `GET /api/bom/watch/:endItem`

```sql
SELECT component_item, label FROM master.bom_watch WHERE end_item = $1 ORDER BY sequence, component_item
```

Respuesta `{ endItem, items: [{ componentItem, label }] }`; sin filas, `items: []` (no 404).

### 5.2 `PUT /api/bom/watch/:endItem` (admin)

Cuerpo `{ items: [{ componentItem, label }] }` en el orden del visor. Una llamada:

```sql
SELECT master.set_bom_watch($1, $2::jsonb) AS items   -- $1 = endItem, $2 = JSON.stringify(msg.payload.items)
```

Respuesta `{ endItem, items: <resultado> }`. Errores con `eps-error` (`EPS_INVALID_INPUT` → 400).

> El permiso de admin lo aplica la interfaz (decisión del usuario: sin protección adicional en las rutas de
> Node-RED). La lista se guarda en la base de esta PC; la base central la distribuirá a las demás estaciones.

### 5.3 `GET /api/andon/bom`

Copia del BOM de la orden activa (la que guardó `local.start_work_order`); funciona aunque el ERP no responda.

```sql
SELECT b.work_order, b.end_item, b.fetched_at, b.payload, c.qty_ordered
FROM local.station_context c
JOIN event.bom_snapshot b USING (bom_snapshot_id)
WHERE c.station_id = $1                                   -- $1 = EPS_STATION
```

- Sin fila (sin orden activa, o activada sin BOM): responder `null`.
- **Flujo 4 (activar orden) debe guardar en `p_bom` el objeto completo del flujo 3** (`{ workOrder, endItem,
  fetchedAt, lines, payload }`), para que aquí se respondan sus `lines`:

```js
// Function node "active-bom"
const row = msg.payload[0]
msg.payload = row ? {
  workOrder: row.work_order, endItem: row.end_item, qtyOrdered: row.qty_ordered, fetchedAt: row.fetched_at,
  lines: row.payload?.lines ?? [], payload: row.payload?.payload ?? row.payload,
} : null
return msg
```

## 6. Flujos 11–14 — Production Scheduling y Dispatch (docs/04)

Endpoints, cuerpos y consultas exactas en el contrato (`/help/api`, etiquetas *Scheduling*, *Sincronización* y
*Dispatch*). Valores de la base en inglés; la API en camelCase (subflujo `to-camel`), salvo los eventos que viajan entre
Node-RED (`/api/dispatch/events`, snake_case tal cual).

| # | Dónde | Qué hace |
|---|---|---|
| 11 | Operations | `/api/scheduling/*`: líneas, órdenes liberadas del ERP (con `releasedAt` del ERP y `hold` de `master.order_hold`), plan (GET/PUT), liberar, mover, cerrar, arrastre, avance, bitácora y hold (`/hold`, `/hold/clear`: `master.set_order_hold` / `master.clear_order_hold`, migración 017). Funciones `master.*` |
| 12 | Operations | Aviso a las estaciones: después de liberar o publicar cambios (`changes > 0`), `POST http://<hostname>:1880/api/plan/notify` a cada `master.station.hostname` de la línea (de ambas líneas al mover). Sin respuesta: se ignora (la alcanza el sondeo) |
| 13 | Operations | `GET /api/plan/:lineId?since=n` (plan de hoy + cambios desde `n`) y `POST /api/events` (`master.ingest_events`, todos los flujos de eventos) |
| 14 | Estación | Sondeo cada 60 s y al recibir `POST /api/plan/notify` (ver abajo); `/api/dispatch/*` con funciones `local.*`; publicar `{ type: "dispatch", data: <cola> }` en `/ws/andon` cuando cambie la cola |

**Sondeo de la estación (flujo 14)** — un solo `inject` de 60 s más el endpoint de aviso, en serie (no en paralelo):

1. `GET http://${EPS_OPERATIONS_HOST}:1880/api/plan/<línea de la estación>?since=<max(revision) de local.plan_queue>`.
   Si responde un plan con `revision` mayor: `SELECT local.sync_plan_queue($1, $2::jsonb)` con `$1 = ${EPS_STATION}`
   y `$2` = la respuesta en snake_case. Si `changed`: publicar la cola por WebSocket.
   Sin respuesta (Operations fuera de línea): seguir con la copia local; no es error para el operador.
2. `SELECT local.record_dispatch_progress($1, $2)` (estación, hostname).
3. `SELECT local.pending_events()` → si algún flujo trae filas, `POST http://${EPS_OPERATIONS_HOST}:1880/api/events`.
   Con 200: por cada flujo con filas, `SELECT local.advance_sync_cursor('<flujo>', <max recorded_at de ese flujo>)`.
   Flujos: `dispatch_status`, `dispatch_progress`, `mold_mount`, `mold_cavity`, `mold_counter`. Con error: no avanzar
   el cursor (se reenvía en el siguiente ciclo; la inserción es idempotente).
4. Con molde montado: `SELECT local.record_mold_counter($1, $2, $3)` (estación, hostname, totalizador; flujo 16).

La línea de la estación sale del catálogo: `SELECT local.station_line(${EPS_STATION})`.
Variable de `.env`: `EPS_OPERATIONS_HOST` (nombre de la PC de Operations; `bootstrap.ps1` la exige si `EPS_MODULES`
incluye `dispatch`). En los flujos: `${EPS_OPERATIONS_HOST}`.

## 7. Flujos 15–17 — Mold Inventory Control (docs/05)

| # | Dónde | Qué hace |
|---|---|---|
| 15 | Supervisión y prensa | Prensa: `GET /api/andon/molds` (catálogo local `master.mold` para elegir al montar). Supervisión: `GET /api/molds/inventory` (`master.v_mold_inventory`), `GET /api/molds/racks`, `GET /api/molds/:moldId/history` (`master.mold_history`), `POST /api/molds/:moldId/status` (`master.set_mold_status`), `GET /api/molds/:moldId/mount-notice` (`master.mold_mount_notice`) |
| 16 | Prensa | **Mold Counter** (totalizador): el PLC da la señal de **ciclo completado** (on/off). En el flanco de subida: `totalizer = (flow.get('totalizer', 'persistent') ?? 0) + 1`, `flow.set('totalizer', totalizer, 'persistent')` y `SELECT local.record_cycle($1, $2, $3)` con `$3 = totalizer`. Al montar/desmontar (`/api/andon/mold/mount`, `/unmount`) pasar `p_plc_counter => flow.get('totalizer', 'persistent')` |
| 17 | Prensa | `GET /api/andon/mold/notice/:moldId`: pedir `GET http://${EPS_OPERATIONS_HOST}:1880/api/molds/:moldId/mount-notice` con tiempo de espera de 3 s; responder lo recibido (camelCase) o `null` si no responde o da 404 |

El contexto `persistent` (archivo en `/data/context`, `settings.js`) sobrevive reinicios y lo respalda `backup.ps1`.
Si el totalizador se pierde o se reinicia, la conciliación del montaje en curso saldrá con diferencia
(`CYCLE_MISMATCH`), que es lo esperado.

## 7.1 Flujo 18 — Usuarios (docs/08)

Solo en la estación de supervisión (Operations), donde vive `master.app_user`. Los llama **el servidor de Nuxt** (no el
navegador): revisa la sesión y el permiso `users.manage` antes y agrega `changedBy`. Respuestas en camelCase
(`to-camel`); errores `EPS_*` con el subflujo `eps-error`. `$hostname` = `${EPS_HOSTNAME}`.

| Endpoint | Consulta |
|---|---|
| `POST /api/auth/verify` `{username, password}` | `SELECT master.authenticate_user($1, $2, $hostname) AS r` → responder `r` con `user` en camelCase (`{result: OK\|INVALID\|LOCKED, user?, lockedUntil?}`). **Siempre 200**: el servidor de Nuxt decide el error. No registrar el cuerpo (trae la contraseña) |
| `POST /api/auth/badge` `{badge}` | `SELECT master.authenticate_badge($1, $hostname) AS r` → igual que `/verify` (siempre 200) |
| `POST /api/auth/password` `{username, current, password}` | `SELECT master.change_own_password($1, $2, $3, $hostname)` → usuario |
| `GET /api/users` | `SELECT * FROM master.v_app_user ORDER BY display_name` |
| `GET /api/users/roles` | `SELECT r.role_id, r.name, r.description, r.permissions, r.escalation_level, r.system, r.updated_at, (SELECT count(*) FROM master.app_user u WHERE u.role_id = r.role_id)::int AS user_count FROM master.app_role r ORDER BY r.escalation_level, r.name` |
| `GET /api/users/lines` | `SELECT line_id, name, area_id FROM master.line WHERE enabled ORDER BY area_id, name` |
| `PUT /api/users` (`AppUserInput` + `changedBy`) | `SELECT master.save_user($1::uuid, $2, $3, $4, $5, $6, $7, $8, $9::text[], $10, $11, $hostname, $12)` (userId, username, displayName, employeeNumber, email, badgeId, roleId, allLines, lines, active, password, changedBy) → usuario |
| `POST /api/users/:userId/password` `{password, changedBy}` | `SELECT master.reset_user_password($1::uuid, $2, $hostname, $3)` → usuario |
| `PUT /api/users/roles/:roleId` `{name, description, permissions, escalationLevel, changedBy}` | `SELECT master.save_role($1, $2, $3, $4::text[], $5::smallint, $hostname, $6)` → rol (agregar `userCount` con la consulta de roles) |
| `DELETE /api/users/roles/:roleId?changedBy=` | `SELECT master.delete_role($1, $hostname, $2)` |

Las contraseñas nunca se guardan en el contexto ni en `debug`; el hash nunca sale de la base (`v_app_user` no lo trae).

## 8. Pendiente

Flujos 4–10: se especifican en la siguiente entrega, junto con el rediseño del módulo BOM (componentes relevantes
por operación y visor consolidado).
