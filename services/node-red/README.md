# node-red

Runtime de los flujos (BOM API, Scan, Persistencia). Imagen propia (`Dockerfile`) sobre
`nodered/node-red:5.0.10-debian` (Node.js 24) con los nodos de `data/package.json` instalados al construir.
Arranca sin esperar a TimescaleDB.

## Puertos

| Host (`.env`) | Contenedor | Uso |
|---|---|---|
| `NR_HTTP_HOST_PORT` (1880) | 1880 | Editor y endpoints HTTP (`POST /bom`) |

## Dispositivos

Node-RED siempre inicia la conexión con cada dispositivo (escáner, multímetros, PLC, básculas, torques, HMIs): no se
publican puertos para ellos. Cada uno se define en `.env` de la PC como `<NOMBRE>_HOST` y `<NOMBRE>_PORT`
(convención 5n00: escáner 5100, siguiente 5200…) y los flujos los leen con `${SCANNER_HOST}` / `${SCANNER_PORT}`
(todo `.env` llega a Node-RED). `scripts\check.ps1` prueba la conexión TCP a cada par definido.

**Simular el escáner en desarrollo (PuTTY):** `compose.dev.yaml` publica `SCANNER_PORT` (5100) solo en desarrollo.
El flujo escucha con un nodo `tcp in` en modo servidor en `${SCANNER_PORT}` y PuTTY se conecta en modo *Raw* a
`localhost:5100`. Si el escáner real trabaja como servidor, en producción el flujo usa modo cliente hacia
`${SCANNER_HOST}:${SCANNER_PORT}`; si trabaja como cliente, también hay que publicar el puerto en `compose.yaml`.
Para simular dispositivos donde Node-RED es el cliente, el simulador debe escuchar (p. ej. Hercules SETUP, pestaña
*TCP Server*) y en `.env`: `<NOMBRE>_HOST=host.docker.internal` (desde el contenedor apunta a Windows).

## `/data` (bind mount a `data/`)

| Archivo | git | Respaldo |
|---|---|---|
| `settings.js` | sí | sí |
| `flows-<operación>.json` | sí | sí |
| `flows-<operación>_cred.json` | no | sí |
| `package.json`, `package-lock.json` | sí | sí |
| `node_modules/` (lo del Palette Manager) | no | no |
| `.config.*.json` | no | no |
| `lib/` | sí | — |

## Nodos

- Al construir, el `Dockerfile` instala lo de `data/package.json` en la imagen (`/usr/src/nodes`).
- **Instalar uno nuevo:** Palette Manager del editor. Queda en `data/node_modules` y se agrega a `package.json`;
  hacer commit de `package.json` y `package-lock.json` para que la próxima construcción lo incluya.
- **Reconstruir:** `docker compose up -d --build node-red` (también tras un `git pull` que cambie `package.json`).
- Los nodos que vienen en la imagen el Palette Manager no los puede actualizar ni quitar: se cambia la versión en
  `package.json` y se reconstruye.

Nodos base: `node-red-contrib-mssql-plus@0.13.1`, `node-red-contrib-postgresql@0.16.2`.

## Config nodes (al importar los flujos)

| Config node | Campo | Valor |
|---|---|---|
| MSSQL (mssql-plus) | Server / Port / Database | `${MSSQL_HOST}` / `${MSSQL_PORT}` / `${MSSQL_DATABASE}` |
| MSSQL (mssql-plus) | Username / Password | `{{{MSSQL_USER}}}` / `{{{MSSQL_PASSWORD}}}` (triple llave) |
| PostgreSQL | Host / Port / Database | tipo **env**: `PG_HOST` / `PG_PORT` / `PG_DATABASE` |
| PostgreSQL | User / Password | tipo **env**: `PG_USER` / `PG_PASSWORD` |
| TCP (Scan, modo cliente) | Host / Port | `${SCANNER_HOST}` / `${SCANNER_PORT}` |

- mssql-plus no evalúa `${VAR}` en credenciales; usa Mustache sobre `process.env`. Con doble llave escapa
  caracteres HTML; por eso triple llave. La contraseña no puede tener `"` ni `\`.
- En `flows-<operación>_cred.json` queda solo el placeholder, no el secreto.

## Flujos por operación

Cada PC carga `flows-<EPS_OPERATION>.json` (p. ej. `flows-moulding-press.json`). Todas las líneas con la misma
operación comparten ese archivo; lo propio de cada línea o estación se lee de `.env`
(`${EPS_PRODUCTION_LINE}`, `${EPS_STATION}`, IPs de dispositivos). Una operación nueva solo necesita su valor de
`EPS_OPERATION`: Node-RED arranca con flujos vacíos y crea el archivo al hacer deploy.

## Conectividad

`scripts\check.ps1` prueba desde dentro del contenedor DNS, TCP y login a SQL Server, y login a TimescaleDB.

| Falla | Causa probable | Qué revisar |
|---|---|---|
| `mssql.dns ENOTFOUND` | DNS corporativo no resuelve desde Docker | Probar `MSSQL_HOST` con la IP; VPN conectada; DNS de Docker Desktop |
| `mssql.tcp ETIMEDOUT` | Firewall / VPN / ruta | `Test-NetConnection <host> -Port 1433` desde Windows; si allí funciona y en el contenedor no, revisar VPN/proxy de Docker Desktop |
| `mssql.tcp ECONNREFUSED` | Puerto o instancia equivocada | Instancia nombrada → puerto fijo de la instancia |
| `mssql.login` | Credenciales, base o TLS | `MSSQL_*` en `.env` |
| `npm` falla con error de certificado (build o Palette Manager) | Proxy SSL corporativo | `HTTP(S)_PROXY` en `.env`; no usar `NODE_TLS_REJECT_UNAUTHORIZED=0` |

## Notas

- `settings.js` falla al arrancar si falta `NR_CREDENTIAL_SECRET` (falla explícita).
- Login del editor obligatorio: usuario `NR_ADMIN_USER` en `.env`; la contraseña se fija con `scripts\bootstrap.ps1 -SetAdminPassword`.
