# Bitácora de versiones

Cada cambio de imagen o de nodo se registra aquí (regla 4). Antes de cambiar: `scripts\backup.ps1 -Label pre-upgrade`.

## Vigentes

| Componente | Versión | Desde | Notas |
|---|---|---|---|
| nodered/node-red | `4.1.18-debian` | 2026-11-27 | Base de `services/node-red/Dockerfile`. Línea 4.1 estable; 5.x excluida. Trae Node.js 20.20.2 (sin soporte upstream desde abr-2026). |
| timescale/timescaledb | `2.32.1-pg17` | 2026-11-27 | Variante community (compresión y políticas). |
| amacneil/dbmate | `2.38.2` | 2026-11-27 | Servicio `timescaledb-dbmate`. |
| fnsys/dockhand | `v1.0.59` | 2026-11-27 | |
| node-red-contrib-mssql-plus | `0.13.1` | 2026-11-27 | Última publicada; requiere Node-RED ≥2, Node ≥18. |
| node-red-contrib-postgresql | `0.16.2` | 2026-11-27 | |
| node (base de nuxt-app) | `24.22.3-bookworm-slim` | 2026-11-30 | Node 24 LTS; Nuxt 4.7 requiere ^22.22.3 o ^24.15.0. |
| nuxt | `4.7.1` | 2026-11-30 | |
| vuetify / vite-plugin-vuetify | `4.3.5` / `2.1.3` | 2026-11-30 | Plugin propio (vuetify-nuxt-module solo tiene rc para Vuetify 4). |
| pinia / @pinia/nuxt / pinia-plugin-persistedstate | `4.1.0` / `1.0.3` / `4.7.1` | 2026-11-30 | |
| @mdi/font / typescript | `7.4.47` / `5.9.3` | 2026-11-30 | TypeScript 5.x por compatibilidad con las herramientas de Vue. |
| sass-embedded | `1.108.2` | 2026-11-30 | Compila las variables SASS de Vuetify (`app/assets/styles/settings.scss`). |
| @nuxt/eslint / eslint | `1.17.0` / `10.16.0` | 2026-11-30 | Lint del frontend (`npm run lint`) y soporte de la extensión ESLint de VS Code. |

## Historial

| Fecha | Componente | De → A | Motivo |
|---|---|---|---|
| 2026-11-27 | (todos) | — → versiones iniciales | Fase 1 |
| 2026-11-30 | fnsys/dockhand | v1.0.59 → (eliminado) | Docker Desktop cubre la administración local |
| 2026-11-30 | fnsys/dockhand | (eliminado) → v1.0.59 | Reincorporado para monitorear el estado de los contenedores |
| 2026-11-30 | nuxt-app (nuevo) | — → versiones iniciales | Frontend de EPS |
