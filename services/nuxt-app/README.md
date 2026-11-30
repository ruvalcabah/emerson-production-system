# nuxt-app

Frontend de EPS: Nuxt 4 + TypeScript + Vuetify 4 + Pinia con persisted state. Imagen propia (`Dockerfile`,
build de producción sobre `node:24.22.3-bookworm-slim`). Publicado en `http://<pc>:5000` (`NUXT_HOST_PORT`).

## Datos

Todo pasa por Node-RED:
- **HTTP:** el navegador llama a `/nodered/<ruta>`; el servidor de Nuxt lo reenvía a Node-RED
  (`http://node-red:1880/<ruta>` dentro de compose). Mismo origen, sin CORS.
- **WebSocket:** el navegador se conecta directo a `ws://<host>:<nodeRedPort>/<ruta>`, con
  `useRuntimeConfig().public.nodeRedPort` (`NUXT_PUBLIC_NODE_RED_PORT`, por defecto 1880).

## Estructura

```
app/
  app.vue                  raíz: layout + página
  assets/css/main.scss     estilos globales
  assets/styles/settings.scss  variables SASS de Vuetify
  assets/images/           imágenes que pasan por el build
  components/              componentes (auto-import), p. ej. TheAppBar.vue
  composables/             lógica reutilizable (auto-import): useNodeRed (HTTP), useNodeRedSocket (WebSocket)
  layouts/                 plantillas de página (default.vue)
  middleware/              middleware de rutas
  pages/                   una página por módulo (rutas automáticas)
  plugins/vuetify.ts       registro de Vuetify
  stores/                  stores de Pinia (persist: true para guardar en localStorage)
  utils/                   funciones auxiliares (auto-import)
public/                    archivos servidos tal cual (favicon.ico)
server/api/                endpoints del servidor de Nuxt (health.get.ts para el healthcheck)
server/middleware/, server/utils/
shared/types/, shared/utils/  tipos y utilidades comunes a app/ y server/ (auto-import)
```

## Variables SASS de Vuetify

Editar `app/assets/styles/settings.scss` (bloque `@use 'vuetify/settings' with (...)`) y reconstruir.

## Desarrollo

Desde `services/nuxt-app/`, en la PC:

```powershell
npm install        # la primera vez y al cambiar package.json; genera package-lock.json (versionarlo)
npm run dev        # http://localhost:3000, con Node-RED del compose en localhost:1880
```

## Producción

```powershell
docker compose up -d --build nuxt-app
```

El build falla si no existe `package-lock.json`.
