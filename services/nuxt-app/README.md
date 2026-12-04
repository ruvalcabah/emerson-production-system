# nuxt-app

Frontend de EPS: Nuxt 4 + TypeScript + Vuetify 4 + Pinia con persisted state. Imagen propia (`Dockerfile`).
Publicado en `http://<pc>:5000` (`NUXT_HOST_PORT`).

## Layout

Estilo "admin app", responsive (puntos de corte de Vuetify):

| Parte | Componente | Escritorio (lg+, 1280 px) | Tablet y celular |
|---|---|---|---|
| Barra superior (azul, a todo lo ancho) | `TheAppBar.vue` | Menú, emblema y nombre, estación y área, hora (AM/PM) con día y fecha, y tema | Menú, emblema y tema |
| Menú lateral | `TheSidebar.vue` | Oculto por defecto; el botón de menú lo muestra junto al contenido (se recuerda) | Se abre encima del contenido y se cierra al navegar |
| Ruta de navegación | `TheBreadcrumbs.vue` | Operación › … › página actual; cada nivel enlaza a su padre | Igual |
| Pie (gris Emerson claro, texto oscuro) | `TheFooter.vue` | "Emerson Manufacturing Engineering - Mexicali" y © del año en curso | Igual |

Estado compartido por composables: `useAppNav` (menú), `useThemeMode` (tema), `useClock` (reloj),
`useBreadcrumbs` (ruta de navegación), `useStationOverview` (datos del inicio, hoy de ejemplo), `useNodeRedHealth` (Node-RED responde), `useScalarColorMode` (tema de `/help/api`) y `useStation` (datos de la PC). Colores en `app/plugins/vuetify.ts`
(`header`, `footer`, `primary`…); tipografía IBM Plex Sans (`@nuxt/fonts`).

El emblema está en `public/img/emerson-emblem.png` (fondo transparente; el original es `emerson-emblem.jpg`).

## Módulos de Nuxt

| Módulo | Uso |
|---|---|
| `@nuxt/content` | Ayuda en `/help` (Markdown de `content/`) |
| `@scalar/nuxt` | Referencia de la API de Node-RED en `/help/api`; se edita `public/openapi/node-red.yaml` |
| `@nuxt/fonts` | IBM Plex Sans y Mono, descargadas al compilar y servida por la app |
| `@nuxt/icon` | `<Icon name="mdi:..." />` con la colección MDI local (Vuetify sigue usando `mdi-...`) |
| `@nuxt/image` | `<NuxtImg>` (redimensiona y optimiza) |
| `@vueuse/nuxt` | `useNow`, `useDateFormat`, `useTimeAgo`, `useStorage`… |
| `sweetalert2` | `useAlert()`: `notify`, `confirm`, `toast` con el tema de la app |
| `@formkit/auto-animate` | `v-auto-animate` en listas que cambian |
| `nuxt-charts` | `<LineChart>`, `<BarChart>`, `<DonutChart>`… |
| `nuxt-qrcode` | Generar y leer códigos QR |
| `@tresjs/nuxt` | Escenas 3D (three.js) |
| `nuxt-pdfmake` | `usePDFMake()` para reportes PDF (IBM Plex Sans, sin CDN) |

Todo funciona sin internet en la PC de planta: fuentes, íconos y PDF se incluyen en el build.

## Rutas

Todo va bajo la operación de la PC (`EPS_OPERATION`):

| Ruta | Página |
|---|---|
| `/` | Inicio: dashboard de la estación. Métricas del turno reales de `GET /api/station/overview` (cada 30 s); la línea de tiempo de estados sigue siendo **de ejemplo** (registro de estados: fase siguiente) |
| `/<operación>` (p. ej. `/molding-press`) | Índice de módulos: tarjetas o lista (se recuerda), con búsqueda |
| `/<operación>/<módulo>` (p. ej. `/molding-press/andon`) | Página del módulo: `bom` (consulta del BOM por orden), `andon` (orden, producción, scrap, molde y cavidades; en vivo por `/ws/andon`), `pokayoke` (pendiente) |
| `/help/**` | Ayuda y runbook (Markdown de `content/`), común a todas las operaciones |

Solo aparecen los módulos de `EPS_MODULES`; un módulo no activo o una ruta de otra operación redirige al índice.

**Simular otra estación (solo desarrollo):** el botón *Dev* de la barra superior permite elegir operación, estación,
área, línea y módulos (vacío = todos) para ver cualquier módulo. Se guarda en la cookie `devStation`; *Usar la de
.env* lo quita. Mientras simula, el dashboard y Andon usan una **estación simulada en memoria**
(`useDevSimulation`: un ciclo cada 45 s, orden, molde, cavidades y scrap editables, con las mismas reglas y errores
`EPS_*` que la base); al recargar la página empieza de nuevo. El BOM **no** se simula (sin mocks del ERP): siempre
consulta a Node-RED. No existe en el build de producción.
Scheduling y Dispatch también se simulan (`useDevPlanningSimulation`): dos líneas con planner codes y órdenes
liberadas de ejemplo (mockup acordado en `docs/04` §9); liberar o cambiar el plan llega al instante a Dispatch de la
estación simulada y las demás estaciones avanzan solas. *Simular admin* muestra la interfaz con permisos de admin sin
iniciar sesión (los permisos son solo de interfaz).
Mold Inventory Control también (`useDevMoldSimulation`): 3 racks y 16 moldes de ejemplo; el molde montado en la
estación simulada aparece montado y, al desmontarlo en Andon, como desmontado sin guardar.

**Agregar un módulo:** su definición (id, título, ícono, descripción) en `moduleDefinitions` de
`app/utils/navigation.ts`, sus páginas en `app/pages/[operation]/<id>/` y su id en `EPS_MODULES` de cada PC.

## Ayuda (`/help`)
 Content convierte los archivos Markdown de `content/` en páginas bajo `/help` (colección `docs` en
`content.config.ts`). El menú lateral tiene la entrada *Ayuda*. Cómo escribir páginas: `content/2.runbook/6.documentacion.md`
(publicada en `/help/runbook/documentacion`). El contenido se incluye en el build: en producción, un cambio requiere
`docker compose up -d --build nuxt-app`.

## Apariencia

- Colores: `app/plugins/vuetify.ts` (temas claro y oscuro). Fuente y demás ajustes de Vuetify: variables CSS `--v-*` en `app/assets/css/main.scss` (sin variables SASS: los estilos de Vuetify van precompilados).
- En las páginas usar la rejilla de Vuetify (`v-row` / `v-col cols="12" md="6"`…) para que se acomoden al ancho.
- **Textos de la interfaz: nunca literales.** Van en `i18n/locales/es.json` y `en.json` (mismas claves) y se usan
  con `t('clave')` / `$t('clave')`. En composables que también corren fuera de un componente (middleware), con
  `useNuxtApp().$i18n.t`. El idioma se elige en Configuración (por defecto español) y también traduce los textos
  internos de Vuetify. La ayuda (`content/`) sigue en español. `EpsErrorAlert` muestra el texto traducido del código
  `EPS_*` (el mensaje de la base es solo respaldo).
- **Datos en inglés:** lo que se guarda o llega como dato (códigos, estatus, nombres del catálogo) va en inglés; la
  interfaz lo traduce con i18n. Nunca guardar una etiqueta traducida.
- **Tooltips** (`v-tooltip:bottom="t('…')"`) en botones de solo ícono y en datos que necesitan explicación (métricas,
  cavidades, estado en vivo). No usar el atributo `title` para eso.
- Encabezado de cada página: `PageHeader` (título, `#meta` y `#actions`): misma altura y posición en todas las
  vistas. No usar `<h1>` sueltos (el navegador les pone margen y el título cambia de altura entre páginas).
- Formularios en diálogo: `AppFormDialog` (encabezado con ícono, error en línea, acciones a la derecha). Los errores
  de una acción se muestran donde se hizo (diálogo o tarjeta) con `EpsErrorAlert`, no en ventanas emergentes.
- SweetAlert2 (`useAlert`) solo para avisos breves (`toast`) o confirmaciones fuera de diálogos; su `z-index` está
  por encima de los diálogos de Vuetify (`assets/css/main.scss`).

## Sesión y permisos

- Sin iniciar sesión se trabaja como **operador**. El ícono de cuenta de la barra superior abre el inicio de sesión:
  **usuario y contraseña** o **gafete RFID**.
- **Usuarios de la base** (gestión de usuarios, `docs/08`): el servidor de Nuxt los valida con Node-RED
  (`POST /api/auth/verify` o `/api/auth/badge`) y guarda en la sesión su rol, permisos y líneas. Con contraseña
  temporal pide cambiarla antes de dar permisos.
- **Admin**: solo el desarrollador, con el usuario y hash del editor de Node-RED (`NR_ADMIN_USER` /
  `NR_ADMIN_PASSWORD_HASH` → `NUXT_ADMIN_*`); tiene todos los permisos y líneas.
- Cookie sellada `eps-session` (`NR_CREDENTIAL_SECRET` → `NUXT_SESSION_PASSWORD`); se cierra tras **4 h sin
  actividad** y cada interacción la renueva (como máximo una vez por minuto).
- En el frontend: `useSessionStore()` → `can('scheduling.edit')`, `canLine(lineId)`, `isAdmin`, `isSignedIn`. Los
  permisos se aplican en la interfaz; la gestión de usuarios (`/api/users/**`) además la revisa el servidor de Nuxt.
  Las rutas de Node-RED no tienen protección adicional (decisión del usuario).
- El ícono de engrane abre la configuración de la interfaz: idioma, tema oscuro, vista del índice de módulos y
  pantalla completa (preferencias guardadas en este navegador).

## Datos

Todo pasa por Node-RED:
- **HTTP:** `useNodeRed().nodeRedFetch('/ruta')` → `/nodered/ruta` → el servidor de Nuxt lo reenvía a Node-RED.
- **WebSocket:** `useNodeRedSocket('/ws/ruta')` se conecta directo a `ws://<host>:<NUXT_PUBLIC_NODE_RED_PORT>/ws/ruta`.
- **Contrato** (`public/openapi/node-red.yaml`, en `/help/api`): tipos en `shared/types/eps.ts`, cliente en
  `useEpsApi()`. `toEpsError()` convierte cualquier error en `{ code, message }`: el `EPS_*` del flujo, o
  `EPS_ENDPOINT_MISSING` (ningún flujo atiende la ruta), `EPS_NODE_RED_UNAVAILABLE` o `EPS_INTERNAL`.
- **Idempotencia:** `newEventId()` genera el uuid de un registro (p. ej. scrap) y se reusa en el reintento. No usa
  `crypto.randomUUID()`: solo existe en https/localhost y la app se abre por `http://<EPS_HOSTNAME>`.

## Estructura

```
app/
  app.vue                      raíz: layout + página
  assets/css/main.scss         estilos globales
  assets/images/               imágenes que pasan por el build
  components/                  TheAppBar, TheSidebar, TheFooter (auto-import)
  components/bom/, andon/       BomPayload; tarjetas de Andon (orden, scrap, molde)
  composables/                 useNodeRed, useNodeRedSocket, useEpsApi, useAndon, useStationOverview, useStation (auto-import)
  layouts/default.vue          barra superior + menú lateral + contenido + pie
  middleware/                  middleware de rutas
  pages/[operation]/           index.vue (índice de módulos) y una carpeta por módulo (bom/, andon/, pokayoke/)
  pages/help/[...slug].vue     ayuda: índice + página Markdown
  plugins/vuetify.ts           Vuetify y colores
  stores/app.ts                tema y vista del índice (persist: true)
  stores/devStation.ts         estación simulada (solo desarrollo)
  utils/                       navigation.ts (módulos y rutas), format.ts (fechas) (auto-import)
content/                       ayuda en Markdown (/help); content.config.ts define la colección/                        favicon.ico, img/emerson-logo.svg
server/api/health.get.ts       healthcheck del contenedor
shared/types/, shared/utils/   tipos y utilidades comunes a app/ y server/ (eps.ts: contrato con Node-RED)
```

## VS Code (tipos, ESLint)

VS Code necesita `node_modules` y `.nuxt/` **en la PC** para resolver tipos (`ref`, auto-imports) y para ESLint.
Una vez, y cada vez que cambie `package.json`, desde `services/nuxt-app/`:

```powershell
npm install
```

`.vscode/settings.json` (raíz del repo) usa el TypeScript 5 del frontend en lugar de TypeScript 7 (tsgo), que no
carga el plugin de Vue, y apunta ESLint a esta carpeta. `npm run lint` revisa el código.

Chequeo de tipos (`vue-tsc`), **dentro del contenedor de desarrollo**, desde la raíz del repo:

```powershell
docker compose exec nuxt-app npm run typecheck
```

No correrlo en la PC: `.nuxt/` es la misma carpeta que usa el contenedor (código montado) y se regeneraría con rutas
de Windows mientras el servidor de desarrollo la usa.

## Desarrollo (contenedor con recarga en caliente)

`compose.dev.yaml` cambia `nuxt-app` a `nuxt dev`, con el código montado: al guardar, el navegador se actualiza.
Desde la raíz del repo:

```powershell
docker compose -f compose.yaml -f compose.dev.yaml up -d --build nuxt-app
docker compose -f compose.yaml -f compose.dev.yaml logs -f nuxt-app
```

O, en la PC de desarrollo, descomentar `COMPOSE_FILE=compose.yaml;compose.dev.yaml` en `.env`.

- Al arrancar corre `npm install` dentro del contenedor y genera `package-lock.json` (versionarlo).
- Nuxt DevTools (Shift + Alt + D) usa su propio WebSocket en el puerto **9777**, publicado solo en desarrollo. La
  primera vez pide un código de 6 dígitos que aparece en `docker compose logs -f nuxt-app` ("Authorize with code").
- El contenedor usa su propio `node_modules` (volumen `eps_nuxt-app-node-modules`, binarios de Linux); el de
  Windows es solo para VS Code. Al cambiar `package.json` basta con reiniciar el contenedor.
- **Página nueva (carpeta nueva en `app/pages/`):** reiniciar `nuxt-app`. La detección de cambios por sondeo (código en
  OneDrive) a veces no ve carpetas nuevas y la ruta no se registra: el navegador muestra 404 aunque el archivo exista.
- **Textos nuevos en `i18n/locales/*.json`:** si la interfaz muestra la clave en lugar del texto (`andon.xxx`), reiniciar
  `nuxt-app`: el módulo de i18n conserva los diccionarios compilados.
- Tras reiniciar, el servidor tarda ~2 min en quedar listo (compila Nitro) y la primera visita a cada página unos
  segundos (Vite la compila en frío). No usar variables SASS de Vuetify (`styles.configFile`): compilan el SASS de
  cada componente y la primera carga pasaba de varios minutos; los ajustes van con variables CSS `--v-*`.

## Producción

```powershell
docker compose up -d --build nuxt-app
```

Usa el build de producción (`target: runtime`). Falla si no existe `package-lock.json`.
