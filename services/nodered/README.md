# nodered

Runtime de los flujos (BOM API, Scan, Persistencia). Imagen `nodered/node-red:4.1.18-debian` (Node.js 20).

## Puertos

| Host (`.env`) | Contenedor | Uso |
|---|---|---|
| `NR_HTTP_HOST_PORT` (1880) | 1880 | Editor y endpoints HTTP (`POST /bom`) |
| `SCANNER_TCP_HOST_PORT` (5100) | `SCANNER_TCP_PORT` (5100) | Listener TCP del escáner (nodo `tcp in` en modo server) |

En Windows, el escáner necesita una regla de entrada en el firewall:
`New-NetFirewallRule -DisplayName "pokayoke scanner" -Direction Inbound -Protocol TCP -LocalPort 5100 -Action Allow`

## `/data` (bind mount a `data/`)

| Archivo | git | Respaldo |
|---|---|---|
| `settings.js` | sí | sí |
| `flows.json` | sí | sí |
| `flows_cred.json` | no | sí |
| `package.json`, `package-lock.json` | sí | sí |
| `node_modules/`, `.config.*.json` | no | no |
| `lib/` | sí | — |

## Instalar nodos

Siempre dentro del contenedor, nunca `npm` desde Windows en `data/`:

```powershell
scripts\nr-install.ps1 node-red-contrib-xyz@1.2.3   # versión exacta
scripts\nr-install.ps1 -Sync                        # tras clonar o restaurar
```

También funciona el Palette Manager del editor; después hay que versionar `package.json` y `package-lock.json`.

Nodos base: `node-red-contrib-mssql-plus@0.13.1`, `node-red-contrib-postgresql@0.16.2`.

## Config nodes (al importar los flujos)

| Config node | Campo | Valor |
|---|---|---|
| MSSQL (mssql-plus) | Server / Port / Database | `${MSSQL_HOST}` / `${MSSQL_PORT}` / `${MSSQL_DATABASE}` |
| MSSQL (mssql-plus) | Username / Password | `{{{MSSQL_USER}}}` / `{{{MSSQL_PASSWORD}}}` (triple llave) |
| PostgreSQL | Host / Port / Database | tipo **env**: `PG_APP_HOST` / `PG_APP_PORT` / `PG_DATABASE` |
| PostgreSQL | User / Password | tipo **env**: `PG_APP_USER` / `PG_APP_PASSWORD` |
| TCP in (Scan) | Port | `${SCANNER_TCP_PORT}` |

- mssql-plus no evalúa `${VAR}` en credenciales; usa Mustache sobre `process.env`. Con doble llave escapa
  caracteres HTML; por eso triple llave. La contraseña no puede tener `"` ni `\`.
- En `flows_cred.json` queda solo el placeholder, no el secreto.

## Conectividad

`scripts\check.ps1` prueba desde dentro del contenedor DNS, TCP y login a SQL Server, y login a TimescaleDB.

| Falla | Causa probable | Qué revisar |
|---|---|---|
| `mssql.dns ENOTFOUND` | DNS corporativo no resuelve desde Docker | Probar `MSSQL_HOST` con la IP; VPN conectada; DNS de Docker Desktop |
| `mssql.tcp ETIMEDOUT` | Firewall / VPN / ruta | `Test-NetConnection <host> -Port 1433` desde Windows; si allí funciona y en el contenedor no, revisar VPN/proxy de Docker Desktop |
| `mssql.tcp ECONNREFUSED` | Puerto o instancia equivocada | Instancia nombrada → puerto fijo de la instancia |
| `mssql.login` | Credenciales, base o TLS | `MSSQL_*` en `.env` |
| `npm` falla con error de certificado | Proxy SSL corporativo | `HTTP(S)_PROXY` en `.env`; no usar `NODE_TLS_REJECT_UNAUTHORIZED=0` |

## Notas

- `settings.js` falla al arrancar si falta `NR_CREDENTIAL_SECRET` (falla explícita).
- Login del editor opcional: se activa con `scripts\bootstrap.ps1 -SetAdminPassword`; vacío = sin login.
- Node.js 20 de la variante Debian ya no recibe soporte upstream; cambiar de imagen es una decisión explícita (`docs/versions.md`).
