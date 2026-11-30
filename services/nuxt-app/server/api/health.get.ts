// Healthcheck del contenedor (compose.yaml): responde si el servidor de Nuxt está arriba
export default defineEventHandler(() => ({ status: 'ok' }))
