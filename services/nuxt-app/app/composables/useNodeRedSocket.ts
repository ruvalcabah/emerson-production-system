import { useWebSocket } from '@vueuse/core'

// WebSocket directo a Node-RED (nodo "websocket in/out" con la ruta indicada), sobre useWebSocket de VueUse:
// se reconecta solo, guarda los envíos mientras no hay conexión y cierra al desmontar el componente.
// Ejemplo: const { data, status, send } = useNodeRedSocket<ScanEvent>('/ws/scan')
export function useNodeRedSocket<T = unknown>(path: string, reconnectMs = 3000) {
  const { public: config } = useRuntimeConfig()
  const protocol = location.protocol === 'https:' ? 'wss' : 'ws'
  const route = path.startsWith('/') ? path : `/${path}`

  const socket = useWebSocket<string>(`${protocol}://${location.hostname}:${config.nodeRedPort}${route}`, {
    autoReconnect: { delay: reconnectMs },
  })

  // Node-RED suele enviar JSON; si no lo es, se entrega el texto tal cual
  const data = computed<T | null>(() => {
    const raw = socket.data.value
    if (raw == null) return null
    try { return JSON.parse(raw) as T }
    catch { return raw as T }
  })

  const statusMap = { OPEN: 'open', CONNECTING: 'connecting', CLOSED: 'closed' } as const
  const status = computed<NodeRedSocketStatus>(() => statusMap[socket.status.value])

  function send(payload: unknown) {
    socket.send(typeof payload === 'string' ? payload : JSON.stringify(payload))
  }

  return { data, status, send, close: socket.close }
}
