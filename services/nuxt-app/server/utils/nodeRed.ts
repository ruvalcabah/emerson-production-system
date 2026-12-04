import type { H3Event } from 'h3'

// Llamadas del servidor de Nuxt a Node-RED (red interna de compose). Se usan para lo que exige sesión: inicio de
// sesión de usuarios y gestión de usuarios (el servidor revisa el permiso antes de llamar).
// Los errores de Node-RED ({ error: { code, message } }) pasan tal cual al navegador.
interface NodeRedErrorLike {
  statusCode?: number
  data?: unknown
}

export async function nodeRedServer<T>(event: H3Event, path: string, options: Parameters<typeof $fetch>[1] = {}): Promise<T> {
  const { nodeRedUrl } = useRuntimeConfig(event)
  try {
    return await $fetch<T>(`${nodeRedUrl}${path}`, { timeout: 10_000, ...options }) as T
  }
  catch (error) {
    const err = error as NodeRedErrorLike
    const body = err.data as { error?: { code?: string } } | undefined
    if (body?.error?.code) {
      throw createError({ statusCode: err.statusCode ?? 400, statusMessage: 'Node-RED', data: body })
    }
    if (err.statusCode === 404) {
      throw createError({
        statusCode: 404,
        statusMessage: 'Not Found',
        data: { error: { code: 'EPS_ENDPOINT_MISSING', message: 'El flujo de Node-RED aún no expone este endpoint.' } },
      })
    }
    throw createError({
      statusCode: 503,
      statusMessage: 'Node-RED unavailable',
      data: { error: { code: 'EPS_NODE_RED_UNAVAILABLE', message: 'Node-RED no responde. Revise que el servicio esté en línea.' } },
    })
  }
}
