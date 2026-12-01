# dockhand

Monitoreo y administración de contenedores (`fnsys/dockhand:v1.0.59`). Datos en el volumen `eps_dockhand` (`/app/data`).

- Abrir `http://<EPS_HOSTNAME>:3000` desde la intranet o `http://localhost:3000` en la misma PC.
- **La autenticación viene desactivada y es obligatoria.** Monta el socket de Docker (equivale a acceso root a la PC)
  y se publica en todas las interfaces: en el primer acceso, Settings → Authentication → activar y crear el usuario
  admin, antes de abrir el puerto 3000 en el firewall de Windows.
- `DOCKHAND_ENCRYPTION_KEY` cifra las credenciales que guarde Dockhand; si se pierde, hay que volver a capturarlas.
