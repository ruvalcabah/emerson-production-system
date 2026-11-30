// HTTP hacia Node-RED a través del proxy /nodered/** del servidor de Nuxt.
// Ejemplo: const bom = await nodeRedFetch('/bom', { method: 'POST', body: { workOrder } })
export function useNodeRed() {
  function nodeRedFetch<T>(path: string, options?: Parameters<typeof $fetch>[1]) {
    const route = path.startsWith('/') ? path : `/${path}`
    return $fetch<T>(`/nodered${route}`, options)
  }

  return { nodeRedFetch }
}
