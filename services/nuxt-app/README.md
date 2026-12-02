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
| `/` | Inicio: dashboard de la estación (estado actual, métricas del turno, línea de tiempo de estados, módulos y conexiones). Métricas y estados son **datos de ejemplo** (`useStationOverview`) hasta que Node-RED los entregue |
| `/<operación>` (p. ej. `/molding-press`) | Índice de módulos: tarjetas o lista (se recuerda), con búsqueda |
| `/<operación>/<módulo>` (p. ej. `/molding-press/pokayoke`) | Página del módulo |
| `/help/**` | Ayuda y runbook (Markdown de `content/`), común a todas las operaciones |

Solo aparecen los módulos de `EPS_MODULES`; un módulo no activo o una ruta de otra operación redirige al índice.

**Agregar un módulo:** su definición (id, título, ícono, descripción) en `moduleDefinitions` de
`app/utils/navigation.ts`, sus páginas en `app/pages/[operation]/<id>/` y su id en `EPS_MODULES` de cada PC.

## Ayuda (`/help`)
 Content convierte los archivos Markdown de `content/` en páginas bajo `/help` (colección `docs` en
`content.config.ts`). El menú lateral tiene la entrada *Ayuda*. Cómo escribir páginas: `content/2.runbook/6.documentacion.md`
(publicada en `/help/runbook/documentacion`). El contenido se incluye en el build: en producción, un cambio requiere
`docker compose up -d --build nuxt-app`.

## Apariencia

- Colores: `app/plugins/vuetify.ts` (temas claro y oscuro). Variables SASS: `app/assets/styles/settings.scss`.
- En las páginas usar la rejilla de Vuetify (`v-row` / `v-col cols="12" md="6"`…) para que se acomoden al ancho.

## Datos

Todo pasa por Node-RED:
- **HTTP:** `useNodeRed().nodeRedFetch('/ruta')` → `/nodered/ruta` → el servidor de Nuxt lo reenvía a Node-RED.
- **WebSocket:** `useNodeRedSocket('/ws/ruta')` se conecta directo a `ws://<host>:<NUXT_PUBLIC_NODE_RED_PORT>/ws/ruta`.

## Estructura

```
app/
  app.vue                      raíz: layout + página
  assets/css/main.scss         estilos globales
  assets/styles/settings.scss  variables SASS de Vuetify
  assets/images/               imágenes que pasan por el build
  components/                  TheAppBar, TheSidebar, TheFooter (auto-import)
  composables/                 useNodeRed, useNodeRedSocket, useClock (auto-import)
  layouts/default.vue          barra superior + menú lateral + contenido + pie
  middleware/                  middleware de rutas
  pages/[operation]/           index.vue (índice de módulos) y una carpeta por módulo (pokayoke/, andon/)
  pages/help/[...slug].vue     ayuda: índice + página Markdown
  plugins/vuetify.ts           Vuetify y colores
  stores/app.ts                tema y vista del índice (persist: true)
  utils/                       navigation.ts (módulos y rutas), format.ts (fechas) (auto-import)
content/                       ayuda en Markdown (/help); content.config.ts define la colección/                        favicon.ico, img/emerson-logo.svg
server/api/health.get.ts       healthcheck del contenedor
shared/types/, shared/utils/   tipos y utilidades comunes a app/ y server/
```

## VS Code (tipos, ESLint)

VS Code necesita `node_modules` y `.nuxt/` **en la PC** para resolver tipos (`ref`, auto-imports) y para ESLint.
Una vez, y cada vez que cambie `package.json`, desde `services/nuxt-app/`:

```powershell
npm install
```

`.vscode/settings.json` (raíz del repo) usa el TypeScript 5 del frontend en lugar de TypeScript 7 (tsgo), que no
carga el plugin de Vue, y apunta ESLint a esta carpeta. `npm run lint` revisa el código.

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

## Producción

```powershell
docker compose up -d --build nuxt-app
```

Usa el build de producción (`target: runtime`). Falla si no existe `package-lock.json`.
