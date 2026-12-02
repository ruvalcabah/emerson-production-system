// Sesión actual (rol, usuario y vencimiento por inactividad). No renueva la actividad: el frontend la consulta
// periódicamente y eso no debe mantener viva una sesión abandonada.
export default defineEventHandler(event => readSession(event))
