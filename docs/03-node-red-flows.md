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
| 4 | Activar orden | `POST /api/andon/work-order/start` | Pendiente |
| 5 | Cerrar orden | `POST /api/andon/work-order/end` | Pendiente |
| 6 | Molde y cavidades | `GET /api/andon/mold`, `POST …/mount`, `…/unmount`, `…/cavities/:n` | Pendiente |
| 7 | Scrap | `POST /api/andon/scrap` | Pendiente |
| 8 | Publicador en vivo | WebSocket `/ws/andon` | Pendiente |
| 9 | Ciclos del PLC | Lectura del PLC | Pendiente |
| 10 | Datalogging | Lectura periódica | Pendiente |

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
| Base | MSSQL (config node del ERP), con la misma consulta que ya usa `POST /bom` |
| Salida | 200 con `{ workOrder, endItem, fetchedAt, payload }` |
| Errores | 404 `EPS_WO_NOT_FOUND`, 503 `EPS_ERP_UNAVAILABLE`, 400 `EPS_INVALID_INPUT` |

Pasos:

1. **Validar** `workOrder`: no vacío, máximo 50 caracteres, solo `[A-Za-z0-9_-]`. Si no: `EPS_INVALID_INPUT`.
2. **Consultar** el ERP con la orden **como parámetro** del nodo mssql-plus (no concatenada en el SQL).
3. **Sin filas:** `EPS_WO_NOT_FOUND` ("La orden <wo> no existe en el ERP").
4. **Error de conexión o timeout** del nodo mssql (`catch`): `EPS_ERP_UNAVAILABLE` ("El ERP no responde").
5. **Armar la respuesta:**

```js
// Function node "bom-response": la estructura de payload la define el usuario (por ahora, las filas del ERP)
msg.payload = {
  workOrder: msg.req.params.workOrder,
  endItem: msg.payload[0]?.<columna_del_numero_de_parte_final> ?? null,
  fetchedAt: new Date().toISOString(),
  payload: { lines: msg.payload },   // BOM completo; el frontend lo muestra sin suponer columnas
}
return msg
```

- Mientras la estructura definitiva no exista, `payload: { lines: [...] }` con las filas tal cual basta: el módulo BOM
  busca la lista de objetos más grande y la muestra como tabla.
- **Subflujo reutilizable:** dejar los pasos 2–4 en un subflujo `erp-bom` (entrada: orden; salida: filas o error). El
  flujo 4 (activar orden) lo reutiliza para guardar la copia del BOM con `local.start_work_order`.
- Timeout del nodo mssql: 15 s (que el frontend, con 10 s, no espere de más: ajustar si el ERP es lento).

**Prueba:** módulo BOM del frontend (`/molding-press/bom`) con una orden real (requiere red de la empresa o VPN).

## 5. Pendiente

Flujos 4–10: se especifican en la siguiente entrega, junto con el rediseño del módulo BOM (componentes relevantes
por operación y visor consolidado).
