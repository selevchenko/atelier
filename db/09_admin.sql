-- =====================================================================
-- 09_admin.sql — принудительные административные операции
-- =====================================================================
SET search_path TO atelier, public;

CREATE OR REPLACE FUNCTION fn_admin_force_order(
    p_order_id uuid,
    p_status text,
    p_action text,
    p_responsible_role text,
    p_responsible_employee uuid,
    p_cutter_id uuid,
    p_reason text
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_emp uuid;
    v_status order_status;
    v_action order_action;
    v_old_status order_status;
    v_responsible_role text;
    v_responsible_employee uuid;
    v_appointment appointment%ROWTYPE;
BEGIN
    PERFORM fn_require_roles(ARRAY['admin']);
    IF p_reason IS NULL OR char_length(btrim(p_reason)) = 0 THEN
        RAISE EXCEPTION 'Укажите основание принудительного действия'
            USING ERRCODE = '22023';
    END IF;
    IF p_status IS NULL OR p_status NOT IN (
        'created', 'awaiting_payment', 'awaiting_materials',
        'awaiting_measurement', 'in_progress', 'awaiting_fitting',
        'quality_check', 'ready', 'issued', 'cancelled'
    ) THEN
        RAISE EXCEPTION 'Неизвестный статус заказа' USING ERRCODE = '22023';
    END IF;
    IF p_action IS NOT NULL AND p_action <> '' AND p_action NOT IN (
        'none', 'measurement', 'cutting', 'sewing', 'rework', 'fitting',
        'quality_check'
    ) THEN
        RAISE EXCEPTION 'Неизвестное действие заказа' USING ERRCODE = '22023';
    END IF;
    IF p_responsible_role IS NOT NULL AND p_responsible_role <> ''
       AND NOT EXISTS (SELECT 1 FROM role WHERE code = p_responsible_role) THEN
        RAISE EXCEPTION 'Неизвестная роль ответственного'
            USING ERRCODE = '22023';
    END IF;
    IF p_responsible_employee IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM employee WHERE id = p_responsible_employee) THEN
        RAISE EXCEPTION 'Ответственный сотрудник не найден'
            USING ERRCODE = 'P0002';
    END IF;
    IF p_cutter_id IS NOT NULL
       AND NOT EXISTS (SELECT 1 FROM employee WHERE id = p_cutter_id) THEN
        RAISE EXCEPTION 'Закройщик не найден' USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    PERFORM fn_set_audit_context(p_reason, true);
    v_emp := fn_current_employee_id();
    v_old_status := v_order.status;
    v_status := p_status::order_status;
    v_action := CASE
        WHEN v_status IN ('issued', 'cancelled') THEN 'none'::order_action
        ELSE COALESCE(NULLIF(p_action, ''), 'none')::order_action
    END;
    v_responsible_role := COALESCE(
        NULLIF(p_responsible_role, ''),
        CASE WHEN v_status IN ('issued', 'cancelled') THEN 'receiver'
             ELSE v_order.responsible_role_code END);
    v_responsible_employee := CASE
        WHEN v_status = 'cancelled' THEN NULL
        WHEN v_status = 'issued' THEN COALESCE(p_responsible_employee, v_emp)
        ELSE p_responsible_employee
    END;

    IF v_status = 'cancelled' THEN
        FOR v_appointment IN
            SELECT * FROM appointment
             WHERE order_id = p_order_id AND status = 'booked'
        LOOP
            PERFORM fn_cancel_appointment(v_appointment.id, false, p_reason);
        END LOOP;
        UPDATE purchase_request
           SET status = 'cancelled',
               cancelled_at = now()
         WHERE order_id = p_order_id
           AND status NOT IN ('received', 'cancelled');
        UPDATE issue_request
           SET status = 'cancelled'
         WHERE order_id = p_order_id
           AND status = 'created';
        PERFORM fn_release_order_reservations(p_order_id);
    ELSIF v_status = 'issued' AND v_order.status <> 'issued' THEN
        PERFORM fn_release_order_reservations(p_order_id);
    END IF;

    UPDATE customer_order
       SET status = v_status,
           current_action = v_action,
           responsible_role_code = v_responsible_role,
           responsible_employee_id = v_responsible_employee,
           cutter_id = p_cutter_id,
           cancellation_reason = CASE WHEN v_status = 'cancelled'
                                      THEN p_reason ELSE NULL END,
           issued_at = CASE WHEN v_status = 'issued' THEN now() ELSE NULL END,
           updated_at = now()
     WHERE id = p_order_id;

    IF v_status <> v_old_status THEN
        PERFORM fn_log_status(
            p_order_id, v_old_status, v_status,
            CASE WHEN v_status IN ('issued', 'cancelled') THEN NULL
                 ELSE NULLIF(v_action, 'none')::order_action END,
            'admin', v_emp, p_reason);
    END IF;
END;
$$;

COMMENT ON FUNCTION fn_admin_force_order IS
    'Принудительная смена статуса/назначений администратором; основание пишется в аудит';

CREATE OR REPLACE FUNCTION fn_admin_force_final(
    p_order_id uuid,
    p_amount numeric,
    p_reason text
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
BEGIN
    PERFORM fn_require_roles(ARRAY['admin']);
    IF p_amount IS NULL OR p_amount < 0 THEN
        RAISE EXCEPTION 'Окончательная стоимость работ не может быть отрицательной'
            USING ERRCODE = '22023';
    END IF;
    IF p_reason IS NULL OR char_length(btrim(p_reason)) = 0 THEN
        RAISE EXCEPTION 'Укажите основание принудительного действия'
            USING ERRCODE = '22023';
    END IF;
    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    PERFORM fn_set_audit_context(p_reason, true);
    UPDATE customer_order
       SET final_work_price = p_amount,
           final_total = materials_total + p_amount,
           updated_at = now()
     WHERE id = p_order_id;
END;
$$;

COMMENT ON FUNCTION fn_admin_force_final IS
    'Принудительное назначение итоговой работы, в том числе ниже аванса и после платежей';
