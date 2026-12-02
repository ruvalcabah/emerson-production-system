# 01 · Arquitectura y estructura del repo

Estado: aprobada (Fase 0, 2026-11-27), con los ajustes de la tabla "Cambios posteriores".

## 0. Decisiones tomadas (respuestas Fase 0, 2026-11-27)

| # | Decisión | Respuesta | Consecuencia en el diseño |
|---|---|---|---|
| 1 | Host | Producción en **PCs Windows con Docker Desktop**, repo clonado en **`C:\emerson-production-system`**. | Bind mounts sobre NTFS (sin semántica real de UID; `chown` no aplica). Scripts en **PowerShell compatible con 5.1** (siempre presente en Windows). |
| 2 | Escáner | **Un solo escáner manual, TCP/IP.** | Solo se publica el puerto TCP. Se elimina del alcance todo lo serial/USB. |
| 3 | Puertos de host | **1880** (editor + `POST /bom`). Los dispositivos no publican puertos: Node-RED se conecta a ellos. | Defaults de `.env.example`; `bootstrap` falla con mensaje claro si están ocupados. Postgres `5432` y Dockhand `3000`, accesibles por nombre de la PC. |
| 4 | Retención/compresión | Se define después. | Sin migración de políticas en la Fase 2. Se agrega cuando se defina. |

### Cambios posteriores (2026-11-30)

| Cambio | Antes | Ahora |
|---|---|---|
| Nombre del servicio | `nodered` | `node-red` |
| Login del editor | Obligatorio | Fue opcional y volvió a ser obligatorio (2026-11-30) |
| Arranque de node-red | `depends_on` timescaledb + migraciones | Sin `depends_on` |
| Nodos de Node-RED | `node_modules` en el bind mount, `nr-install.ps1` | `Dockerfile` instala `data/package.json` en la imagen al construir; Palette Manager para nodos nuevos |
| Usuarios de base | Superusuario + rol de app con privilegios mínimos (`db-roles`) | Un solo usuario `POSTGRES_USER` (superusuario), también para Node-RED |
| Servicio de migraciones | `db-migrate` | `timescaledb-dbmate` |
| Dockhand | Servicio en `127.0.0.1:3000` | Puerto 3000 en todas las interfaces (acceso por nombre de la PC) con autenticación obligatoria |
| Migraciones | `YYYYMMDDHHMMSS_*.sql` | `NNN_*.sql` |
| Nombre del proyecto | `work-order-pokayoke` / `wo-pokayoke` | Directorio `emerson-production-system`; `eps` en compose, volúmenes y base. Base de un MES; la verificación por escaneo es el primer módulo |
| Estaciones | Una sola configuración | `EPS_AREA`, `EPS_PRODUCTION_LINE`, `EPS_OPERATION` (flujos `flows-<operación>.json` compartidos por todas las líneas con esa operación), `EPS_STATION`, `EPS_MODULES` (módulos del frontend) |
| Dispositivos | Escáner como listener (`tcp in` server) en 5100 publicado | Node-RED siempre inicia la conexión: `<NOMBRE>_HOST`/`<NOMBRE>_PORT` en `.env` (5n00: escáner 5100); sin puertos publicados |
| Frontend en desarrollo | — | `compose.dev.yaml`: `nuxt-app` con `nuxt dev`, código montado, `node_modules` en volumen y detección de cambios por sondeo |
| Frontend | — | Servicio `nuxt-app` (Nuxt 4 + Vuetify 4 + Pinia persisted state), build de producción, puerto 5000, datos vía Node-RED |

## 1. Vista general

```mermaid
flowchart LR
  subgraph host["PC Windows + Docker Desktop"]
    subgraph compose["proyecto compose: eps"]
      NX["nuxt-app<br/>Dockerfile sobre node:24.22.3-bookworm-slim"]
      NR["node-red<br/>Dockerfile sobre nodered/node-red:5.0.10-debian<br/>/data ← bind mount"]
      TS[("timescaledb<br/>timescale/timescaledb:2.32.1-pg17<br/>volumen nombrado")]
      MIG["timescaledb-dbmate (una vez por up)<br/>amacneil/dbmate:2.38.2"]
      DH["dockhand<br/>fnsys/dockhand:v1.0.59<br/>socket docker"]
    end
  end
  NR -- "TCP a IP:5n00 (escáner 5100, multímetros, PLC, básculas, torques)" --> DEV["Dispositivos de la estación"]
  CONS["Consumidores<br/>POST /bom"] -- "HOST:NR_HTTP_HOST_PORT" --> NR
  NR -- "TCP 1433 saliente" --> MSSQL[("SQL Server corporativo<br/>linked server → Oracle EBS")]
  OP["Operadores<br/>navegador"] -- "HOST:NUXT_HOST_PORT" --> NX
  NX -- "/nodered/** (proxy)" --> NR
  NR -- "red interna :5432" --> TS
  MIG --> TS
  ADM["Admin (intranet)"] -- "EPS_HOSTNAME:DOCKHAND_HOST_PORT" --> DH
```

Orden de arranque: solo `timescaledb-dbmate` espera a `timescaledb (healthy)`. `node-red`, `nuxt-app` y `dockhand` arrancan de inmediato.

## 2. Servicios

| Servicio | Imagen (tag exacto) | Responsabilidad | Persistencia | Puertos de host |
|---|---|---|---|---|
| `node-red` | build `services/node-red` (`FROM nodered/node-red:5.0.10-debian`) | Runtime de los flujos (BOM API, Scan, Persistencia) | bind mount `./services/node-red/data` → `/data`; nodos base en la imagen (`/usr/src/nodes`) | `${NR_HTTP_HOST_PORT}`→1880 |
| `nuxt-app` | build `services/nuxt-app` (`FROM node:24.22.3-bookworm-slim`) | Frontend (Nuxt 4, Vuetify 4, Pinia) | — (sin estado en el servidor) | `${NUXT_HOST_PORT}`→3000 |
| `timescaledb` | `timescale/timescaledb:2.32.1-pg17` | Estado, eventos, snapshots | volumen `eps_pgdata` + respaldos `pg_dump` en `backups/` | `${PG_HOST_PORT}`→5432 (todas las interfaces, acceso por nombre de la PC) |
| `timescaledb-dbmate` | `amacneil/dbmate:2.38.2` | `dbmate --wait up`; termina con código 0/≠0 | `./services/timescaledb-dbmate/migrations` (ro) | — |
| `dockhand` | `fnsys/dockhand:v1.0.59` | Monitoreo y administración de contenedores | volumen `eps_dockhand` → `/app/data` | `${DOCKHAND_HOST_PORT}`→3000 (con autenticación) |

Solo `node-red` tiene `Dockerfile`: es el único servicio al que se le agrega algo (sus nodos). Los demás usan la
imagen oficial sin cambios.

### Usuario de base
Un solo usuario, `POSTGRES_USER` (superusuario), creado por la imagen de PostgreSQL con la contraseña de `.env` cuando el
volumen está vacío. Node-RED, `timescaledb-dbmate` y los respaldos lo usan. Node-RED solo hace consultas y DML.

### Nodos de Node-RED y Palette Manager
- `data/package.json` + `package-lock.json` (bind mount, en git) son la lista de nodos.
- El `Dockerfile` los instala en `/usr/src/nodes` al construir; `settings.js` lo agrega con `nodesDir`.
- El Palette Manager instala en `/data/node_modules` (carpeta del repo, fuera de git) y actualiza `package.json`,
  así que la siguiente construcción lo incluye en la imagen.
- Si un nodo está en ambos lados, Node-RED usa el de la imagen (verificado en `@node-red/registry` 4.1.18 y 5.0.10,
  `lib/localfilesystem.js`: los módulos se indexan por nombre y `nodesDir` se lee después de `/data/node_modules`).
- Los nodos de la imagen no se actualizan desde el Palette Manager: se cambia `package.json` y se reconstruye.

## 3. Node-RED

### `/data` (bind mount, todo dentro de `services/node-red/data/`)

| Archivo | En git | En respaldo | Notas |
|---|---|---|---|
| `settings.js` | Sí | Sí | Versionado; sin secretos literales. |
| `flows-<operación>.json` | Sí | Sí | Nunca lo escribe Claude. Lo escribe Node-RED al hacer deploy. |
| `flows-<operación>_cred.json` | **No** | Sí | Cifrado con `NR_CREDENTIAL_SECRET`. Sin ese secreto el respaldo no sirve. |
| `package.json` / `package-lock.json` | Sí | Sí | Fuente de verdad del palette; versiones exactas. |
| `node_modules/` | No | No | Solo lo instalado con el Palette Manager; los nodos base están en la imagen. |
| `lib/` | Sí (`.gitkeep`) | Sí | Librería de flujos/funciones del editor. |
| `.config.*.json` | No | No | Estado del runtime y preferencias del editor; se regeneran. Con el secreto en env, `.config.runtime.json` ya no contiene `_credentialSecret`. |
| `context/` | No | No | Solo si se habilita contexto persistente (no previsto). |

### `settings.js` (puntos clave)
- `credentialSecret: process.env.NR_CREDENTIAL_SECRET`; si falta o es corto, `settings.js` **lanza error** y el
  contenedor no arranca (en vez de autogenerar uno silenciosamente).
- `flowFile: flows-${EPS_OPERATION}.json` (un archivo por operación), `flowFilePretty: true`.
- `adminAuth` obligatorio: usuario `NR_ADMIN_USER` y hash bcrypt `NR_ADMIN_PASSWORD_HASH` (`bootstrap.ps1 -SetAdminPassword`).
  Si falta alguno o el hash es inválido, Node-RED no arranca (error explícito).
- `editorTheme.projects.enabled: false`.
- `logging.console.level: process.env.NR_LOG_LEVEL`; `TZ` por variable de entorno del contenedor.
- `uiPort` fijo 1880 dentro del contenedor (el host lo mapea desde `.env`); el healthcheck de la imagen lo lee de `settings.js`.
- `httpNodeAuth`: **no** se activa para no romper a los consumidores actuales de `POST /bom`.
- `functionExternalModules: false` (no instalar módulos desde nodos function; todo pasa por `package.json`).

### Variables para los config nodes (después de importar los flujos)

| Config node | Campo | Valor a escribir en el editor |
|---|---|---|
| MSSQL (mssql-plus) | Server / Port / Database | `${MSSQL_HOST}` / `${MSSQL_PORT}` / `${MSSQL_DATABASE}` |
| MSSQL (mssql-plus) | Username / Password | `{{{MSSQL_USER}}}` / `{{{MSSQL_PASSWORD}}}` (triple llave; sin `"` ni `\` en la contraseña) |
| PostgreSQL | Host / Port / Database | tipo `env`: `PG_HOST` / `PG_PORT` / `PG_DATABASE` |
| PostgreSQL | User / Password | tipo `env`: `PG_USER` / `PG_PASSWORD` |
| TCP (Scan, modo cliente) | Host / Port | `${SCANNER_HOST}` / `${SCANNER_PORT}` |

### Dispositivos de la estación
- Node-RED siempre inicia la conexión (TCP cliente) con cada dispositivo; el escáner es servidor TCP y Node-RED se
  conecta a él para recibir las lecturas (`tcp in` en modo cliente). No se publican puertos ni hacen falta reglas
  de entrada en el firewall de la PC.
- Cada dispositivo se define en `.env` como `<NOMBRE>_HOST` / `<NOMBRE>_PORT`, con puertos 5n00 (escáner 5100, siguiente
  5200…). `check.ps1` prueba la conexión a cada par definido.

## 4. Base de datos (resumen; detalle en `02-db-schema-proposal.md`)
- Un solo usuario, `POSTGRES_USER` (superusuario): Node-RED, migraciones y respaldo.
- Primera migración: `CREATE EXTENSION IF NOT EXISTS timescaledb;`.
- Las migraciones del esquema de negocio **no se escriben hasta aprobarlo**.

## 5. Scripts (`scripts/`, PowerShell compatible con 5.1, idempotentes, `$ErrorActionPreference = 'Stop'`)

| Script | Qué hace |
|---|---|
| `bootstrap.ps1` | Verifica Docker Desktop y compose; crea carpetas; crea `.env` desde `.env.example` si no existe (nunca lo sobrescribe); `EPS_HOSTNAME` = nombre del equipo; descifra `secrets/site.env.enc` (pide la frase o `-SitePassphrase`) y llena los secretos del sitio vacíos (`-Refresh` reemplaza los que difieren); valida variables obligatorias y que los puertos de host estén libres (dice qué proceso los ocupa). Opcional `-SetAdminPassword` para generar el hash del editor. No construye ni levanta contenedores. |
| `load-catalog.ps1` | Descifra `secrets/catalog.sql.enc` (o `-PlainFile`) y lo ejecuta con psql en el contenedor, en una transacción; idempotente (no borra). Requiere el stack levantado y las migraciones aplicadas. |
| `site-secrets.ps1` | `-Target site.env|catalog.sql`. `-Encrypt`: `secrets/site.env` (en claro, fuera de git) → `secrets/site.env.enc` (versionado). `-Decrypt`: lo inverso, para editar. AES-256-CBC + HMAC-SHA256, PBKDF2-SHA256 600 000 iteraciones, frase ≥ 24 caracteres; solo acepta las variables comunes a todas las PCs. |
| `backup.ps1` | `backups/<yyyyMMdd-HHmmss>/`: `flows-<operación>.json` y su `_cred.json`, `package*.json`, `settings.js`, `timescaledb.dump` (respaldo de la BD con `pg_dump -Fc`), `manifest.json` (versiones de imágenes, sha256). Lectura de los archivos, sin modificarlos. Retención local configurable. |
| `restore.ps1 <nombre>` | Valida manifiesto y sha256 y hace un respaldo de seguridad. Node-RED: copia archivos y recarga con `POST /flows` + `Node-RED-Deployment-Type: reload`; si cambió `package*.json`, reconstruye la imagen. `-Target Db`: `pg_restore` con `timescaledb_pre_restore()`/`post_restore()`. Pide confirmación. |
| `check.ps1` | Diagnóstico: estado/health de servicios; desde `node-red`: DNS, TCP y TLS a `${MSSQL_HOST}:${MSSQL_PORT}`, conexión a TimescaleDB; variables de proxy presentes. |

> **Nota sobre la regla 1:** `restore.ps1` escribe los archivos de flujos y credenciales solo cuando el usuario lo ejecuta.

## 6. Estructura del repo

```
emerson-production-system/
├── CLAUDE.md                     # reglas de trabajo + contexto
├── README.md                     # índice, quickstart, mapa de servicios
├── compose.yaml                  # todos los servicios; tags exactos
├── .env.example                  # versionado, sin valores reales
├── .gitignore  .gitattributes    # todo LF salvo *.ps1 y *.psm1 (CRLF)
├── services/                     # un directorio por servicio, cada uno con README
│   ├── nuxt-app/
│   │   ├── Dockerfile            # build multi-stage (nuxt build → node .output)
│   │   ├── README.md
│   │   ├── nuxt.config.ts  package.json  tsconfig.json
│   │   ├── app/                  # assets/, components/, composables/, layouts/, middleware/, pages/, plugins/, stores/, utils/
│   │   ├── public/               # favicon.ico
│   │   ├── server/               # api/ (health), middleware/, utils/
│   │   └── shared/               # types/, utils/ comunes a app y server
│   ├── node-red/
│   │   ├── Dockerfile            # FROM nodered/node-red:5.0.10-debian + npm ci de data/package.json
│   │   ├── README.md             # puertos, variables, config nodes, escáner, nodos
│   │   └── data/                 # ← bind mount /data
│   │       ├── settings.js
│   │       ├── package.json  package-lock.json
│   │       ├── flows-<operación>.json  # uno por operación (lo importas tú)
│   │       └── lib/.gitkeep
│   ├── timescaledb/
│   │   └── README.md             # versión, extensión, respaldo, upgrade
│   ├── timescaledb-dbmate/
│   │   ├── README.md             # cómo crear/aplicar/revertir migraciones
│   │   └── migrations/           # NNN_<nombre>.sql (dbmate)
│   └── dockhand/
│       └── README.md             # acceso por nombre de PC, auth obligatoria, ENCRYPTION_KEY
├── scripts/
│   ├── lib/Common.psm1           # logging, validaciones, carga de .env
│   ├── lib/SiteSecrets.psm1      # cifrado de los secretos del sitio
│   ├── bootstrap.ps1  backup.ps1  restore.ps1  check.ps1  site-secrets.ps1  load-catalog.ps1
├── secrets/                      # site.env.enc y catalog.sql.enc (versionados, cifrados), site.env.example; en claro fuera de git
├── backups/                      # fuera de git (.gitkeep)
└── docs/
    ├── 00-reference-analysis.md
    ├── 01-architecture.md
    ├── 02-db-schema-proposal.md
    ├── versions.md               # bitácora de cambios de versión (regla 4)
    └── runbook.md                # Fase 3
```

`.gitignore` (resumen): `.env`, `.env.*` con `!.env.example`, `backups/*` con `!backups/.gitkeep`,
`services/node-red/data/node_modules/`, `services/node-red/data/*_cred.json`, `services/node-red/data/.config.*.json`,
`services/node-red/data/*.backup` (respaldos `.backup` que genera Node-RED), `services/node-red/data/context/`.

## 7. `.env` (variables previstas, sin valores)

```
COMPOSE_PROJECT_NAME, TZ
NUXT_HOST_PORT
NR_HTTP_HOST_PORT, NR_LOG_LEVEL, NR_CREDENTIAL_SECRET, NR_ADMIN_USER, NR_ADMIN_PASSWORD_HASH ('...' en comillas simples)
EPS_AREA, EPS_PRODUCTION_LINE, EPS_OPERATION, EPS_STATION, EPS_MODULES
<NOMBRE>_HOST, <NOMBRE>_PORT por dispositivo (p. ej. SCANNER_HOST, SCANNER_PORT=5100)
MSSQL_HOST, MSSQL_PORT, MSSQL_DATABASE, MSSQL_USER, MSSQL_PASSWORD
POSTGRES_USER, POSTGRES_PASSWORD, PG_DATABASE, PG_HOST_PORT
(Node-RED recibe PG_HOST, PG_PORT, PG_DATABASE, PG_USER, PG_PASSWORD desde compose)
DOCKHAND_HOST_PORT, DOCKHAND_ENCRYPTION_KEY
HTTP_PROXY, HTTPS_PROXY, NO_PROXY (opcionales; npm en el build y Palette Manager)
BACKUP_KEEP
```

Trampa conocida: el hash bcrypt contiene `$`; Compose lo interpola. Debe ir **entre comillas simples** en `.env`
(o con `$$`). `bootstrap.ps1` lo valida.
