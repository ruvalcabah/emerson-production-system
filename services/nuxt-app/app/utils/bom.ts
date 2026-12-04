// BOM consolidado para el visor: solo los componentes vigilados del número de parte final (master.bom_watch),
// con las apariciones del mismo componente en distintos niveles sumadas en una sola fila.

// ─── Interpretación del BOM extendido ───────────────────────────────────────
// La consulta del ERP es global y no trae la ruta de cada fila: padre e hijo se relacionan por nivel
// (fila de nivel L con ASSEMBLY_ITEM = X ↔ filas de nivel L-1 con COMPONENT_ITEM = X). Reglas (docs/03 §4):
// - No se baja de un artículo comprado (PURCHASED / BUY): su estructura es del proveedor o de costeo; llega terminado.
//   Tampoco de un documento (LITERATURE): sus hijos son renglones de relleno ("NO I & M REQUIRED").
// - No se baja de un padre con cantidad 0 (p. ej. un kit de reparación de referencia dentro del BOM).
// - Cantidad por pieza final = cantidad por padre × Σ cantidad por pieza final de las apariciones del padre en el
//   nivel anterior (sumar por artículo es correcto aunque llegue por varios caminos: la multiplicación distribuye).
// - Los fantasmas (PHANTOM) no son material físico: sus hijos se consumen en la operación del padre.

/** Por qué una fila no se consume en piso */
export type BomSkipReason = 'ZERO_QTY' | 'ZERO_PARENT' | 'NOT_EXPLODED'

export interface InterpretedBomLine extends BomLine {
  /** Cantidad por pieza final calculada (0 si no se consume) */
  qtyExtended: number
  /** Se consume en piso */
  consumed: boolean
  skipReason: BomSkipReason | null
  /** Artículo agrupador sin existencias (fantasma) */
  phantom: boolean
}

/** Tipos que no se explotan: comprados y documentos */
const STOPS = new Set(['PURCHASED ITEM', 'BUY ITEM', 'LITERATURE'])
const typeOf = (value: string | null | undefined) => (value ?? '').trim().toUpperCase()

export function interpretBom(lines: BomLine[]): InterpretedBomLine[] {
  // Raíz: el padre de las filas de nivel 1
  const root = lines.find(l => l.level === 1)?.parentItem?.trim() ?? null
  const byLevel = new Map<number, BomLine[]>()
  for (const line of lines) byLevel.set(line.level, [...(byLevel.get(line.level) ?? []), line])
  const levels = [...byLevel.keys()].sort((a, b) => a - b)

  /** Por nivel: artículo → Σ cantidad por pieza final de sus apariciones que sí se explotan */
  const explodable = new Map<number, Map<string, number>>()
  const result = new Map<BomLine, InterpretedBomLine>()

  for (const level of levels) {
    const parents = explodable.get(level - 1)
    const next = new Map<string, number>()
    for (const line of byLevel.get(level)!) {
      const parent = line.parentItem?.trim() ?? ''
      const qtyPer = Number(line.qtyPer ?? 0)
      let parentQty: number | undefined
      let parentSkip: BomSkipReason | null = null
      if (level === 1) parentQty = parent === root || !root ? 1 : undefined
      else parentQty = parents?.get(parent)
      if (parentQty === undefined) {
        // El padre existe en el nivel anterior pero no se explota: es comprado / documento o quedó en 0
        parentSkip = STOPS.has(typeOf(line.parentType)) ? 'NOT_EXPLODED' : 'ZERO_PARENT'
        parentQty = 0
      }
      const qtyExtended = line.qtyExtended ?? qtyPer * parentQty
      const skipReason: BomSkipReason | null = parentSkip ?? (qtyPer <= 0 ? 'ZERO_QTY' : null)
      const interpreted: InterpretedBomLine = {
        ...line,
        qtyExtended: skipReason ? 0 : qtyExtended,
        consumed: !skipReason,
        skipReason,
        phantom: typeOf(line.itemType) === 'PHANTOM ITEM',
      }
      result.set(line, interpreted)
      if (!skipReason && !STOPS.has(typeOf(line.itemType))) {
        const key = line.componentItem.trim()
        next.set(key, (next.get(key) ?? 0) + interpreted.qtyExtended)
      }
    }
    explodable.set(level, next)
  }
  return lines.map(line => result.get(line)!)
}

/**
 * Material físico por pieza final: filas consumidas que no son fantasmas ni ensambles que se explotan (sus hijos ya
 * cuentan), sumadas por componente.
 */
export function bomMaterials(lines: BomLine[]): { componentItem: string, description: string | null, uom: string | null, itemType: string | null, operation: number | null, qtyPerUnit: number }[] {
  const interpreted = interpretBom(lines)
  const parents = new Set(interpreted.filter(l => l.consumed).map(l => `${l.level}|${l.parentItem?.trim()}`))
  const totals = new Map<string, { componentItem: string, description: string | null, uom: string | null, itemType: string | null, operation: number | null, qtyPerUnit: number }>()
  for (const line of interpreted) {
    if (!line.consumed || line.phantom) continue
    // Un ensamble fabricado que tiene hijos consumidos en el nivel siguiente ya está representado por sus hijos
    if (parents.has(`${line.level + 1}|${line.componentItem.trim()}`) && !STOPS.has(typeOf(line.itemType))) continue
    const key = line.componentItem.trim()
    const row = totals.get(key) ?? { componentItem: key, description: line.description ?? null, uom: line.uom ?? null, itemType: line.itemType ?? null, operation: line.operation ?? null, qtyPerUnit: 0 }
    row.qtyPerUnit += line.qtyExtended
    totals.set(key, row)
  }
  return [...totals.values()]
}

export interface ConsolidatedBomRow {
  componentItem: string
  /** Nombre corto configurado por el admin; si no hay, la descripción del ERP */
  label: string | null
  description: string | null
  uom: string | null
  /** Cantidad por pieza final: Σ qtyExtended (o qtyPer si el ERP no la trae) de todas sus apariciones */
  qtyPerUnit: number | null
  /** qtyPerUnit × cantidad de la orden (null sin cantidad) */
  qtyTotal: number | null
  /** Veces que aparece en el BOM */
  occurrences: number
  /** false: está en la lista del visor pero no en el BOM de esta orden */
  found: boolean
}

/**
 * Filtra y consolida. Las filas salen en el orden de la lista del visor (el que definió el admin).
 * La cantidad por pieza final la calcula interpretBom (o la manda el flujo en qtyExtended).
 */
export function consolidateBom(lines: BomLine[], watch: BomWatchItem[], qtyOrdered?: number | null): ConsolidatedBomRow[] {
  // Solo lo que se consume en piso, con su cantidad por pieza final ya calculada (interpretBom)
  const byComponent = new Map<string, BomLine[]>()
  for (const line of interpretBom(lines).filter(l => l.consumed)) {
    const key = line.componentItem.trim()
    byComponent.set(key, [...(byComponent.get(key) ?? []), line])
  }

  return watch.map((item) => {
    const matches = byComponent.get(item.componentItem.trim()) ?? []
    const quantities = matches.map(line => line.qtyExtended ?? line.qtyPer).filter((qty): qty is number => qty !== null && qty !== undefined)
    const qtyPerUnit = quantities.length ? quantities.reduce((sum, qty) => sum + Number(qty), 0) : null
    const first = matches[0]
    return {
      componentItem: item.componentItem,
      label: item.label,
      description: first?.description ?? null,
      uom: first?.uom ?? null,
      qtyPerUnit,
      qtyTotal: qtyPerUnit !== null && qtyOrdered ? qtyPerUnit * qtyOrdered : null,
      occurrences: matches.length,
      found: matches.length > 0,
    }
  })
}

/** Cantidad legible: hasta 4 decimales, sin ceros sobrantes */
export function formatQty(value: number | null): string {
  if (value === null) return '—'
  return new Intl.NumberFormat('es-MX', { maximumFractionDigits: 4 }).format(value)
}

/**
 * Filas de la consulta del ERP (POST /bom) → líneas del contrato. Mismo mapeo que el function node "bom-response"
 * del flujo 3 (docs/03); aquí lo usa la simulación de desarrollo con el BOM de ejemplo.
 */
export function bomLinesFromErpRows(rows: Record<string, unknown>[]): BomLine[] {
  const num = (v: unknown) => (v === null || v === undefined || v === '' ? null : Number(v))
  const str = (v: unknown) => (v === null || v === undefined ? null : String(v))
  return rows.map(r => ({
    level: num(r.LEVEL) ?? 1,
    parentItem: str(r.ASSEMBLY_ITEM),
    parentType: str(r.ASSEMBLY_ITEM_TYPE) as BomItemType | null,
    componentItem: String(r.COMPONENT_ITEM ?? '').trim(),
    itemType: str(r.COMPONENT_ITEM_TYPE) as BomItemType | null,
    description: str(r.COMPONENT_DESCRIPTION),
    qtyPer: num(r.QTY),
    operation: num(r.OPERATION),
    uom: str(r.PRIMARY_UOM_CODE),
    plannerCode: str(r.PLANNER_CODE),
  }))
}
