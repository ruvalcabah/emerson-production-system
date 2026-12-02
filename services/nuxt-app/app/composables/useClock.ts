import { useDateFormat, useIntervalFn, useNow } from '@vueuse/core'
import { DATE_FORMAT, TIME_FORMAT } from '~/utils/format'

// Reloj (barra superior): hora y fecha por separado; se actualiza cada segundo mientras el componente existe
export function useClock() {
  // VueUse 15: el intervalo se da con scheduler (la opción interval ya no existe y sin esto actualiza en cada cuadro)
  const now = useNow({ scheduler: callback => useIntervalFn(callback, 1000) })
  const time = useDateFormat(now, TIME_FORMAT)
  const date = useDateFormat(now, DATE_FORMAT)
  // Día de la semana en español, con mayúscula inicial: "Martes"
  const weekdayRaw = useDateFormat(now, 'dddd', { locales: 'es-MX' })
  const weekday = computed(() => weekdayRaw.value.charAt(0).toUpperCase() + weekdayRaw.value.slice(1))

  return { now, time, date, weekday }
}
