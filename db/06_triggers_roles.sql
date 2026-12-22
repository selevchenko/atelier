-- =====================================================================
-- 06_triggers_roles.sql — триггеры неизменяемости, updated_at и права API
-- =====================================================================
SET search_path TO atelier, public;

-- --------------------------------------------------------------- updated_at
DO $$
DECLARE
    t text;
BEGIN
    FOREACH t IN ARRAY ARRAY[
        'client', 'employee', 'account', 'material', 'card',
        'customer_order', 'order_material', 'order_measurement_field',
        'work_schedule', 'notification_template'
    ]
    LOOP
        EXECUTE format(
            'DROP TRIGGER IF EXISTS trg_%s_updated ON %I', t, t);
        EXECUTE format(
            'CREATE TRIGGER trg_%s_updated BEFORE UPDATE ON %I '
            'FOR EACH ROW EXECUTE FUNCTION fn_touch_updated_at()', t, t);
    END LOOP;
END;
$$;

-- --------------------------------------------------------------- неизменяемость
DROP TRIGGER IF EXISTS trg_payment_immutable ON payment;
CREATE TRIGGER trg_payment_immutable
    BEFORE UPDATE OR DELETE ON payment
    FOR EACH ROW EXECUTE FUNCTION fn_deny_mutation();

DROP TRIGGER IF EXISTS trg_stock_movement_immutable ON stock_movement;
CREATE TRIGGER trg_stock_movement_immutable
    BEFORE UPDATE OR DELETE ON stock_movement
    FOR EACH ROW EXECUTE FUNCTION fn_deny_mutation();

DROP TRIGGER IF EXISTS trg_order_note_immutable ON order_note;
CREATE TRIGGER trg_order_note_immutable
    BEFORE UPDATE OR DELETE ON order_note
    FOR EACH ROW EXECUTE FUNCTION fn_deny_mutation();

DROP TRIGGER IF EXISTS trg_order_history_immutable ON order_status_history;
CREATE TRIGGER trg_order_history_immutable
    BEFORE UPDATE OR DELETE ON order_status_history
    FOR EACH ROW EXECUTE FUNCTION fn_deny_mutation();

DROP TRIGGER IF EXISTS trg_audit_immutable ON audit_log;
CREATE TRIGGER trg_audit_immutable
    BEFORE UPDATE OR DELETE ON audit_log
    FOR EACH ROW EXECUTE FUNCTION fn_deny_mutation();

-- --------------------------------------------------------------- роль API
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'atelier_admin') THEN
        CREATE ROLE atelier_admin NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'atelier_app') THEN
        CREATE ROLE atelier_app LOGIN;
    END IF;
END;
$$;

-- Сервер подключается ролью atelier_app, не имеющей прямых прав на объекты
-- схемы, и на время транзакции переключается на atelier_admin.
ALTER ROLE atelier_admin NOLOGIN;
ALTER ROLE atelier_app LOGIN NOINHERIT;
GRANT atelier_admin TO atelier_app;

GRANT USAGE ON SCHEMA atelier TO atelier_admin;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA atelier TO atelier_admin;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA atelier TO atelier_admin;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA atelier TO atelier_admin;

REVOKE ALL ON ALL TABLES IN SCHEMA atelier FROM PUBLIC;
REVOKE ALL ON ALL SEQUENCES IN SCHEMA atelier FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA atelier FROM PUBLIC;
