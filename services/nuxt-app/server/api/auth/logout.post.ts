// Cierra la sesión: vuelve al rol de operador
export default defineEventHandler(async (event): Promise<SessionInfo> => {
  const session = await getAppSession(event)
  await session.clear()
  return { role: 'operator', user: null, expiresAt: null }
})
