-- migrate:up
-- Usuarios de la app (gestión de usuarios, docs/08): supervisores y gerentes con rol, permisos y líneas asignadas.
-- El admin (NR_ADMIN_USER del .env) es solo del desarrollador: no vive aquí y no se comparte.
-- Contraseñas con bcrypt (pgcrypto: crypt/gen_salt('bf')); la base nunca devuelve el hash.
-- master.app_role: roles con permisos (lista fija de la app); master.app_user + app_user_line: usuarios y líneas;
-- master.app_user_login: intentos y bloqueo (sin version: no se sincroniza cada inicio de sesión);
-- event.user_log: bitácora (solo inserción).

CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- Permisos que entiende la interfaz (el frontend los usa para habilitar acciones)
CREATE FUNCTION master.app_permissions() RETURNS text[]
LANGUAGE sql IMMUTABLE AS $$
  SELECT ARRAY['users.manage', 'scheduling.edit', 'molds.edit', 'bom.edit']
$$;

CREATE TABLE master.app_role (
  role_id     text PRIMARY KEY CHECK (role_id ~ '^[A-Z][A-Z0-9_]{1,31}$'),     -- 'SUPERVISOR'
  name        text NOT NULL CHECK (btrim(name) <> ''),
  description text,
  permissions text[] NOT NULL DEFAULT '{}' CHECK (permissions <@ master.app_permissions()),
  -- Nivel de escalación (1 = más cercano al operador: lead, técnico; sube hacia supervisor, ingeniería/calidad y
  -- gerencia). Por ahora informativo: servirá para escalar problemas del andon y dar más derechos por nivel.
  escalation_level smallint NOT NULL DEFAULT 1 CHECK (escalation_level BETWEEN 1 AND 9),
  system      boolean NOT NULL DEFAULT false,                                    -- de fábrica: no se borra
  version     integer NOT NULL DEFAULT 1,
  updated_at  timestamptz NOT NULL DEFAULT now()
);
CREATE TRIGGER app_role_touch BEFORE UPDATE ON master.app_role FOR EACH ROW EXECUTE FUNCTION master.touch_row();

INSERT INTO master.app_role (role_id, name, description, permissions, escalation_level, system) VALUES
  ('LINE_LEAD', 'Line lead', 'Leads its line on the floor: first support for the operator',
   ARRAY['bom.edit'], 1, true),
  ('TECHNICIAN', 'Technician', 'Maintains molds and equipment of its lines: first support for the operator',
   ARRAY['molds.edit'], 1, true),
  ('SUPERVISOR', 'Supervisor', 'Plans and supervises its assigned lines',
   ARRAY['scheduling.edit', 'molds.edit', 'bom.edit'], 2, true),
  ('ENGINEER', 'Engineer', 'Process and manufacturing engineering of its lines',
   ARRAY['molds.edit', 'bom.edit'], 3, true),
  ('QUALITY', 'Quality', 'Quality engineering: scrap review and holds of its lines',
   ARRAY[]::text[], 3, true),
  ('MANAGER', 'Manager', 'Manages users and edits every module of its lines',
   ARRAY['users.manage', 'scheduling.edit', 'molds.edit', 'bom.edit'], 4, true);

CREATE TABLE master.app_user (
  user_id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  username             text NOT NULL UNIQUE CHECK (username ~ '^[a-z0-9][a-z0-9._-]{2,31}$'),
  display_name         text NOT NULL CHECK (btrim(display_name) <> ''),
  employee_number      text,
  email                text CHECK (email ~* '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
  badge_id             text UNIQUE CHECK (badge_id ~ '^[A-Za-z0-9]{4,32}$'),   -- gafete RFID (inicio de sesión por tarjeta)
  role_id              text NOT NULL REFERENCES master.app_role,
  all_lines            boolean NOT NULL DEFAULT false,      -- true: todas las líneas (p. ej. gerente)
  active               boolean NOT NULL DEFAULT true,
  password_hash        text NOT NULL,
  must_change_password boolean NOT NULL DEFAULT true,       -- contraseña temporal: la cambia al entrar
  created_at           timestamptz NOT NULL DEFAULT now(),
  created_by           text,
  version              integer NOT NULL DEFAULT 1,
  updated_at           timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX app_user_role_idx ON master.app_user (role_id);
CREATE TRIGGER app_user_touch BEFORE UPDATE ON master.app_user FOR EACH ROW EXECUTE FUNCTION master.touch_row();

CREATE TABLE master.app_user_line (
  user_id uuid NOT NULL REFERENCES master.app_user ON DELETE CASCADE,
  line_id text NOT NULL REFERENCES master.line,
  PRIMARY KEY (user_id, line_id)
);
CREATE INDEX app_user_line_line_idx ON master.app_user_line (line_id);

CREATE TABLE master.app_user_login (
  user_id         uuid PRIMARY KEY REFERENCES master.app_user ON DELETE CASCADE,
  failed_attempts integer NOT NULL DEFAULT 0,
  locked_until    timestamptz,
  last_login_at   timestamptz
);

CREATE TABLE event.user_log (
  event_id   uuid NOT NULL DEFAULT gen_random_uuid(),
  ts         timestamptz NOT NULL DEFAULT now(),
  username   text NOT NULL,                  -- usuario o rol afectado
  action     text NOT NULL CHECK (action IN ('CREATE', 'UPDATE', 'PASSWORD_RESET', 'PASSWORD_CHANGE', 'LOGIN',
                                             'LOGIN_FAILED', 'LOCKED', 'ROLE_SAVE', 'ROLE_DELETE')),
  detail     jsonb,
  hostname   text NOT NULL,
  changed_by text,
  PRIMARY KEY (event_id, ts)
);
CREATE INDEX user_log_username_idx ON event.user_log (username, ts DESC);

-- Usuarios sin hash: lo que lee la interfaz (y la sesión al iniciar)
CREATE VIEW master.v_app_user AS
SELECT u.user_id, u.username, u.display_name, u.employee_number, u.email, u.badge_id, u.role_id, r.name AS role_name,
       r.permissions, r.escalation_level,
       u.all_lines,
       coalesce((SELECT array_agg(ul.line_id ORDER BY ul.line_id) FROM master.app_user_line ul
                 WHERE ul.user_id = u.user_id), '{}') AS lines,
       u.active, u.must_change_password,
       (l.locked_until IS NOT NULL AND l.locked_until > now()) AS locked, l.locked_until, l.last_login_at,
       u.created_at, u.created_by, u.updated_at
FROM master.app_user u
JOIN master.app_role r USING (role_id)
LEFT JOIN master.app_user_login l USING (user_id);

-- Constantes de acceso: 5 intentos fallidos bloquean 15 minutos; contraseña de 8+ caracteres
CREATE FUNCTION master.user_password_ok(p_password text) RETURNS boolean
LANGUAGE sql IMMUTABLE AS $$ SELECT p_password IS NOT NULL AND length(p_password) >= 8 $$;

-- Valida usuario y contraseña. No lanza error (así los intentos fallidos sí se guardan): devuelve
-- {result: OK | INVALID | LOCKED, user?, lockedUntil?}. Usuario inexistente o inactivo = INVALID (no se revela cuál).
CREATE FUNCTION master.authenticate_user(p_username text, p_password text, p_hostname text)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_user   master.app_user%ROWTYPE;
  v_login  master.app_user_login%ROWTYPE;
  v_name   text := lower(btrim(coalesce(p_username, '')));
  v_exists boolean;
BEGIN
  SELECT * INTO v_user FROM master.app_user WHERE username = v_name;
  v_exists := FOUND;
  IF NOT v_exists OR NOT v_user.active THEN
    -- Mismo costo que un usuario real (bcrypt) para no revelar si existe
    PERFORM crypt(coalesce(p_password, ''), gen_salt('bf', 10));
    INSERT INTO event.user_log (username, action, detail, hostname)
    VALUES (left(v_name, 64), 'LOGIN_FAILED', jsonb_build_object('reason', CASE WHEN v_exists THEN 'INACTIVE' ELSE 'UNKNOWN' END), p_hostname);
    RETURN jsonb_build_object('result', 'INVALID');
  END IF;

  INSERT INTO master.app_user_login (user_id) VALUES (v_user.user_id) ON CONFLICT (user_id) DO NOTHING;
  SELECT * INTO v_login FROM master.app_user_login WHERE user_id = v_user.user_id FOR UPDATE;
  IF v_login.locked_until IS NOT NULL AND v_login.locked_until > now() THEN
    RETURN jsonb_build_object('result', 'LOCKED', 'lockedUntil', v_login.locked_until);
  END IF;

  IF p_password IS NULL OR crypt(p_password, v_user.password_hash) <> v_user.password_hash THEN
    IF v_login.failed_attempts + 1 >= 5 THEN
      UPDATE master.app_user_login SET failed_attempts = 0, locked_until = now() + interval '15 minutes'
      WHERE user_id = v_user.user_id;
      INSERT INTO event.user_log (username, action, hostname) VALUES (v_user.username, 'LOCKED', p_hostname);
      RETURN jsonb_build_object('result', 'LOCKED', 'lockedUntil', now() + interval '15 minutes');
    END IF;
    UPDATE master.app_user_login SET failed_attempts = failed_attempts + 1 WHERE user_id = v_user.user_id;
    INSERT INTO event.user_log (username, action, detail, hostname)
    VALUES (v_user.username, 'LOGIN_FAILED', jsonb_build_object('reason', 'PASSWORD'), p_hostname);
    RETURN jsonb_build_object('result', 'INVALID');
  END IF;

  UPDATE master.app_user_login SET failed_attempts = 0, locked_until = NULL, last_login_at = now()
  WHERE user_id = v_user.user_id;
  INSERT INTO event.user_log (username, action, hostname) VALUES (v_user.username, 'LOGIN', p_hostname);
  RETURN jsonb_build_object('result', 'OK',
    'user', (SELECT to_jsonb(v) FROM master.v_app_user v WHERE v.user_id = v_user.user_id));
END;
$$;

-- Inicio de sesión con gafete RFID (el lector escribe el id como teclado). Sin contraseña: no cuenta intentos; un
-- gafete desconocido o de un usuario inactivo = INVALID. Mismo resultado que authenticate_user.
CREATE FUNCTION master.authenticate_badge(p_badge text, p_hostname text)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_user master.app_user%ROWTYPE;
  v_lock timestamptz;
BEGIN
  SELECT * INTO v_user FROM master.app_user WHERE badge_id = btrim(coalesce(p_badge, '')) AND active;
  IF NOT FOUND THEN
    INSERT INTO event.user_log (username, action, detail, hostname)
    VALUES ('(badge)', 'LOGIN_FAILED', jsonb_build_object('reason', 'BADGE'), p_hostname);
    RETURN jsonb_build_object('result', 'INVALID');
  END IF;
  SELECT locked_until INTO v_lock FROM master.app_user_login WHERE user_id = v_user.user_id;
  IF v_lock IS NOT NULL AND v_lock > now() THEN
    RETURN jsonb_build_object('result', 'LOCKED', 'lockedUntil', v_lock);
  END IF;
  INSERT INTO master.app_user_login (user_id, last_login_at) VALUES (v_user.user_id, now())
  ON CONFLICT (user_id) DO UPDATE SET last_login_at = now();
  INSERT INTO event.user_log (username, action, detail, hostname)
  VALUES (v_user.username, 'LOGIN', jsonb_build_object('method', 'BADGE'), p_hostname);
  RETURN jsonb_build_object('result', 'OK',
    'user', (SELECT to_jsonb(v) FROM master.v_app_user v WHERE v.user_id = v_user.user_id));
END;
$$;

-- Alta (p_user_id NULL, exige contraseña temporal) o cambio de un usuario. Las líneas se reemplazan completas.
-- Devuelve el usuario (sin hash).
CREATE FUNCTION master.save_user(
  p_user_id         uuid,
  p_username        text,
  p_display_name    text,
  p_employee_number text,
  p_email           text,
  p_badge_id        text,
  p_role_id         text,
  p_all_lines       boolean,
  p_lines           text[],
  p_active          boolean,
  p_password        text,
  p_hostname        text,
  p_changed_by      text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_id      uuid := p_user_id;
  v_name    text := lower(btrim(coalesce(p_username, '')));
  v_unknown text[];
  v_lines   text[] := CASE WHEN coalesce(p_all_lines, false) THEN '{}' ELSE coalesce(p_lines, '{}') END;
  v_badge   text := nullif(btrim(p_badge_id), '');
  v_email   text := lower(nullif(btrim(p_email), ''));
BEGIN
  IF v_email IS NOT NULL AND v_email !~* '^[^@\s]+@[^@\s]+\.[^@\s]+$' THEN
    RAISE EXCEPTION 'EPS_INVALID_EMAIL: correo no válido' USING ERRCODE = 'P0001';
  END IF;
  IF v_badge IS NOT NULL AND v_badge !~ '^[A-Za-z0-9]{4,32}$' THEN
    RAISE EXCEPTION 'EPS_INVALID_BADGE: gafete de 4 a 32 letras o números' USING ERRCODE = 'P0001';
  END IF;
  IF v_badge IS NOT NULL AND EXISTS (SELECT 1 FROM master.app_user WHERE badge_id = v_badge AND user_id IS DISTINCT FROM p_user_id) THEN
    RAISE EXCEPTION 'EPS_BADGE_TAKEN: el gafete ya está asignado a otro usuario' USING ERRCODE = 'P0001';
  END IF;
  IF nullif(btrim(p_display_name), '') IS NULL THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el nombre del usuario' USING ERRCODE = 'P0001';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM master.app_role WHERE role_id = p_role_id) THEN
    RAISE EXCEPTION 'EPS_INVALID_ROLE: rol no válido (%)', p_role_id USING ERRCODE = 'P0001';
  END IF;
  SELECT array_agg(l) INTO v_unknown FROM unnest(v_lines) l WHERE NOT EXISTS (SELECT 1 FROM master.line WHERE line_id = l);
  IF v_unknown IS NOT NULL THEN
    RAISE EXCEPTION 'EPS_UNKNOWN_LINE: líneas que no existen en el catálogo (%)', array_to_string(v_unknown, ', ') USING ERRCODE = 'P0001';
  END IF;

  IF v_id IS NULL THEN
    IF v_name !~ '^[a-z0-9][a-z0-9._-]{2,31}$' THEN
      RAISE EXCEPTION 'EPS_INVALID_USERNAME: usuario de 3 a 32 caracteres: letras, números, punto, guion' USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM master.app_user WHERE username = v_name) THEN
      RAISE EXCEPTION 'EPS_USERNAME_TAKEN: el usuario % ya existe', v_name USING ERRCODE = 'P0001';
    END IF;
    IF NOT master.user_password_ok(p_password) THEN
      RAISE EXCEPTION 'EPS_PASSWORD_TOO_SHORT: la contraseña debe tener al menos 8 caracteres' USING ERRCODE = 'P0001';
    END IF;
    INSERT INTO master.app_user (username, display_name, employee_number, email, badge_id, role_id, all_lines, active, password_hash, created_by)
    VALUES (v_name, btrim(p_display_name), nullif(btrim(p_employee_number), ''), v_email, v_badge, p_role_id, coalesce(p_all_lines, false),
            coalesce(p_active, true), crypt(p_password, gen_salt('bf', 10)), p_changed_by)
    RETURNING user_id INTO v_id;
  ELSE
    UPDATE master.app_user
       SET display_name = btrim(p_display_name), employee_number = nullif(btrim(p_employee_number), ''), email = v_email, badge_id = v_badge,
           role_id = p_role_id, all_lines = coalesce(p_all_lines, false), active = coalesce(p_active, active)
     WHERE user_id = v_id
     RETURNING username INTO v_name;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'EPS_USER_NOT_FOUND: el usuario no existe' USING ERRCODE = 'P0001';
    END IF;
    DELETE FROM master.app_user_line WHERE user_id = v_id AND line_id <> ALL (v_lines);
  END IF;

  INSERT INTO master.app_user_line (user_id, line_id)
  SELECT v_id, l FROM unnest(v_lines) l ON CONFLICT DO NOTHING;

  INSERT INTO event.user_log (username, action, detail, hostname, changed_by)
  VALUES (v_name, CASE WHEN p_user_id IS NULL THEN 'CREATE' ELSE 'UPDATE' END,
          jsonb_build_object('role', p_role_id, 'badge', v_badge IS NOT NULL, 'allLines', coalesce(p_all_lines, false), 'lines', to_jsonb(v_lines),
                             'active', coalesce(p_active, true)),
          p_hostname, p_changed_by);
  RETURN (SELECT to_jsonb(v) FROM master.v_app_user v WHERE v.user_id = v_id);
END;
$$;

-- Contraseña temporal puesta por un gestor: el usuario la cambia al entrar; quita el bloqueo
CREATE FUNCTION master.reset_user_password(p_user_id uuid, p_password text, p_hostname text, p_changed_by text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_name text;
BEGIN
  IF NOT master.user_password_ok(p_password) THEN
    RAISE EXCEPTION 'EPS_PASSWORD_TOO_SHORT: la contraseña debe tener al menos 8 caracteres' USING ERRCODE = 'P0001';
  END IF;
  UPDATE master.app_user SET password_hash = crypt(p_password, gen_salt('bf', 10)), must_change_password = true
   WHERE user_id = p_user_id RETURNING username INTO v_name;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'EPS_USER_NOT_FOUND: el usuario no existe' USING ERRCODE = 'P0001';
  END IF;
  UPDATE master.app_user_login SET failed_attempts = 0, locked_until = NULL WHERE user_id = p_user_id;
  INSERT INTO event.user_log (username, action, hostname, changed_by) VALUES (v_name, 'PASSWORD_RESET', p_hostname, p_changed_by);
  RETURN (SELECT to_jsonb(v) FROM master.v_app_user v WHERE v.user_id = p_user_id);
END;
$$;

-- El usuario cambia su propia contraseña (con la actual)
CREATE FUNCTION master.change_own_password(p_username text, p_current text, p_new text, p_hostname text)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_user master.app_user%ROWTYPE;
BEGIN
  SELECT * INTO v_user FROM master.app_user WHERE username = lower(btrim(coalesce(p_username, ''))) AND active;
  IF NOT FOUND OR p_current IS NULL OR crypt(p_current, v_user.password_hash) <> v_user.password_hash THEN
    RAISE EXCEPTION 'EPS_INVALID_CREDENTIALS: la contraseña actual no es correcta' USING ERRCODE = 'P0001';
  END IF;
  IF NOT master.user_password_ok(p_new) THEN
    RAISE EXCEPTION 'EPS_PASSWORD_TOO_SHORT: la contraseña debe tener al menos 8 caracteres' USING ERRCODE = 'P0001';
  END IF;
  IF p_new = p_current THEN
    RAISE EXCEPTION 'EPS_PASSWORD_REUSED: la nueva contraseña debe ser distinta de la actual' USING ERRCODE = 'P0001';
  END IF;
  UPDATE master.app_user SET password_hash = crypt(p_new, gen_salt('bf', 10)), must_change_password = false
   WHERE user_id = v_user.user_id;
  INSERT INTO event.user_log (username, action, hostname, changed_by)
  VALUES (v_user.username, 'PASSWORD_CHANGE', p_hostname, v_user.username);
  RETURN (SELECT to_jsonb(v) FROM master.v_app_user v WHERE v.user_id = v_user.user_id);
END;
$$;

-- Alta o cambio de un rol (los de sistema conservan su clave; sus permisos sí se pueden ajustar)
CREATE FUNCTION master.save_role(p_role_id text, p_name text, p_description text, p_permissions text[],
                                 p_escalation_level smallint, p_hostname text, p_changed_by text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_role text := upper(btrim(coalesce(p_role_id, '')));
BEGIN
  IF v_role !~ '^[A-Z][A-Z0-9_]{1,31}$' THEN
    RAISE EXCEPTION 'EPS_INVALID_ROLE: clave de rol de 2 a 32 caracteres: letras, números y guion bajo' USING ERRCODE = 'P0001';
  END IF;
  IF nullif(btrim(p_name), '') IS NULL THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: falta el nombre del rol' USING ERRCODE = 'P0001';
  END IF;
  IF NOT coalesce(p_permissions, '{}') <@ master.app_permissions() THEN
    RAISE EXCEPTION 'EPS_INVALID_PERMISSION: permisos no válidos' USING ERRCODE = 'P0001';
  END IF;
  IF p_escalation_level IS NULL OR p_escalation_level NOT BETWEEN 1 AND 9 THEN
    RAISE EXCEPTION 'EPS_INVALID_INPUT: nivel de escalación de 1 a 9' USING ERRCODE = 'P0001';
  END IF;
  INSERT INTO master.app_role (role_id, name, description, permissions, escalation_level)
  VALUES (v_role, btrim(p_name), nullif(btrim(p_description), ''), coalesce(p_permissions, '{}'), p_escalation_level)
  ON CONFLICT (role_id) DO UPDATE
    SET name = EXCLUDED.name, description = EXCLUDED.description, permissions = EXCLUDED.permissions,
        escalation_level = EXCLUDED.escalation_level;
  INSERT INTO event.user_log (username, action, detail, hostname, changed_by)
  VALUES (v_role, 'ROLE_SAVE', jsonb_build_object('permissions', to_jsonb(coalesce(p_permissions, '{}')), 'level', p_escalation_level), p_hostname, p_changed_by);
  RETURN (SELECT to_jsonb(r) - 'version' FROM master.app_role r WHERE r.role_id = v_role);
END;
$$;

CREATE FUNCTION master.delete_role(p_role_id text, p_hostname text, p_changed_by text DEFAULT NULL)
RETURNS jsonb
LANGUAGE plpgsql AS $$
DECLARE
  v_system boolean;
BEGIN
  SELECT system INTO v_system FROM master.app_role WHERE role_id = p_role_id;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'EPS_INVALID_ROLE: el rol no existe (%)', p_role_id USING ERRCODE = 'P0001';
  END IF;
  IF v_system THEN
    RAISE EXCEPTION 'EPS_ROLE_SYSTEM: los roles de sistema no se borran' USING ERRCODE = 'P0001';
  END IF;
  IF EXISTS (SELECT 1 FROM master.app_user WHERE role_id = p_role_id) THEN
    RAISE EXCEPTION 'EPS_ROLE_IN_USE: hay usuarios con este rol' USING ERRCODE = 'P0001';
  END IF;
  DELETE FROM master.app_role WHERE role_id = p_role_id;
  INSERT INTO event.user_log (username, action, hostname, changed_by) VALUES (p_role_id, 'ROLE_DELETE', p_hostname, p_changed_by);
  RETURN jsonb_build_object('roleId', p_role_id);
END;
$$;

-- migrate:down
DROP FUNCTION master.delete_role(text, text, text);
DROP FUNCTION master.save_role(text, text, text, text[], smallint, text, text);
DROP FUNCTION master.change_own_password(text, text, text, text);
DROP FUNCTION master.reset_user_password(uuid, text, text, text);
DROP FUNCTION master.save_user(uuid, text, text, text, text, text, text, boolean, text[], boolean, text, text, text);
DROP FUNCTION master.authenticate_badge(text, text);
DROP FUNCTION master.authenticate_user(text, text, text);
DROP FUNCTION master.user_password_ok(text);
DROP VIEW master.v_app_user;
DROP TABLE event.user_log;
DROP TABLE master.app_user_login;
DROP TABLE master.app_user_line;
DROP TABLE master.app_user;
DROP TABLE master.app_role;
DROP FUNCTION master.app_permissions();
DROP EXTENSION IF EXISTS pgcrypto;
