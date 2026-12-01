// Formatos de texto, fecha y hora de la interfaz

const pad = (value: number) => String(value).padStart(2, '0')

/** MM/DD/YYYY - HH:mm:ss */
export function formatDateTime(date: Date): string {
  const day = `${pad(date.getMonth() + 1)}/${pad(date.getDate())}/${date.getFullYear()}`
  const time = `${pad(date.getHours())}:${pad(date.getMinutes())}:${pad(date.getSeconds())}`
  return `${day} - ${time}`
}

/** moulding-press → Moulding Press */
export function slugToTitle(slug: string): string {
  return slug
    .split('-')
    .filter(Boolean)
    .map(word => word.charAt(0).toUpperCase() + word.slice(1))
    .join(' ')
}
