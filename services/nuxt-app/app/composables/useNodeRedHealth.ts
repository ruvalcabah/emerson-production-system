import { useIntervalFn } from '@vueuse/core'

export type NodeRedHealth = 'checking' | 'online' | 'offline'

// ¿Responde Node-RED? Consulta real a través del proxy /nodered/ cada `intervalMs` mientras la página está abierta.
export function useNodeRedHealth(intervalMs = 15_000) {
  const status = ref<NodeRedHealth>('checking')
  const checkedAt = ref<Date | null>(null)

  async function check() {
    try {
      await $fetch('/nodered/', { method: 'HEAD', timeout: 5000 })
      status.value = 'online'
    }
    catch {
      status.value = 'offline'
    }
    checkedAt.value = new Date()
  }

  useIntervalFn(check, intervalMs, { immediateCallback: true })

  return { status, checkedAt, check }
}
