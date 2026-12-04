# 09 — Servicios a evaluar a futuro

Referencia, **no integrados** (decisión del usuario, 2026-12-04). Antes de agregar cualquiera: propuesta aprobada,
versión publicada hace al menos 2 semanas (`docs/versions.md`) y tag fijo en compose.

## 1. Grafana — análisis sobre TimescaleDB

**Para qué**
- Tendencias para ingeniería, calidad y gerencia sin desarrollar pantallas en Nuxt: ciclos (Mold Counter) por
  prensa y turno, ciclos contra mantenimiento por molde, Pareto de scrap por código/línea/parte con valor en USD,
  paros, cumplimiento del plan (avance de Scheduling) y setups por día.
- Consultas ad hoc: el ingeniero arma su propio tablero.
- Alertas (scrap ≥ X USD por turno, molde vencido de mantenimiento) por correo (`master.app_user.email`) o Teams.

**Para qué no**
- Pantallas de operador o supervisor: siguen en Nuxt (flujo, permisos, estilo compacto).
- Monitoreo de contenedores: ya lo cubre Dockhand.

**Condiciones**
1. Una sola instancia en la PC de Operations (base central), no en cada estación.
2. Usuario de base **de solo lectura** para Grafana (migración: rol con `SELECT` en `event` y `master`, sin las tablas
   de usuarios). Hoy existe un solo superusuario (decisión del usuario); no se le da a Grafana.
3. Usuarios propios de Grafana al inicio (ingeniería, calidad, gerencia); ligarlo al inicio de sesión de EPS después.
4. Momento: cuando los flujos ya registren eventos reales (scrap, ciclos, despacho).

## 2. Mosquitto (MQTT) — mensajería pub/sub

**Hoy no hace falta**: cada estación guarda sus eventos en una bandeja local y los manda por HTTP a Operations cuando
responde (sin pérdida si se cae la red); el plan baja por sondeo cada 60 s más aviso inmediato (`docs/03` §6). Un
broker agrega un servicio central más, usuarios/ACLs propios y caminos duplicados para los mismos datos.

**Evaluarlo si aparece alguno de estos casos**
- Dispositivos que hablan MQTT (PLCs, gateways IoT, sensores, básculas): Node-RED se suscribe con sus nodos nativos.
- Escalación en tiempo real (`docs/08`, niveles de escalación): el andon avisa al lead/técnico y escala si nadie
  atiende; muchas estaciones y pantallas suscritas al mismo evento.
- Decenas de estaciones: el sondeo pesa; un broker central con mensajes retenidos por línea es más eficiente.

**Diseño probable**: un broker en la PC de Operations, usuario por estación, ACL por tópicos por línea; la bandeja HTTP
actual se queda como respaldo.

**Referencia para la integración** (aportada por el usuario; no revisada):
https://www.youtube.com/watch?v=rid5M4ifGPA

## 3. Orden sugerido

Flujos de Node-RED con datos reales → Grafana con usuario de solo lectura → MQTT solo si surge uno de los casos de §2.
