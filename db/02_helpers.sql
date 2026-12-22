-- =====================================================================
-- 02_helpers.sql — контекст пользователя, история, пересчёт заказа,
-- резервирование и освобождение материалов
-- =====================================================================
SET search_path TO atelier, public;

-- --------------------------------------------------------------- контекст
CREATE OR REPLACE FUNCTION fn_current_account_id()
RETURNS uuid
LANGUAGE plpgsql STABLE
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v text := current_setting('app.account_id', true);
BEGIN
    IF v IS NULL OR v = '' THEN
        RETURN NULL;
    END IF;
    RETURN v::uuid;
EXCEPTION WHEN invalid_text_representation THEN
    RETURN NULL;
END;
$$;

CREATE OR REPLACE FUNCTION fn_msk_today()
RETURNS date
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT (now() AT TIME ZONE 'Europe/Moscow')::date;
$$;

CREATE OR REPLACE FUNCTION fn_force_mode()
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT COALESCE(
        NULLIF(current_setting('app.audit_force', true), '')::boolean, false);
$$;

CREATE OR REPLACE FUNCTION fn_account_blocked(p_account_id uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
          FROM account a
         WHERE a.id = p_account_id
           AND a.blocked_until IS NOT NULL
           AND a.blocked_until >= fn_msk_today());
$$;

CREATE OR REPLACE FUNCTION fn_account_usable(p_account_id uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
          FROM account a
          LEFT JOIN employee e ON e.id = a.employee_id
         WHERE a.id = p_account_id
           AND a.active
           AND (e.id IS NULL OR e.active)
           AND NOT (a.blocked_until IS NOT NULL
                    AND a.blocked_until >= fn_msk_today()));
$$;

CREATE OR REPLACE FUNCTION fn_current_client_id()
RETURNS uuid
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT a.client_id
      FROM account a
     WHERE a.id = fn_current_account_id()
       AND a.active
       AND a.activated_at IS NOT NULL
       AND NOT fn_account_blocked(a.id);
$$;

CREATE OR REPLACE FUNCTION fn_current_employee_id()
RETURNS uuid
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT a.employee_id
      FROM account a
     WHERE a.id = fn_current_account_id()
       AND fn_account_usable(a.id);
$$;

CREATE OR REPLACE FUNCTION fn_account_has_role(p_code text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
          FROM account a
          JOIN account_role ar ON ar.account_id = a.id
          JOIN role r ON r.id = ar.role_id
         WHERE a.id = fn_current_account_id()
           AND fn_account_usable(a.id)
           AND r.code = p_code);
$$;

CREATE OR REPLACE FUNCTION fn_current_role_code()
RETURNS text
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT r.code
      FROM account a
      JOIN account_role ar ON ar.account_id = a.id
      JOIN role r ON r.id = ar.role_id
     WHERE a.id = fn_current_account_id()
       AND fn_account_usable(a.id)
     ORDER BY CASE WHEN r.code = 'admin' THEN 0 ELSE 1 END, r.code
     LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION fn_require_roles(p_roles text[])
RETURNS void
LANGUAGE plpgsql STABLE
SET search_path = atelier, pg_temp
AS $$
BEGIN
    IF fn_current_account_id() IS NULL THEN
        RAISE EXCEPTION 'Требуется вход в систему'
            USING ERRCODE = '42501';
    END IF;
    IF NOT EXISTS (
        SELECT 1
          FROM account a
          JOIN account_role ar ON ar.account_id = a.id
          JOIN role r ON r.id = ar.role_id
         WHERE a.id = fn_current_account_id()
           AND fn_account_usable(a.id)
           AND r.code = ANY (p_roles)
    ) THEN
        RAISE EXCEPTION 'Недостаточно прав для операции'
            USING ERRCODE = '42501';
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION fn_employee_has_role(p_employee_id uuid, p_code text)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
          FROM account a
          JOIN account_role ar ON ar.account_id = a.id
          JOIN role r ON r.id = ar.role_id
         WHERE a.employee_id = p_employee_id
           AND fn_account_usable(a.id)
           AND r.code = p_code);
$$;

-- --------------------------------------------------------------- служебные триггеры
CREATE OR REPLACE FUNCTION fn_touch_updated_at()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    NEW.updated_at := now();
    RETURN NEW;
END;
$$;

CREATE OR REPLACE FUNCTION fn_deny_mutation()
RETURNS trigger
LANGUAGE plpgsql
AS $$
BEGIN
    RAISE EXCEPTION 'Таблица % является неизменяемой: операция % запрещена',
        TG_TABLE_NAME, TG_OP
        USING ERRCODE = '55000';
END;
$$;

-- --------------------------------------------------------------- журнал
CREATE OR REPLACE FUNCTION fn_set_audit_context(
    p_reason text,
    p_forced boolean DEFAULT false
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
BEGIN
    PERFORM set_config('app.audit_reason',
                       COALESCE(btrim(p_reason), ''), true);
    PERFORM set_config('app.audit_force',
                       CASE WHEN p_forced THEN 'true' ELSE 'false' END, true);
END;
$$;

CREATE OR REPLACE FUNCTION fn_audit(
    p_action text,
    p_entity text,
    p_entity_id text,
    p_details jsonb DEFAULT '{}'::jsonb
)
RETURNS void
LANGUAGE sql
SET search_path = atelier, pg_temp
AS $$
    INSERT INTO audit_log
        (account_id, actor_role_code, action, entity, entity_id, details,
         reason, forced)
    VALUES
        (fn_current_account_id(), fn_current_role_code(), p_action, p_entity,
         p_entity_id, COALESCE(p_details, '{}'::jsonb),
         NULLIF(current_setting('app.audit_reason', true), ''),
         COALESCE(NULLIF(current_setting('app.audit_force', true), '')::boolean,
                  false));
$$;

CREATE OR REPLACE FUNCTION fn_log_status(
    p_order_id uuid,
    p_from order_status,
    p_to order_status,
    p_action order_action,
    p_role text,
    p_employee uuid,
    p_comment text DEFAULT NULL
)
RETURNS void
LANGUAGE sql
SET search_path = atelier, pg_temp
AS $$
    INSERT INTO order_status_history
        (order_id, from_status, to_status, action, role_code, employee_id, comment)
    VALUES
        (p_order_id, p_from, p_to, p_action, p_role, p_employee, p_comment);
$$;

-- --------------------------------------------------------------- проверки заказа
CREATE OR REPLACE FUNCTION fn_order_advance_paid(p_order_id uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT COALESCE((SELECT o.advance_required = 0
                       FROM customer_order o
                      WHERE o.id = p_order_id), false)
        OR EXISTS (SELECT 1 FROM payment p
                    WHERE p.order_id = p_order_id
                      AND p.kind = 'advance');
$$;

CREATE OR REPLACE FUNCTION fn_order_materials_ready(p_order_id uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT NOT EXISTS (
               SELECT 1
                 FROM order_material om
                WHERE om.order_id = p_order_id
                  AND om.source = 'warehouse'
                  AND om.required_qty > om.reserved_qty + om.issued_qty)
       AND NOT EXISTS (
               SELECT 1
                 FROM purchase_request pr
                 JOIN order_material om ON om.id = pr.order_material_id
                WHERE om.order_id = p_order_id
                  AND pr.status IN ('created', 'price_set',
                                    'awaiting_payment', 'purchasing'));
$$;

CREATE OR REPLACE FUNCTION fn_order_has_completed_fitting(p_order_id uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
          FROM appointment a
         WHERE a.order_id = p_order_id
           AND a.kind = 'fitting'
           AND a.status = 'completed');
$$;

CREATE OR REPLACE FUNCTION fn_order_has_booked_measurement(p_order_id uuid)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT EXISTS (
        SELECT 1
          FROM appointment a
         WHERE a.order_id = p_order_id
           AND a.kind = 'measurement'
           AND a.status = 'booked');
$$;

CREATE OR REPLACE FUNCTION fn_effective_cutter(p_client_id uuid, p_order_id uuid)
RETURNS uuid
LANGUAGE sql STABLE
SET search_path = atelier, pg_temp
AS $$
    SELECT COALESCE(
        (SELECT o.cutter_id FROM customer_order o WHERE o.id = p_order_id),
        (SELECT o.cutter_id
           FROM customer_order o
          WHERE o.client_id = p_client_id
            AND o.status NOT IN ('cancelled')
            AND o.cutter_id IS NOT NULL
          ORDER BY o.created_at DESC
          LIMIT 1));
$$;

-- --------------------------------------------------------------- пересчёт
CREATE OR REPLACE FUNCTION fn_refresh_order_status(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_advance_paid boolean;
    v_materials_ready boolean;
    v_target order_status;
    v_role text;
    v_action order_action;
    v_role_for_history text;
    v_emp uuid;
    v_measurement appointment%ROWTYPE;
BEGIN
    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    IF v_order.status NOT IN ('created', 'awaiting_payment',
                              'awaiting_materials', 'awaiting_measurement') THEN
        RETURN;
    END IF;

    v_advance_paid := fn_order_advance_paid(p_order_id);
    v_materials_ready := fn_order_materials_ready(p_order_id);
    v_action := 'none';
    v_role := 'receiver';

    IF NOT v_advance_paid THEN
        IF v_order.advance_required IS NULL THEN
            v_target := 'created';
        ELSIF v_order.advance_required = 0 THEN
            v_advance_paid := true;
            IF v_materials_ready THEN
                IF v_order.requires_measurement THEN
                    v_target := 'awaiting_measurement';
                    v_action := 'measurement';
                    v_role := 'client';
                ELSE
                    v_target := 'in_progress';
                    v_action := 'none';
                    v_role := 'cutter';
                END IF;
            ELSE
                v_target := 'awaiting_materials';
                v_role := 'storekeeper';
            END IF;
        ELSE
            v_target := 'awaiting_payment';
        END IF;
    ELSE
        IF v_materials_ready THEN
            IF v_order.requires_measurement THEN
                v_target := 'awaiting_measurement';
                v_action := 'measurement';
                v_role := 'client';
            ELSE
                v_target := 'in_progress';
                v_action := 'none';
                v_role := 'cutter';
            END IF;
        ELSE
            v_target := 'awaiting_materials';
            v_role := 'storekeeper';
        END IF;
    END IF;

    IF v_target = 'awaiting_measurement' THEN
        SELECT a.* INTO v_measurement
          FROM appointment a
         WHERE a.order_id = p_order_id
           AND a.kind = 'measurement'
           AND a.status = 'booked'
         ORDER BY a.created_at DESC
         LIMIT 1;
        IF FOUND THEN
            v_role := 'cutter';
        END IF;
    END IF;

    v_role_for_history := COALESCE(fn_current_role_code(), 'admin');
    v_emp := fn_current_employee_id();

    UPDATE customer_order
       SET status = v_target,
           current_action = v_action,
           responsible_role_code = v_role,
           responsible_employee_id = CASE
               WHEN v_role = 'cutter' AND v_target = 'awaiting_measurement'
                   THEN v_measurement.cutter_id
               ELSE NULL
           END,
           updated_at = now()
     WHERE id = p_order_id;

    IF v_order.status <> v_target THEN
        PERFORM fn_log_status(p_order_id, v_order.status, v_target,
                              NULL, v_role_for_history, v_emp, NULL);
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION fn_recalc_order(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_materials numeric(12, 2);
    v_work numeric(12, 2);
    v_unpriced integer;
    v_advance numeric(12, 2);
    v_advance_final numeric(12, 2);
    v_final numeric(12, 2);
    v_paid numeric(12, 2);
    v_advance_paid boolean;
BEGIN
    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    SELECT COALESCE(SUM(om.required_qty * om.unit_price), 0),
           COUNT(*) FILTER (WHERE om.unit_price IS NULL)
      INTO v_materials, v_unpriced
      FROM order_material om
     WHERE om.order_id = p_order_id
       AND om.source = 'warehouse';

    SELECT COALESCE(SUM(os.estimated_price * os.quantity), 0)
           + COALESCE((
               SELECT c.approx_work_price
                 FROM order_garment og
                 JOIN card c ON c.id = og.card_id
                WHERE og.order_id = p_order_id
             ), 0)
      INTO v_work
      FROM order_service os
     WHERE os.order_id = p_order_id;

    v_advance := CASE
        WHEN v_unpriced > 0 THEN NULL
        ELSE round((v_materials + v_work) * 0.5, 2)
    END;

    IF EXISTS (
        SELECT 1
          FROM purchase_request pr
          JOIN order_material om ON om.id = pr.order_material_id
         WHERE om.order_id = p_order_id
           AND pr.status IN ('created', 'price_set', 'awaiting_payment')
           AND pr.unit_price IS NULL
    ) THEN
        v_advance := NULL;
    END IF;

    v_advance_paid := fn_order_advance_paid(p_order_id);
    v_advance_final := CASE
        WHEN v_advance_paid AND v_order.advance_required IS NOT NULL
            THEN v_order.advance_required
        ELSE v_advance
    END;

    v_final := CASE
        WHEN v_order.final_work_price IS NOT NULL
            THEN v_materials + v_order.final_work_price
        ELSE NULL
    END;

    SELECT COALESCE(SUM(p.amount), 0)
      INTO v_paid
      FROM payment p
     WHERE p.order_id = p_order_id;

    IF v_final IS NOT NULL AND v_advance_final IS NOT NULL
       AND v_final < v_advance_final THEN
        RAISE EXCEPTION 'Итоговая стоимость не может быть меньше внесённого аванса'
            USING ERRCODE = '23514';
    END IF;
    IF v_final IS NOT NULL AND v_paid > v_final THEN
        RAISE EXCEPTION 'Сумма платежей превышает итоговую стоимость'
            USING ERRCODE = '23514';
    END IF;

    UPDATE customer_order
       SET materials_total = v_materials,
           work_estimated = v_work,
           advance_required = v_advance_final,
           final_total = v_final,
           updated_at = now()
     WHERE id = p_order_id;

    -- Статус заявки на закупку следует за готовностью аванса:
    -- price_set -> awaiting_payment, после оплаты -> purchasing.
    IF v_advance_final IS NOT NULL THEN
        IF v_advance_final = 0 OR v_advance_paid THEN
            UPDATE purchase_request
               SET status = 'purchasing'
             WHERE order_id = p_order_id
               AND status IN ('price_set', 'awaiting_payment');
        ELSE
            UPDATE purchase_request
               SET status = 'awaiting_payment'
             WHERE order_id = p_order_id
               AND status = 'price_set';
        END IF;
    END IF;

    PERFORM fn_refresh_order_status(p_order_id);
END;
$$;

-- --------------------------------------------------------------- резерв
CREATE OR REPLACE FUNCTION fn_reserve_order_materials(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_line order_material%ROWTYPE;
    v_material material%ROWTYPE;
    v_need numeric(12, 3);
    v_available numeric(12, 3);
    v_reserve numeric(12, 3);
    v_emp uuid;
BEGIN
    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_order.status IN ('cancelled', 'issued') THEN
        RETURN;
    END IF;

    v_emp := COALESCE(fn_current_employee_id(), v_order.created_by);

    FOR v_line IN
        SELECT *
          FROM order_material
         WHERE order_id = p_order_id
           AND source = 'warehouse'
           AND material_id IS NOT NULL
         ORDER BY id
    LOOP
        v_need := v_line.required_qty - v_line.reserved_qty - v_line.issued_qty;
        IF v_need <= 0 THEN
            CONTINUE;
        END IF;

        SELECT * INTO v_material
          FROM material
         WHERE id = v_line.material_id
           FOR UPDATE;

        v_available := v_material.stock_qty - v_material.reserved_qty;
        v_reserve := LEAST(v_need, v_available);
        IF v_reserve <= 0 THEN
            CONTINUE;
        END IF;

        UPDATE material
           SET reserved_qty = reserved_qty + v_reserve,
               updated_at = now()
         WHERE id = v_material.id;

        UPDATE order_material
           SET reserved_qty = reserved_qty + v_reserve,
               updated_at = now()
         WHERE id = v_line.id;

        INSERT INTO stock_movement
            (material_id, kind, stock_delta, reserved_delta,
             order_id, order_material_id, employee_id, basis)
        VALUES
            (v_material.id, 'reserve', 0, v_reserve,
             p_order_id, v_line.id, v_emp,
             'Резерв по заказу ' || v_order.number);
    END LOOP;
END;
$$;

CREATE OR REPLACE FUNCTION fn_release_order_reservations(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_line order_material%ROWTYPE;
    v_emp uuid;
BEGIN
    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    v_emp := COALESCE(fn_current_employee_id(), v_order.created_by);

    FOR v_line IN
        SELECT *
          FROM order_material
         WHERE order_id = p_order_id
           AND source = 'warehouse'
           AND reserved_qty > 0
         ORDER BY id
         FOR UPDATE
    LOOP
        UPDATE material
           SET reserved_qty = reserved_qty - v_line.reserved_qty,
               updated_at = now()
         WHERE id = v_line.material_id;

        INSERT INTO stock_movement
            (material_id, kind, stock_delta, reserved_delta,
             order_id, order_material_id, employee_id, basis)
        VALUES
            (v_line.material_id, 'reserve_release', 0, -v_line.reserved_qty,
             p_order_id, v_line.id, v_emp,
             'Освобождение резерва по заказу ' || v_order.number);

        UPDATE order_material
           SET reserved_qty = 0,
               updated_at = now()
         WHERE id = v_line.id;
    END LOOP;
END;
$$;
