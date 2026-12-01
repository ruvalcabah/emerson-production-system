# Frontend Nuxt de EPS.
#   dev:     nuxt dev con recarga en caliente (compose.dev.yaml monta el código y usa este target)
#   build / runtime: build de producción (compose.yaml, target por defecto)

# ─── Desarrollo ──────────────────────────────────────────────────────────────
FROM node:24.22.3-bookworm-slim AS dev
WORKDIR /app
ENV HOST=0.0.0.0 \
    PORT=3000
EXPOSE 3000
# El código llega por bind mount y node_modules por volumen: se sincroniza al arrancar.
# --no-tui: sin la interfaz interactiva de nuxt dev, sus avisos (p. ej. el código de autorización de DevTools)
# quedan como texto en docker compose logs
CMD ["sh", "-c", "npm install --no-audit --no-fund && npx nuxt dev --host 0.0.0.0 --port 3000 --no-tui"]

# ─── Build ───────────────────────────────────────────────────────────────────
FROM node:24.22.3-bookworm-slim AS build
WORKDIR /app

# Destino del proxy /nodered/** (nombre del servicio en compose)
ENV NODE_RED_URL=http://node-red:1880

# npm ci exige package-lock.json: si falta, el build falla (se genera con npm install y se versiona)
COPY . .
RUN npm ci --no-audit --no-fund
RUN npm run build

# ─── Runtime (producción) ────────────────────────────────────────────────────
FROM node:24.22.3-bookworm-slim AS runtime
ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=3000
WORKDIR /app

# Solo la salida compilada (.output incluye servidor y archivos públicos)
COPY --from=build --chown=node:node /app/.output ./
# Nuxt Content guarda su base SQLite de trabajo en .data/: el usuario node debe poder escribir ahí
RUN mkdir -p .data && chown node:node .data
USER node
EXPOSE 3000
CMD ["node", "server/index.mjs"]
