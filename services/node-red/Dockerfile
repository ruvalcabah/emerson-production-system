# Imagen de Node-RED con los nodos del proyecto instalados al construir.
# data/package.json lo actualiza el Palette Manager, así que al reconstruir se instala
# también lo que se agregó desde el editor.
FROM nodered/node-red:5.0.10-debian

# Los nodos van en /usr/src/nodes (no en /data: el bind mount lo taparía).
# settings.js agrega esta ruta con nodesDir.
USER root
COPY data/package.json data/package-lock.json /usr/src/nodes/
RUN npm ci --prefix /usr/src/nodes --omit=dev --no-audit --no-fund
USER node-red
