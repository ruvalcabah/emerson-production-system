# 00 · Análisis de proyectos de referencia

Fase 0. Revisión de solo lectura. Se analizó solo estructura, compose, mapeo de `/data`, `.env`/secretos,
scripts, respaldo/restauración, qué va en git y versionado. Se ignoró la lógica de negocio y los flujos.
No se reproducen valores de `.env`, credenciales ni `flows_cred.json`.

| Id | Proyecto | Stack relevante |
|---|---|---|
| P1 | Asco Resistance ANDON | Nuxt + **Node-RED** (imagen propia), sin BD propia |
| P2 | andon-system | Nuxt (Node-RED reemplazado por server API) + **TimescaleDB** |
| P3 | claude-demo (solo referencia de monorepo) | Nuxt + FastAPI + Postgres + Alembic |

## 1. Hallazgos por proyecto

### P1 · Asco Resistance ANDON
- Estructura `services/<servicio>/` con un `Dockerfile` por servicio; compose en la raíz.
- Node-RED: imagen propia `FROM node:22-alpine` + `npm install -g node-red` **sin versión**. Los
  `*.json` de `services/node-red/` se **copian a la imagen** (`COPY`) y se hace `npm install` en el build.
  **No hay bind mount ni volumen de `/data`**: lo que se edite o instale desde el editor se pierde al
  recrear el contenedor.
- `package.json` de Node-RED con rangos `~` (no exactos); no se usa `npm ci`.
- `settings.js` versionado, con el manejo de credenciales y seguridad del editor resuelto de otra forma; en este
  proyecto se definen explícitamente (ver tabla: `credentialSecret`, `adminAuth`, `flows_cred.json`, TLS).
- Compose: publica puertos innecesarios (53/DNS y 1433/MSSQL **hacia dentro** del contenedor, que no
  escucha en ellos), puertos fijos sin `.env`, `container_name` fijo, sin healthchecks, `depends_on` sin condición.
- `.env` solo para Nuxt; `.env.example` versionado; `.gitignore` con patrón `.env.*` + `!.env.example` (bueno).
- Sin scripts de respaldo/restauración. El README es una lista de comandos manuales de Docker/WSL.
- Projects feature deshabilitado en `settings.js` (coincide con lo que queremos).

### P2 · andon-system
- Repositorio plano (app Nuxt en la raíz) + `docker-compose.yml` con `timescaledb` y `frontend`.
- TimescaleDB: `timescale/timescaledb:latest-pg16` (**tag flotante**), volumen **nombrado con `name:`
  explícito** (`andon_timescaledb_data`), healthcheck `pg_isready`, y el consumidor usa
  `depends_on: condition: service_healthy`. Credenciales del superusuario desde `.env` por interpolación.
- Esquema: `database/setup.ts` idempotente (`CREATE TABLE IF NOT EXISTS` + `create_hypertable(..., if_not_exists)`)
  ejecutado en **cada arranque** desde el entrypoint. Sin migraciones versionadas: no hay forma de evolucionar
  columnas, índices ni políticas; la app se conecta con el **superusuario** de Postgres.
- `node_modules` en volumen nombrado separado del bind mount (evita problemas de Windows/NTFS).
- `docker-entrypoint.sh` normaliza CRLF→LF (`sed -i 's/\r$//'`) — útil en hosts Windows.
- `.env.example` bien documentado por secciones; override de host interno (`TIMESCALE_HOST: timescaledb`)
  en `environment:` del compose.
- `CLAUDE.md` + README con tabla de variables y sección de troubleshooting de conectividad
  (`nc -zv` desde dentro del contenedor). Documenta el proxy SSL corporativo (paquetes con binarios nativos fallan).
- Sin respaldo/restauración. Sin git inicializado.

### P3 · claude-demo (monorepo de referencia)
- Un directorio por servicio (`backend/`, `frontend/`) con su `Dockerfile`, `.env.example` y config propia.
- Migraciones versionadas (Alembic, `versions/0001_...`), aplicadas en el entrypoint del backend.
- Wrappers de operación en `package.json` raíz (`npm run up`, `frontend:install` = `docker compose exec ... npm install`).
- `depends_on: condition: service_healthy` hacia Postgres.
- Contras: credenciales en claro en el compose y README, puertos fijos, `postgres:16-alpine` (minor flotante),
  migraciones acopladas al arranque de la app.

## 2. Tabla comparativa

| Práctica | Proyecto 1 (Asco ANDON) | Proyecto 2 (andon-system) | ¿Se adopta? | Razón |
|---|---|---|---|---|
| Carpeta por servicio (`services/<svc>/`) | Sí (`services/node-red`, `services/nuxt-app`) | No (plano) | **Sí** | Encaja con documentar como microservicios (también lo hace P3). Cada servicio con su README. |
| Imagen de Node-RED | Propia: `node:22-alpine` + `npm i -g node-red` sin versión | N/A (sin Node-RED) | **No** | Usamos `nodered/node-red:4.1.x-debian` oficial: healthcheck incluido, UID 1000, toolchain para módulos nativos. Alpine + versión flotante no es reproducible. |
| `/data` de Node-RED | `COPY` de json a la imagen; sin persistencia | N/A | **No** → bind mount completo | Requisito: recrear el contenedor no debe perder flujos, credenciales ni nodos. |
| Instalación de nodos | `npm install` en `docker build` | N/A | **No** → `npm install` dentro del contenedor contra `/data` | node_modules en el bind mount, compilado para el SO del contenedor; package-lock como fuente de verdad. |
| node_modules fuera del bind mount (volumen nombrado) | No | Sí (`frontend_node_modules`) | **No** (con justificación) | El requisito pide `node_modules` dentro de `/data`. Es la causa del riesgo de rendimiento en Windows → ver decisión abierta 1 (WSL2/ext4). |
| `settings.js` versionado | Sí | N/A | **Sí** | Con `credentialSecret`, `adminAuth`, log y TZ desde env; sin valores literales. |
| `credentialSecret` | Manejo distinto | N/A | `process.env.NR_CREDENTIAL_SECRET`, falla si falta | Evita que el secreto termine en git; falla explícita (regla 5). |
| `adminAuth` | Manejo distinto | N/A | Opcional, bcrypt desde `.env` | El editor queda expuesto en la red de planta. |
| `flows_cred.json` / `.config.*.json` en git | Manejo distinto | N/A | Fuera de git | Juntos permiten descifrar credenciales. Fuera de git y cubiertos por el respaldo. |
| Projects feature | Deshabilitado | N/A | **Sí** | El repo es el control de versiones. |
| Validación TLS | Manejo distinto | Por conexión (`trustServerCertificate`) | Por conexión | Se decide en el config node de MSSQL; no se debilita todo el runtime. |
| `.env` + `.env.example` | Sí (solo Nuxt) | Sí, bien comentado | **Sí** (estilo P2) | `.env.example` por secciones, sin valores reales; un solo `.env` en la raíz. |
| `.gitignore` `.env.*` + `!.env.example` | Sí | Parcial | **Sí** | Patrón robusto. |
| Puertos de host en `.env` | No (fijos) | Sí (`${APP_PORT:-3000}`) | **Sí** sin defaults implícitos | Un default silencioso puede chocar con otro servicio de la PC. Bootstrap valida que estén libres. |
| Puertos publicados innecesarios | 53 y 1433 publicados | No | **No** | Las conexiones salientes (MSSQL) no requieren publicar puertos. |
| `container_name` fijo | Sí | Sí | **No** | Se usa `name:` del proyecto compose; evita colisiones con otras instancias en el mismo host. |
| Tags de imagen | Node sin patch; Node-RED sin versión | `latest-pg16`, `node:22-alpine` | **No** → tags exactos + `docs/versions.md` | Regla 4. |
| Rangos en package.json | `~x.y.z` | `^x.y.z` | **No** → `--save-exact` + lock | Reproducibilidad del palette. |
| Volumen nombrado para la BD con `name:` explícito | N/A | Sí | **Sí** | Nombre estable; no depende del nombre de la carpeta. |
| Healthcheck `pg_isready` + `service_healthy` | No | Sí | **Sí** | Requisito. Para Node-RED se usa el healthcheck de la imagen. |
| Esquema por script idempotente en cada arranque | N/A | Sí (`setup.ts`) | **No** → dbmate | Requisito de migraciones versionadas; P3 confirma el patrón (Alembic). |
| Migraciones en el entrypoint de la app | N/A | Sí | **No** → servicio one-shot `timescaledb-dbmate` | Desacopla: Node-RED no ejecuta DDL; falla visible en `docker compose ps`. |
| App conectada como superusuario | N/A | Sí | **No** | Rol de aplicación con privilegios mínimos. |
| `/docker-entrypoint-initdb.d` | No | No | **No** | Solo corre con volumen vacío; todo cambio de esquema va por dbmate. |
| Normalizar CRLF | No | Sí (`sed` en Dockerfile) | **Sí**, vía `.gitattributes` (`eol=lf`) | Más simple que parchear en build; aplica a lo que leen los contenedores Linux (`settings.js`, SQL, json). |
| Wrappers de operación | README con comandos manuales | Comandos en README | **Sí**, como `scripts/*.ps1` (no npm, no bash) | Producción es Windows + Docker Desktop: PowerShell 5.1 siempre está presente. P3 usa `package.json` raíz, pero Node en el host invita a instalar módulos desde Windows (prohibido). |
| Respaldo / restauración | No | No | **Nuevo** | Ninguno lo resuelve: `scripts/backup.sh` / `restore.sh`. |
| Troubleshooting de conectividad desde el contenedor | No | Sí (`nc -zv`) | **Sí**, ampliado | Script de diagnóstico: DNS, TCP y TLS a MSSQL; proxy/VPN. |
| `CLAUDE.md` con contexto y reglas | No | Sí | **Sí** | Reglas de trabajo de este proyecto. |
| Documentación del proxy SSL corporativo | No | Sí | **Sí** | `mssql-plus` (tedious) y `postgresql` (pg) son JS puro; los módulos nativos (p. ej. serialport) pueden requerir CA corporativa → se documenta. |
| Git inicializado | Sí | No | **Sí** | `flows.json` versionado es requisito. |

## 3. Verificaciones técnicas (fuentes primarias)

| Tema | Resultado | Fuente |
|---|---|---|
| Node-RED 4.1 vigente | `4.1.18-debian` (17-nov-2026). 5.0.x existe pero se excluye (beta según la directiva). | Docker Hub tags |
| TimescaleDB pg17 | `2.32.1-pg17` (19-nov-2026). Variante **no** `-oss`: la `-oss` no incluye compresión ni políticas de retención. | Docker Hub tags |
| dbmate | `2.38.2` (`amacneil/dbmate:2.38.2`) | Docker Hub tags |
| Dockhand | `v1.0.59` (22-nov-2026); puerto interno 3000; datos en `/app/data`; soporta `ENCRYPTION_KEY`. Los tags `*-baseline` son builds alternos; se usa el estándar salvo que la CPU lo requiera (verificar en Fase 1). | Docker Hub, dockhand.pro/manual |
| `node-red-contrib-mssql-plus@0.13.1` | `node-red: >=2.0.0`, `engines.node: >=18`, depende de `mssql ^11` (tedious, JS puro). **Compatible con Node-RED 4.1.** Es la última versión publicada (may-2025). | npm registry + código fuente |
| `node-red-contrib-postgresql` | Última `0.16.2` (ago-2026), depende de `pg ^8.22` (JS puro). | npm registry |

### Credenciales desde variables de entorno (revisado en el código fuente)

- **node-red-contrib-postgresql 0.16.2**: `user` y `password` son typedInput con tipo **`env`**: se escribe
  el **nombre** de la variable (p. ej. `PG_APP_USER`), no `${...}`. `host`, `port`, `database` también aceptan `env`.
- **node-red-contrib-mssql-plus 0.13.1**: **no** evalúa `${VAR}` en credenciales. En su lugar aplica
  **Mustache** sobre la configuración y sobre las credenciales con `process.env` (`src/mssql.js`, función `connection`).
  - Sintaxis a usar: `{{{MSSQL_PASSWORD}}}` (**triple llave**). Con doble llave Mustache escapa HTML
    (`&` → `&amp;`, `<`, `>`, `"`, `'`, `/`, `=`, `` ` ``) y la contraseña llega alterada.
  - La transformación se hace sobre el JSON serializado: una contraseña con `"` o `\` rompe el `JSON.parse`
    y el nodo conserva el texto literal (solo se registra un error en consola). **Restricción: las contraseñas
    de MSSQL en `.env` no deben contener `"` ni `\`.**
  - En `flows_cred.json` (cifrado) queda solo el placeholder, no el secreto.
  - Para campos que no son credenciales (server, port, database), además funciona el `${VAR}` nativo de Node-RED
    cuando el campo completo es `${VAR}`.

Ambos puntos se validan en vivo en la Fase 1 con el SQL Server real.
