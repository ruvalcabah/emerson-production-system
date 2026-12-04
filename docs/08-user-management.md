# 08 — Gestión de usuarios

Usuarios de la app para supervisión y piso (gerentes, supervisores, leads de línea, técnicos…) con rol, permisos y líneas asignadas. El **admin**
(`NR_ADMIN_USER` del `.env`, el mismo del editor de Node-RED) queda solo para el desarrollador: no se comparte con
supervisores y no aparece en la gestión de usuarios.

## 1. Modelo (migración 018)

| Tabla / función | Qué guarda |
|---|---|
| `master.app_role` | Rol con permisos y `escalation_level` (1–9). De sistema: `LINE_LEAD`, `TECHNICIAN`, `SUPERVISOR`, `ENGINEER`, `QUALITY`, `MANAGER`; se pueden crear más |
| `master.app_user` | Usuario: `username` (minúsculas), nombre, número de empleado, `email`, `badge_id` (gafete RFID, único, opcional), rol, `all_lines`, `active`, hash bcrypt, `must_change_password` |
| `master.app_user_line` | Líneas asignadas (catálogo `master.line`) |
| `master.app_user_login` | Intentos fallidos, bloqueo y último acceso (sin `version`: no se sincroniza cada inicio de sesión) |
| `event.user_log` | Bitácora: altas, cambios, contraseñas, inicios de sesión, fallos, bloqueos y roles |
| `master.v_app_user` | Usuario con rol, permisos y líneas, **sin hash** (lo único que sale de la base) |

Funciones: `master.authenticate_user` (no lanza error, así se guardan los fallos), `authenticate_badge`, `save_user`, `reset_user_password`,
`change_own_password`, `save_role`, `delete_role`. Contraseñas con `pgcrypto` (`crypt` + `gen_salt('bf', 10)`):
mínimo 8 caracteres; 5 fallos seguidos bloquean 15 minutos; un usuario inexistente o inactivo responde igual que una
contraseña incorrecta.

Roles de sistema con su **nivel de escalación** y permisos de fábrica (nombre, descripción, nivel y permisos se editan
en la pantalla de roles; la clave no):

| Nivel | Rol | Permisos |
|---|---|---|
| 1 · Piso | `LINE_LEAD` (Lead de línea), `TECHNICIAN` (Técnico) | `bom.edit` / `molds.edit` |
| 2 · Supervisión | `SUPERVISOR` | `scheduling.edit`, `molds.edit`, `bom.edit` |
| 3 · Ingeniería | `ENGINEER` (Ingeniero), `QUALITY` (Calidad) | `molds.edit`, `bom.edit` / ninguno |
| 4 · Gerencia | `MANAGER` (Gerente) | todos |

**Escalación (a futuro, decisión del usuario 2026-12-04)**: ante un problema, el lead o el técnico (nivel 1, los más
cercanos al operador) asisten con algo más de derechos que el operador, y el problema sube de nivel si no se resuelve.
Por ahora `escalation_level` es solo informativo: no bloquea ni habilita nada. Servirá para el andon (a quién avisar
y en qué orden) y para dar derechos por nivel.

## 2. Permisos

Lista fija de la app (`master.app_permissions()`); cada rol tiene un subconjunto:

| Permiso | Habilita |
|---|---|
| `users.manage` | Módulo de gestión de usuarios (usuarios, roles, contraseñas temporales) |
| `scheduling.edit` | Armar, liberar y publicar el plan **de sus líneas** |
| `molds.edit` | Mover moldes y cambiar su estatus (Mold Inventory Control) |
| `bom.edit` | Configurar el visor de BOM |

Líneas: `all_lines` (todas) o las asignadas. En Scheduling el selector muestra solo las asignadas (sin ninguna, todas
en consulta) y se edita únicamente con `scheduling.edit` y la línea asignada. El admin tiene todo.

Permisos y líneas se guardan en la cookie de sesión al entrar: un cambio hecho por el gerente aplica en el siguiente
inicio de sesión del usuario (o tras 4 h sin actividad).

## 3. Flujo

1. **Inicio de sesión** (servidor de Nuxt, `/api/auth/login`): si el usuario es el admin del `.env`, se valida ahí;
   si no, el servidor llama a Node-RED `POST /api/auth/verify` → `master.authenticate_user`. La contraseña viaja del
   navegador al servidor de Nuxt y de ahí por la red interna de compose a Node-RED y a la base.
2. **Gafete RFID**: el lector funciona como teclado (escribe el id y Enter). En el inicio de sesión, pestaña *Gafete*:
   el servidor de Nuxt llama a `POST /api/auth/badge` → `master.authenticate_badge`. Sin contraseña (el gafete es el
   factor): no cuenta intentos, pero respeta el bloqueo y `active`. El admin no entra por gafete. El gerente asigna el
   gafete en el alta/edición del usuario (con el campo activo, acerca el gafete al lector).
3. **Contraseña temporal**: al crear un usuario o restablecer su contraseña, el gerente entrega una contraseña
   temporal (generada en la pantalla). Al entrar, la app pide cambiarla antes de dar permisos; cerrar el diálogo
   cierra la sesión.
4. **Gestión** (`/<operación>/users`, módulo `users`): el navegador llama a `/api/users/**` del servidor de Nuxt, que
   revisa la sesión y `users.manage` y reenvía a Node-RED (flujo 18, `docs/03` §7.1) con `changedBy`.
5. Bajas: los usuarios no se borran, se desactivan (la bitácora y los registros con su nombre se conservan). Los roles
   sin usuarios se pueden borrar, salvo los de sistema.

## 4. Despliegue

- Agregar `users` a `EPS_MODULES` de la estación de supervisión y construir el flujo 18 en su Node-RED.
- Primer gerente: lo crea el desarrollador con la sesión de admin; después el gerente da de alta a los supervisores.
- Otras estaciones (BOM en prensas, por ejemplo) validan contra su base local: cuando exista la sincronización de
  `master`, `app_user`/`app_role`/`app_user_line` bajan como el resto del catálogo. Mientras tanto, en esas estaciones
  solo entra el admin.
- Los permisos son de interfaz (decisión del usuario), salvo la gestión de usuarios, que también revisa el servidor
  de Nuxt. Los endpoints de Node-RED (puerto 1880) siguen accesibles en la intranet como el resto.

## 5. Simulación Dev

Con el selector *Dev*, la gestión de usuarios se simula en el navegador (`stores/devUsers`, 4 usuarios de ejemplo con
las líneas simuladas de Scheduling) y "Simular usuario" aplica los permisos y líneas de cualquiera de ellos o del admin.
