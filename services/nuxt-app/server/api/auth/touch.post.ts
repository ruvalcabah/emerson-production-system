// Renueva la actividad de la sesión (sesión deslizante de 4 h). El frontend lo llama cuando el usuario interactúa
// (teclado, ratón, toque), como máximo una vez por minuto.
export default defineEventHandler(event => readSession(event, true))
