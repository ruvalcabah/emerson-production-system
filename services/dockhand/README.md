# dockhand

Administración de contenedores, `fnsys/dockhand:v1.0.59`. Datos en el volumen `wo-pokayoke_dockhand` (`/app/data`).

- Monta el socket de Docker: equivale a acceso root al host. Publicado **solo** en `127.0.0.1:${DOCKHAND_HOST_PORT}`.
- **La autenticación viene desactivada.** En el primer acceso: Settings → Authentication → activar y crear el usuario admin.
- `ENCRYPTION_KEY` (desde `DOCKHAND_ENCRYPTION_KEY`) cifra las credenciales que guarde Dockhand; si se pierde, hay que volver a capturarlas.
- Acceso remoto: no publicar en `0.0.0.0`; usar escritorio remoto a la PC o un túnel.
