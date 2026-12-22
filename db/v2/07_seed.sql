-- =====================================================================
-- 07_seed.sql — демонстрационные данные «Ателье 2.0»
-- Пароли: receiver123, cutter123, seamstress123, storekeeper123,
-- admin123, client123. Пароли только для учебного стенда.
-- =====================================================================
SET search_path TO atelier, public;
BEGIN;

-- --------------------------------------------------------------- клиенты
INSERT INTO client
    (id, last_name, first_name, patronymic, phone, email,
     consent_pd, consent_at)
VALUES
    ('00000000-0000-0000-0000-000000000101', 'Иванов', 'Иван', 'Иванович',
     '+79990000001', 'ivanov@example.test', true, now() - interval '3 days'),
    ('00000000-0000-0000-0000-000000000102', 'Петрова', 'Анна', 'Сергеевна',
     '+79990000002', 'petrova@example.test', true, now() - interval '3 days'),
    ('00000000-0000-0000-0000-000000000103', 'Сидоров', 'Олег', 'Павлович',
     '+79990000003', 'sidorov@example.test', true, now() - interval '2 days'),
    ('00000000-0000-0000-0000-000000000104', 'Кузнецова', 'Мария',
     'Андреевна', '+79990000004', 'kuznetsova@example.test', true,
     now() - interval '2 days');

-- --------------------------------------------------------------- сотрудники
INSERT INTO employee
    (id, last_name, first_name, patronymic, phone, email, hired_at)
VALUES
    ('00000000-0000-0000-0000-000000000201', 'Смирнова', 'Ольга',
     'Владимировна', '+79991110001', 'receiver1@atelier.test',
     current_date - 400),
    ('00000000-0000-0000-0000-000000000202', 'Морозова', 'Елена',
     'Дмитриевна', '+79991110002', 'receiver2@atelier.test',
     current_date - 300),
    ('00000000-0000-0000-0000-000000000203', 'Волков', 'Артём',
     'Николаевич', '+79991110003', 'cutter1@atelier.test',
     current_date - 500),
    ('00000000-0000-0000-0000-000000000204', 'Козлов', 'Дмитрий',
     'Андреевич', '+79991110004', 'cutter2@atelier.test',
     current_date - 250),
    ('00000000-0000-0000-0000-000000000205', 'Соколова', 'Ирина',
     'Викторовна', '+79991110005', 'seamstress1@atelier.test',
     current_date - 350),
    ('00000000-0000-0000-0000-000000000206', 'Белова', 'Наталья',
     'Олеговна', '+79991110006', 'seamstress2@atelier.test',
     current_date - 200),
    ('00000000-0000-0000-0000-000000000207', 'Орлов', 'Павел',
     'Сергеевич', '+79991110007', 'storekeeper1@atelier.test',
     current_date - 300),
    ('00000000-0000-0000-0000-000000000208', 'Зайцева', 'Татьяна',
     'Игоревна', '+79991110008', 'storekeeper2@atelier.test',
     current_date - 180),
    ('00000000-0000-0000-0000-000000000209', 'Лебедев', 'Максим',
     'Викторович', '+79991110009', 'admin1@atelier.test',
     current_date - 600),
    ('00000000-0000-0000-0000-000000000210', 'Громова', 'Анна',
     'Павловна', '+79991110010', 'admin2@atelier.test',
     current_date - 450);

-- --------------------------------------------------------------- учётные записи
INSERT INTO account
    (id, login, password_hash, client_id, employee_id, active,
     activated_at)
VALUES
    ('00000000-0000-0000-0000-000000000301', '+79990000001',
     '$2b$10$TJNRlfE32rutxNKJ/HZAAO9ZZPab57ufR7tQNGucR.Rn0AMzxVrNy',
     '00000000-0000-0000-0000-000000000101', NULL, true,
     now() - interval '3 days'),
    ('00000000-0000-0000-0000-000000000302', '+79990000002',
     '$2b$10$TJNRlfE32rutxNKJ/HZAAO9ZZPab57ufR7tQNGucR.Rn0AMzxVrNy',
     '00000000-0000-0000-0000-000000000102', NULL, true,
     now() - interval '3 days'),
    ('00000000-0000-0000-0000-000000000303', '+79990000003',
     NULL, '00000000-0000-0000-0000-000000000103', NULL, true, NULL),
    ('00000000-0000-0000-0000-000000000304', '+79990000004',
     '$2b$10$TJNRlfE32rutxNKJ/HZAAO9ZZPab57ufR7tQNGucR.Rn0AMzxVrNy',
     '00000000-0000-0000-0000-000000000104', NULL, true,
     now() - interval '2 days'),
    ('00000000-0000-0000-0000-000000000311', 'receiver1',
     '$2b$10$J/lUFCgDZv/3LGEzFfBowe1KgtHYVnMh54aoZAiQxf.6niqhsGuku',
     NULL, '00000000-0000-0000-0000-000000000201', true, now()),
    ('00000000-0000-0000-0000-000000000312', 'receiver2',
     '$2b$10$J/lUFCgDZv/3LGEzFfBowe1KgtHYVnMh54aoZAiQxf.6niqhsGuku',
     NULL, '00000000-0000-0000-0000-000000000202', true, now()),
    ('00000000-0000-0000-0000-000000000313', 'cutter1',
     '$2b$10$GrUVLh9jctIlhlXfdZBUbeg42jT0hyPAKQ0aBNWgKBzO8SReGeALi',
     NULL, '00000000-0000-0000-0000-000000000203', true, now()),
    ('00000000-0000-0000-0000-000000000314', 'cutter2',
     '$2b$10$GrUVLh9jctIlhlXfdZBUbeg42jT0hyPAKQ0aBNWgKBzO8SReGeALi',
     NULL, '00000000-0000-0000-0000-000000000204', true, now()),
    ('00000000-0000-0000-0000-000000000315', 'seamstress1',
     '$2b$10$yj4o6RQ/KKsMfa2gysoouu747G3oZ6uiQV8GYFnwyJgwU/.y7MWA.',
     NULL, '00000000-0000-0000-0000-000000000205', true, now()),
    ('00000000-0000-0000-0000-000000000316', 'seamstress2',
     '$2b$10$yj4o6RQ/KKsMfa2gysoouu747G3oZ6uiQV8GYFnwyJgwU/.y7MWA.',
     NULL, '00000000-0000-0000-0000-000000000206', true, now()),
    ('00000000-0000-0000-0000-000000000317', 'storekeeper1',
     '$2b$10$fnYsvYDKuKueSsDwKIYZ8uWqJmsFOAXTZ4y/nKwkMEIxo7Xy36U.a',
     NULL, '00000000-0000-0000-0000-000000000207', true, now()),
    ('00000000-0000-0000-0000-000000000318', 'storekeeper2',
     '$2b$10$fnYsvYDKuKueSsDwKIYZ8uWqJmsFOAXTZ4y/nKwkMEIxo7Xy36U.a',
     NULL, '00000000-0000-0000-0000-000000000208', true, now()),
    ('00000000-0000-0000-0000-000000000319', 'admin1',
     '$2b$10$H6aonPj.9k0z67PnRN7eCuOblmpdwvM7hbKhti6lUfRc4KWqCq5gS',
     NULL, '00000000-0000-0000-0000-000000000209', true, now()),
    ('00000000-0000-0000-0000-000000000320', 'admin2',
     '$2b$10$H6aonPj.9k0z67PnRN7eCuOblmpdwvM7hbKhti6lUfRc4KWqCq5gS',
     NULL, '00000000-0000-0000-0000-000000000210', true, now());

INSERT INTO account_role (account_id, role_id) VALUES
    ('00000000-0000-0000-0000-000000000301', (SELECT id FROM role WHERE code = 'client')),
    ('00000000-0000-0000-0000-000000000302', (SELECT id FROM role WHERE code = 'client')),
    ('00000000-0000-0000-0000-000000000303', (SELECT id FROM role WHERE code = 'client')),
    ('00000000-0000-0000-0000-000000000304', (SELECT id FROM role WHERE code = 'client')),
    ('00000000-0000-0000-0000-000000000311', (SELECT id FROM role WHERE code = 'receiver')),
    ('00000000-0000-0000-0000-000000000312', (SELECT id FROM role WHERE code = 'receiver')),
    ('00000000-0000-0000-0000-000000000313', (SELECT id FROM role WHERE code = 'cutter')),
    ('00000000-0000-0000-0000-000000000314', (SELECT id FROM role WHERE code = 'cutter')),
    ('00000000-0000-0000-0000-000000000315', (SELECT id FROM role WHERE code = 'seamstress')),
    ('00000000-0000-0000-0000-000000000316', (SELECT id FROM role WHERE code = 'seamstress')),
    ('00000000-0000-0000-0000-000000000317', (SELECT id FROM role WHERE code = 'storekeeper')),
    ('00000000-0000-0000-0000-000000000318', (SELECT id FROM role WHERE code = 'storekeeper')),
    ('00000000-0000-0000-0000-000000000319', (SELECT id FROM role WHERE code = 'admin')),
    ('00000000-0000-0000-0000-000000000320', (SELECT id FROM role WHERE code = 'admin'));

-- --------------------------------------------------------------- материалы
INSERT INTO material (id, sku, name, unit, price, stock_qty)
VALUES
    ('00000000-0000-0000-0000-000000000401', 'MAT-001',
     'Ткань шерстяная', 'м²', 1500, 20),
    ('00000000-0000-0000-0000-000000000402', 'MAT-002',
     'Ткань хлопковая', 'м²', 800, 15),
    ('00000000-0000-0000-0000-000000000403', 'MAT-003',
     'Подкладочная ткань', 'м²', 500, 12),
    ('00000000-0000-0000-0000-000000000404', 'MAT-004',
     'Молния 20 см', 'шт', 60, 30),
    ('00000000-0000-0000-0000-000000000405', 'MAT-005',
     'Нитки', 'катушка', 120, 40),
    ('00000000-0000-0000-0000-000000000406', 'MAT-006',
     'Пуговицы', 'шт', 15, 100);

-- --------------------------------------------------------------- карточки
-- Изделия: работа, нормы и необходимость замера задаются карточкой изделия.
INSERT INTO card
    (id, code, kind, name, category, description, approx_work_price,
     duration_days, requires_measurement)
VALUES
    ('00000000-0000-0000-0000-000000000501', 'garment_dress', 'garment',
     'Платье', 'Платья',
     'Платье по индивидуальным меркам', 3000, 7, true),
    ('00000000-0000-0000-0000-000000000502', 'garment_shirt', 'garment',
     'Рубашка', 'Рубашки',
     'Рубашка по индивидуальным меркам', 1800, 5, true),
    ('00000000-0000-0000-0000-000000000503', 'garment_trousers', 'garment',
     'Брюки', 'Брюки',
     'Брюки по индивидуальным меркам', 2200, 6, true),
    ('00000000-0000-0000-0000-000000000504', 'service_hem', 'service',
     'Укорачивание брюк', 'Ремонт',
     'Укорачивание брюк без снятия замера', 800, 1, false),
    ('00000000-0000-0000-0000-000000000505', 'service_zipper', 'service',
     'Замена молнии', 'Ремонт',
     'Замена молнии без снятия замера', 600, 1, false),
    ('00000000-0000-0000-0000-000000000506', 'service_fit', 'service',
     'Подгонка по фигуре', 'Ремонт',
     'Подгонка изделия по фигуре', 1000, 1, true),
    ('00000000-0000-0000-0000-000000000507', 'service_buttons', 'service',
     'Замена пуговиц', 'Ремонт',
     'Замена пуговиц без снятия замера', 200, 1, false);

INSERT INTO card_measurement_field
    (card_id, name, unit, hint, field_type, required, sort_order)
VALUES
    ('00000000-0000-0000-0000-000000000501', 'Рост', 'см',
     'Измеряется без обуви', 'number', true, 1),
    ('00000000-0000-0000-0000-000000000501', 'Обхват груди', 'см',
     'По наиболее выступающим точкам', 'number', true, 2),
    ('00000000-0000-0000-0000-000000000501', 'Обхват талии', 'см',
     'По естественной линии талии', 'number', true, 3),
    ('00000000-0000-0000-0000-000000000501', 'Обхват бёдер', 'см',
     'По наиболее выступающим точкам', 'number', true, 4),
    ('00000000-0000-0000-0000-000000000501', 'Длина спинки', 'см',
     'От седьмого шейного позвонка до талии', 'number', true, 5),
    ('00000000-0000-0000-0000-000000000501', 'Длина рукава', 'см',
     'От плечевой точки до запястья', 'number', true, 6),
    ('00000000-0000-0000-0000-000000000502', 'Обхват шеи', 'см',
     'По основанию шеи', 'number', true, 1),
    ('00000000-0000-0000-0000-000000000502', 'Обхват груди', 'см',
     'По наиболее выступающим точкам', 'number', true, 2),
    ('00000000-0000-0000-0000-000000000502', 'Обхват талии', 'см',
     'По естественной линии талии', 'number', true, 3),
    ('00000000-0000-0000-0000-000000000502', 'Обхват бёдер', 'см',
     'По наиболее выступающим точкам', 'number', true, 4),
    ('00000000-0000-0000-0000-000000000502', 'Длина изделия', 'см',
     'От плечевой точки до низа', 'number', true, 5),
    ('00000000-0000-0000-0000-000000000502', 'Длина рукава', 'см',
     'От плечевой точки до запястья', 'number', true, 6),
    ('00000000-0000-0000-0000-000000000503', 'Обхват талии', 'см',
     'По естественной линии талии', 'number', true, 1),
    ('00000000-0000-0000-0000-000000000503', 'Обхват бёдер', 'см',
     'По наиболее выступающим точкам', 'number', true, 2),
    ('00000000-0000-0000-0000-000000000503', 'Высота сидения', 'см',
     'Сидя, от линии талии до поверхности', 'number', true, 3),
    ('00000000-0000-0000-0000-000000000503', 'Длина по боку', 'см',
     'От талии до низа брюк', 'number', true, 4),
    ('00000000-0000-0000-0000-000000000503', 'Длина по внутреннему шву',
     'см', 'От паха до низа брюк', 'number', true, 5),
    ('00000000-0000-0000-0000-000000000504', 'Сколько отрезать', 'см',
     'Укажите длину, которую нужно убрать', 'number', true, 1),
    ('00000000-0000-0000-0000-000000000504', 'Примечание', NULL,
     'Дополнительные пожелания', 'text', false, 2),
    ('00000000-0000-0000-0000-000000000505', 'Длина молнии', 'см',
     'Укажите длину новой молнии', 'number', true, 1),
    ('00000000-0000-0000-0000-000000000505', 'Тип и цвет', NULL,
     'Например: металл, тёмно-синий', 'text', true, 2),
    ('00000000-0000-0000-0000-000000000506', 'Что подогнать', NULL,
     'Опишите, что нужно изменить', 'text', true, 1),
    ('00000000-0000-0000-0000-000000000507', 'Количество пуговиц', 'шт',
     'Сколько пуговиц заменить', 'number', true, 1),
    ('00000000-0000-0000-0000-000000000507', 'Примечание', NULL,
     'Тип, цвет или пожелания', 'text', false, 2);

INSERT INTO card_material_norm (card_id, material_id, quantity) VALUES
    ('00000000-0000-0000-0000-000000000501', '00000000-0000-0000-0000-000000000401', 2.5),
    ('00000000-0000-0000-0000-000000000501', '00000000-0000-0000-0000-000000000403', 1.0),
    ('00000000-0000-0000-0000-000000000501', '00000000-0000-0000-0000-000000000404', 1),
    ('00000000-0000-0000-0000-000000000501', '00000000-0000-0000-0000-000000000405', 2),
    ('00000000-0000-0000-0000-000000000502', '00000000-0000-0000-0000-000000000402', 1.8),
    ('00000000-0000-0000-0000-000000000502', '00000000-0000-0000-0000-000000000406', 7),
    ('00000000-0000-0000-0000-000000000502', '00000000-0000-0000-0000-000000000405', 1.5),
    ('00000000-0000-0000-0000-000000000503', '00000000-0000-0000-0000-000000000401', 1.6),
    ('00000000-0000-0000-0000-000000000503', '00000000-0000-0000-0000-000000000404', 1),
    ('00000000-0000-0000-0000-000000000503', '00000000-0000-0000-0000-000000000405', 1),
    ('00000000-0000-0000-0000-000000000503', '00000000-0000-0000-0000-000000000406', 1),
    ('00000000-0000-0000-0000-000000000504', '00000000-0000-0000-0000-000000000405', 0.5),
    ('00000000-0000-0000-0000-000000000505', '00000000-0000-0000-0000-000000000404', 1),
    ('00000000-0000-0000-0000-000000000505', '00000000-0000-0000-0000-000000000405', 1),
    ('00000000-0000-0000-0000-000000000506', '00000000-0000-0000-0000-000000000405', 0.5);

-- --------------------------------------------------------------- графики и слоты
INSERT INTO work_schedule
    (employee_id, weekday, start_time, end_time, slot_minutes, valid_from,
     valid_to, created_by)
SELECT '00000000-0000-0000-0000-000000000203', d, '09:00', '18:00',
       60, current_date + 1, current_date + 14,
       '00000000-0000-0000-0000-000000000209'
  FROM generate_series(1, 5) AS d;

INSERT INTO work_schedule
    (employee_id, weekday, start_time, end_time, slot_minutes, valid_from,
     valid_to, created_by)
SELECT '00000000-0000-0000-0000-000000000204', d, '10:00', '19:00',
       60, current_date + 1, current_date + 14,
       '00000000-0000-0000-0000-000000000209'
  FROM generate_series(1, 5) AS d;

SELECT set_config('app.account_id',
                  '00000000-0000-0000-0000-000000000319', false);
SELECT fn_generate_slots(id, current_date + 1, current_date + 10)
  FROM work_schedule;

-- --------------------------------------------------------------- шаблоны уведомлений
INSERT INTO notification_template
    (id, code, name, audience, title_template, body_template,
     is_manual, active)
VALUES
    ('00000000-0000-0000-0000-000000000701', 'materials_priced',
     'Стоимость материалов', 'client',
     'Стоимость материалов по заказу {{order_number}}',
     'Аванс по заказу {{order_number}}: {{advance}}. Оплатите его, чтобы начать закупку.',
     false, true),
    ('00000000-0000-0000-0000-000000000702', 'materials_arrived',
     'Материалы поступили', 'client',
     'Материалы по заказу {{order_number}} готовы',
     'Материалы по заказу {{order_number}} поступили. Выберите время замера.',
     false, true),
    ('00000000-0000-0000-0000-000000000703', 'fitting_required',
     'Требуется примерка', 'client',
     'Назначена примерка по заказу {{order_number}}',
     'По заказу {{order_number}} требуется примерка. Выберите удобное время.',
     false, true),
    ('00000000-0000-0000-0000-000000000704', 'order_ready',
     'Заказ готов', 'client',
     'Заказ {{order_number}} готов к выдаче',
     'Заказ {{order_number}} готов к выдаче. Итоговая стоимость: {{final_total}}. Остаток: {{balance}}.',
     false, true),
    ('00000000-0000-0000-0000-000000000705', 'appointment_cancelled',
     'Запись отменена', 'client',
     'Запись по заказу {{order_number}} отменена',
     'Запись на {{kind}} по заказу {{order_number}} отменена. Выберите новое время.',
     false, true),
    ('00000000-0000-0000-0000-000000000706', 'manual_delay',
     'Задержка или обстоятельства', 'client',
     'Изменение по заказу {{order_number}}',
     '{{comment}}',
     true, true),
    ('00000000-0000-0000-0000-000000000707', 'new_purchase_request',
     'Новая заявка на закупку', 'staff',
     'Новая заявка на закупку',
     'Заказ {{order_number}}: запрошен материал «{{material}}», {{quantity}} {{unit}}. Заявитель: {{employee}}.',
     false, true),
    ('00000000-0000-0000-0000-000000000708', 'new_issue_request',
     'Новая заявка на выдачу', 'staff',
     'Новая заявка на выдачу',
     'Заказ {{order_number}}: материал «{{material}}», {{quantity}} {{unit}}. Получатель: {{employee}}.',
     false, true);

-- --------------------------------------------------------------- заказы
SELECT set_config('app.account_id',
                  '00000000-0000-0000-0000-000000000311', false);

-- Заказ 1: новый пошив платья без дополнительных услуг.
SELECT fn_create_order(
    '00000000-0000-0000-0000-000000000101',
    '00000000-0000-0000-0000-000000000203',
    '00000000-0000-0000-0000-000000000501',
    NULL, NULL, '[]'::jsonb, '[]'::jsonb, 'seed-order-1');

SELECT fn_register_payment(
    (SELECT id FROM customer_order WHERE idempotency_key = 'seed-order-1'),
    'advance', 3775, 'cash', 'Аванс по заказу', 'seed-pay-1');

SELECT set_config('app.account_id',
                  '00000000-0000-0000-0000-000000000301', false);
SELECT fn_book_slot(
    (SELECT id FROM customer_order WHERE idempotency_key = 'seed-order-1'),
    (SELECT id FROM appointment_slot
      WHERE cutter_id = '00000000-0000-0000-0000-000000000203'
        AND status = 'free'
        AND starts_at > now()
      ORDER BY starts_at LIMIT 1),
    'measurement', 'seed-app-1');

-- Заказ 2: ремонт без замера. Услуга «Укорачивание брюк».
SELECT set_config('app.account_id',
                  '00000000-0000-0000-0000-000000000311', false);
SELECT fn_create_order(
    '00000000-0000-0000-0000-000000000102',
    '00000000-0000-0000-0000-000000000204',
    NULL, 'Брюки клиента', 'Тёмно-синие брюки',
    '[{"card_id":"00000000-0000-0000-0000-000000000504","quantity":1}]'::jsonb,
    '[]'::jsonb, 'seed-order-2');

SELECT fn_add_note(
    (SELECT id FROM customer_order WHERE idempotency_key = 'seed-order-2'),
    'client_wish', 'Клиент просит укоротить брюки на 4 см и сохранить подгиб.');

SELECT fn_register_payment(
    (SELECT id FROM customer_order WHERE idempotency_key = 'seed-order-2'),
    'advance', 430, 'card', 'Аванс по заказу', 'seed-pay-2');

SELECT fn_save_order_fields(
    (SELECT id FROM customer_order WHERE idempotency_key = 'seed-order-2'),
    jsonb_build_object(
        (SELECT id::text FROM order_measurement_field
          WHERE order_id = (SELECT id FROM customer_order
                             WHERE idempotency_key = 'seed-order-2')
            AND name = 'Сколько отрезать'),
        jsonb_build_object('value_num', 4,
                           'note', 'Укоротить на 4 см, подгиб сохранить')),
    'Параметры услуги');

-- Заказ 3: новый пошив рубашки; позже появляется новый материал.
SELECT fn_create_order(
    '00000000-0000-0000-0000-000000000104',
    NULL,
    '00000000-0000-0000-0000-000000000502',
    NULL, NULL, '[]'::jsonb, '[]'::jsonb, 'seed-order-3');

SELECT fn_create_new_material_request(
    (SELECT id FROM customer_order WHERE idempotency_key = 'seed-order-3'),
    'Шелковая лента', 'м', 2, 'Ткацкая лавка',
    'Отделка рубашки', 'seed-purchase-1');

-- --------------------------------------------------------------- уведомления
INSERT INTO notification (account_id, order_id, title, body, action_type)
SELECT '00000000-0000-0000-0000-000000000301',
       o.id,
       'Запись на замер',
       'Вы записаны на замер по заказу ' || o.number || ' на '
           || to_char(s.starts_at AT TIME ZONE 'Europe/Moscow',
                      'DD.MM.YYYY HH24:MI') || '.',
       'reschedule'
  FROM customer_order o
  JOIN appointment a ON a.order_id = o.id AND a.kind = 'measurement'
  JOIN appointment_slot s ON s.id = a.slot_id
 WHERE o.idempotency_key = 'seed-order-1'
   AND a.status = 'booked'
 LIMIT 1;

INSERT INTO notification (account_id, order_id, title, body)
SELECT '00000000-0000-0000-0000-000000000317',
       NULL,
       'Новая заявка на закупку',
       'Заказ ' || o.number
           || ': запрошен материал «Шелковая лента», 2 м. Заявитель: '
           || e.last_name || ' ' || e.first_name || '.'
  FROM purchase_request pr
  JOIN customer_order o ON o.id = pr.order_id
  JOIN employee e ON e.id = pr.requested_by
 WHERE pr.idempotency_key = 'seed-purchase-1'
 LIMIT 1;

SELECT set_config('app.account_id', '', false);
COMMIT;
