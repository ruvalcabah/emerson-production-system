// WebSocket directo a Node-RED (nodo "websocket in/out" con la ruta indicada).
// Se reconecta solo y cierra la conexión al desmontar el componente.
// Ejemplo: const { data, status, send } = useNodeRedSocket('/ws/scan')
export function useNodeRedSocket<T = unknown>(path: string, reconnectMs = 3000) {
  const { public: config } = useRuntimeConfig()
  const data = ref<T | null>(null)
  const status = ref<NodeRedSocketStatus>('connecting')

  let socket: WebSocket | null = null
  let retry: ReturnType<typeof setTimeout> | undefined
  let stopped = false

  function connect() {
    const protocol = location.protocol === 'https:' ? 'wss' : 'ws'
    const route = path.startsWith('/') ? path : `/${path}`
    status.value = 'connecting'
    socket = new WebSocket(`${protocol}://${location.hostname}:${config.nodeRedPort}${route}`)

    socket.onopen = () => { status.value = 'open' }
    socket.onmessage = (event) => {
      // Node-RED suele enviar JSON; si no lo es, se entrega el texto tal cual
      try { data.value = JSON.parse(event.data) as T }
      catch { data.value = event.data as T }
    }
    socket.onclose = () => {
      status.value = 'closed'
      if (!stopped) retry = setTimeout(connect, reconnectMs)
    }
  }

  function send(payload: unknown) {
    if (socket?.readyState === WebSocket.OPEN) {
      socket.send(typeof payload === 'string' ? payload : JSON.stringify(payload))
    }
  }

  function close() {
    stopped = true
    clearTimeout(retry)
    socket?.close()
  }

  onMounted(connect)
  onBeforeUnmount(close)

  return { data, status, send, close }
}
