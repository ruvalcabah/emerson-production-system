// Tipos del contrato Node-RED ↔ frontend (public/openapi/node-red.yaml, publicado en /help/api).
// Las fechas llegan como texto ISO 8601; las páginas las convierten con new Date() al mostrarlas.

/** Motivo para desactivar una cavidad */
export type CavityReason = 'QUALITY' | 'MAINTENANCE' | 'OTHER'

/** Error de la API: código EPS_* y mensaje para el operador */
export interface EpsErrorBody {
  error: { code: string, message: string }
}

/** GET /api/bom/{workOrder} */
export interface Bom {
  workOrder: string
  endItem?: string
  fetchedAt: string
  /** BOM completo como lo entrega el flujo (estructura por definir) */
  payload: Record<string, unknown>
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
