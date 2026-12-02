# Emerson Production System (EPS)

Base de un MES (Sistema de Ejecución de Manufactura) in-house, con Docker Compose: frontend Nuxt, Node-RED, TimescaleDB,
migraciones (dbmate) y Dockhand. Primer módulo: verificación de material por escaneo.

| Servicio | Puerto |
|---|---|
| Frontend (Nuxt) | 5000 |
| Node-RED (editor y `POST /bom`) | 1880 |
| TimescaleDB | 5432 |
| Dockhand (monitoreo de contenedores) | 3000 |

## Requisitos

- Docker Desktop corriendo.
- Git.

## Despliegue

Ejecutar en PowerShell, desde la carpeta del repo.

**1. Clonar**

```powershell
git clone <url-del-repo> C:\emerson-production-system
cd C:\emerson-production-system
```

**2. Crear `.env`**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
```

Crea `.env` desde `.env.example`, toma `EPS_HOSTNAME` del nombre del equipo y pide la **frase de los secretos del
sitio**: descifra en memoria `secrets\site.env.enc` y llena lo común a todas las PCs (SQL Server, login de
Node-RED, Postgres, Dockhand, proxy). La primera vez marca como faltantes los datos de la estación.

**3. Completar `.env` con lo propio de la estación**

- Estación: `EPS_AREA` (área, p. ej. COILS), `EPS_PRODUCTION_LINE` (línea), `EPS_OPERATION` (operación, define los flujos de Node-RED),
  `EPS_MODULES` (módulos del frontend) y `EPS_STATION` (clave de la estación en el catálogo, `<LÍNEA>-<OPERACIÓN>-<N>`,
  p. ej. `COILS-M6-MOLDING-PRESS-1`; obligatoria). `EPS_PRODUCTION_LINE` como en el catálogo (p. ej. `M6`).
- Dispositivos: `<NOMBRE>_HOST` y `<NOMBRE>_PORT` de cada uno, p. ej. `SCANNER_HOST` / `SCANNER_PORT=5100` (ver `.env.example`).

**4. Validación**

Repetir `bootstrap.ps1` hasta que no reporte problemas.

**Secretos del sitio** (`secrets\`): iguales en todas las PCs; solo se versiona `site.env.enc` (AES-256 +
HMAC-SHA256, llave por PBKDF2 a partir de la frase). La frase no va en el repo ni en `.env`.

| Tarea | Comando |
|---|---|
| Crear o editar | `scripts\site-secrets.ps1 -Decrypt` (o copiar `site.env.example` a `site.env`), editar `secrets\site.env`, `scripts\site-secrets.ps1 -Encrypt`, commit de `site.env.enc` |
| Aplicar un cambio en una PC | `git pull`, `scripts\bootstrap.ps1 -Refresh`, reiniciar servicios |
| Nueva contraseña del editor | `scripts\bootstrap.ps1 -SetAdminPassword` genera el hash en `.env`; copiarlo a `site.env` y cifrar |

- `MSSQL_HOST` con nombre completo (p. ej. `servidor.dominio`): el contenedor no completa nombres cortos.
- Si `-Refresh` cambia `POSTGRES_PASSWORD` en una PC con base ya creada, cambiarla también en la base (`ALTER ROLE`).
- Si la frase se filtra, cambiar las contraseñas reales: git conserva las versiones cifradas anteriores.
- Sin `site.env.enc`, `bootstrap.ps1` genera secretos solo para esa PC (no compartidos).

**5. Construir y levantar**

```powershell
docker compose up -d --build
```

Construye las imágenes de Node-RED y del frontend y levanta todos los servicios.
Antes del primer build de producción del frontend hace falta `package-lock.json` en `services/nuxt-app`: se genera
al levantarlo una vez en modo desarrollo (ver [services/nuxt-app/README.md](services/nuxt-app/README.md)).

**6. Cargar el catálogo de planta**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\load-catalog.ps1
```

Descifra `secrets\catalog.sql.enc` (misma frase) y carga áreas, líneas, celdas y operaciones en la base local.
Idempotente: repetirlo tras cada cambio del catálogo.

**7. Verificar**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\check.ps1
```

**8. Acceso desde la intranet**

Para abrir el frontend y el editor desde otras PCs (`http://<EPS_HOSTNAME>:5000` y `:1880`), en PowerShell como administrador:

```powershell
New-NetFirewallRule -DisplayName "EPS" -Direction Inbound -Protocol TCP -LocalPort 5000,1880,3000,5432 -Action Allow
```

**9. Importar los flujos**

Abrir `http://localhost:1880` e importar los flujos. Los valores de los config nodes están en
[services/node-red/README.md](services/node-red/README.md).

## Operación

| Tarea | Comando |
|---|---|
| Detener | `docker compose down` |
| Ver logs | `docker compose logs -f node-red` |
| Instalar un nodo | Palette Manager del editor; commit de `package.json` y `package-lock.json` |
| Reconstruir Node-RED | `docker compose up -d --build node-red` |
| Reconstruir el frontend | `docker compose up -d --build nuxt-app` |
| Frontend en modo desarrollo (recarga en caliente) | `docker compose -f compose.yaml -f compose.dev.yaml up -d --build nuxt-app` |
| Respaldar | `scripts\backup.ps1` |
| Restaurar | `scripts\restore.ps1 <carpeta-del-respaldo>` |

`.env` no va en git. Guárdelo aparte: sin `NR_CREDENTIAL_SECRET` no se pueden descifrar las credenciales respaldadas.

## Documentación

- Ayuda y runbook dentro de EPS: `http://<EPS_HOSTNAME>:5000/help` (Markdown en `services/nuxt-app/content/`)
- [docs/01-architecture.md](docs/01-architecture.md) — arquitectura y decisiones
- [docs/versions.md](docs/versions.md) — versiones de imágenes y nodos
- `services/*/README.md` — detalle por servicio
