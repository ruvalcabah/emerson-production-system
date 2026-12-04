# 10 — Entorno de desarrollo (colaboradores con Claude Code)

Cómo replicar en otra PC el entorno con el que se desarrolla EPS: herramientas de terminal, CLI, Claude Code, sus
plugins y servidores MCP, y la forma de trabajo. Supone un desarrollador con el mismo acceso: el usuario admin
compartido (editor de Node-RED, Postgres, Dockhand, app) y la frase de los secretos del sitio. **Ninguna contraseña ni
frase va en este documento ni en el repo.**

## 1. Herramientas de la PC (Windows 11)

Versiones con las que se desarrolla hoy (2026-12-04); cualquier versión igual o posterior compatible sirve, salvo
lo que fija el repo (imágenes en `compose.yaml`, dependencias en `package.json`, ver `docs/versions.md`).

| Herramienta | Versión | Para qué |
|---|---|---|
| Docker Desktop (WSL 2) | Engine 28.5, Compose 2.40 | Todos los servicios; también dbmate, `psql` y `npm` del frontend corren en contenedores |
| Git for Windows (incluye **Git Bash**) | 2.39+ | Repo; Claude Code usa Git Bash como shell POSIX |
| PowerShell 7 (`pwsh`) | 7.7 | Terminal principal; los scripts del repo son compatibles con **Windows PowerShell 5.1** (el de producción) |
| Node.js + npm | 22.x / 10.x | Solo para `npm install` en `services/nuxt-app` (tipos y ESLint de VS Code). El contenedor usa Node 24 |
| GitHub CLI (`gh`) | 2.x | PRs, issues y API de GitHub desde la terminal o el agente (`gh auth login`) |
| Python | 3.11 | Opcional: scripts de apoyo del agente (ediciones masivas de JSON/i18n). No lo usa la plataforma |
| VS Code | reciente | Editor. Extensiones: Vue (Official), ESLint, Docker, PostgreSQL. `.vscode/settings.json` del repo ya ajusta TypeScript y ESLint |
| Claude Code | 2.1+ | Agente (CLI, extensión de VS Code o app de escritorio) |

## 2. Clonar y levantar en modo desarrollo

```powershell
git clone <url-del-repo> <carpeta>
cd <carpeta>
powershell -ExecutionPolicy Bypass -File scripts\bootstrap.ps1   # crea .env; pide la frase de los secretos del sitio
```

1. Completar en `.env` la estación de desarrollo (ver README §3). Para la PC de desarrollo, descomentar
   `COMPOSE_FILE=compose.yaml;compose.dev.yaml` (frontend con recarga en caliente).
2. Dependencias del frontend **en la PC** (tipos y ESLint de VS Code), desde `services/nuxt-app`:
   `npm install --ignore-scripts` (sin scripts: no reescribe `.nuxt/`, que comparte con el contenedor).
3. `docker compose up -d --build` y esperar a que `nuxt-app` compile (~2 min).
4. Migraciones: `docker compose run --rm timescaledb-dbmate up`.
5. Catálogo de planta: `scripts\load-catalog.ps1` (pide la frase; descifra `secrets/catalog.sql.enc`).
6. Diagnóstico: `scripts\check.ps1`.

Datos internos que **no** están en git (pedirlos al equipo y copiarlos a mano):
- `docs/examples/` (BOM real de ejemplo) y `services/nuxt-app/.dev-data/sample-bom.json` (copia que usa la simulación
  *Dev* como orden, end item y BOM).
- Archivos de referencia en `docs/` (xlsx del Operations Mapping, planner codes y moldes; PDF de ICC-8.7-03).

## 3. Comandos de todos los días

| Tarea | Comando (raíz del repo) |
|---|---|
| Estado de servicios | `docker compose ps` |
| Logs del frontend | `docker compose logs -f nuxt-app` |
| Reiniciar el frontend (textos i18n nuevos, carpeta nueva en `pages/`) | `docker compose restart nuxt-app` |
| Lint y tipos | `docker compose exec nuxt-app sh -c "npx eslint app server shared && npm run typecheck"` |
| Migraciones: aplicar / revertir la última / estado | `docker compose run --rm timescaledb-dbmate up` / `rollback` / `status` |
| SQL en la base | `docker compose exec -T timescaledb sh -c 'psql -U "$POSTGRES_USER" -d "$POSTGRES_DB"' < archivo.sql` |
| Probar funciones sin dejar rastro | archivo con `BEGIN; … ROLLBACK;` y `psql -v ON_ERROR_ROLLBACK=on` (sigue tras los errores esperados) |
| Respaldo / restauración | `scripts\backup.ps1` / `scripts\restore.ps1` |
| Secretos del sitio | `scripts\site-secrets.ps1 -Decrypt` / `-Encrypt` (y `-Target catalog.sql` para el catálogo) |

Notas:
- Git Bash y PowerShell no comparten `/tmp`: un script de Python de Windows no ve los archivos que Git Bash escribió
  en `/tmp`. Usar rutas del repo o de la carpeta temporal de Windows.
- Antes de reiniciar `nuxt-app` para probar, esperar a que responda `curl --retry 40 --retry-delay 5 --retry-all-errors
  --fail http://localhost:5000/api/health`.

## 4. Claude Code

### 4.1 Instrucciones del proyecto
- `CLAUDE.md` (raíz, versionado): rol del agente, reglas de trabajo, autoridad sobre ejecución, estado y documentos.
  Es lo primero que lee el agente; mantenerlo al día (plugin `claude-md-management`).
- La memoria propia del agente (`~/.claude/projects/<proyecto>/memory/`) es por PC y no se comparte; lo que deba
  heredar otro desarrollador va en `CLAUDE.md` o en `docs/`.
- `.claude/` está en `.gitignore`: la configuración de Claude Code es local (permisos, `settings.local.json`).

### 4.2 Plugins
Instalar desde `/plugin` (marketplaces `anthropic-plugin-directory` y `claude-plugins-official`):

| Plugin | Uso en este proyecto |
|---|---|
| `playwright` | **MCP del navegador**: el agente abre la app (`http://localhost:5000`), hace clic, arrastra y toma capturas para revisar cada pantalla antes de entregarla. Imprescindible (regla del proyecto: autorrevisión con captura) |
| `frontend-design` | Guía de diseño para pantallas nuevas o rediseños (escala compacta de panel de administración) |
| `superpowers` | Flujo de trabajo: lluvia de ideas, planes, depuración sistemática, verificación antes de entregar |
| `feature-dev` | Exploración del código y arquitectura de funciones nuevas |
| `backend-design` | Revisión de esquemas, migraciones y seguridad (dbmate / PL/pgSQL) |
| `typescript-lsp` | Navegación y diagnóstico de TypeScript para el agente |
| `security-guidance` | Avisos de seguridad al editar |
| `claude-md-management` | Revisar y actualizar `CLAUDE.md` |
| `claude-for-manufacturing`, `postman` | Opcionales (instalados, poco usados aquí) |

El único servidor MCP que usa el desarrollo es el de **Playwright** (lo trae el plugin; la primera vez descarga su
navegador). No hay servidores MCP propios del proyecto. Las capturas quedan en `.playwright-mcp/` (fuera de git).

### 4.3 Cómo se trabaja con el agente (reglas que ya están en `CLAUDE.md` y en la práctica)
- El agente es **ingeniero de plataforma**: compose, migraciones, contrato (`public/openapi/node-red.yaml`), frontend y
  documentación. **No** escribe flujos de Node-RED: los especifica en `docs/03` y el desarrollador los arma en el
  editor. Nunca toca `flows-*.json` ni `*_cred.json`.
- **No levanta, reinicia ni prueba contenedores sin instrucción** explícita en la sesión.
- Secretos: nunca mostrar ni copiar valores de `.env`, credenciales ni `*_cred.json`; la frase de cifrado no va en el
  repo. `secrets/catalog.sql` y `site.env` en claro están fuera de git; solo se versionan los `.enc` (los cifra el
  desarrollador).
- **Repo público:** antes de cada commit, revisar lo que va en stage y buscar datos internos (nombres de servidores,
  dominios, IPs, números de parte reales, costos, proveedores). Fuera de git: xlsx, PDF, `docs/examples/`, `.dev-data/`.
- Valores en base de datos siempre en inglés; textos de interfaz solo en `i18n/locales/{es,en}.json`.
- Cambios de esquema solo con migraciones dbmate, probadas con `ROLLBACK` y con `up`/`down`/`up` antes del commit.
- Interfaz compacta (escala de panel de administración) y captura de cada pantalla nueva antes de entregarla.
- Versiones: solo publicadas hace al menos 2 semanas, registradas en `docs/versions.md`.
- Commits chicos con mensaje en español; el agente hace commit/push solo cuando se le pide (en este proyecto el
  usuario lo autorizó por entrega).

### 4.4 Simulación *Dev* (probar sin flujos ni ERP)
En modo desarrollo, el botón **Dev** de la barra superior simula otra estación (operación, estación, área, línea,
módulos) y un **usuario** (admin o los usuarios de ejemplo de la gestión de usuarios). Con la simulación activa, los
módulos responden con datos simulados en el navegador (Scheduling, Andon, moldes, usuarios, inicio de sesión con
contraseña o gafete). Estación de supervisión de ejemplo: `COILS-OPERATIONS-SUPERVISION-1` (operación `supervision`).
Contraseña de los usuarios simulados: `temp1234` (solo existe en el navegador).

## 5. Checklist de una PC nueva

1. Docker Desktop, Git (con Git Bash), PowerShell 7, Node.js, `gh` (`gh auth login`), VS Code, Claude Code.
2. Clonar, `bootstrap.ps1` (frase), completar `.env`, `COMPOSE_FILE` de desarrollo.
3. `npm install --ignore-scripts` en `services/nuxt-app`.
4. `docker compose up -d --build`, migraciones, `load-catalog.ps1`, `check.ps1`.
5. Copiar los datos internos de §2 que hagan falta.
6. En Claude Code: instalar los plugins de §4.2 y abrir la sesión en la carpeta del repo (lee `CLAUDE.md`).
7. Abrir `http://localhost:5000`, activar **Dev** con la estación de supervisión y revisar Scheduling y Gestión de
   usuarios.
