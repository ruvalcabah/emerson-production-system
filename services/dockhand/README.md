# dockhand

Monitoreo y administración de contenedores (`fnsys/dockhand:v1.0.59`). Datos en el volumen `wo-pokayoke_dockhand` (`/app/data`).

- Abrir `http://localhost:3000` desde la PC donde corre el proyecto.
- **La autenticación viene desactivada.** En el primer acceso: Settings → Authentication → activar y crear el usuario admin.
- Monta el socket de Docker (equivale a acceso root a la PC): por eso solo se publica en `127.0.0.1`.
- `DOCKHAND_ENCRYPTION_KEY` cifra las credenciales que guarde Dockhand; si se pierde, hay que volver a capturarlas.
