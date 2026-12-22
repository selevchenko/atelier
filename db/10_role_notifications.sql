-- =====================================================================
-- 10_role_notifications.sql — уведомления следующей ответственной роли
-- =====================================================================
SET search_path TO atelier, public;

CREATE OR REPLACE FUNCTION fn_notify_role_transfer()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
BEGIN
    IF NEW.status IN ('issued', 'cancelled') THEN
        RETURN NEW;
    END IF;
    IF NEW.responsible_role_code = 'client' THEN
        RETURN NEW;
    END IF;
    -- Передача другому сотруднику той же роли не создаёт лишний шум.
    IF fn_current_role_code() = NEW.responsible_role_code THEN
        RETURN NEW;
    END IF;

    INSERT INTO notification
        (id, account_id, order_id, template_id, title, body, action_type)
    SELECT gen_random_uuid(), a.id, NEW.id, t.id,
           replace(t.title_template, '{{order_number}}', NEW.number),
           replace(replace(t.body_template, '{{order_number}}', NEW.number),
                   '{{role}}', r.name),
           'none'
      FROM notification_template t
      JOIN role r ON r.code = NEW.responsible_role_code
      JOIN account_role ar ON ar.role_id = r.id
      JOIN account a ON a.id = ar.account_id
     WHERE t.code = 'role_transfer'
       AND t.active
       AND fn_account_usable(a.id)
       AND a.id IS DISTINCT FROM fn_current_account_id();
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_order_role_transfer ON customer_order;
CREATE TRIGGER trg_order_role_transfer
    AFTER UPDATE OF responsible_role_code ON customer_order
    FOR EACH ROW
    WHEN (OLD.responsible_role_code IS DISTINCT FROM NEW.responsible_role_code)
    EXECUTE FUNCTION fn_notify_role_transfer();
