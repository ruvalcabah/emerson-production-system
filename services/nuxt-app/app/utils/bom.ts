// BOM consolidado para el visor: solo los componentes vigilados del número de parte final (master.bom_watch),
// con las apariciones del mismo componente en distintos niveles sumadas en una sola fila.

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
 * Nota: si el ERP no entrega qtyExtended, se suma qtyPer; en BOM multinivel eso es la cantidad por padre, no por
 * pieza final (Node-RED debería entregar qtyExtended cuando el ERP la calcule).
 */
export function consolidateBom(lines: BomLine[], watch: BomWatchItem[], qtyOrdered?: number | null): ConsolidatedBomRow[] {
  const byComponent = new Map<string, BomLine[]>()
  for (const line of lines) {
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
