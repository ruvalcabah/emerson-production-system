# Bitácora de versiones

Cada cambio de imagen o de nodo se registra aquí (regla 4). Antes de cambiar: `scripts\backup.ps1 -Label pre-upgrade`.

## Vigentes

| Componente | Versión | Desde | Notas |
|---|---|---|---|
| nodered/node-red | `5.0.10-debian` | 2026-11-30 | Base de `services/node-red/Dockerfile`. Node.js 24.22.3, Debian 13. |
| timescale/timescaledb | `2.32.1-pg17` | 2026-11-27 | Variante community (compresión y políticas). |
| amacneil/dbmate | `2.38.2` | 2026-11-27 | Servicio `timescaledb-dbmate`. |
| fnsys/dockhand | `v1.0.59` | 2026-11-27 | |
| node-red-contrib-mssql-plus | `0.13.1` | 2026-11-27 | Última publicada; requiere Node-RED ≥2, Node ≥18. |
| node-red-contrib-postgresql | `0.16.2` | 2026-11-27 | |
| node-red-contrib-cip-suite | `0.2.3` | 2026-11-30 | EtherNet/IP (CIP), depende de `st-ethernet-ip`. |
| node-red-contrib-open-protocol | `1.0.3` | 2026-11-30 | Atlas Copco Open Protocol (torques). Última publicación en 2020: sin mantenimiento activo. |
| node (base de nuxt-app) | `24.22.3-bookworm-slim` | 2026-11-30 | Node 24 LTS; Nuxt 4.7 requiere ^22.22.3 o ^24.15.0. |
| nuxt | `4.7.1` | 2026-11-30 | |
| vuetify / vite-plugin-vuetify | `4.3.5` / `2.1.3` | 2026-11-30 | Plugin propio (vuetify-nuxt-module solo tiene rc para Vuetify 4). |
| pinia / @pinia/nuxt / pinia-plugin-persistedstate | `4.1.0` / `1.0.3` / `4.7.1` | 2026-11-30 | |
| @mdi/font / typescript | `7.4.47` / `5.9.3` | 2026-11-30 | TypeScript 5.x por compatibilidad con las herramientas de Vue. |
| @nuxt/content | `3.17.0` | 2026-12-01 | Ayuda en `/help` desde Markdown (`content/`); SQLite nativo de Node (`node:sqlite`). |
| @nuxt/fonts / @nuxt/icon (+ @iconify-json/mdi) / @nuxt/image | `1.2.0` / `2.6.3` (`1.2.3`) / `2.2.1` | 2026-12-01 | IBM Plex Sans / Mono locales; íconos MDI sin API externa; `<NuxtImg>`. |
| @vueuse/nuxt / @vueuse/core | `15.0.0` / `15.0.0` | 2026-12-01 | Composables (`useNow`, `useDateFormat`, `useTimeAgo`…); cubre lo que daría dayjs. |
| sweetalert2 | `11.26.25` | 2026-12-01 | Avisos y confirmaciones (`useAlert`). |
| sortablejs | `1.15.7` | 2026-12-02 | Arrastrar y soltar en Production Scheduling (`useSortableList`): reordenar y pasar órdenes entre listas, con mouse o pantalla táctil. Tipos: `@types/sortablejs` `1.15.9` (dev). |
| @formkit/auto-animate | `0.10.2` | 2026-12-01 | Directiva `v-auto-animate` (listas que cambian). |
| nuxt-charts | `3.3.0` | 2026-12-01 | Gráficas (Unovis). |
| nuxt-qrcode | `0.4.10` | 2026-12-01 | Generar y leer códigos QR. |
| @tresjs/nuxt / @tresjs/core / three | `5.10.0` / `5.12.0` / `0.187.0` | 2026-12-01 | Escenas 3D. |
| nuxt-pdfmake / pdfmake | `0.1.3` / `0.3.14` | 2026-12-01 | Reportes PDF con IBM Plex Sans de @nuxt/fonts (sin CDN). |
| @scalar/nuxt | `0.6.92` | 2026-12-01 | Referencia de la API de Node-RED en `/help/api` (`public/openapi/node-red.yaml`); sin herramientas en la nube. |
| sass-embedded | `1.108.2` | 2026-11-30 | Compila los `.scss` propios (`app/assets/css/main.scss`). Vuetify usa sus estilos precompilados. |
| @nuxt/eslint / eslint | `1.17.0` / `10.16.0` | 2026-11-30 | Lint del frontend (`npm run lint`) y soporte de la extensión ESLint de VS Code. |
| @nuxtjs/i18n | `10.6.0` | 2026-12-02 | Idioma de la interfaz (español / inglés) elegido en Configuración; sin prefijo en las rutas. |
| bcryptjs | `3.0.3` | 2026-12-02 | Verifica la contraseña de admin contra el hash bcrypt en el servidor de Nuxt (`/api/auth/login`); sin dependencias. |
| vue-tsc | `3.3.14` | 2026-12-02 | Chequeo de tipos de Vue/TypeScript (`npm run typecheck`, vía `nuxi typecheck`); solo desarrollo. |
| @nuxt/devtools | `4.2.2` | 2026-11-30 | Herramientas de desarrollo en el navegador (Shift + Alt + D); no entra al build de producción. |

## Historial

| Fecha | Componente | De → A | Motivo |
|---|---|---|---|
| 2026-11-27 | (todos) | — → versiones iniciales | Fase 1 |
| 2026-11-30 | fnsys/dockhand | v1.0.59 → (eliminado) | Docker Desktop cubre la administración local |
| 2026-11-30 | fnsys/dockhand | (eliminado) → v1.0.59 | Reincorporado para monitorear el estado de los contenedores |
| 2026-11-30 | nuxt-app (nuevo) | — → versiones iniciales | Frontend de EPS |
| 2026-12-01 | nuxt-app | + @nuxt/content 3.17.0 | Sección de ayuda y runbook en `/help` |
| 2026-12-01 | nuxt-app | + fonts, icon, image, vueuse, sweetalert2, auto-animate, charts, qrcode, tresjs, pdfmake, scalar | Versiones con al menos 2 semanas de publicadas; no se agregaron VeeValidate (sin soporte de Nuxt 4 desde 2025), axios (`$fetch` ya lo cubre), nuxt-realtime (requiere Redis; los WebSocket vienen de Node-RED) ni dayjs-nuxt (sin cambios desde 2024; VueUse e Intl lo cubren) |
| 2026-11-30 | nodered/node-red | 4.1.18-debian → 5.0.10-debian | 5.0 es la línea vigente (latest) y 4.1 pasó a mantenimiento; sale de Node.js 20 (sin soporte) a Node.js 24. settings.js sin cambios (mismas opciones activas por defecto); orden de carga de nodos verificado igual. Nota de 5.0: el archivo de credenciales va junto al de flujos (aquí ya lo estaba). |
| 2026-12-02 | nuxt-app | + vue-tsc 3.3.14 (dev) | Chequeo de tipos del frontend; publicada el 2026-10-29 (más de 2 semanas) |
| 2026-12-02 | nuxt-app | + bcryptjs 3.0.3 | Inicio de sesión de admin con el hash bcrypt del editor de Node-RED; publicada el 2025-11-02 (más de 2 semanas) |
| 2026-12-02 | nuxt-app | + @nuxtjs/i18n 10.6.0 | Selección de idioma; publicada el 2026-07-30. No 10.7.0: publicada el 2026-11-25 (menos de 2 semanas) |
| 2026-12-02 | nuxt-app | + sortablejs 1.15.7, @types/sortablejs 1.15.9 (dev) | Arrastrar y soltar del plan de producción; publicadas el 2026-02-11 y 2025-10-24 (más de 2 semanas). Sin @vueuse/integrations: un composable propio cubre lo necesario |
