# Frontend Nuxt de EPS: build de producción en dos etapas.

# ─── Build ───────────────────────────────────────────────────────────────────
FROM node:24.22.3-bookworm-slim AS build
WORKDIR /app

# Destino del proxy /nodered/** (nombre del servicio en compose)
ENV NODE_RED_URL=http://node-red:1880

# npm ci exige package-lock.json: si falta, el build falla (generarlo con npm install y versionarlo)
COPY . .
RUN npm ci --no-audit --no-fund
RUN npm run build

# ─── Runtime ─────────────────────────────────────────────────────────────────
FROM node:24.22.3-bookworm-slim
ENV NODE_ENV=production \
    HOST=0.0.0.0 \
    PORT=3000
WORKDIR /app

# Solo la salida compilada (.output incluye servidor y archivos públicos)
COPY --from=build --chown=node:node /app/.output ./
USER node
EXPOSE 3000
CMD ["node", "server/index.mjs"]
