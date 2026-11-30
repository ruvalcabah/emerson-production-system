// Tipos compartidos entre app/ y server/ (Nuxt los importa automáticamente desde shared/types)

/** Estado de la conexión WebSocket con Node-RED */
export type NodeRedSocketStatus = 'connecting' | 'open' | 'closed'
