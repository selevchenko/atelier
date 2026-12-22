-- =====================================================================
-- 03_orders.sql — создание заказа, замеры, действия, оплата,
-- окончательная стоимость, выдача, отмена и заметки
-- =====================================================================
SET search_path TO atelier, public;

CREATE OR REPLACE FUNCTION fn_create_order(
    p_client_id uuid,
    p_cutter_id uuid,
    p_garment_card_id uuid,
    p_repair_name text,
    p_repair_description text,
    p_services jsonb,
    p_extra_materials jsonb,
    p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_emp uuid;
    v_order_id uuid;
    v_client client%ROWTYPE;
    v_effective_cutter uuid;
    v_garment_card card%ROWTYPE;
    v_requires_measurement boolean := false;
    v_kind garment_kind;
    v_garment_name text;
    v_garment_description text;
    v_services jsonb;
    v_extra jsonb;
    v_item jsonb;
    v_card card%ROWTYPE;
    v_material material%ROWTYPE;
    v_card_id uuid;
    v_qty numeric(12, 3);
    v_line order_material%ROWTYPE;
    v_fingerprint text;
    v_existing_fp text;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'admin']);
    v_emp := fn_current_employee_id();
    IF v_emp IS NULL THEN
        RAISE EXCEPTION 'Не найден сотрудник текущей учётной записи'
            USING ERRCODE = '42501';
    END IF;

    v_fingerprint := md5(jsonb_build_object(
        'client', p_client_id,
        'cutter', p_cutter_id,
        'garment', p_garment_card_id,
        'repair_name', NULLIF(btrim(COALESCE(p_repair_name, '')), ''),
        'repair_description',
            NULLIF(btrim(COALESCE(p_repair_description, '')), ''),
        'services', COALESCE(p_services, '[]'::jsonb),
        'extras', COALESCE(p_extra_materials, '[]'::jsonb)
    )::text);

    IF p_idempotency_key IS NOT NULL THEN
        SELECT id, idempotency_fingerprint
          INTO v_order_id, v_existing_fp
          FROM customer_order
         WHERE idempotency_key = p_idempotency_key;
        IF v_order_id IS NOT NULL THEN
            IF v_existing_fp IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION
                    'Ключ идемпотентности уже использован для другого запроса'
                    USING ERRCODE = 'P0001';
            END IF;
            RETURN v_order_id;
        END IF;
    END IF;

    SELECT * INTO v_client FROM client WHERE id = p_client_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Клиент не найден' USING ERRCODE = 'P0002';
    END IF;

    IF NOT EXISTS (
        SELECT 1
          FROM account a
         WHERE a.client_id = p_client_id
           AND a.active
           AND a.activated_at IS NOT NULL
    ) THEN
        RAISE EXCEPTION 'Клиент ещё не активировал аккаунт'
            USING ERRCODE = 'P0001';
    END IF;

    v_effective_cutter := fn_effective_cutter(p_client_id, NULL);
    IF p_cutter_id IS NOT NULL THEN
        IF NOT fn_employee_has_role(p_cutter_id, 'cutter') THEN
            RAISE EXCEPTION 'Выбранный сотрудник не является закройщиком'
                USING ERRCODE = '22023';
        END IF;
        IF v_effective_cutter IS NOT NULL AND v_effective_cutter <> p_cutter_id THEN
            RAISE EXCEPTION 'У клиента уже есть закреплённый закройщик'
                USING ERRCODE = 'P0001';
        END IF;
        v_effective_cutter := p_cutter_id;
    END IF;

    IF p_garment_card_id IS NOT NULL THEN
        SELECT * INTO v_garment_card
          FROM card
         WHERE id = p_garment_card_id;
        IF NOT FOUND OR NOT v_garment_card.active
           OR v_garment_card.kind <> 'garment' THEN
            RAISE EXCEPTION 'Карточка изделия не найдена или неактивна'
                USING ERRCODE = 'P0001';
        END IF;
        v_kind := 'new_tailoring';
        v_garment_name := v_garment_card.name;
        v_garment_description := v_garment_card.description;
        v_requires_measurement := v_garment_card.requires_measurement;
    ELSE
        IF p_repair_name IS NULL OR char_length(btrim(p_repair_name)) = 0 THEN
            RAISE EXCEPTION 'Для ремонта необходимо указать вещь клиента'
                USING ERRCODE = '22023';
        END IF;
        v_kind := 'repair';
        v_garment_name := btrim(p_repair_name);
        v_garment_description := p_repair_description;
    END IF;

    IF p_services IS NOT NULL AND jsonb_typeof(p_services) <> 'array' THEN
        RAISE EXCEPTION 'Список услуг должен быть массивом'
            USING ERRCODE = '22023';
    END IF;
    IF p_extra_materials IS NOT NULL
       AND jsonb_typeof(p_extra_materials) <> 'array' THEN
        RAISE EXCEPTION 'Список материалов должен быть массивом'
            USING ERRCODE = '22023';
    END IF;

    v_services := COALESCE(p_services, '[]'::jsonb);

    FOR v_item IN SELECT value FROM jsonb_array_elements(v_services) LOOP
        v_card_id := (v_item ->> 'card_id')::uuid;
        SELECT * INTO v_card FROM card WHERE id = v_card_id;
        IF NOT FOUND OR NOT v_card.active OR v_card.kind <> 'service' THEN
            RAISE EXCEPTION 'Услуга не найдена или неактивна'
                USING ERRCODE = 'P0001';
        END IF;
        v_requires_measurement := v_requires_measurement OR v_card.requires_measurement;
        v_qty := COALESCE((v_item ->> 'quantity')::numeric, 1);
        IF v_qty <= 0 THEN
            RAISE EXCEPTION 'Количество услуги должно быть больше нуля'
                USING ERRCODE = '22023';
        END IF;
    END LOOP;

    INSERT INTO customer_order
        (client_id, created_by, cutter_id, status, current_action,
         requires_measurement, responsible_role_code, responsible_employee_id,
         idempotency_key, idempotency_fingerprint)
    VALUES
        (p_client_id, v_emp, v_effective_cutter, 'created', 'none',
         v_requires_measurement, 'receiver', v_emp, p_idempotency_key,
         v_fingerprint)
    RETURNING id INTO v_order_id;

    INSERT INTO order_status_history
        (order_id, from_status, to_status, action, role_code, employee_id)
    VALUES
        (v_order_id, NULL, 'created', NULL, 'receiver', v_emp);

    INSERT INTO order_garment (order_id, kind, card_id, name, description)
    VALUES (v_order_id, v_kind, p_garment_card_id, v_garment_name,
            v_garment_description);

    FOR v_item IN SELECT value FROM jsonb_array_elements(v_services) LOOP
        v_card_id := (v_item ->> 'card_id')::uuid;
        v_qty := COALESCE((v_item ->> 'quantity')::numeric, 1);
        SELECT * INTO v_card FROM card WHERE id = v_card_id;
        INSERT INTO order_service
            (order_id, card_id, name, description, quantity,
             estimated_price, sort_order)
        VALUES
            (v_order_id, v_card.id, v_card.name, v_card.description, v_qty,
             v_card.approx_work_price,
             (SELECT COALESCE(MAX(sort_order), 0) + 1
                FROM order_service WHERE order_id = v_order_id));
    END LOOP;

    INSERT INTO order_measurement_field
        (order_id, card_id, card_name, field_id, name, unit, hint,
         field_type, required, sort_order)
    SELECT v_order_id, c.id, c.name, f.id, f.name, f.unit, f.hint,
           f.field_type, f.required, f.sort_order
      FROM card c
      JOIN card_measurement_field f ON f.card_id = c.id
     WHERE c.id = p_garment_card_id
        OR c.id = ANY (
            SELECT os.card_id
              FROM order_service os
             WHERE os.order_id = v_order_id
               AND os.card_id IS NOT NULL)
    ON CONFLICT (order_id, card_id, field_id) DO NOTHING;

    INSERT INTO order_measurement (order_id)
    VALUES (v_order_id);

    -- Нормы материалов изделия и услуг суммируются по одной позиции.
    INSERT INTO order_material
        (order_id, material_id, name, unit, required_qty, unit_price, source)
    SELECT v_order_id, m.id, m.name, m.unit, SUM(q.qty), m.price, 'warehouse'
      FROM (
            SELECT n.material_id, n.quantity AS qty
              FROM card_material_norm n
             WHERE n.card_id = p_garment_card_id
            UNION ALL
            SELECT n.material_id, n.quantity * os.quantity
              FROM order_service os
              JOIN card_material_norm n ON n.card_id = os.card_id
             WHERE os.order_id = v_order_id
           ) q
      JOIN material m ON m.id = q.material_id
     GROUP BY m.id, m.name, m.unit, m.price
    ON CONFLICT (order_id, material_id, source) DO NOTHING;

    v_extra := COALESCE(p_extra_materials, '[]'::jsonb);
    FOR v_item IN SELECT value FROM jsonb_array_elements(v_extra) LOOP
        v_qty := COALESCE((v_item ->> 'quantity')::numeric, 0);
        IF v_qty <= 0 THEN
            RAISE EXCEPTION 'Количество материала должно быть больше нуля'
                USING ERRCODE = '22023';
        END IF;

        IF COALESCE((v_item ->> 'client')::boolean, false)
           OR v_item ->> 'material_id' IS NULL THEN
            IF btrim(COALESCE(v_item ->> 'name', '')) = ''
               OR btrim(COALESCE(v_item ->> 'unit', '')) = '' THEN
                RAISE EXCEPTION 'Для материала клиента нужны наименование и единица'
                    USING ERRCODE = '22023';
            END IF;
            INSERT INTO order_material
                (order_id, material_id, name, unit, required_qty, unit_price, source)
            VALUES
                (v_order_id, NULL, btrim(v_item ->> 'name'),
                 btrim(v_item ->> 'unit'), v_qty, NULL, 'client');
        ELSE
            v_card_id := (v_item ->> 'material_id')::uuid;
            SELECT * INTO v_material FROM material WHERE id = v_card_id;
            IF NOT FOUND OR NOT v_material.active THEN
                RAISE EXCEPTION 'Материал не найден или неактивен'
                    USING ERRCODE = 'P0002';
            END IF;
            INSERT INTO order_material
                (order_id, material_id, name, unit, required_qty, unit_price, source)
            VALUES
                (v_order_id, v_material.id, v_material.name, v_material.unit,
                 v_qty, v_material.price, 'warehouse')
            ON CONFLICT (order_id, material_id, source) DO UPDATE
                SET required_qty = order_material.required_qty + EXCLUDED.required_qty,
                    updated_at = now();
        END IF;
    END LOOP;

    PERFORM fn_reserve_order_materials(v_order_id);

    -- Недостача сразу превращается в заявку на закупку. Цена такой
    -- позиции остаётся неопределённой до решения кладовщика.
    FOR v_line IN
        SELECT *
          FROM order_material
         WHERE order_id = v_order_id
           AND source = 'warehouse'
           AND required_qty > reserved_qty + issued_qty
         ORDER BY id
    LOOP
        INSERT INTO purchase_request
            (order_id, order_material_id, quantity, requested_by, status)
        VALUES
            (v_order_id, v_line.id,
             v_line.required_qty - v_line.reserved_qty - v_line.issued_qty,
             v_emp, 'created');

        UPDATE order_material
           SET unit_price = NULL,
               updated_at = now()
         WHERE id = v_line.id;
    END LOOP;

    PERFORM fn_recalc_order(v_order_id);
    RETURN v_order_id;
END;
$$;

-- --------------------------------------------------------------- замеры
CREATE OR REPLACE FUNCTION fn_save_measurements(
    p_order_id uuid,
    p_values jsonb,
    p_measurement_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_emp uuid;
    v_appointment appointment%ROWTYPE;
    v_key text;
    v_value jsonb;
    v_field order_measurement_field%ROWTYPE;
    v_required_missing integer;
BEGIN
    PERFORM fn_require_roles(ARRAY['cutter', 'admin']);
    v_emp := fn_current_employee_id();

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_order.status <> 'awaiting_measurement' THEN
        RAISE EXCEPTION 'Заказ не ожидает замера'
            USING ERRCODE = 'P0001';
    END IF;
    IF v_order.cutter_id IS NOT NULL AND v_order.cutter_id <> v_emp
       AND NOT fn_account_has_role('admin') THEN
        RAISE EXCEPTION 'Замер выполняет закреплённый закройщик'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_appointment
      FROM appointment
     WHERE order_id = p_order_id
       AND kind = 'measurement'
       AND status = 'booked'
     ORDER BY created_at DESC
     LIMIT 1;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Нет активной записи на замер'
            USING ERRCODE = 'P0001';
    END IF;

    IF p_values IS NOT NULL AND jsonb_typeof(p_values) <> 'object' THEN
        RAISE EXCEPTION 'Значения замера должны быть объектом'
            USING ERRCODE = '22023';
    END IF;

    FOR v_key, v_value IN SELECT * FROM jsonb_each(COALESCE(p_values, '{}'::jsonb)) LOOP
        SELECT * INTO v_field
          FROM order_measurement_field
         WHERE order_id = p_order_id
           AND id = v_key::uuid
           FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Поле замера не найдено: %', v_key
                USING ERRCODE = 'P0002';
        END IF;

        UPDATE order_measurement_field
           SET value_num = CASE WHEN field_type = 'number'
                                THEN (v_value ->> 'value_num')::numeric
                                ELSE NULL END,
               value_text = CASE WHEN field_type = 'text'
                                 THEN v_value ->> 'value_text'
                                 ELSE NULL END,
               note = CASE WHEN v_value ? 'note'
                           THEN v_value ->> 'note'
                           ELSE note END,
               updated_by = v_emp,
               updated_at = now()
         WHERE id = v_field.id;
    END LOOP;

    SELECT count(*) INTO v_required_missing
      FROM order_measurement_field
     WHERE order_id = p_order_id
       AND required
       AND value_num IS NULL
       AND value_text IS NULL;
    IF v_required_missing > 0 THEN
        RAISE EXCEPTION 'Заполнены не все обязательные поля замера'
            USING ERRCODE = '22023';
    END IF;

    UPDATE order_measurement
       SET taken_by = v_emp,
           taken_at = now(),
           note = p_measurement_note
     WHERE order_id = p_order_id;

    UPDATE appointment
       SET status = 'completed',
           completed_by = v_emp,
           completed_at = now()
     WHERE id = v_appointment.id;

    UPDATE appointment_slot
       SET status = 'unavailable'
     WHERE id = v_appointment.slot_id;

    UPDATE customer_order
       SET status = 'in_progress',
           current_action = 'cutting',
           responsible_role_code = 'cutter',
           responsible_employee_id = v_emp,
           cutter_id = COALESCE(cutter_id, v_emp),
           updated_at = now()
     WHERE id = p_order_id;

    PERFORM fn_log_status(p_order_id, 'awaiting_measurement', 'in_progress',
                          'measurement', 'cutter', v_emp, NULL);
END;
$$;

-- --------------------------------------------------------------- параметры без замера
CREATE OR REPLACE FUNCTION fn_save_order_fields(
    p_order_id uuid,
    p_values jsonb,
    p_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_emp uuid;
    v_key text;
    v_value jsonb;
    v_field order_measurement_field%ROWTYPE;
    v_required_missing integer;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'cutter', 'seamstress', 'admin']);
    v_emp := fn_current_employee_id();

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_order.requires_measurement THEN
        RAISE EXCEPTION 'Для этого заказа используется обычный замер'
            USING ERRCODE = 'P0001';
    END IF;
    IF v_order.status IN ('issued', 'cancelled') THEN
        RAISE EXCEPTION 'Заказ уже закрыт' USING ERRCODE = 'P0001';
    END IF;
    IF p_values IS NOT NULL AND jsonb_typeof(p_values) <> 'object' THEN
        RAISE EXCEPTION 'Параметры должны быть объектом'
            USING ERRCODE = '22023';
    END IF;

    FOR v_key, v_value IN SELECT * FROM jsonb_each(COALESCE(p_values, '{}'::jsonb)) LOOP
        SELECT * INTO v_field
          FROM order_measurement_field
         WHERE order_id = p_order_id
           AND id = v_key::uuid
           FOR UPDATE;
        IF NOT FOUND THEN
            RAISE EXCEPTION 'Поле не найдено: %', v_key
                USING ERRCODE = 'P0002';
        END IF;
        UPDATE order_measurement_field
           SET value_num = CASE WHEN field_type = 'number'
                                THEN (v_value ->> 'value_num')::numeric
                                ELSE NULL END,
               value_text = CASE WHEN field_type = 'text'
                                 THEN v_value ->> 'value_text'
                                 ELSE NULL END,
               note = CASE WHEN v_value ? 'note'
                           THEN v_value ->> 'note'
                           ELSE note END,
               updated_by = v_emp,
               updated_at = now()
         WHERE id = v_field.id;
    END LOOP;

    SELECT count(*) INTO v_required_missing
      FROM order_measurement_field
     WHERE order_id = p_order_id
       AND required
       AND value_num IS NULL
       AND value_text IS NULL;
    IF v_required_missing > 0 THEN
        RAISE EXCEPTION 'Заполнены не все обязательные параметры'
            USING ERRCODE = '22023';
    END IF;

    UPDATE order_measurement
       SET taken_by = v_emp,
           taken_at = now(),
           note = p_note
     WHERE order_id = p_order_id;
END;
$$;

-- --------------------------------------------------------------- действия
CREATE OR REPLACE FUNCTION fn_order_action(
    p_order_id uuid,
    p_action text,
    p_comment text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_emp uuid;
    v_role text;
    v_action order_action;
    v_target order_status;
    v_target_role text;
    v_current_role text;
    v_has_fitting boolean;
BEGIN
    v_emp := fn_current_employee_id();
    v_role := fn_current_role_code();
    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    IF p_action IS NULL OR p_action NOT IN
       ('cutting', 'sewing', 'rework', 'fitting', 'quality_check', 'ready') THEN
        RAISE EXCEPTION 'Неизвестное действие' USING ERRCODE = '22023';
    END IF;
    v_action := CASE WHEN p_action = 'ready' THEN NULL
                     ELSE p_action::order_action END;
    v_has_fitting := fn_order_has_completed_fitting(p_order_id);

    IF p_action IN ('cutting', 'fitting', 'quality_check', 'ready') THEN
        IF NOT (fn_account_has_role('cutter') OR fn_account_has_role('admin')) THEN
            RAISE EXCEPTION 'Действие доступно закройщику'
                USING ERRCODE = '42501';
        END IF;
        IF fn_account_has_role('cutter')
           AND v_order.cutter_id IS NOT NULL
           AND v_order.cutter_id <> v_emp THEN
            RAISE EXCEPTION 'Заказ закреплён за другим закройщиком'
                USING ERRCODE = '42501';
        END IF;
    ELSIF p_action = 'sewing' THEN
        IF NOT (fn_account_has_role('seamstress') OR fn_account_has_role('admin')) THEN
            RAISE EXCEPTION 'Пошив доступен швее'
                USING ERRCODE = '42501';
        END IF;
    ELSIF p_action = 'rework' THEN
        IF NOT (fn_account_has_role('seamstress')
                OR fn_account_has_role('cutter')
                OR fn_account_has_role('admin')) THEN
            RAISE EXCEPTION 'Действие доступно швее или закройщику'
                USING ERRCODE = '42501';
        END IF;
        IF fn_account_has_role('cutter')
           AND v_order.cutter_id IS NOT NULL
           AND v_order.cutter_id <> v_emp THEN
            RAISE EXCEPTION 'Заказ закреплён за другим закройщиком'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    IF p_action = 'ready' AND fn_account_has_role('seamstress') THEN
        RAISE EXCEPTION 'Швея не ставит готовность'
            USING ERRCODE = '42501';
    END IF;

    IF v_order.status NOT IN ('in_progress', 'quality_check', 'awaiting_fitting') THEN
        RAISE EXCEPTION 'Действие недоступно в текущем статусе'
            USING ERRCODE = 'P0001';
    END IF;

    IF p_action IN ('cutting') AND v_order.status <> 'in_progress' THEN
        RAISE EXCEPTION 'Раскрой доступен только в работе'
            USING ERRCODE = 'P0001';
    END IF;

    IF p_action IN ('sewing', 'rework') THEN
        IF v_order.status = 'awaiting_fitting' AND NOT v_has_fitting THEN
            RAISE EXCEPTION 'Примерка ещё не завершена'
                USING ERRCODE = 'P0001';
        END IF;
        IF v_order.status = 'quality_check'
           AND NOT fn_account_has_role('cutter')
           AND NOT fn_account_has_role('admin') THEN
            RAISE EXCEPTION 'Возврат на доработку после проверки выполняет закройщик'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    IF p_action = 'quality_check' AND v_order.status = 'awaiting_fitting'
       AND NOT v_has_fitting THEN
        RAISE EXCEPTION 'Примерка ещё не завершена'
            USING ERRCODE = 'P0001';
    END IF;

    IF p_action = 'ready' THEN
        IF NOT (v_order.status = 'quality_check'
                OR (v_order.status = 'awaiting_fitting' AND v_has_fitting)) THEN
            RAISE EXCEPTION 'Готовность ставится после проверки или примерки'
                USING ERRCODE = 'P0001';
        END IF;
    END IF;

    IF p_action = 'fitting' AND v_order.status = 'quality_check' THEN
        NULL; -- разрешаем назначить примерку после проверки
    END IF;

    v_target := v_order.status;
    v_target_role := v_order.responsible_role_code;

    IF p_action IN ('sewing', 'rework') THEN
        v_target := 'in_progress';
        v_target_role := 'seamstress';
    ELSIF p_action = 'cutting' THEN
        v_target := 'in_progress';
        v_target_role := 'cutter';
    ELSIF p_action = 'fitting' THEN
        v_target := 'awaiting_fitting';
        v_target_role := 'client';
    ELSIF p_action = 'quality_check' THEN
        v_target := 'quality_check';
        v_target_role := 'cutter';
    ELSIF p_action = 'ready' THEN
        v_target := 'ready';
        v_target_role := 'receiver';
    END IF;

    UPDATE customer_order
       SET status = v_target,
           current_action = CASE
               WHEN p_action = 'ready' THEN 'none'::order_action
               ELSE v_action
           END,
           responsible_role_code = v_target_role,
           responsible_employee_id = CASE
               WHEN v_target_role = 'cutter' THEN v_emp
               WHEN v_target_role = 'seamstress' AND fn_account_has_role('seamstress')
                   THEN v_emp
               ELSE NULL
           END,
           cutter_id = CASE WHEN fn_account_has_role('cutter')
                            THEN COALESCE(cutter_id, v_emp)
                            ELSE cutter_id END,
           updated_at = now()
     WHERE id = p_order_id;

    PERFORM fn_log_status(p_order_id, v_order.status, v_target, v_action,
                          v_role, v_emp, p_comment);
END;
$$;

-- --------------------------------------------------------------- платежи
CREATE OR REPLACE FUNCTION fn_register_payment(
    p_order_id uuid,
    p_kind text,
    p_amount numeric,
    p_method text,
    p_purpose text,
    p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_emp uuid;
    v_order customer_order%ROWTYPE;
    v_payment_id uuid;
    v_paid numeric(12, 2);
    v_balance numeric(12, 2);
    v_method payment_method;
    v_fingerprint text;
    v_existing_fp text;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'admin']);
    v_emp := fn_current_employee_id();
    IF p_kind NOT IN ('advance', 'final') THEN
        RAISE EXCEPTION 'Неизвестный вид платежа' USING ERRCODE = '22023';
    END IF;
    IF p_method NOT IN ('cash', 'card', 'transfer') THEN
        RAISE EXCEPTION 'Неизвестный способ оплаты' USING ERRCODE = '22023';
    END IF;
    v_method := p_method::payment_method;
    v_fingerprint := md5(jsonb_build_object(
        'order', p_order_id,
        'kind', p_kind,
        'amount', p_amount::numeric(12, 2),
        'method', p_method,
        'purpose', NULLIF(btrim(COALESCE(p_purpose, '')), '')
    )::text);

    IF p_idempotency_key IS NOT NULL THEN
        SELECT id, idempotency_fingerprint
          INTO v_payment_id, v_existing_fp
          FROM payment
         WHERE idempotency_key = p_idempotency_key;
        IF v_payment_id IS NOT NULL THEN
            IF v_existing_fp IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION
                    'Ключ идемпотентности уже использован для другого запроса'
                    USING ERRCODE = 'P0001';
            END IF;
            RETURN v_payment_id;
        END IF;
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    IF p_amount IS NULL OR p_amount <= 0 THEN
        RAISE EXCEPTION 'Сумма платежа должна быть больше нуля'
            USING ERRCODE = '22023';
    END IF;

    SELECT COALESCE(SUM(amount), 0) INTO v_paid
      FROM payment WHERE order_id = p_order_id;

    IF p_kind = 'advance' THEN
        IF v_order.status <> 'awaiting_payment' THEN
            RAISE EXCEPTION 'Заказ не ожидает аванс'
                USING ERRCODE = 'P0001';
        END IF;
        IF v_order.advance_required IS NULL OR v_order.advance_required <= 0 THEN
            RAISE EXCEPTION 'Сумма аванса не определена'
                USING ERRCODE = 'P0001';
        END IF;
        IF p_amount <> v_order.advance_required THEN
            RAISE EXCEPTION 'Сумма аванса должна быть равна %',
                v_order.advance_required
                USING ERRCODE = '22023';
        END IF;
        IF EXISTS (SELECT 1 FROM payment
                    WHERE order_id = p_order_id AND kind = 'advance') THEN
            RAISE EXCEPTION 'Аванс по заказу уже внесён'
                USING ERRCODE = 'P0001';
        END IF;

        INSERT INTO payment
            (order_id, kind, amount, method, purpose, accepted_by,
             idempotency_key, idempotency_fingerprint)
        VALUES
            (p_order_id, 'advance', p_amount, v_method, p_purpose, v_emp,
             p_idempotency_key, v_fingerprint)
        RETURNING id INTO v_payment_id;

        UPDATE purchase_request
           SET status = 'purchasing'
         WHERE order_id = p_order_id
           AND status = 'awaiting_payment';

        PERFORM fn_refresh_order_status(p_order_id);
        RETURN v_payment_id;
    END IF;

    -- окончательный платёж
    IF v_order.status <> 'ready' THEN
        RAISE EXCEPTION 'Окончательный платёж доступен только для готового заказа'
            USING ERRCODE = 'P0001';
    END IF;
    IF v_order.final_total IS NULL THEN
        RAISE EXCEPTION 'Окончательная стоимость ещё не назначена'
            USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM payment
                WHERE order_id = p_order_id AND kind = 'final') THEN
        RAISE EXCEPTION 'Окончательный платёж уже внесён'
            USING ERRCODE = 'P0001';
    END IF;
    v_balance := v_order.final_total - v_paid;
    IF v_balance <= 0 THEN
        RAISE EXCEPTION 'Остаток к оплате отсутствует'
            USING ERRCODE = 'P0001';
    END IF;
    IF p_amount <> v_balance THEN
        RAISE EXCEPTION 'Сумма платежа должна быть равна остатку %', v_balance
            USING ERRCODE = '22023';
    END IF;

    INSERT INTO payment
        (order_id, kind, amount, method, purpose, accepted_by,
         idempotency_key, idempotency_fingerprint)
    VALUES
        (p_order_id, 'final', p_amount, v_method, p_purpose, v_emp,
         p_idempotency_key, v_fingerprint)
    RETURNING id INTO v_payment_id;

    RETURN v_payment_id;
END;
$$;

-- --------------------------------------------------------------- окончательная работа
CREATE OR REPLACE FUNCTION fn_set_final_work(
    p_order_id uuid,
    p_amount numeric
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'admin']);
    IF p_amount IS NULL OR p_amount < 0 THEN
        RAISE EXCEPTION 'Окончательная стоимость работ не может быть отрицательной'
            USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_order.status <> 'ready' THEN
        RAISE EXCEPTION 'Окончательная стоимость назначается только для готового заказа'
            USING ERRCODE = 'P0001';
    END IF;
    IF EXISTS (SELECT 1 FROM payment
                WHERE order_id = p_order_id AND kind = 'final') THEN
        RAISE EXCEPTION 'После окончательного платежа стоимость менять нельзя'
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE customer_order
       SET final_work_price = p_amount,
           updated_at = now()
     WHERE id = p_order_id;

    PERFORM fn_recalc_order(p_order_id);
END;
$$;

-- --------------------------------------------------------------- выдача
CREATE OR REPLACE FUNCTION fn_issue_order(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_emp uuid;
    v_role text;
    v_order customer_order%ROWTYPE;
    v_paid numeric(12, 2);
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'admin']);
    v_emp := fn_current_employee_id();
    v_role := fn_current_role_code();

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_order.status <> 'ready' THEN
        RAISE EXCEPTION 'Выдача доступна только для готового заказа'
            USING ERRCODE = 'P0001';
    END IF;
    IF v_order.final_total IS NULL THEN
        RAISE EXCEPTION 'Окончательная стоимость не назначена'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT COALESCE(SUM(amount), 0) INTO v_paid
      FROM payment WHERE order_id = p_order_id;
    IF v_paid < v_order.final_total THEN
        RAISE EXCEPTION 'Остаток к оплате не погашен'
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE customer_order
       SET status = 'issued',
           current_action = 'none',
           responsible_role_code = 'receiver',
           responsible_employee_id = v_emp,
           issued_at = now(),
           updated_at = now()
     WHERE id = p_order_id;

    PERFORM fn_release_order_reservations(p_order_id);
    PERFORM fn_log_status(p_order_id, 'ready', 'issued', NULL,
                          v_role, v_emp, NULL);
END;
$$;

-- --------------------------------------------------------------- отмена
CREATE OR REPLACE FUNCTION fn_cancel_order(
    p_order_id uuid,
    p_reason text
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_emp uuid;
    v_role text;
    v_client_id uuid;
    v_appointment appointment%ROWTYPE;
BEGIN
    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    v_role := fn_current_role_code();
    v_emp := fn_current_employee_id();
    IF fn_account_has_role('client') THEN
        v_client_id := fn_current_client_id();
        IF v_client_id IS NULL OR v_order.client_id <> v_client_id THEN
            RAISE EXCEPTION 'Нельзя отменить чужой заказ'
                USING ERRCODE = '42501';
        END IF;
    ELSIF NOT (fn_account_has_role('receiver') OR fn_account_has_role('admin')) THEN
        RAISE EXCEPTION 'Недостаточно прав для отмены'
            USING ERRCODE = '42501';
    END IF;

    IF NOT fn_account_has_role('client')
       AND (p_reason IS NULL OR char_length(btrim(p_reason)) = 0) THEN
        RAISE EXCEPTION 'Укажите причину отмены' USING ERRCODE = '22023';
    END IF;

    IF v_order.status IN ('issued', 'cancelled') THEN
        RAISE EXCEPTION 'Заказ уже выдан или отменён'
            USING ERRCODE = 'P0001';
    END IF;

    FOR v_appointment IN
        SELECT * FROM appointment
         WHERE order_id = p_order_id AND status = 'booked'
    LOOP
        UPDATE appointment
           SET status = 'cancelled',
               cancelled_by = fn_current_account_id(),
               cancelled_at = now()
         WHERE id = v_appointment.id;
        UPDATE appointment_slot
           SET status = 'free'
         WHERE id = v_appointment.slot_id;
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

    UPDATE customer_order
       SET status = 'cancelled',
           current_action = 'none',
           responsible_role_code = 'receiver',
           responsible_employee_id = NULL,
           cancellation_reason = p_reason,
           updated_at = now()
     WHERE id = p_order_id;

    PERFORM fn_log_status(p_order_id, v_order.status, 'cancelled', NULL,
                          COALESCE(v_role, 'admin'), v_emp, p_reason);
END;
$$;

-- --------------------------------------------------------------- заметки
CREATE OR REPLACE FUNCTION fn_add_note(
    p_order_id uuid,
    p_type text,
    p_text text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_order customer_order%ROWTYPE;
    v_emp uuid;
    v_role text;
    v_note_id uuid;
BEGIN
    v_emp := fn_current_employee_id();
    v_role := fn_current_role_code();
    IF v_emp IS NULL OR v_role IS NULL THEN
        RAISE EXCEPTION 'Заметки доступны сотрудникам'
            USING ERRCODE = '42501';
    END IF;
    IF v_role NOT IN ('receiver', 'cutter', 'seamstress', 'admin') THEN
        RAISE EXCEPTION 'Роль не может добавлять заметки'
            USING ERRCODE = '42501';
    END IF;
    IF p_type NOT IN ('client_wish', 'tech_spec', 'fitting_note', 'internal') THEN
        RAISE EXCEPTION 'Неизвестный тип заметки' USING ERRCODE = '22023';
    END IF;
    IF p_text IS NULL OR char_length(btrim(p_text)) = 0 THEN
        RAISE EXCEPTION 'Текст заметки не может быть пустым'
            USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;

    IF v_role <> 'admin'
       AND (v_order.status IN ('issued', 'cancelled')
            OR v_order.responsible_role_code <> v_role) THEN
        RAISE EXCEPTION 'Заметка доступна только пока заказ у вашей роли'
            USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO order_note (order_id, author_id, author_role_code, type, text)
    VALUES (p_order_id, v_emp, v_role, p_type::note_type, btrim(p_text))
    RETURNING id INTO v_note_id;
    RETURN v_note_id;
END;
$$;
