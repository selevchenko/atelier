-- =====================================================================
-- 04_materials.sql — заявки на закупку и выдачу, складские операции
-- =====================================================================
SET search_path TO atelier, public;

CREATE OR REPLACE FUNCTION fn_create_purchase_request(
    p_order_material_id uuid,
    p_quantity numeric,
    p_supplier text,
    p_note text,
    p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_request_id uuid;
    v_om order_material%ROWTYPE;
    v_order customer_order%ROWTYPE;
    v_open numeric(12, 3);
    v_remaining numeric(12, 3);
    v_emp uuid;
    v_fingerprint text;
    v_existing_fp text;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'storekeeper', 'admin']);
    v_emp := fn_current_employee_id();
    v_fingerprint := md5(jsonb_build_object(
        'order_material', p_order_material_id,
        'quantity', p_quantity::numeric(12, 3),
        'supplier', NULLIF(btrim(COALESCE(p_supplier, '')), ''),
        'note', NULLIF(btrim(COALESCE(p_note, '')), '')
    )::text);

    IF p_idempotency_key IS NOT NULL THEN
        SELECT id, idempotency_fingerprint
          INTO v_request_id, v_existing_fp
          FROM purchase_request
         WHERE idempotency_key = p_idempotency_key;
        IF v_request_id IS NOT NULL THEN
            IF v_existing_fp IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION
                    'Ключ идемпотентности уже использован для другого запроса'
                    USING ERRCODE = 'P0001';
            END IF;
            RETURN v_request_id;
        END IF;
    END IF;

    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Количество должно быть больше нуля'
            USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_om
      FROM order_material
     WHERE id = p_order_material_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Строка материала не найдена' USING ERRCODE = 'P0002';
    END IF;
    IF v_om.source <> 'warehouse' OR v_om.material_id IS NULL THEN
        RAISE EXCEPTION 'Закупка возможна только для складского материала'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = v_om.order_id
       FOR UPDATE;
    IF v_order.status NOT IN ('created', 'awaiting_payment',
                              'awaiting_materials', 'awaiting_measurement') THEN
        RAISE EXCEPTION 'Закупка недоступна в текущем статусе заказа'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT COALESCE(SUM(quantity), 0)
      INTO v_open
      FROM purchase_request
     WHERE order_material_id = p_order_material_id
       AND status IN ('created', 'price_set', 'awaiting_payment', 'purchasing');

    v_remaining := v_om.required_qty - v_om.reserved_qty - v_om.issued_qty - v_open;
    IF p_quantity > v_remaining THEN
        RAISE EXCEPTION 'Количество превышает оставшуюся потребность %', v_remaining
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO purchase_request
        (order_id, order_material_id, quantity, requested_by, created_at,
         status, supplier, note, idempotency_key, idempotency_fingerprint)
    VALUES
        (v_order.id, v_om.id, p_quantity, v_emp, now(),
         'created', p_supplier, p_note, p_idempotency_key, v_fingerprint)
    RETURNING id INTO v_request_id;

    UPDATE order_material
       SET unit_price = NULL,
           updated_at = now()
     WHERE id = v_om.id;

    PERFORM fn_recalc_order(v_order.id);
    RETURN v_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION fn_create_new_material_request(
    p_order_id uuid,
    p_name text,
    p_unit text,
    p_quantity numeric,
    p_supplier text,
    p_note text,
    p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_request_id uuid;
    v_order customer_order%ROWTYPE;
    v_material_id uuid;
    v_om_id uuid;
    v_emp uuid;
    v_sku text;
    v_fingerprint text;
    v_existing_fp text;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'storekeeper', 'admin']);
    v_emp := fn_current_employee_id();
    v_fingerprint := md5(jsonb_build_object(
        'order', p_order_id,
        'name', NULLIF(btrim(COALESCE(p_name, '')), ''),
        'unit', NULLIF(btrim(COALESCE(p_unit, '')), ''),
        'quantity', p_quantity::numeric(12, 3),
        'supplier', NULLIF(btrim(COALESCE(p_supplier, '')), ''),
        'note', NULLIF(btrim(COALESCE(p_note, '')), '')
    )::text);

    IF p_idempotency_key IS NOT NULL THEN
        SELECT id, idempotency_fingerprint
          INTO v_request_id, v_existing_fp
          FROM purchase_request
         WHERE idempotency_key = p_idempotency_key;
        IF v_request_id IS NOT NULL THEN
            IF v_existing_fp IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION
                    'Ключ идемпотентности уже использован для другого запроса'
                    USING ERRCODE = 'P0001';
            END IF;
            RETURN v_request_id;
        END IF;
    END IF;

    IF p_name IS NULL OR char_length(btrim(p_name)) = 0 THEN
        RAISE EXCEPTION 'Укажите наименование материала' USING ERRCODE = '22023';
    END IF;
    IF p_unit IS NULL OR char_length(btrim(p_unit)) = 0 THEN
        RAISE EXCEPTION 'Укажите единицу измерения' USING ERRCODE = '22023';
    END IF;
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Количество должно быть больше нуля'
            USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_order.status NOT IN ('created', 'awaiting_payment',
                              'awaiting_materials', 'awaiting_measurement') THEN
        RAISE EXCEPTION 'Новый материал можно заказать только до начала работ'
            USING ERRCODE = 'P0001';
    END IF;

    v_sku := 'MAT-' || upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 12));

    INSERT INTO material (sku, name, unit, price, stock_qty, reserved_qty)
    VALUES (v_sku, btrim(p_name), btrim(p_unit), NULL, 0, 0)
    RETURNING id INTO v_material_id;

    INSERT INTO order_material
        (order_id, material_id, name, unit, required_qty, unit_price, source)
    VALUES
        (v_order.id, v_material_id, btrim(p_name), btrim(p_unit),
         p_quantity, NULL, 'warehouse')
    RETURNING id INTO v_om_id;

    INSERT INTO purchase_request
        (order_id, order_material_id, quantity, requested_by,
         status, supplier, note, idempotency_key, idempotency_fingerprint)
    VALUES
        (v_order.id, v_om_id, p_quantity, v_emp,
         'created', p_supplier, p_note, p_idempotency_key, v_fingerprint)
    RETURNING id INTO v_request_id;

    PERFORM fn_recalc_order(v_order.id);
    RETURN v_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION fn_set_purchase_price(
    p_request_id uuid,
    p_price numeric,
    p_supplier text,
    p_note text
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_req purchase_request%ROWTYPE;
    v_om order_material%ROWTYPE;
    v_order customer_order%ROWTYPE;
    v_emp uuid;
    v_other_order uuid;
BEGIN
    PERFORM fn_require_roles(ARRAY['storekeeper', 'admin']);
    v_emp := fn_current_employee_id();

    IF p_price IS NULL OR p_price < 0 THEN
        RAISE EXCEPTION 'Цена не может быть отрицательной'
            USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_req
      FROM purchase_request
     WHERE id = p_request_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заявка на закупку не найдена'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_req.status NOT IN ('created', 'price_set', 'awaiting_payment') THEN
        RAISE EXCEPTION 'Цену можно менять только до начала закупки'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_om
      FROM order_material
     WHERE id = v_req.order_material_id
       FOR UPDATE;
    IF v_om.material_id IS NULL THEN
        RAISE EXCEPTION 'Материал заявки не связан со справочником'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = v_req.order_id
       FOR UPDATE;

    UPDATE material
       SET price = p_price,
           updated_at = now()
     WHERE id = v_om.material_id;

    UPDATE order_material
       SET unit_price = p_price,
           updated_at = now()
     WHERE id = v_om.id;

    -- Цена материала становится общей для ещё не оценённых открытых заказов.
    FOR v_other_order IN
        SELECT DISTINCT om.order_id
          FROM order_material om
          JOIN customer_order o ON o.id = om.order_id
         WHERE om.material_id = v_om.material_id
           AND om.source = 'warehouse'
           AND om.unit_price IS NULL
           AND om.order_id <> v_order.id
           AND o.status NOT IN ('issued', 'cancelled')
    LOOP
        UPDATE order_material
           SET unit_price = p_price,
               updated_at = now()
         WHERE material_id = v_om.material_id
           AND source = 'warehouse'
           AND unit_price IS NULL
           AND order_id = v_other_order;
        PERFORM fn_recalc_order(v_other_order);
    END LOOP;

    UPDATE purchase_request
       SET unit_price = p_price,
           supplier = COALESCE(p_supplier, supplier),
           note = COALESCE(p_note, note),
           status = 'price_set',
           priced_by = v_emp,
           priced_at = now()
     WHERE id = v_req.id;

    PERFORM fn_recalc_order(v_order.id);
END;
$$;

CREATE OR REPLACE FUNCTION fn_receive_purchase(p_request_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_req purchase_request%ROWTYPE;
    v_order customer_order%ROWTYPE;
    v_emp uuid;
BEGIN
    PERFORM fn_require_roles(ARRAY['storekeeper', 'admin']);
    v_emp := fn_current_employee_id();

    SELECT * INTO v_req
      FROM purchase_request
     WHERE id = p_request_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заявка на закупку не найдена'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_req.status <> 'purchasing' THEN
        RAISE EXCEPTION 'Заявка не находится в закупке'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = v_req.order_id
       FOR UPDATE;
    IF v_order.status IN ('cancelled', 'issued') THEN
        RAISE EXCEPTION 'Заказ отменён или выдан'
            USING ERRCODE = 'P0001';
    END IF;
    IF NOT fn_order_advance_paid(v_order.id) THEN
        RAISE EXCEPTION 'Аванс по заказу не внесён'
            USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO stock_movement
        (material_id, kind, stock_delta, reserved_delta,
         order_id, order_material_id, purchase_request_id, employee_id, basis)
    SELECT om.material_id, 'receipt', v_req.quantity, 0,
           v_req.order_id, v_req.order_material_id, v_req.id, v_emp,
           'Поступление по заявке на закупку'
      FROM order_material om
     WHERE om.id = v_req.order_material_id;

    UPDATE material m
       SET stock_qty = stock_qty + v_req.quantity,
           updated_at = now()
      FROM order_material om
     WHERE om.id = v_req.order_material_id
       AND m.id = om.material_id;

    UPDATE purchase_request
       SET status = 'received',
           received_at = now()
     WHERE id = v_req.id;

    PERFORM fn_reserve_order_materials(v_req.order_id);
    PERFORM fn_recalc_order(v_req.order_id);
END;
$$;

CREATE OR REPLACE FUNCTION fn_cancel_purchase_request(p_request_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_req purchase_request%ROWTYPE;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'storekeeper', 'admin']);

    SELECT * INTO v_req
      FROM purchase_request
     WHERE id = p_request_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заявка на закупку не найдена'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_req.status IN ('received', 'cancelled') THEN
        RAISE EXCEPTION 'Заявка уже получена или отменена'
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE purchase_request
       SET status = 'cancelled',
           cancelled_at = now()
     WHERE id = v_req.id;

    PERFORM fn_recalc_order(v_req.order_id);
END;
$$;

-- --------------------------------------------------------------- выдача
CREATE OR REPLACE FUNCTION fn_create_issue_request(
    p_order_id uuid,
    p_order_material_id uuid,
    p_quantity numeric,
    p_employee_id uuid,
    p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_request_id uuid;
    v_order customer_order%ROWTYPE;
    v_om order_material%ROWTYPE;
    v_open numeric(12, 3);
    v_available numeric(12, 3);
    v_emp uuid;
    v_fingerprint text;
    v_existing_fp text;
BEGIN
    PERFORM fn_require_roles(ARRAY['cutter', 'seamstress', 'admin']);
    v_emp := fn_current_employee_id();
    v_fingerprint := md5(jsonb_build_object(
        'order', p_order_id,
        'order_material', p_order_material_id,
        'quantity', p_quantity::numeric(12, 3),
        'employee', p_employee_id
    )::text);

    IF p_idempotency_key IS NOT NULL THEN
        SELECT id, idempotency_fingerprint
          INTO v_request_id, v_existing_fp
          FROM issue_request
         WHERE idempotency_key = p_idempotency_key;
        IF v_request_id IS NOT NULL THEN
            IF v_existing_fp IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION
                    'Ключ идемпотентности уже использован для другого запроса'
                    USING ERRCODE = 'P0001';
            END IF;
            RETURN v_request_id;
        END IF;
    END IF;

    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Количество должно быть больше нуля'
            USING ERRCODE = '22023';
    END IF;
    IF p_employee_id IS NULL OR NOT EXISTS (
        SELECT 1 FROM employee e
         WHERE e.id = p_employee_id AND e.active)
       OR NOT (fn_employee_has_role(p_employee_id, 'cutter')
               OR fn_employee_has_role(p_employee_id, 'seamstress')
               OR fn_employee_has_role(p_employee_id, 'admin')) THEN
        RAISE EXCEPTION 'Получатель должен быть активным сотрудником'
            USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_om
      FROM order_material
     WHERE id = p_order_material_id
       FOR UPDATE;
    IF NOT FOUND OR v_om.order_id <> p_order_id THEN
        RAISE EXCEPTION 'Строка материала заказа не найдена'
            USING ERRCODE = 'P0002';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF v_order.status NOT IN ('awaiting_measurement', 'in_progress',
                              'awaiting_fitting', 'quality_check') THEN
        RAISE EXCEPTION 'Заявка на выдачу недоступна в текущем статусе заказа'
            USING ERRCODE = 'P0001';
    END IF;

    IF NOT fn_account_has_role('admin') THEN
        IF fn_account_has_role('cutter') THEN
            IF v_order.cutter_id IS NOT NULL
               AND v_order.cutter_id <> v_emp THEN
                RAISE EXCEPTION 'Заказ закреплён за другим закройщиком'
                    USING ERRCODE = '42501';
            END IF;
        ELSIF fn_account_has_role('seamstress') THEN
            IF v_order.status NOT IN ('in_progress', 'quality_check')
               AND NOT EXISTS (
                   SELECT 1 FROM order_status_history h
                    WHERE h.order_id = v_order.id
                      AND h.employee_id = v_emp) THEN
                RAISE EXCEPTION 'Заявка недоступна для этого заказа'
                    USING ERRCODE = '42501';
            END IF;
        END IF;
    END IF;

    SELECT COALESCE(SUM(quantity), 0)
      INTO v_open
      FROM issue_request
     WHERE order_material_id = p_order_material_id
       AND status = 'created';

    IF v_om.source = 'warehouse' THEN
        v_available := v_om.reserved_qty - v_om.issued_qty - v_open;
    ELSE
        v_available := v_om.required_qty - v_om.issued_qty - v_open;
    END IF;

    IF p_quantity > v_available THEN
        RAISE EXCEPTION 'Количество превышает доступный остаток по заказу %',
            v_available
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO issue_request
        (order_id, order_material_id, quantity, employee_id, requested_by,
         status, idempotency_key, idempotency_fingerprint)
    VALUES
        (p_order_id, p_order_material_id, p_quantity, p_employee_id, v_emp,
         'created', p_idempotency_key, v_fingerprint)
    RETURNING id INTO v_request_id;

    RETURN v_request_id;
END;
$$;

CREATE OR REPLACE FUNCTION fn_issue_request(p_request_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_req issue_request%ROWTYPE;
    v_om order_material%ROWTYPE;
    v_order customer_order%ROWTYPE;
    v_material material%ROWTYPE;
    v_emp uuid;
    v_force boolean := fn_force_mode();
    v_order_reserved numeric(12, 3);
    v_stock_reserved numeric(12, 3);
BEGIN
    PERFORM fn_require_roles(ARRAY['storekeeper', 'admin']);
    IF v_force AND NOT fn_account_has_role('admin') THEN
        RAISE EXCEPTION 'Принудительная выдача доступна администратору'
            USING ERRCODE = '42501';
    END IF;
    v_emp := fn_current_employee_id();

    SELECT * INTO v_req
      FROM issue_request
     WHERE id = p_request_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заявка на выдачу не найдена'
            USING ERRCODE = 'P0002';
    END IF;
    IF v_req.status <> 'created' THEN
        RAISE EXCEPTION 'Заявка уже обработана'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = v_req.order_id
       FOR UPDATE;
    IF NOT v_force AND v_order.status NOT IN ('awaiting_measurement', 'in_progress',
                                              'awaiting_fitting', 'quality_check') THEN
        RAISE EXCEPTION 'Выдача недоступна в текущем статусе заказа'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_om
      FROM order_material
     WHERE id = v_req.order_material_id
       FOR UPDATE;
    IF v_om.source = 'warehouse' THEN
        IF v_om.material_id IS NULL THEN
            RAISE EXCEPTION 'Материал заявки не связан со справочником'
                USING ERRCODE = 'P0001';
        END IF;
        IF v_req.quantity > v_om.required_qty - v_om.issued_qty THEN
            RAISE EXCEPTION 'Недостаточно материала по заказу'
                USING ERRCODE = 'P0001';
        END IF;
        IF NOT v_force
           AND v_req.quantity > v_om.reserved_qty - v_om.issued_qty THEN
            RAISE EXCEPTION 'Недостаточный резерв по заказу'
                USING ERRCODE = 'P0001';
        END IF;

        SELECT * INTO v_material
          FROM material
         WHERE id = v_om.material_id
           FOR UPDATE;
        IF v_material.stock_qty < v_req.quantity THEN
            RAISE EXCEPTION 'Недостаточно материала на складе'
                USING ERRCODE = 'P0001';
        END IF;
        IF NOT v_force AND v_material.reserved_qty < v_req.quantity THEN
            RAISE EXCEPTION 'Недостаточно материала на складе'
                USING ERRCODE = 'P0001';
        END IF;

        v_order_reserved := LEAST(v_om.reserved_qty, v_req.quantity);
        v_stock_reserved := LEAST(v_material.reserved_qty, v_req.quantity);

        INSERT INTO stock_movement
            (material_id, kind, stock_delta, reserved_delta,
             order_id, order_material_id, issue_request_id, employee_id, basis)
        VALUES
            (v_om.material_id, 'issue', -v_req.quantity, -v_stock_reserved,
             v_req.order_id, v_om.id, v_req.id, v_emp,
             'Выдача по заявке ' || v_req.id::text);

        UPDATE material
           SET stock_qty = stock_qty - v_req.quantity,
               reserved_qty = reserved_qty - v_stock_reserved,
               updated_at = now()
         WHERE id = v_om.material_id;

        UPDATE order_material
           SET reserved_qty = reserved_qty - v_order_reserved,
               issued_qty = issued_qty + v_req.quantity,
               updated_at = now()
         WHERE id = v_om.id;
    ELSE
        IF v_req.quantity > v_om.required_qty - v_om.issued_qty THEN
            RAISE EXCEPTION 'Недостаточно материала клиента по заказу'
                USING ERRCODE = 'P0001';
        END IF;
        UPDATE order_material
           SET issued_qty = issued_qty + v_req.quantity,
               updated_at = now()
         WHERE id = v_om.id;
    END IF;

    UPDATE issue_request
       SET status = 'issued',
           issued_by = v_emp,
           issued_at = now()
     WHERE id = v_req.id;
END;
$$;

-- --------------------------------------------------------------- склад
CREATE OR REPLACE FUNCTION fn_stock_add(
    p_material_id uuid,
    p_quantity numeric,
    p_basis text
)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_movement_id bigint;
    v_emp uuid;
BEGIN
    PERFORM fn_require_roles(ARRAY['storekeeper', 'admin']);
    v_emp := fn_current_employee_id();
    IF p_quantity IS NULL OR p_quantity <= 0 THEN
        RAISE EXCEPTION 'Количество должно быть больше нуля'
            USING ERRCODE = '22023';
    END IF;
    IF p_basis IS NULL OR char_length(btrim(p_basis)) = 0 THEN
        RAISE EXCEPTION 'Укажите основание'
            USING ERRCODE = '22023';
    END IF;
    IF NOT EXISTS (SELECT 1 FROM material WHERE id = p_material_id) THEN
        RAISE EXCEPTION 'Материал не найден' USING ERRCODE = 'P0002';
    END IF;

    INSERT INTO stock_movement
        (material_id, kind, stock_delta, reserved_delta, employee_id, basis)
    VALUES
        (p_material_id, 'receipt', p_quantity, 0, v_emp, p_basis)
    RETURNING id INTO v_movement_id;

    UPDATE material
       SET stock_qty = stock_qty + p_quantity,
           updated_at = now()
     WHERE id = p_material_id;
    RETURN v_movement_id;
END;
$$;

CREATE OR REPLACE FUNCTION fn_stock_adjust(
    p_material_id uuid,
    p_delta numeric,
    p_basis text
)
RETURNS bigint
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_movement_id bigint;
    v_material material%ROWTYPE;
    v_emp uuid;
BEGIN
    PERFORM fn_require_roles(ARRAY['storekeeper', 'admin']);
    IF fn_force_mode() AND NOT fn_account_has_role('admin') THEN
        RAISE EXCEPTION 'Принудительное изменение остатка доступно администратору'
            USING ERRCODE = '42501';
    END IF;
    v_emp := fn_current_employee_id();
    IF p_delta IS NULL OR p_delta = 0 THEN
        RAISE EXCEPTION 'Изменение остатка не может быть нулевым'
            USING ERRCODE = '22023';
    END IF;
    IF p_basis IS NULL OR char_length(btrim(p_basis)) = 0 THEN
        RAISE EXCEPTION 'Укажите основание'
            USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_material
      FROM material
     WHERE id = p_material_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Материал не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_material.stock_qty + p_delta < 0 THEN
        RAISE EXCEPTION 'Остаток не может быть отрицательным'
            USING ERRCODE = 'P0001';
    END IF;
    IF NOT fn_force_mode()
       AND v_material.stock_qty + p_delta < v_material.reserved_qty THEN
        RAISE EXCEPTION 'Остаток не может быть меньше резерва'
            USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO stock_movement
        (material_id, kind, stock_delta, reserved_delta, employee_id, basis)
    VALUES
        (p_material_id, 'adjustment', p_delta, 0, v_emp, p_basis)
    RETURNING id INTO v_movement_id;

    UPDATE material
       SET stock_qty = stock_qty + p_delta,
           updated_at = now()
     WHERE id = p_material_id;
    RETURN v_movement_id;
END;
$$;
