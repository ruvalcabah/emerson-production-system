import { readFile } from 'node:fs/promises'
import { join } from 'node:path'

// SOLO DESARROLLO. BOM real de ejemplo para la simulación (selector "Dev"): orden activa, end item y BOM de Andon y
// del módulo BOM. El archivo es local y no va en git (repo público): .dev-data/sample-bom.json con el formato de
// docs/examples ({ source, payload: { meta, bom: [...] } }). Sin archivo, 404 y la simulación usa sus datos genéricos.
export default defineEventHandler(async () => {
  if (!import.meta.dev) throw createError({ statusCode: 404 })
  try {
    const file = JSON.parse(await readFile(join(process.cwd(), '.dev-data', 'sample-bom.json'), 'utf8'))
    const payload = file.payload ?? file
    const rows = payload.bom ?? []
    if (!Array.isArray(rows) || !rows.length) throw new Error('sin filas')
    return { meta: payload.meta ?? null, rows }
  }
  catch {
    throw createError({ statusCode: 404, statusMessage: 'Sin BOM de ejemplo (.dev-data/sample-bom.json)' })
  }
})
