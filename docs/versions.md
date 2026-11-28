# Bitácora de versiones

Cada cambio de imagen o de nodo se registra aquí (regla 4). Antes de cambiar: `scripts\backup.ps1 -Label pre-upgrade`.

## Vigentes

| Componente | Versión | Desde | Notas |
|---|---|---|---|
| nodered/node-red | `4.1.18-debian` | 2026-11-27 | Línea 4.1 estable; 5.x excluida. Trae Node.js 20.20.2 (sin soporte upstream desde abr-2026). |
| timescale/timescaledb | `2.32.1-pg17` | 2026-11-27 | Variante community (compresión y políticas). |
| amacneil/dbmate | `2.38.2` | 2026-11-27 | |
| fnsys/dockhand | `v1.0.59` | 2026-11-27 | |
| node-red-contrib-mssql-plus | `0.13.1` | 2026-11-27 | Última publicada; requiere Node-RED ≥2, Node ≥18. |
| node-red-contrib-postgresql | `0.16.2` | 2026-11-27 | |

## Historial

| Fecha | Componente | De → A | Motivo |
|---|---|---|---|
| 2026-11-27 | (todos) | — → versiones iniciales | Fase 1 |
