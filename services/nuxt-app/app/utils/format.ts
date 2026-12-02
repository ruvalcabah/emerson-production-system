// Formatos de texto, fecha y hora de la interfaz
import { formatDate } from '@vueuse/core'

/** Fecha y hora de la app: 12/01/2026 01:34:49 PM (tokens de VueUse useDateFormat) */
export const DATE_TIME_FORMAT = 'MM/DD/YYYY hh:mm:ss A'

/** Partes del reloj de la barra superior: 01:34:49 PM y 12/01/2026 */
export const TIME_FORMAT = 'hh:mm:ss A'
export const DATE_FORMAT = 'MM/DD/YYYY'
/** Hora corta para ejes y rangos: 01:34 PM */
export const SHORT_TIME_FORMAT = 'hh:mm A'

/** Fecha y hora con el formato de la app */
export function formatDateTime(date: Date): string {
  return formatDate(date, DATE_TIME_FORMAT)
}

/** Hora corta: 01:34 PM */
export function formatShortTime(date: Date): string {
  return formatDate(date, SHORT_TIME_FORMAT)
}

/** Duración legible: 2 h 05 min, 45 min */
export function formatDuration(ms: number): string {
  const totalMinutes = Math.max(0, Math.round(ms / 60_000))
  const hours = Math.floor(totalMinutes / 60)
  const minutes = totalMinutes % 60
  if (!hours) return `${minutes} min`
  return `${hours} h ${String(minutes).padStart(2, '0')} min`
}

/** molding-press → Molding Press */
export function slugToTitle(slug: string): string {
  return slug
    .split('-')
    .filter(Boolean)
    .map(word => word.charAt(0).toUpperCase() + word.slice(1))
    .join(' ')
}
