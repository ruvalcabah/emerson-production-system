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

Para desarrollar (herramientas, Claude Code, plugins y MCP): [docs/10-dev-environment.md](docs/10-dev-environment.md).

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
- Con el módulo `dispatch`: `EPS_OPERATIONS_HOST`, nombre de la PC de *Coils/Operations* (de ahí baja el plan).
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

## Hoja de ruta (módulos MES)

Lista para evaluar y priorizar. Ninguno de los módulos "por evaluar" está aprobado: cada uno pasa por su propia
propuesta (esquema, contrato con Node-RED y pantallas) antes de construirse. Criterio general: mantener el alcance
lo más sencillo posible y no duplicar lo que ya resuelve el ERP.

### Construido o en curso (Fase 2)

| Módulo | Estado |
|---|---|
| Catálogo de planta (área → línea → celda → operación → estación) | Esquema y carga inicial desde el Operations Mapping |
| BOM: consulta del BOM extendido y visor consolidado por número de parte final | Frontend y esquema listos; flujos de Node-RED en desarrollo (`docs/03`) |
| Andon de producción: orden activa, ciclos, scrap, molde y cavidades | Frontend y esquema listos; flujos en desarrollo |
| Sesión: operador por defecto, admin con permisos superiores | Listo |
| Interfaz en español e inglés (Configuración) | Listo |
| **Production Scheduling** (Operations) y **Production Dispatch** (estaciones): plan del día por línea, arrastrar y soltar, avance orden × estación, bitácora y arrastre | Esquema, contrato y pantallas listos (`docs/04`, simulados con *Dev*); flujos de Node-RED pendientes (`docs/03` §6) |
| **Mold Inventory Control** (supervisión de Coils/Operations): moldes en racks (plano 2D), prensa donde están montados, ciclos con totalizador, mantenimiento y aviso al montar | Esquema, contrato y pantallas listos (`docs/05`, simulados con *Dev*); flujos pendientes (`docs/03` §7) y lista de moldes y racks |
| **Mapa del sitio**: layout interactivo del estado de producción | Página provisional; pendiente del plano del sitio |

### Por evaluar

| Módulo | Qué haría | Depende de | Complejidad | Notas |
|---|---|---|---|---|
| **Administración** | Altas y cambios de turnos, líneas, celdas, estaciones y moldes desde la app | Catálogo, sesión de admin | Media | Turnos desde *Coils/Operations/Shifts Management*: base fija + extensiones por tiempo extra |
| **Moldes** | Catálogo de dados (cavidades, partes que corren, características) | Catálogo | Baja–media | Las partes por molde requieren un análisis del item master |
| **Paros y causas** | Registrar paros con motivo de catálogo; disponibilidad | Andon, turnos | Baja | Siguiente paso natural de Andon |
| **Estados de la estación** | Línea de tiempo real (produciendo, espera, paro, cambio de modelo) | Andon, PLC | Media | Hoy el dashboard muestra datos de ejemplo |
| **OEE / KPIs** | Disponibilidad, desempeño y calidad por turno, estación y línea | Paros, producción, tiempo de ciclo estándar | Media | |
| **Pokayoke** | Verificación de material por escaneo contra el BOM; interlock con el PLC | BOM, escáner, PLC | Media | La señal de interlock la envía Node-RED al PLC |
| **Calidad** | Códigos de defecto, liberación de primera pieza, checklists de arranque | Andon | Baja–media | |
| **Instrucciones de trabajo** | Documentos y fotos por operación y número de parte, en pantalla | Catálogo | Baja | Nuxt Content o PDFs |
| **Trazabilidad** | Ligar lote de material ↔ orden ↔ producción | BOM, Pokayoke | Media–alta | |
| **Llamadas de soporte** | Pedir ayuda a mantenimiento, calidad o materiales; tiempo de respuesta | Andon | Baja | |
| **Operadores** | Quién está en la estación; certificaciones por operación | Catálogo, sesión | Media | |
| **Usuarios individuales** | Una cuenta por persona en lugar del admin compartido; registro de quién hizo cada cambio | Sesión | Media | Hoy hay un solo admin, igual en todas las PCs |
| **Datalogging** | Variables críticas del proceso leídas por Node-RED | PLC | Baja | La tabla `event.process_sample` ya existe |
| **Reportes PDF** | Reportes de producción, scrap y paros | Datos de los módulos anteriores | Baja–media | `nuxt-pdfmake` (ya instalado) |
| **Monitoreo de conexiones** | Estado de Node-RED ↔ frontend, dispositivos y bases; servidor de Nuxt ↔ TimescaleDB | — | Baja–media | El enlace Nuxt ↔ TimescaleDB cambia la arquitectura (hoy los datos solo pasan por Node-RED) |
| **Base central y sincronización** | Fuente única de verdad: recibe los eventos de cada estación y distribuye los datos maestros | Esquema `event`/`master` | Alta | Hoy la PC de *Coils/Operations* hace de central temporal; las estaciones operan sin conexión |
| **Primer arranque desde la app** | Elegir área, línea y operación en pantalla y reconfigurar la estación | Catálogo, base central | Alta | Hoy lo resuelve `bootstrap.ps1` con el catálogo |
| **Familias de material en el visor de BOM** | Marcar componentes por familia o regla en lugar de número exacto | Visor de BOM, lista de familias | Baja | Falta investigar si el ERP permite obtener la familia |

### Fuera de alcance

Planeación y secuenciación de la producción, inventarios y costos: los resuelve el ERP. AMPER (sistema de
terceros) convive con EPS; no se integra ni se reemplaza.

## Documentación

- Ayuda y runbook dentro de EPS: `http://<EPS_HOSTNAME>:5000/help` (Markdown en `services/nuxt-app/content/`)
- [docs/01-architecture.md](docs/01-architecture.md) — arquitectura y decisiones
- [docs/02-db-schema-proposal.md](docs/02-db-schema-proposal.md) — esquema de base de datos (Fase 2)
- [docs/03-node-red-flows.md](docs/03-node-red-flows.md) — especificación de los flujos de Node-RED
- [docs/04-production-dispatch-proposal.md](docs/04-production-dispatch-proposal.md) — Production Scheduling / Dispatch (aprobada)
- [docs/05-mold-andon-proposal.md](docs/05-mold-andon-proposal.md) — Mold Inventory Control / andon de moldes (aprobada)
- [docs/06-scrap-codes-proposal.md](docs/06-scrap-codes-proposal.md) — Códigos de scrap según ICC-8.7-03 (implementado en Andon; preguntas abiertas)
- [docs/versions.md](docs/versions.md) — versiones de imágenes y nodos
- `services/*/README.md` — detalle por servicio
