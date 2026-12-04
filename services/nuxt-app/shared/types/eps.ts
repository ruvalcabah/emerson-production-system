// Tipos del contrato Node-RED ↔ frontend (public/openapi/node-red.yaml, publicado en /help/api).
// Las fechas llegan como texto ISO 8601; las páginas las convierten con new Date() al mostrarlas.

/** Motivo para desactivar una cavidad */
export type CavityReason = 'QUALITY' | 'MAINTENANCE' | 'OTHER'

/** Error de la API: código EPS_* y mensaje para el operador */
export interface EpsErrorBody {
  error: { code: string, message: string }
}

/** Tipo de artículo del ERP (COMPONENT_ITEM_TYPE / ASSEMBLY_ITEM_TYPE), tal como llega */
export type BomItemType = 'FINISHED GOOD' | 'MAKE ITEM' | 'PHANTOM ITEM' | 'PURCHASED ITEM' | 'BUY ITEM' | 'EXPENSE ITEM' | 'LITERATURE' | string

/**
 * Línea del BOM normalizada por Node-RED a partir de las columnas del ERP (consulta extendida, sin modificar):
 * level ← LEVEL, parentItem ← ASSEMBLY_ITEM, parentType ← ASSEMBLY_ITEM_TYPE, componentItem ← COMPONENT_ITEM,
 * itemType ← COMPONENT_ITEM_TYPE, description ← COMPONENT_DESCRIPTION, qtyPer ← QTY, operation ← OPERATION,
 * uom ← PRIMARY_UOM_CODE, plannerCode ← PLANNER_CODE. La cantidad por pieza final la calcula EPS (utils/bom.ts).
 */
export interface BomLine {
  level: number
  parentItem: string | null
  componentItem: string
  description?: string | null
  /** Cantidad por padre */
  qtyPer: number | null
  /** Cantidad por pieza final: si el flujo no la manda, la calcula interpretBom */
  qtyExtended?: number | null
  uom?: string | null
  parentType?: BomItemType | null
  itemType?: BomItemType | null
  /** Operación de la ruta donde se consume */
  operation?: number | null
  plannerCode?: string | null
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

/**
 * Rol de la sesión: sin iniciar sesión se es operador; "user" = usuario de la base (supervisor, gerente…, con los
 * permisos de su rol); "admin" = desarrollador (.env), con todo.
 */
export type UserRole = 'operator' | 'user' | 'admin'

/** Permisos de la interfaz (master.app_permissions()) */
export type Permission = 'users.manage' | 'scheduling.edit' | 'molds.edit' | 'bom.edit'

/** GET /api/auth/session (servidor de Nuxt) */
export interface SessionInfo {
  role: UserRole
  /** Usuario con el que inició sesión (null para operador) */
  user: string | null
  displayName: string | null
  /** Rol de la base (MANAGER, SUPERVISOR…); null para admin y operador */
  roleId: string | null
  roleName: string | null
  permissions: Permission[]
  /** Líneas asignadas; null = todas (admin o usuario con "todas las líneas") */
  lines: string[] | null
  /** Contraseña temporal: debe cambiarla antes de seguir */
  mustChangePassword: boolean
  /** Hasta cuándo dura la sesión si no hay actividad (ISO); null para operador */
  expiresAt: string | null
}

// ─── Gestión de usuarios (master.app_user / app_role, migración 018) ─────────

/** GET /api/users: usuario sin hash (master.v_app_user) */
export interface AppUser {
  userId: string
  username: string
  displayName: string
  employeeNumber: string | null
  email: string | null
  /** Gafete RFID (inicio de sesión por tarjeta) */
  badgeId: string | null
  roleId: string
  roleName: string
  permissions: Permission[]
  /** Nivel de escalación del rol (1 = más cercano al operador) */
  escalationLevel: number
  allLines: boolean
  lines: string[]
  active: boolean
  mustChangePassword: boolean
  locked: boolean
  lockedUntil: string | null
  lastLoginAt: string | null
  createdAt: string
  createdBy: string | null
  updatedAt: string
}

/** PUT /api/users: alta (sin userId, con contraseña temporal) o cambio */
export interface AppUserInput {
  userId?: string
  username: string
  displayName: string
  employeeNumber?: string | null
  email?: string | null
  /** Vacío = sin gafete */
  badgeId?: string | null
  roleId: string
  allLines: boolean
  lines: string[]
  active: boolean
  password?: string
}

/** GET /api/users/roles */
export interface AppRole {
  roleId: string
  name: string
  description: string | null
  permissions: Permission[]
  /**
   * Nivel de escalación: 1 = más cercano al operador (lead, técnico), luego supervisor, ingeniería/calidad, gerencia.
   * Por ahora informativo (escalar problemas y dar más derechos por nivel, a futuro)
   */
  escalationLevel: number
  /** De fábrica: no se borra */
  system: boolean
  userCount: number
  updatedAt: string
}

export interface AppRoleInput {
  roleId: string
  name: string
  description?: string | null
  permissions: Permission[]
  escalationLevel: number
}

/** GET /api/users/lines: líneas del catálogo para asignar */
export interface CatalogLine {
  lineId: string
  name: string
  areaId: string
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
  /** Totalizador de Node-RED al montar y el último registrado (null sin lectura) */
  counterStart: number | null
  counterNow: number | null
  /** Conciliación: (actual − al montar) contra los ciclos registrados desde el montaje */
  counterStatus: 'OK' | 'CYCLE_MISMATCH' | 'NO_COUNTER'
}

/** Código de scrap del procedimiento ICC-8.7-03 */
export interface ScrapCode {
  code: string
  description: string
  /** Categoría del procedimiento, p. ej. COILS:MOLDING, ADDITIONAL, SLEEVES */
  category: string | null
}

/** GET /api/andon/scrap-codes (local.station_scrap_context): catálogo y datos de la línea de la estación */
export interface ScrapContext {
  /** null: la línea no tiene catálogo asignado (motivo libre) */
  catalog: string | null
  /** Código de área de Oracle: CO, EN, AMT… */
  areaCode: string | null
  lineLetter: string | null
  lineId: string | null
  /** Categorías que se ofrecen primero según la operación */
  categories: string[]
  /** Operación de Oracle para la baja (Coils: 30 / 200) */
  oracleOperation: number | null
  /** Costo estándar (USD por pieza) del end item de la orden activa; null sin orden o sin costo del ERP */
  unitStdCost: number | null
  /** ICC-8.7-03: desde este valor (USD) la captura en Oracle la decide el ingeniero de calidad */
  qualityThreshold: number
  codes: ScrapCode[]
}

/** Respuesta de POST /api/andon/scrap */
export interface ScrapResult {
  eventId: string
  duplicate?: boolean
  workOrder?: string
  oracleReference: string | null
  /** qty × costo estándar (null sin costo) */
  scrapValue: number | null
  /** Valor ≥ umbral: la captura en Oracle la decide el ingeniero de calidad */
  qualityReview: boolean
}

/** POST /api/andon/scrap */
export interface ScrapInput {
  qty: number
  eventId: string
  scrapCode?: string
  cardFolio?: string
  causeCode?: string
  /** Motivo libre si la línea no tiene catálogo */
  reasonCode?: string
  note?: string
}

/** GET /api/andon/molds: catálogo de moldes de la planta para montar */
export interface MoldCatalogItem {
  moldId: string
  description: string | null
  cavityCount: number
}

/** Respuesta de las escrituras */
export interface EventOk {
  eventId: string
}

export interface StartWorkOrderResult extends EventOk {
  bomSnapshotId: string | null
  bomAvailable: boolean
}

/** Mensaje del WebSocket /ws/andon: estado de la estación o cola de Dispatch */
export type AndonSocketMessage =
  | { type: 'overview', data: StationOverview }
  | { type: 'dispatch', data: DispatchQueue }

// ─── Production Scheduling / Dispatch (docs/04) ──────────────────────────────
export type Priority = 'NORMAL' | 'HIGH' | 'URGENT'
export type PlanStatus = 'DRAFT' | 'RELEASED' | 'CLOSED'
/** Estatus de una orden en UNA estación (null = aún no la abre) */
export type StationOrderStatus = 'IN_PROGRESS' | 'PAUSED' | 'CLOSED' | 'CLOSED_PARTIAL'
/** Estatus de una orden en el plan (derivado de sus estaciones) */
export type PlanOrderStatus = 'PENDING' | 'IN_PROGRESS' | 'COMPLETED' | 'CARRIED_OVER'
export type Delivery = 'ON_TIME' | 'AT_RISK' | 'PAST_DUE'
export type PlanChangeType = 'RELEASE' | 'REORDER' | 'ADD' | 'REMOVE' | 'MOVE_LINE' | 'EDIT' | 'CARRY_OVER'
export type CloseStatus = 'CLOSED' | 'CLOSED_PARTIAL'

/** GET /api/scheduling/lines */
export interface PlanLine {
  lineId: string
  name: string
  areaId: string
  countTolerancePct: number
  plannerCodes: string[]
  /** Tiene operaciones de producción (las de soporte, como la supervisión, no se planean) */
  production: boolean
}

/** GET /api/scheduling/released-orders: orden liberada en el ERP (campos provisionales, docs/04 §8.1) */
export interface ReleasedOrder {
  workOrder: string
  partNumber: string
  plannerCode: string
  qtyOrdered: number
  qtyOpen: number
  dueDate: string | null
  /** Fecha de liberación en el ERP */
  releasedAt: string | null
  /** Fecha del plan donde ya está programada */
  scheduledOn: string | null
  /** Detenida en EPS (master.order_hold); null si no */
  hold: OrderHold | null
}

/** Motivos de hold (valores de la base) */
export type HoldReason = 'MATERIAL' | 'QUALITY' | 'ENGINEERING' | 'EQUIPMENT' | 'CUSTOMER' | 'OTHER'
export interface OrderHold {
  reason: HoldReason
  note: string | null
  heldAt: string
  heldBy: string | null
}

/** Orden del plan tal como se guarda (el orden del arreglo es la secuencia) */
export interface PlanOrderInput {
  workOrder: string
  partNumber: string
  qtyPlanned: number
  priority: Priority
  dueDate: string | null
  note: string | null
  carriedFrom: string | null
}

export interface PlanOrder extends PlanOrderInput {
  sequence: number
  removed: boolean
  movedTo: string | null
}

/** Plan del día de una línea */
export interface Plan {
  planId: string
  planDate: string
  lineId: string
  status: PlanStatus
  revision: number
  releasedAt: string | null
  closedAt: string | null
  note: string | null
  updatedAt: string
  orders: PlanOrder[]
  /** PUT /api/scheduling/plan: cambios registrados en la bitácora */
  changes?: number
  /** POST .../close: órdenes que quedaron para arrastre */
  carriedOver?: string[]
}

/** Bitácora de cambios del plan (event.plan_change) */
export interface PlanChange {
  eventId: string
  ts: string
  planId: string
  lineId: string
  revision: number
  changeType: PlanChangeType
  workOrder: string | null
  detail: Record<string, unknown> | null
  note: string | null
  hostname: string
  changedBy: string | null
}

export interface PlanProgressStation {
  stationId: string
  stationName: string
  operationId: string
  /** Empaque final: su cierre completa la orden */
  isFinal: boolean
  status: StationOrderStatus | null
  offPlan: boolean | null
  countMismatch: boolean
  qtyGood: number | null
  qtyScrap: number | null
  updatedAt: string | null
}

/** GET /api/scheduling/progress y /carry-over (vista master.v_plan_progress) */
export interface PlanProgress {
  planId: string
  planDate: string
  lineId: string
  planStatus: PlanStatus
  revision: number
  workOrder: string
  partNumber: string
  sequence: number
  qtyPlanned: number
  priority: Priority
  dueDate: string | null
  carriedFrom: string | null
  note: string | null
  orderStatus: PlanOrderStatus
  delivery: Delivery | null
  stations: PlanProgressStation[]
}

/** Reporte de piezas al cerrar una orden en la estación */
export interface CloseReport {
  status: CloseStatus
  qtyGood: number
  qtyScrap: number
  /** Obligatoria en CLOSED_PARTIAL (motivo) */
  note?: string
}

export interface CloseResult {
  eventId: string
  workOrder: string
  status: CloseStatus
  qtyGood: number
  /** Contadas por Andon; null si la estación no cuenta */
  qtyCounted: number | null
  /** Aviso de discrepancia (no bloquea) */
  countMismatch: boolean
}

export interface OpenDispatchResult {
  eventId: string
  workOrder: string
  offPlan: boolean
  planId: string | null
  bomAvailable: boolean
  previous: CloseResult | null
}

export interface DispatchQueueOrder {
  workOrder: string
  partNumber: string
  sequence: number | null
  qtyPlanned: number | null
  priority: Priority
  dueDate: string | null
  carriedFrom: string | null
  note: string | null
  offPlan: boolean
  stationStatus: StationOrderStatus | null
  qtyGood: number | null
  qtyScrap: number | null
  countMismatch: boolean | null
  /** Es la orden activa de la estación */
  active: boolean
}

/** Aviso de cambio del plan (visible hasta que el operador lo confirma) */
export interface PlanNotice {
  noticeId: string
  planId: string
  revision: number
  receivedAt: string
  changes: PlanChange[]
}

/** GET /api/dispatch/queue */
export interface DispatchQueue {
  planId: string | null
  planDate: string | null
  planStatus: PlanStatus | null
  revision: number | null
  /** Última vez que llegó el plan desde Operations */
  syncedAt: string | null
  /** Eventos aún no enviados a Operations */
  pendingEvents: number
  lastSentAt: string | null
  orders: DispatchQueueOrder[]
  notices: PlanNotice[]
}

// ─── Mold Inventory Control (docs/05) ────────────────────────────────────────
/** MOUNTED y UNMOUNTED (desmontado, sin almacenar) se derivan de las prensas; los demás, de los movimientos */
export type MoldStatusValue = 'IN_STORAGE' | 'MOUNTED' | 'UNMOUNTED' | 'IN_MAINTENANCE' | 'IN_REPAIR' | 'OUT_OF_SERVICE'
/** Movimientos que se registran en Mold Inventory Control */
export type MoldMovement = 'IN_STORAGE' | 'IN_MAINTENANCE' | 'IN_REPAIR' | 'OUT_OF_SERVICE'
export type PmAlert = 'OK' | 'DUE_SOON' | 'OVERDUE'
export type MaintenanceType = 'PREVENTIVE' | 'CORRECTIVE'
export type RunReconciliation = 'OPEN' | 'OK' | 'CYCLE_MISMATCH' | 'NO_COUNTER'

export interface DisabledCavity {
  cavityNo: number
  active: boolean
  reason: CavityReason | null
  note: string | null
  stationId: string
  changedAt: string
}

/** GET /api/molds/inventory (vista master.v_mold_inventory) */
export interface MoldInventoryItem {
  moldId: string
  description: string | null
  cavityCount: number
  enabled: boolean
  status: MoldStatusValue
  stationId: string | null
  mountedAt: string | null
  rackId: string | null
  level: number | null
  position: number | null
  homeRack: string | null
  homeLevel: number | null
  homePosition: number | null
  /** Almacenado fuera de su lugar habitual */
  outOfPlace: boolean
  totalCycles: number
  cyclesSincePm: number
  pmIntervalCycles: number | null
  pmAlert: PmAlert
  activeCavities: number
  disabledCavities: DisabledCavity[]
  /** Montajes con diferencia entre totalizador y ciclos registrados */
  mismatches: number
  lastActivity: string | null
  statusNote: string | null
  statusAt: string | null
  statusBy: string | null
}

/** GET /api/molds/racks */
export interface MoldRack {
  rackId: string
  name: string
  levels: number
  positions: number
  x: number | null
  y: number | null
  rotation: number
}

export interface MoldHistoryEntry {
  kind: 'RUN' | 'STATUS' | 'CAVITY'
  ts: string
  data: Record<string, unknown>
}

/** POST /api/molds/{moldId}/status */
export interface MoldStatusChange {
  status: MoldMovement
  rackId?: string
  level?: number
  position?: number
  maintenance?: MaintenanceType
  resetsPm?: boolean
  note?: string
}

/** Aviso al montar en la prensa: ubicación y cavidades desactivadas en otra prensa */
export interface MoldMountNotice {
  moldId: string
  status: MoldStatusValue
  stationId: string | null
  rackId: string | null
  level: number | null
  position: number | null
  outOfPlace: boolean
  homeRack: string | null
  homeLevel: number | null
  homePosition: number | null
  totalCycles: number
  pmAlert: PmAlert
  disabledCavities: DisabledCavity[]
}
