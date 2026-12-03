# 05 · Andon de moldes (PROPUESTA — no implementar hasta aprobación)

Revisión 1 del 2026-12-02. Módulo `mold-andon` en la estación *Coils/Operations/Mold Inventory Control*
(operación `mold-inventory-control`, ya en el catálogo): inventario de moldes, ciclos acumulados, prensa donde está
montado cada uno, estatus y alertas de mantenimiento.

## 1. Qué existe hoy y qué falta

| Ya existe (Fase 2) | Falta |
|---|---|
| `master.mold` (cavidades, `base_cycle_count`, `attrs`) y `master.mold_part` | Ubicación en almacén, estatus del molde, intervalo de mantenimiento |
| En cada prensa: montaje/desmontaje (`event.mold_mount`), cavidades (`event.mold_cavity`), ciclos del PLC (`event.mold_cycle`) | Que esos eventos **lleguen a Operations**: hoy solo viven en la base de cada prensa |
| `local.v_mold_status`: ciclos **en esa prensa** desde el montaje | Ciclos **totales** del molde (se mueve entre prensas) y desde el último mantenimiento |
| Cavidades desactivadas guardadas por prensa (`local.mold_cavity_state`) | Que el estado de las cavidades siga al molde cuando cambia de prensa |

## 2. Flujo

```mermaid
flowchart LR
  subgraph P["Prensas (cada PC)"]
    E["event.mold_mount / mold_cavity / mold_cycle"]
  end
  subgraph OPS["Operations (central temporal)"]
    I["Recibe eventos (idempotente)"]
    V["Andon de moldes: inventario, ciclos, estatus, alertas"]
    S["Cuarto de moldes: almacén, mantenimiento, baja"]
  end
  E -- "sube cada 60 s (mismo ciclo que Dispatch)" --> I --> V
  S -- "eventos de estatus" --> V
  OPS -- "baja: cavidades del molde al montarlo" --> P
```

1. Cada prensa **sube** sus eventos de moldes a Operations con el mismo ciclo de 60 s de Dispatch (cursor por
   flujo, inserción idempotente). Es la primera parte del "vaciado" de la base local a la central (`docs/02` §2).
2. Operations calcula por molde: dónde está, ciclos totales y desde el último mantenimiento, cavidades activas.
3. El cuarto de moldes registra los movimientos que no pasan por una prensa: entrada a almacén (con ubicación),
   mantenimiento o reparación, regreso a servicio y baja.
4. Al montar un molde en una prensa, la prensa pide a Operations el estado de sus cavidades (si no responde, usa
   el que tenga guardado).

## 3. Valores (en inglés, regla del proyecto)

| Campo | Valores |
|---|---|
| Estatus del molde | `IN_STORAGE`, `MOUNTED`, `IN_MAINTENANCE`, `IN_REPAIR`, `OUT_OF_SERVICE` |
| Alerta de mantenimiento | `OK`, `DUE_SOON` (≥ 90 % del intervalo), `OVERDUE` (≥ 100 %) |
| Tipo de mantenimiento | `PREVENTIVE`, `CORRECTIVE` |

`MOUNTED` se deriva de los eventos de montaje de las prensas; los demás los registra el cuarto de moldes.

## 4. Esquema propuesto

**Catálogo** (`master.mold`, columnas nuevas):

```sql
ALTER TABLE master.mold
  ADD COLUMN pm_interval_cycles bigint CHECK (pm_interval_cycles > 0),  -- ciclos entre mantenimientos preventivos
  ADD COLUMN home_location      text;                                   -- ubicación habitual en almacén (rack/posición)
```

**Eventos del cuarto de moldes** (solo inserción; los escribe Operations):

```sql
CREATE TABLE event.mold_status (
  event_id     uuid NOT NULL DEFAULT gen_random_uuid(),
  ts           timestamptz NOT NULL DEFAULT now(),
  recorded_at  timestamptz NOT NULL DEFAULT clock_timestamp(),
  hostname     text NOT NULL,
  mold_id      text NOT NULL,
  status       text NOT NULL CHECK (status IN ('IN_STORAGE','IN_MAINTENANCE','IN_REPAIR','OUT_OF_SERVICE')),
  location     text,                     -- IN_STORAGE: rack/posición
  maintenance  text CHECK (maintenance IN ('PREVENTIVE','CORRECTIVE')),  -- al regresar de mantenimiento
  resets_pm    boolean NOT NULL DEFAULT false,   -- true: el contador desde el último mantenimiento vuelve a 0
  cavities     jsonb,                    -- cavidades reparadas o desactivadas en el cuarto de moldes
  note         text,
  changed_by   text,
  PRIMARY KEY (event_id, ts)
);
```

**Sincronización de las prensas:** `recorded_at` con `clock_timestamp()` en `event.mold_mount`, `mold_cavity` y
`mold_cycle` (cursor de envío, como en `docs/04`), `local.pending_events(stream, limit)` genérica y
`master.ingest_events(stream, rows)` idempotente. Los cursores existentes de Dispatch se reusan.

**Vista en Operations:** `master.v_mold_andon`, una fila por molde:

| Columna | Origen |
|---|---|
| `status`, `location` | Último evento entre `mold_mount` (prensas) y `mold_status` (cuarto de moldes) |
| `station_id`, `mounted_at` | Último `MOUNT` sin `UNMOUNT` posterior |
| `total_cycles` | `base_cycle_count` + ciclos de todas las prensas |
| `cycles_since_pm` | Ciclos desde el último `mold_status` con `resets_pm` |
| `pm_alert` | `OK` / `DUE_SOON` / `OVERDUE` contra `pm_interval_cycles` (sin intervalo: sin alerta) |
| `active_cavities`, `cavities` | Último estado de cada cavidad, venga de la prensa o del cuarto de moldes |
| `last_cycle_at`, `cycles_today` | Para ver si está corriendo |

Funciones: `master.set_mold_status(...)` (una transacción por movimiento), `master.mold_cavities(mold_id)` (lo que
pide la prensa al montar).

## 5. Pantallas

- **Tablero** (`/mold-inventory-control/mold-andon`): tarjetas o tabla de moldes con filtros por estatus, alerta y
  prensa. Cada molde: estatus con color, prensa o ubicación, ciclos totales, barra de avance al próximo
  mantenimiento, cavidades activas de N, última actividad. Alertas arriba: vencidos y por vencer.
- **Detalle del molde** (panel lateral): historial de montajes, mantenimientos y cavidades; ciclos por día.
- **Acciones del cuarto de moldes** (admin): mandar a almacén (ubicación), a mantenimiento o reparación, regresar a
  servicio (con tipo de mantenimiento y si reinicia el contador), reparar o desactivar cavidades, dar de baja.
- En la **prensa** (Andon, tarjeta del molde): ciclos totales y alerta de mantenimiento del molde montado cuando
  Operations responde.

## 6. Preguntas para aprobar

1. **Estatus:** ¿la lista del §3 cubre los casos reales? ¿Falta, p. ej., "en préstamo a otra planta" o "en
   espera de partes"?
2. **Mantenimiento preventivo:** ¿se programa por ciclos (intervalo por molde)? ¿Por tiempo también? ¿El aviso
   "por vencer" al 90 % está bien?
3. **Quién registra los movimientos del cuarto de moldes:** ¿el admin de EPS, o hace falta un rol de técnico de
   moldes (hoy solo existen operador y admin)?
4. **Ubicación en almacén:** ¿texto libre (rack/posición) o un catálogo de ubicaciones?
5. **Cavidades entre prensas:** propuesta: el estado de las cavidades sigue al molde (lo desactivado en una prensa
   llega desactivado a la siguiente) y solo el cuarto de moldes las vuelve a activar tras reparar. ¿O cada prensa
   decide?
6. **Catálogo de moldes:** ¿de dónde sale la lista inicial (número, cavidades, ciclos previos a EPS, intervalo de
   mantenimiento)? Hoy no hay moldes cargados (pendiente desde `docs/02`).
7. **Ciclos al subir:** propuesta: se suben todos los ciclos (≈ 2 000 por prensa al día) para tener el historial
   completo en la central. Alternativa: solo un acumulado cada minuto. ¿Algún inconveniente con la red de planta?
