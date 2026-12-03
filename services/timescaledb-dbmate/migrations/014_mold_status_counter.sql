-- migrate:up
-- Andon: estado del totalizador del molde montado (docs/05). La vista agrega el totalizador de Node-RED al montar,
-- el último registrado y su conciliación contra los ciclos registrados en esta estación desde el montaje:
-- OK (diferencia = ciclos), CYCLE_MISMATCH o NO_COUNTER (sin lectura del totalizador).
DROP VIEW local.v_mold_status;
CREATE VIEW local.v_mold_status AS
SELECT
  c.station_id, c.mold_id, c.mold_mounted_at, m.cavity_count, local.active_cavities(c.mold_id) AS active_cavities,
  (SELECT jsonb_agg(jsonb_build_object(
            'cavity_no', n, 'active', coalesce(cs.active, true), 'reason', cs.reason, 'changed_at', cs.changed_at)
          ORDER BY n)
   FROM generate_series(1, m.cavity_count) AS n
   LEFT JOIN local.mold_cavity_state cs ON cs.mold_id = c.mold_id AND cs.cavity_no = n) AS cavities,
  cyc.cycles AS cycles_since_mount,
  m.base_cycle_count,
  mnt.plc_counter AS counter_start,
  coalesce(cyc.last_counter, mnt.plc_counter) AS counter_now,
  CASE
    WHEN mnt.plc_counter IS NULL OR (cyc.cycles > 0 AND cyc.last_counter IS NULL) THEN 'NO_COUNTER'
    WHEN coalesce(cyc.last_counter, mnt.plc_counter) - mnt.plc_counter = cyc.cycles THEN 'OK'
    ELSE 'CYCLE_MISMATCH'
  END AS counter_status
FROM local.station_context c
JOIN master.mold m ON m.mold_id = c.mold_id
LEFT JOIN LATERAL (
  SELECT mm.plc_counter FROM event.mold_mount mm
  WHERE mm.station_id = c.station_id AND mm.mold_id = c.mold_id AND mm.action = 'MOUNT' AND mm.ts = c.mold_mounted_at
  ORDER BY mm.recorded_at DESC LIMIT 1) mnt ON true
LEFT JOIN LATERAL (
  SELECT count(*) AS cycles,
         (SELECT mc2.plc_counter FROM event.mold_cycle mc2
          WHERE mc2.station_id = c.station_id AND mc2.mold_id = c.mold_id AND mc2.ts >= c.mold_mounted_at
          ORDER BY mc2.ts DESC, mc2.recorded_at DESC LIMIT 1) AS last_counter
  FROM event.mold_cycle mc
  WHERE mc.station_id = c.station_id AND mc.mold_id = c.mold_id AND mc.ts >= c.mold_mounted_at) cyc ON true;

-- migrate:down
DROP VIEW local.v_mold_status;
CREATE VIEW local.v_mold_status AS
SELECT
  c.station_id, c.mold_id, c.mold_mounted_at, m.cavity_count, local.active_cavities(c.mold_id) AS active_cavities,
  (SELECT jsonb_agg(jsonb_build_object(
            'cavity_no', n, 'active', coalesce(cs.active, true), 'reason', cs.reason, 'changed_at', cs.changed_at)
          ORDER BY n)
   FROM generate_series(1, m.cavity_count) AS n
   LEFT JOIN local.mold_cavity_state cs ON cs.mold_id = c.mold_id AND cs.cavity_no = n) AS cavities,
  (SELECT count(*) FROM event.mold_cycle mc
   WHERE mc.station_id = c.station_id AND mc.mold_id = c.mold_id AND mc.ts >= c.mold_mounted_at) AS cycles_since_mount,
  m.base_cycle_count
FROM local.station_context c
JOIN master.mold m ON m.mold_id = c.mold_id;
