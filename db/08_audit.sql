-- =====================================================================
-- 08_audit.sql — полный журнал изменений и события аутентификации
-- =====================================================================
SET search_path TO atelier, public;

-- --------------------------------------------------------------- строка таблицы
CREATE OR REPLACE FUNCTION fn_audit_row()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_old jsonb;
    v_new jsonb;
    v_old_changed jsonb := '{}'::jsonb;
    v_new_changed jsonb := '{}'::jsonb;
    v_key text;
    v_value jsonb;
    v_entity_id text;
    v_order_id uuid;
    v_actor uuid := fn_current_account_id();
    v_role text := fn_current_role_code();
    v_reason text := NULLIF(current_setting('app.audit_reason', true), '');
    v_forced boolean := COALESCE(
        NULLIF(current_setting('app.audit_force', true), '')::boolean, false);
BEGIN
    IF TG_OP IN ('UPDATE', 'DELETE') THEN
        v_old := to_jsonb(OLD) - 'password_hash';
    END IF;
    IF TG_OP IN ('INSERT', 'UPDATE') THEN
        v_new := to_jsonb(NEW) - 'password_hash';
    END IF;

    -- Идентификаторы берём из полной строки до вычисления diff.
    IF TG_TABLE_NAME = 'account_role' THEN
        v_entity_id := COALESCE(v_new ->> 'account_id', v_old ->> 'account_id');
    ELSE
        v_entity_id := COALESCE(v_new ->> 'id', v_old ->> 'id');
    END IF;

    IF TG_TABLE_NAME = 'customer_order' THEN
        v_order_id := CASE WHEN TG_OP = 'DELETE' THEN NULL
                           ELSE (v_new ->> 'id')::uuid END;
    ELSIF v_new IS NOT NULL AND (v_new ? 'order_id') THEN
        v_order_id := NULLIF(v_new ->> 'order_id', '')::uuid;
    ELSIF v_old IS NOT NULL AND (v_old ? 'order_id') THEN
        v_order_id := NULLIF(v_old ->> 'order_id', '')::uuid;
    END IF;

    IF TG_OP = 'INSERT' THEN
        v_old := NULL;
    ELSIF TG_OP = 'DELETE' THEN
        v_new := NULL;
    ELSE
        FOR v_key, v_value IN SELECT * FROM jsonb_each(v_new) LOOP
            IF (v_old -> v_key) IS DISTINCT FROM v_value THEN
                v_old_changed := v_old_changed
                    || jsonb_build_object(v_key, v_old -> v_key);
                v_new_changed := v_new_changed
                    || jsonb_build_object(v_key, v_value);
            END IF;
        END LOOP;
        v_old := v_old_changed;
        v_new := v_new_changed;
    END IF;

    INSERT INTO audit_log
        (account_id, actor_role_code, order_id, action, entity, entity_id,
         details, reason, forced)
    VALUES
        (v_actor, v_role, v_order_id, lower(TG_OP), TG_TABLE_NAME, v_entity_id,
         jsonb_build_object('old', v_old, 'new', v_new),
         v_reason, v_forced);
    RETURN NULL;
END;
$$;

-- --------------------------------------------------------------- вход/выход
CREATE OR REPLACE FUNCTION fn_audit_auth(
    p_account_id uuid,
    p_action text,
    p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE sql
SET search_path = atelier, pg_temp
AS $$
    INSERT INTO audit_log
        (account_id, actor_role_code, action, entity, entity_id, details,
         reason, forced)
    SELECT p_account_id,
           (SELECT r.code
              FROM account_role ar
              JOIN role r ON r.id = ar.role_id
             WHERE ar.account_id = p_account_id
             ORDER BY CASE WHEN r.code = 'admin' THEN 0 ELSE 1 END, r.code
             LIMIT 1),
           p_action, 'auth', p_account_id::text,
           COALESCE(p_details, '{}'::jsonb), NULL, false;
$$;

-- --------------------------------------------------------------- триггеры
DO $$
DECLARE
    t text;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'role', 'client', 'employee', 'account', 'account_role',
        'material', 'card', 'card_measurement_field', 'card_material_norm',
        'customer_order', 'order_garment', 'order_service', 'order_material',
        'order_measurement', 'order_measurement_field', 'order_note',
        'order_status_history', 'payment', 'purchase_request',
        'issue_request', 'stock_movement', 'work_schedule',
        'appointment_slot', 'appointment', 'notification_template',
        'notification'
    ] LOOP
        EXECUTE format(
            'DROP TRIGGER IF EXISTS %I ON atelier.%I',
            'trg_audit_' || t, t);
        EXECUTE format(
            'CREATE TRIGGER %I AFTER INSERT OR UPDATE OR DELETE ON atelier.%I '
            'FOR EACH ROW EXECUTE FUNCTION fn_audit_row()',
            'trg_audit_' || t, t);
    END LOOP;
END;
$$;
