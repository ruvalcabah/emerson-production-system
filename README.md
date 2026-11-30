# work-order-pokayoke

Plataforma para la verificación de material por escaneo: Node-RED, TimescaleDB, migraciones (dbmate) y Dockhand, con Docker Compose.

| Servicio | Puerto |
|---|---|
| Node-RED (editor y `POST /bom`) | 1880 |
| Escáner (TCP) | 5100 |
| TimescaleDB | 127.0.0.1:5432 |
| Dockhand (monitoreo de contenedores) | 127.0.0.1:3000 |

## Requisitos

- Docker Desktop corriendo.
- Git.

## Despliegue

Ejecutar en PowerShell, desde la carpeta del repo.

**1. Clonar**

```powershell
git clone <url-del-repo> C:\pokayoke
cd C:\pokayoke
```

**2. Crear `.env`**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
```

Crea `.env` con los secretos generados. La primera vez marca como faltantes los datos de SQL Server.

**3. Completar SQL Server en `.env`**

`MSSQL_HOST`, `MSSQL_PORT`, `MSSQL_DATABASE`, `MSSQL_USER`, `MSSQL_PASSWORD`.

**4. Validar**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\bootstrap.ps1
```

Repetir hasta que no reporte problemas.

**5. Construir y levantar**

```powershell
docker compose up -d --build --wait
```

Construye la imagen de Node-RED con sus nodos y levanta todos los servicios.

**6. Verificar**

```powershell
powershell -ExecutionPolicy Bypass -File scripts\check.ps1
```

**7. Importar los flujos**

Abrir `http://localhost:1880` e importar los flujos. Los valores de los config nodes están en
[services/node-red/README.md](services/node-red/README.md).

## Operación

| Tarea | Comando |
|---|---|
| Detener | `docker compose down` |
| Ver logs | `docker compose logs -f node-red` |
| Instalar un nodo | Palette Manager del editor; commit de `package.json` y `package-lock.json` |
| Reconstruir Node-RED | `docker compose up -d --build node-red` |
| Respaldar | `scripts\backup.ps1` |
| Restaurar | `scripts\restore.ps1 <carpeta-del-respaldo>` |

`.env` no va en git. Guárdelo aparte: sin `NR_CREDENTIAL_SECRET` no se pueden descifrar las credenciales respaldadas.

## Documentación

- [docs/01-architecture.md](docs/01-architecture.md) — arquitectura y decisiones
- [docs/versions.md](docs/versions.md) — versiones de imágenes y nodos
- `services/*/README.md` — detalle por servicio
