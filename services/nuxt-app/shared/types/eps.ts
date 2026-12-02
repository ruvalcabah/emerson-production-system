// Tipos del contrato Node-RED ↔ frontend (public/openapi/node-red.yaml, publicado en /help/api).
// Las fechas llegan como texto ISO 8601; las páginas las convierten con new Date() al mostrarlas.

/** Motivo para desactivar una cavidad */
export type CavityReason = 'QUALITY' | 'MAINTENANCE' | 'OTHER'

/** Error de la API: código EPS_* y mensaje para el operador */
export interface EpsErrorBody {
  error: { code: string, message: string }
}

/** Línea del BOM normalizada por Node-RED a partir de las columnas del ERP */
export interface BomLine {
  level: number
  parentItem: string | null
  componentItem: string
  description?: string | null
  /** Cantidad por padre */
  qtyPer: number | null
  /** Cantidad por pieza final, si el ERP la trae (si no, el visor usa qtyPer) */
  qtyExtended?: number | null
  uom?: string | null
}

/** GET /api/bom/{workOrder} */
export interface Bom {
  workOrder: string
  endItem?: string
  fetchedAt: string
  /** Líneas normalizadas (las usa el visor); ausentes si el flujo aún no las arma */
  lines?: BomLine[]
  /** BOM completo como lo entrega el ERP */
  payload: Record<string, unknown>
}

/** Componente relevante de un número de parte final (master.bom_watch) */
export interface BomWatchItem {
  componentItem: string
  label: string | null
}

/** GET /api/bom/watch/{endItem} */
export interface BomWatch {
  endItem: string
  items: BomWatchItem[]
}

/** GET /api/andon/bom: copia del BOM guardada al activar la orden activa (null si no hay orden o se activó sin BOM) */
export interface ActiveBom {
  workOrder: string
  endItem: string
  qtyOrdered: number | null
  fetchedAt: string
  lines?: BomLine[]
  payload: Record<string, unknown>
}

/** Rol de la sesión: sin iniciar sesión se es operador */
export type UserRole = 'operator' | 'admin'

/** GET /api/auth/session (servidor de Nuxt) */
export interface SessionInfo {
  role: UserRole
  user: string | null
  /** Hasta cuándo dura la sesión si no hay actividad (ISO); null para operador */
  expiresAt: string | null
}

/** GET /api/station/overview (vista local.v_station_overview) */
export interface StationOverview {
  stationId: string
  stationName: string | null
  areaId: string | null
  lineId: string | null
  cellId: string | null
  operationId: string | null
  workOrder: string | null
  partNumber: string | null
  qtyOrdered: number | null
  woStartedAt: string | null
  moldId: string | null
  moldMountedAt: string | null
  cavityCount: number | null
  activeCavities: number | null
  woCycles: number
  woPieces: number
  woScrap: number
  woGood: number
  shiftId: string | null
  shiftName: string | null
  shiftStartsAt: string | null
  shiftEndsAt: string | null
  shiftCycles: number
  shiftPieces: number
  shiftScrap: number
  shiftGood: number
}

export interface MoldCavity {
  cavityNo: number
  active: boolean
  reason: CavityReason | null
  changedAt: string | null
}

/** GET /api/andon/mold (vista local.v_mold_status); null si no hay molde montado */
export interface MoldStatus {
  moldId: string
  moldMountedAt: string
  cavityCount: number
  activeCavities: number
  cavities: MoldCavity[]
  cyclesSinceMount: number
  baseCycleCount: number
}

/** Respuesta de las escrituras */
export interface EventOk {
  eventId: string
}

export interface StartWorkOrderResult extends EventOk {
  bomSnapshotId: string | null
  bomAvailable: boolean
}

/** Mensaje del WebSocket /ws/andon */
export interface AndonSocketMessage {
  type: 'overview'
  data: StationOverview
}
