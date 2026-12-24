-- =====================================================================
-- 05_appointments.sql — графики, слоты, запись, перенос, неявка
-- =====================================================================
SET search_path TO atelier, public;

CREATE OR REPLACE FUNCTION fn_generate_slots(
    p_schedule_id uuid,
    p_from date,
    p_to date
)
RETURNS integer
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_sched work_schedule%ROWTYPE;
    v_date date;
    v_start timestamptz;
    v_end timestamptz;
    v_day_end timestamptz;
    v_count integer := 0;
BEGIN
    PERFORM fn_require_roles(ARRAY['admin']);
    IF p_from IS NULL OR p_to IS NULL OR p_to < p_from THEN
        RAISE EXCEPTION 'Некорректный диапазон дат' USING ERRCODE = '22023';
    END IF;

    SELECT * INTO v_sched
      FROM work_schedule
     WHERE id = p_schedule_id;
    IF NOT FOUND OR NOT v_sched.active THEN
        RAISE EXCEPTION 'График не найден или неактивен'
            USING ERRCODE = 'P0002';
    END IF;
    IF NOT fn_employee_has_role(v_sched.employee_id, 'cutter') THEN
        RAISE EXCEPTION 'Сотрудник временно недоступен или не является закройщиком'
            USING ERRCODE = 'P0001';
    END IF;

    IF p_from < v_sched.valid_from THEN
        p_from := v_sched.valid_from;
    END IF;
    IF v_sched.valid_to IS NOT NULL AND p_to > v_sched.valid_to THEN
        p_to := v_sched.valid_to;
    END IF;
    IF p_to < p_from THEN
        RETURN 0;
    END IF;

    FOR v_date IN
        SELECT d::date
          FROM generate_series(p_from, p_to, interval '1 day') d
    LOOP
        IF EXTRACT(ISODOW FROM v_date)::integer <> v_sched.weekday THEN
            CONTINUE;
        END IF;

        v_start := (v_date + v_sched.start_time) AT TIME ZONE 'Europe/Moscow';
        v_day_end := (v_date + v_sched.end_time) AT TIME ZONE 'Europe/Moscow';

        WHILE v_start + make_interval(mins => v_sched.slot_minutes) <= v_day_end LOOP
            v_end := v_start + make_interval(mins => v_sched.slot_minutes);
            INSERT INTO appointment_slot
                (cutter_id, schedule_id, starts_at, ends_at, status)
            VALUES
                (v_sched.employee_id, v_sched.id, v_start, v_end, 'free')
            ON CONFLICT (cutter_id, starts_at) DO NOTHING;
            IF FOUND THEN
                v_count := v_count + 1;
            END IF;
            v_start := v_end;
        END LOOP;
    END LOOP;

    RETURN v_count;
END;
$$;

CREATE OR REPLACE FUNCTION fn_book_slot(
    p_order_id uuid,
    p_slot_id uuid,
    p_kind text,
    p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_account_id uuid;
    v_order customer_order%ROWTYPE;
    v_slot appointment_slot%ROWTYPE;
    v_client_id uuid;
    v_effective uuid;
    v_appointment_id uuid;
    v_kind appointment_kind;
    v_fingerprint text;
    v_existing_fp text;
BEGIN
    PERFORM fn_require_roles(ARRAY['client', 'receiver', 'admin']);
    v_account_id := fn_current_account_id();

    IF p_kind NOT IN ('measurement', 'fitting') THEN
        RAISE EXCEPTION 'Неизвестный вид записи' USING ERRCODE = '22023';
    END IF;
    v_kind := p_kind::appointment_kind;
    v_fingerprint := md5(jsonb_build_object(
        'order', p_order_id,
        'slot', p_slot_id,
        'kind', p_kind
    )::text);

    IF p_idempotency_key IS NOT NULL THEN
        SELECT id, idempotency_fingerprint
          INTO v_appointment_id, v_existing_fp
          FROM appointment
         WHERE idempotency_key = p_idempotency_key;
        IF v_appointment_id IS NOT NULL THEN
            IF v_existing_fp IS DISTINCT FROM v_fingerprint THEN
                RAISE EXCEPTION
                    'Ключ идемпотентности уже использован для другой записи'
                    USING ERRCODE = 'P0001';
            END IF;
            RETURN v_appointment_id;
        END IF;
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = p_order_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Заказ не найден' USING ERRCODE = 'P0002';
    END IF;
    v_client_id := v_order.client_id;

    IF fn_account_has_role('client') THEN
        IF fn_current_client_id() IS NULL
           OR fn_current_client_id() <> v_client_id THEN
            RAISE EXCEPTION 'Нельзя записаться по чужому заказу'
                USING ERRCODE = '42501';
        END IF;
    END IF;

    IF p_kind = 'measurement' THEN
        IF NOT v_order.requires_measurement THEN
            RAISE EXCEPTION 'Для этого заказа замер не требуется'
                USING ERRCODE = 'P0001';
        END IF;
        IF v_order.status <> 'awaiting_measurement' THEN
            RAISE EXCEPTION 'Заказ не ожидает записи на замер'
                USING ERRCODE = 'P0001';
        END IF;
    END IF;
    IF p_kind = 'fitting' AND v_order.status <> 'awaiting_fitting' THEN
        RAISE EXCEPTION 'Заказ не ожидает примерки'
            USING ERRCODE = 'P0001';
    END IF;

    SELECT * INTO v_slot
      FROM appointment_slot
     WHERE id = p_slot_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Слот не найден' USING ERRCODE = 'P0002';
    END IF;
    IF v_slot.status <> 'free' THEN
        RAISE EXCEPTION 'Слот уже занят или недоступен'
            USING ERRCODE = 'P0001';
    END IF;
    IF NOT fn_employee_has_role(v_slot.cutter_id, 'cutter') THEN
        RAISE EXCEPTION 'Слот принадлежит не закройщику'
            USING ERRCODE = '22023';
    END IF;
    IF v_slot.starts_at <= now()
       OR (v_slot.starts_at AT TIME ZONE 'Europe/Moscow')::date
          > (fn_msk_today() + interval '1 month')::date THEN
        RAISE EXCEPTION
            'Запись возможна с % по %; выбранный слот — %',
            to_char(fn_msk_today(), 'DD.MM.YYYY'),
            to_char((fn_msk_today() + interval '1 month')::date, 'DD.MM.YYYY'),
            to_char(v_slot.starts_at AT TIME ZONE 'Europe/Moscow',
                    'DD.MM.YYYY HH24:MI')
            USING ERRCODE = '22023';
    END IF;

    v_effective := fn_effective_cutter(v_client_id, p_order_id);
    IF v_effective IS NOT NULL AND v_effective <> v_slot.cutter_id THEN
        RAISE EXCEPTION 'У клиента закреплён другой закройщик'
            USING ERRCODE = 'P0001';
    END IF;

    IF EXISTS (
        SELECT 1
          FROM appointment a
          JOIN appointment_slot s ON s.id = a.slot_id
         WHERE a.client_id = v_client_id
           AND a.status = 'booked'
           AND s.starts_at < v_slot.ends_at
           AND s.ends_at > v_slot.starts_at
    ) THEN
        RAISE EXCEPTION 'У клиента уже есть запись на это время'
            USING ERRCODE = 'P0001';
    END IF;

    INSERT INTO appointment
        (slot_id, order_id, client_id, cutter_id, kind, status,
         created_by, idempotency_key, idempotency_fingerprint)
    VALUES
        (v_slot.id, v_order.id, v_client_id, v_slot.cutter_id, v_kind,
         'booked', v_account_id, p_idempotency_key, v_fingerprint)
    RETURNING id INTO v_appointment_id;

    UPDATE appointment_slot
       SET status = 'booked'
     WHERE id = v_slot.id;

    UPDATE customer_order
       SET cutter_id = COALESCE(cutter_id, v_slot.cutter_id),
           responsible_role_code = 'cutter',
           responsible_employee_id = v_slot.cutter_id,
           updated_at = now()
     WHERE id = p_order_id;

    RETURN v_appointment_id;
END;
$$;

CREATE OR REPLACE FUNCTION fn_cancel_appointment(
    p_appointment_id uuid,
    p_slot_unavailable boolean,
    p_reason text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_appointment appointment%ROWTYPE;
    v_order customer_order%ROWTYPE;
    v_account_id uuid;
    v_slot_status slot_status;
BEGIN
    v_account_id := fn_current_account_id();

    SELECT * INTO v_appointment
      FROM appointment
     WHERE id = p_appointment_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Запись не найдена' USING ERRCODE = 'P0002';
    END IF;
    IF v_appointment.status <> 'booked' THEN
        RAISE EXCEPTION 'Запись уже не активна' USING ERRCODE = 'P0001';
    END IF;

    IF fn_account_has_role('client') THEN
        IF fn_current_client_id() IS NULL
           OR fn_current_client_id() <> v_appointment.client_id THEN
            RAISE EXCEPTION 'Нельзя отменить чужую запись'
                USING ERRCODE = '42501';
        END IF;
        v_slot_status := 'free';
    ELSIF fn_account_has_role('receiver')
          OR fn_account_has_role('cutter')
          OR fn_account_has_role('admin') THEN
        IF fn_account_has_role('cutter')
           AND NOT fn_account_has_role('admin')
           AND v_appointment.cutter_id <> fn_current_employee_id() THEN
            RAISE EXCEPTION 'Чужую запись отменяет приёмщик или администратор'
                USING ERRCODE = '42501';
        END IF;
        v_slot_status := CASE WHEN p_slot_unavailable
                              THEN 'unavailable'::slot_status
                              ELSE 'free'::slot_status END;
    ELSE
        RAISE EXCEPTION 'Недостаточно прав для отмены записи'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = v_appointment.order_id
       FOR UPDATE;

    UPDATE appointment
       SET status = 'cancelled',
           cancelled_by = v_account_id,
           cancelled_at = now()
     WHERE id = v_appointment.id;

    UPDATE appointment_slot
       SET status = v_slot_status
     WHERE id = v_appointment.slot_id;

    IF v_order.status IN ('awaiting_measurement', 'awaiting_fitting')
       AND NOT EXISTS (
           SELECT 1 FROM appointment a
            WHERE a.order_id = v_order.id
              AND a.kind = v_appointment.kind
              AND a.status = 'booked'
       ) THEN
        UPDATE customer_order
           SET responsible_role_code = 'client',
               responsible_employee_id = NULL,
               updated_at = now()
         WHERE id = v_order.id;
    END IF;
END;
$$;

CREATE OR REPLACE FUNCTION fn_reschedule_appointment(
    p_appointment_id uuid,
    p_new_slot_id uuid,
    p_idempotency_key text
)
RETURNS uuid
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_appointment appointment%ROWTYPE;
BEGIN
    IF NOT (fn_account_has_role('client') OR fn_account_has_role('admin')) THEN
        RAISE EXCEPTION 'Переносить запись может только клиент'
            USING ERRCODE = '42501';
    END IF;
    SELECT * INTO v_appointment
      FROM appointment
     WHERE id = p_appointment_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Запись не найдена' USING ERRCODE = 'P0002';
    END IF;
    IF fn_account_has_role('client')
       AND (fn_current_client_id() IS NULL
            OR fn_current_client_id() <> v_appointment.client_id) THEN
        RAISE EXCEPTION 'Нельзя перенести чужую запись'
            USING ERRCODE = '42501';
    END IF;
    IF v_appointment.status <> 'booked' THEN
        RAISE EXCEPTION 'Запись уже не активна' USING ERRCODE = 'P0001';
    END IF;

    PERFORM fn_cancel_appointment(p_appointment_id, false, NULL);
    RETURN fn_book_slot(v_appointment.order_id, p_new_slot_id,
                        v_appointment.kind::text, p_idempotency_key);
END;
$$;

CREATE OR REPLACE FUNCTION fn_no_show(p_appointment_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_appointment appointment%ROWTYPE;
    v_order customer_order%ROWTYPE;
    v_emp uuid;
BEGIN
    PERFORM fn_require_roles(ARRAY['receiver', 'cutter', 'admin']);
    v_emp := fn_current_employee_id();

    SELECT * INTO v_appointment
      FROM appointment
     WHERE id = p_appointment_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Запись не найдена' USING ERRCODE = 'P0002';
    END IF;
    IF v_appointment.status <> 'booked' THEN
        RAISE EXCEPTION 'Запись уже не активна' USING ERRCODE = 'P0001';
    END IF;
    IF fn_account_has_role('cutter')
       AND NOT fn_account_has_role('admin')
       AND v_appointment.cutter_id <> v_emp THEN
        RAISE EXCEPTION 'Чужую неявку отмечает приёмщик или администратор'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = v_appointment.order_id
       FOR UPDATE;

    UPDATE appointment
       SET status = 'no_show',
           no_show_by = v_emp,
           no_show_at = now()
     WHERE id = v_appointment.id;
    UPDATE appointment_slot
       SET status = 'free'
     WHERE id = v_appointment.slot_id;

    UPDATE customer_order
       SET responsible_role_code = 'client',
           responsible_employee_id = NULL,
           updated_at = now()
     WHERE id = v_order.id
       AND status IN ('awaiting_measurement', 'awaiting_fitting');
END;
$$;

CREATE OR REPLACE FUNCTION fn_complete_appointment(p_appointment_id uuid)
RETURNS void
LANGUAGE plpgsql
SET search_path = atelier, pg_temp
AS $$
DECLARE
    v_appointment appointment%ROWTYPE;
    v_order customer_order%ROWTYPE;
    v_emp uuid;
BEGIN
    PERFORM fn_require_roles(ARRAY['cutter', 'admin']);
    v_emp := fn_current_employee_id();

    SELECT * INTO v_appointment
      FROM appointment
     WHERE id = p_appointment_id
       FOR UPDATE;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Запись не найдена' USING ERRCODE = 'P0002';
    END IF;
    IF v_appointment.kind = 'measurement' THEN
        RAISE EXCEPTION 'Замер фиксируется значениями, а не кнопкой'
            USING ERRCODE = 'P0001';
    END IF;
    IF v_appointment.status <> 'booked' THEN
        RAISE EXCEPTION 'Запись уже не активна' USING ERRCODE = 'P0001';
    END IF;
    IF fn_account_has_role('cutter')
       AND v_appointment.cutter_id <> v_emp THEN
        RAISE EXCEPTION 'Примерку завершает закреплённый закройщик'
            USING ERRCODE = '42501';
    END IF;

    SELECT * INTO v_order
      FROM customer_order
     WHERE id = v_appointment.order_id
       FOR UPDATE;
    IF v_order.status <> 'awaiting_fitting' THEN
        RAISE EXCEPTION 'Заказ не ожидает примерки'
            USING ERRCODE = 'P0001';
    END IF;

    UPDATE appointment
       SET status = 'completed',
           completed_by = v_emp,
           completed_at = now()
     WHERE id = v_appointment.id;
    UPDATE appointment_slot
       SET status = 'unavailable'
     WHERE id = v_appointment.slot_id;

    UPDATE customer_order
       SET responsible_role_code = 'cutter',
           responsible_employee_id = v_emp,
           updated_at = now()
     WHERE id = v_order.id;
END;
$$;
