import { useEventListener, useIntervalFn, useThrottleFn } from '@vueuse/core'
import { useSessionStore } from '~/stores/session'

// Carga la sesión al abrir la app y la mantiene:
// - Actividad del usuario (teclado, ratón, toque) → renueva la sesión en el servidor, como máximo una vez por minuto.
// - Cada minuto revisa el vencimiento: tras 4 h sin actividad el servidor ya no la reconoce y se vuelve a operador.
export default defineNuxtPlugin(() => {
  const session = useSessionStore()
  // Sin await: la app monta de inmediato como operador y el rol se actualiza al llegar la respuesta
  session.refresh()

  const touch = useThrottleFn(() => {
    if (session.info.role !== 'operator') session.touch().catch(() => session.refresh())
  }, 60_000, true, false)

  for (const name of ['pointerdown', 'keydown', 'wheel', 'touchstart'] as const) {
    useEventListener(window, name, touch, { passive: true })
  }

  useIntervalFn(() => {
    if (session.info.role === 'operator' || !session.info.expiresAt) return
    if (Date.now() >= new Date(session.info.expiresAt).getTime()) session.refresh()
  }, 60_000)
})
