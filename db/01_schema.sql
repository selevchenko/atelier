-- =====================================================================
-- 01_schema.sql — структура БД «Ателье» версии 2.0
-- =====================================================================
SET search_path TO atelier, public;

-- --------------------------------------------------------------- перечисления
CREATE TYPE card_kind AS ENUM ('garment', 'service');
CREATE TYPE field_type AS ENUM ('number', 'text');
CREATE TYPE order_status AS ENUM (
    'created',
    'awaiting_payment',
    'awaiting_materials',
    'awaiting_measurement',
    'in_progress',
    'awaiting_fitting',
    'quality_check',
    'ready',
    'issued',
    'cancelled'
);
CREATE TYPE order_action AS ENUM (
    'none',
    'measurement',
    'cutting',
    'sewing',
    'rework',
    'fitting',
    'quality_check'
);
CREATE TYPE garment_kind AS ENUM ('new_tailoring', 'repair');
CREATE TYPE payment_kind AS ENUM ('advance', 'final');
CREATE TYPE payment_method AS ENUM ('cash', 'card', 'transfer');
CREATE TYPE material_source AS ENUM ('warehouse', 'client');
CREATE TYPE purchase_status AS ENUM (
    'created',
    'price_set',
    'awaiting_payment',
    'purchasing',
    'received',
    'cancelled'
);
CREATE TYPE issue_status AS ENUM ('created', 'issued', 'cancelled');
CREATE TYPE stock_movement_kind AS ENUM (
    'receipt',
    'adjustment',
    'reserve',
    'reserve_release',
    'issue'
);
CREATE TYPE sms_purpose AS ENUM ('activation', 'password_reset');
CREATE TYPE note_type AS ENUM (
    'client_wish',
    'tech_spec',
    'fitting_note',
    'internal'
);
CREATE TYPE appointment_kind AS ENUM ('measurement', 'fitting');
CREATE TYPE appointment_status AS ENUM (
    'booked',
    'completed',
    'cancelled',
    'no_show'
);
CREATE TYPE slot_status AS ENUM ('free', 'booked', 'unavailable');
CREATE TYPE notification_audience AS ENUM ('client', 'staff');

-- --------------------------------------------------------------- роли
CREATE TABLE role (
    id       smallint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    code     text NOT NULL,
    name     text NOT NULL,
    CONSTRAINT uq_role_code UNIQUE (code),
    CONSTRAINT chk_role_code CHECK (code ~ '^[a-z_]+$'),
    CONSTRAINT chk_role_name CHECK (char_length(btrim(name)) BETWEEN 1 AND 100)
);
COMMENT ON TABLE role IS 'Роли пользователей приложения';
COMMENT ON COLUMN role.code IS
    'client, receiver, cutter, seamstress, storekeeper, admin';

INSERT INTO role (code, name) VALUES
    ('client', 'Клиент'),
    ('receiver', 'Приёмщик'),
    ('cutter', 'Закройщик'),
    ('seamstress', 'Швея'),
    ('storekeeper', 'Кладовщик'),
    ('admin', 'Администратор');

-- --------------------------------------------------------------- клиенты
CREATE TABLE client (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    last_name    text NOT NULL,
    first_name   text NOT NULL,
    patronymic   text,
    phone        text NOT NULL,
    email        text,
    address      text,
    consent_pd   boolean NOT NULL DEFAULT false,
    consent_at   timestamptz,
    created_at   timestamptz NOT NULL DEFAULT now(),
    updated_at   timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_client_phone UNIQUE (phone),
    CONSTRAINT chk_client_last_name
        CHECK (char_length(btrim(last_name)) BETWEEN 1 AND 100),
    CONSTRAINT chk_client_first_name
        CHECK (char_length(btrim(first_name)) BETWEEN 1 AND 100),
    CONSTRAINT chk_client_phone
        CHECK (phone ~ '^\+?[0-9][0-9 ()-]{9,19}$'),
    CONSTRAINT chk_client_email CHECK (
        email IS NULL OR
        email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$'),
    CONSTRAINT chk_client_consent
        CHECK (NOT consent_pd OR consent_at IS NOT NULL)
);
COMMENT ON TABLE client IS 'Клиент ателье; создаётся приёмщиком или администратором';
COMMENT ON COLUMN client.consent_pd IS 'Согласие на обработку персональных данных';

-- --------------------------------------------------------------- сотрудники
CREATE TABLE employee (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    last_name   text NOT NULL,
    first_name  text NOT NULL,
    patronymic  text,
    phone       text NOT NULL,
    email       text,
    hired_at    date NOT NULL DEFAULT CURRENT_DATE,
    active      boolean NOT NULL DEFAULT true,
    created_at  timestamptz NOT NULL DEFAULT now(),
    updated_at  timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_employee_phone UNIQUE (phone),
    CONSTRAINT chk_employee_last_name
        CHECK (char_length(btrim(last_name)) BETWEEN 1 AND 100),
    CONSTRAINT chk_employee_first_name
        CHECK (char_length(btrim(first_name)) BETWEEN 1 AND 100),
    CONSTRAINT chk_employee_phone
        CHECK (phone ~ '^\+?[0-9][0-9 ()-]{9,19}$'),
    CONSTRAINT chk_employee_email CHECK (
        email IS NULL OR
        email ~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$')
);
COMMENT ON TABLE employee IS 'Сотрудник ателье';

-- --------------------------------------------------------------- учётные записи
CREATE TABLE account (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    login          text NOT NULL,
    password_hash  text,
    client_id      uuid REFERENCES client (id) ON DELETE RESTRICT,
    employee_id    uuid REFERENCES employee (id) ON DELETE RESTRICT,
    active         boolean NOT NULL DEFAULT true,
    activated_at   timestamptz,
    blocked_until  date,
    block_reason   text,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_account_login UNIQUE (login),
    CONSTRAINT uq_account_client UNIQUE (client_id),
    CONSTRAINT uq_account_employee UNIQUE (employee_id),
    CONSTRAINT chk_account_login
        CHECK (char_length(btrim(login)) BETWEEN 3 AND 64),
    CONSTRAINT chk_account_password
        CHECK (password_hash IS NULL OR char_length(password_hash) >= 20),
    CONSTRAINT chk_account_owner
        CHECK (num_nonnulls(client_id, employee_id) = 1),
    CONSTRAINT chk_account_activated
        CHECK (activated_at IS NULL OR password_hash IS NOT NULL),
    CONSTRAINT chk_account_block
        CHECK (
            (blocked_until IS NULL AND block_reason IS NULL)
            OR (blocked_until IS NOT NULL AND block_reason IS NOT NULL
                AND char_length(btrim(block_reason)) > 0)
        )
);
COMMENT ON TABLE account IS
    'Учётная запись клиента или сотрудника. Для клиента login — телефон';
COMMENT ON COLUMN account.activated_at IS
    'Время активации клиентом; у сотрудника заполняется при создании';
COMMENT ON COLUMN account.password_hash IS 'bcrypt; у неактивированного клиента может быть NULL';
COMMENT ON COLUMN account.blocked_until IS
    'Дата окончания временной блокировки включительно (МСК); NULL — блокировки нет';
COMMENT ON COLUMN account.block_reason IS 'Причина временной блокировки сотрудника';

CREATE TABLE account_role (
    account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
    role_id     smallint NOT NULL REFERENCES role (id) ON DELETE CASCADE,
    granted_at  timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (account_id, role_id)
);
COMMENT ON TABLE account_role IS 'Роль учётной записи; в прототипе одна активная роль';

CREATE TABLE session (
    id          uuid PRIMARY KEY,
    account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
    created_at  timestamptz NOT NULL DEFAULT now(),
    expires_at  timestamptz NOT NULL,
    revoked_at  timestamptz,
    CONSTRAINT chk_session_expiry CHECK (expires_at > created_at)
);
COMMENT ON TABLE session IS
    'Серверная сессия; id совпадает с jti токена, отзыв выполняется через revoked_at';
CREATE INDEX idx_session_account ON session (account_id);
CREATE INDEX idx_session_expiry ON session (expires_at);

CREATE TABLE sms_code (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
    purpose     sms_purpose NOT NULL,
    code_hash   text NOT NULL,
    expires_at  timestamptz NOT NULL,
    attempts    integer NOT NULL DEFAULT 0,
    consumed_at timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_sms_attempts CHECK (attempts BETWEEN 0 AND 10),
    CONSTRAINT chk_sms_expiry CHECK (expires_at > created_at)
);
COMMENT ON TABLE sms_code IS
    'Код подтверждения. В прототипе код дополнительно возвращается в debug-поле';
CREATE INDEX idx_sms_code_account ON sms_code (account_id, purpose, created_at DESC);

-- --------------------------------------------------------------- материалы и карточки
CREATE TABLE material (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    sku           text NOT NULL,
    name          text NOT NULL,
    unit          text NOT NULL,
    price         numeric(12, 2),
    stock_qty     numeric(12, 3) NOT NULL DEFAULT 0,
    reserved_qty  numeric(12, 3) NOT NULL DEFAULT 0,
    active        boolean NOT NULL DEFAULT true,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_material_sku UNIQUE (sku),
    CONSTRAINT chk_material_name CHECK (char_length(btrim(name)) BETWEEN 1 AND 200),
    CONSTRAINT chk_material_unit CHECK (char_length(btrim(unit)) BETWEEN 1 AND 20),
    CONSTRAINT chk_material_price CHECK (price IS NULL OR price >= 0),
    CONSTRAINT chk_material_stock CHECK (stock_qty >= 0),
    CONSTRAINT chk_material_reserved
        CHECK (reserved_qty >= 0)
);
COMMENT ON TABLE material IS 'Материал (ткань, фурнитура, расходник)';
COMMENT ON COLUMN material.price IS
    'Текущая цена; NULL до назначения кладовщиком по заявке на закупку';
COMMENT ON COLUMN material.stock_qty IS 'Физический остаток; меняется только движениями';
COMMENT ON COLUMN material.reserved_qty IS 'Зарезервировано под активные заказы';

CREATE TABLE card (
    id                  uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code                text NOT NULL,
    kind                card_kind NOT NULL,
    name                text NOT NULL,
    category            text,
    description         text,
    approx_work_price   numeric(12, 2) NOT NULL DEFAULT 0,
    duration_days       integer NOT NULL DEFAULT 1,
    requires_measurement boolean NOT NULL DEFAULT false,
    active              boolean NOT NULL DEFAULT true,
    created_at          timestamptz NOT NULL DEFAULT now(),
    updated_at          timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_card_code UNIQUE (code),
    CONSTRAINT chk_card_name CHECK (char_length(btrim(name)) BETWEEN 1 AND 200),
    CONSTRAINT chk_card_price CHECK (approx_work_price >= 0),
    CONSTRAINT chk_card_duration CHECK (duration_days BETWEEN 1 AND 365)
);
COMMENT ON TABLE card IS
    'Шаблон изделия или услуги: описание, примерная работа, поля замеров и нормы';
COMMENT ON COLUMN card.requires_measurement IS
    'Нужна ли карточке запись на замер; для простых услуг может быть false';

CREATE TABLE card_measurement_field (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    card_id     uuid NOT NULL REFERENCES card (id) ON DELETE CASCADE,
    name        text NOT NULL,
    unit        text,
    hint        text,
    field_type  field_type NOT NULL DEFAULT 'number',
    required    boolean NOT NULL DEFAULT true,
    sort_order  integer NOT NULL DEFAULT 0,
    CONSTRAINT chk_field_name CHECK (char_length(btrim(name)) BETWEEN 1 AND 120),
    CONSTRAINT chk_field_unit
        CHECK (field_type <> 'number' OR (unit IS NOT NULL AND char_length(btrim(unit)) >= 1))
);
COMMENT ON TABLE card_measurement_field IS 'Поле замера, принадлежащее карточке';

CREATE TABLE card_material_norm (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    card_id     uuid NOT NULL REFERENCES card (id) ON DELETE CASCADE,
    material_id uuid NOT NULL REFERENCES material (id) ON DELETE RESTRICT,
    quantity    numeric(12, 3) NOT NULL,
    CONSTRAINT chk_norm_quantity CHECK (quantity > 0),
    CONSTRAINT uq_norm_card_material UNIQUE (card_id, material_id)
);
COMMENT ON TABLE card_material_norm IS 'Норма расхода материала на одну единицу карточки';

-- --------------------------------------------------------------- заказы
CREATE SEQUENCE order_number_seq START WITH 1 INCREMENT BY 1;

CREATE TABLE customer_order (
    id                       uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    number                   text NOT NULL DEFAULT (
        'АТ-' || to_char(CURRENT_DATE, 'YYYY') || '-' ||
        lpad(nextval('atelier.order_number_seq')::text, 6, '0')),
    client_id                uuid NOT NULL REFERENCES client (id) ON DELETE RESTRICT,
    created_by               uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    cutter_id                uuid REFERENCES employee (id) ON DELETE RESTRICT,
    status                   order_status NOT NULL DEFAULT 'created',
    current_action           order_action NOT NULL DEFAULT 'none',
    requires_measurement     boolean NOT NULL DEFAULT false,
    responsible_role_code    text NOT NULL DEFAULT 'receiver'
        REFERENCES role (code) ON DELETE RESTRICT,
    responsible_employee_id  uuid REFERENCES employee (id) ON DELETE RESTRICT,
    materials_total          numeric(12, 2) NOT NULL DEFAULT 0,
    work_estimated           numeric(12, 2) NOT NULL DEFAULT 0,
    advance_required         numeric(12, 2),
    final_work_price         numeric(12, 2),
    final_total              numeric(12, 2),
    cancellation_reason      text,
    issued_at                timestamptz,
    created_at               timestamptz NOT NULL DEFAULT now(),
    updated_at               timestamptz NOT NULL DEFAULT now(),
    idempotency_key          text,
    idempotency_fingerprint  text,
    CONSTRAINT uq_order_number UNIQUE (number),
    CONSTRAINT uq_order_idempotency UNIQUE (idempotency_key),
    CONSTRAINT chk_order_materials CHECK (materials_total >= 0),
    CONSTRAINT chk_order_work CHECK (work_estimated >= 0),
    CONSTRAINT chk_order_advance CHECK (
        advance_required IS NULL OR advance_required >= 0),
    CONSTRAINT chk_order_final_work CHECK (
        final_work_price IS NULL OR final_work_price >= 0),
    CONSTRAINT chk_order_final_total CHECK (
        final_total IS NULL OR final_total >= 0),
    CONSTRAINT chk_order_issued CHECK (
        status <> 'issued' OR issued_at IS NOT NULL),
    CONSTRAINT chk_order_idempotency_key CHECK (
        idempotency_key IS NULL OR
        char_length(idempotency_key) BETWEEN 8 AND 128)
);
COMMENT ON TABLE customer_order IS
    'Заказ на изготовление или ремонт одного изделия';
COMMENT ON COLUMN customer_order.status IS
    'created=оформлен, awaiting_payment=ожидает оплаты, awaiting_materials=ожидает материалы,
     awaiting_measurement=ожидает записи на замер, in_progress=в работе,
     awaiting_fitting=ожидает примерки, quality_check=на проверке,
     ready=готов к выдаче, issued=выдан, cancelled=отменён';
COMMENT ON COLUMN customer_order.current_action IS
    'Текущее производственное действие; не задаёт жёсткий маршрут';
COMMENT ON COLUMN customer_order.advance_required IS
    'NULL до определения цен всех материалов; затем 50% от материалов и примерной работы';
COMMENT ON COLUMN customer_order.final_total IS
    'Заполняется после окончательной стоимости работ; не ниже аванса';
CREATE INDEX idx_order_client ON customer_order (client_id);
CREATE INDEX idx_order_status ON customer_order (status);
CREATE INDEX idx_order_cutter ON customer_order (cutter_id);
CREATE INDEX idx_order_responsible ON customer_order (responsible_role_code);

CREATE TABLE order_garment (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id     uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    kind         garment_kind NOT NULL,
    card_id      uuid REFERENCES card (id) ON DELETE RESTRICT,
    name         text NOT NULL,
    description  text,
    created_at   timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_order_garment UNIQUE (order_id),
    CONSTRAINT chk_garment_name CHECK (char_length(btrim(name)) BETWEEN 1 AND 200),
    CONSTRAINT chk_garment_card CHECK (
        (kind = 'new_tailoring' AND card_id IS NOT NULL) OR
        (kind = 'repair' AND card_id IS NULL))
);
COMMENT ON TABLE order_garment IS
    'Одна строка изделия на заказ: новый пошив из карточки или вещь клиента';

CREATE TABLE order_service (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id         uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    card_id          uuid REFERENCES card (id) ON DELETE SET NULL,
    name             text NOT NULL,
    description      text,
    quantity         numeric(12, 3) NOT NULL DEFAULT 1,
    estimated_price  numeric(12, 2) NOT NULL DEFAULT 0,
    sort_order       integer NOT NULL DEFAULT 0,
    created_at       timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_service_name CHECK (char_length(btrim(name)) BETWEEN 1 AND 200),
    CONSTRAINT chk_service_qty CHECK (quantity > 0),
    CONSTRAINT chk_service_price CHECK (estimated_price >= 0)
);
COMMENT ON TABLE order_service IS
    'Услуга заказа; у заказа должна быть минимум одна услуга';
CREATE INDEX idx_order_service_order ON order_service (order_id);

CREATE TABLE order_material (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id      uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    material_id   uuid REFERENCES material (id) ON DELETE RESTRICT,
    name          text NOT NULL,
    unit          text NOT NULL,
    required_qty  numeric(12, 3) NOT NULL,
    unit_price    numeric(12, 2),
    source        material_source NOT NULL DEFAULT 'warehouse',
    reserved_qty  numeric(12, 3) NOT NULL DEFAULT 0,
    issued_qty    numeric(12, 3) NOT NULL DEFAULT 0,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_order_material_qty CHECK (required_qty > 0),
    CONSTRAINT chk_order_material_price CHECK (unit_price IS NULL OR unit_price >= 0),
    CONSTRAINT chk_order_material_reserved
        CHECK (reserved_qty >= 0 AND reserved_qty <= required_qty),
    CONSTRAINT chk_order_material_issued
        CHECK (issued_qty >= 0 AND issued_qty <= required_qty),
    CONSTRAINT chk_order_material_warehouse CHECK (
        (source = 'warehouse' AND material_id IS NOT NULL) OR
        (source = 'client' AND material_id IS NULL AND unit_price IS NULL)),
    CONSTRAINT chk_order_material_client_reserved CHECK (
        source = 'warehouse' OR (reserved_qty = 0 AND issued_qty <= required_qty)),
    CONSTRAINT uq_order_material_line UNIQUE (order_id, material_id, source)
);
COMMENT ON TABLE order_material IS
    'Потребность заказа в материале; клиентский материал не входит в складской остаток';
CREATE INDEX idx_order_material_order ON order_material (order_id);
CREATE INDEX idx_order_material_material ON order_material (material_id);

CREATE TABLE order_measurement (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id    uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    taken_by    uuid REFERENCES employee (id) ON DELETE RESTRICT,
    taken_at    timestamptz,
    note        text,
    created_at  timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_order_measurement UNIQUE (order_id)
);
COMMENT ON TABLE order_measurement IS 'Факт снятия замера по заказу';

CREATE TABLE order_measurement_field (
    id           uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id     uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    card_id      uuid REFERENCES card (id) ON DELETE SET NULL,
    card_name    text NOT NULL,
    field_id     uuid REFERENCES card_measurement_field (id) ON DELETE SET NULL,
    name         text NOT NULL,
    unit         text,
    hint         text,
    field_type   field_type NOT NULL DEFAULT 'number',
    required     boolean NOT NULL DEFAULT true,
    sort_order   integer NOT NULL DEFAULT 0,
    value_num    numeric(12, 3),
    value_text   text,
    note         text,
    updated_by   uuid REFERENCES employee (id) ON DELETE RESTRICT,
    updated_at   timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_order_field_name CHECK (char_length(btrim(name)) BETWEEN 1 AND 120),
    CONSTRAINT uq_order_field UNIQUE (order_id, card_id, field_id),
    CONSTRAINT chk_order_field_value CHECK (
        (field_type = 'number' AND value_text IS NULL) OR
        (field_type = 'text' AND value_num IS NULL))
);
COMMENT ON TABLE order_measurement_field IS
    'Снимок поля замера в заказе; значения заполняет закройщик';
CREATE INDEX idx_order_measurement_field_order ON order_measurement_field (order_id);
CREATE INDEX idx_order_measurement_card ON order_measurement_field (card_id);

CREATE TABLE order_note (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id         uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    author_id        uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    author_role_code text NOT NULL REFERENCES role (code) ON DELETE RESTRICT,
    type             note_type NOT NULL,
    text             text NOT NULL,
    created_at       timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_note_text CHECK (char_length(btrim(text)) BETWEEN 1 AND 2000)
);
COMMENT ON TABLE order_note IS 'Добавляемая заметка; изменять и удалять нельзя';
CREATE INDEX idx_order_note_order ON order_note (order_id, created_at);

CREATE TABLE order_status_history (
    id           bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    order_id     uuid NOT NULL REFERENCES customer_order (id) ON DELETE CASCADE,
    from_status  order_status,
    to_status    order_status NOT NULL,
    action       order_action,
    role_code    text NOT NULL REFERENCES role (code) ON DELETE RESTRICT,
    employee_id  uuid REFERENCES employee (id) ON DELETE RESTRICT,
    comment      text,
    created_at   timestamptz NOT NULL DEFAULT now()
);
COMMENT ON TABLE order_status_history IS
    'Хронология статусов и действий; клиенту показывается без ФИО сотрудников';
CREATE INDEX idx_order_history_order ON order_status_history (order_id, created_at);

-- --------------------------------------------------------------- платежи
CREATE TABLE payment (
    id               uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id         uuid NOT NULL REFERENCES customer_order (id) ON DELETE RESTRICT,
    kind             payment_kind NOT NULL,
    amount           numeric(12, 2) NOT NULL,
    method           payment_method NOT NULL,
    purpose          text,
    paid_at          timestamptz NOT NULL DEFAULT now(),
    accepted_by      uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    idempotency_key  text,
    idempotency_fingerprint text,
    created_at       timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_payment_amount CHECK (amount > 0),
    CONSTRAINT uq_payment_order_kind UNIQUE (order_id, kind),
    CONSTRAINT uq_payment_idempotency UNIQUE (idempotency_key),
    CONSTRAINT chk_payment_idempotency CHECK (
        idempotency_key IS NULL OR
        char_length(idempotency_key) BETWEEN 8 AND 128)
);
COMMENT ON TABLE payment IS
    'Аванс и окончательный платёж; возвраты отсутствуют; записи неизменяемы';
CREATE INDEX idx_payment_order ON payment (order_id, paid_at);

-- --------------------------------------------------------------- закупки и выдача
CREATE TABLE purchase_request (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id          uuid NOT NULL REFERENCES customer_order (id) ON DELETE RESTRICT,
    order_material_id uuid NOT NULL REFERENCES order_material (id) ON DELETE RESTRICT,
    quantity          numeric(12, 3) NOT NULL,
    status            purchase_status NOT NULL DEFAULT 'created',
    unit_price        numeric(12, 2),
    supplier          text,
    note              text,
    requested_by      uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    priced_by         uuid REFERENCES employee (id) ON DELETE RESTRICT,
    priced_at         timestamptz,
    purchase_started_at timestamptz,
    received_at       timestamptz,
    cancelled_at      timestamptz,
    created_at        timestamptz NOT NULL DEFAULT now(),
    idempotency_key   text,
    idempotency_fingerprint text,
    CONSTRAINT uq_purchase_idempotency UNIQUE (idempotency_key),
    CONSTRAINT chk_purchase_qty CHECK (quantity > 0),
    CONSTRAINT chk_purchase_price CHECK (unit_price IS NULL OR unit_price >= 0),
    CONSTRAINT chk_purchase_idempotency CHECK (
        idempotency_key IS NULL OR
        char_length(idempotency_key) BETWEEN 8 AND 128)
);
COMMENT ON TABLE purchase_request IS
    'Заявка на закупку; новая позиция материала создаётся при её оформлении';
CREATE INDEX idx_purchase_order ON purchase_request (order_id, status);
CREATE INDEX idx_purchase_material ON purchase_request (order_material_id);

CREATE TABLE issue_request (
    id                uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id          uuid NOT NULL REFERENCES customer_order (id) ON DELETE RESTRICT,
    order_material_id uuid NOT NULL REFERENCES order_material (id) ON DELETE RESTRICT,
    quantity          numeric(12, 3) NOT NULL,
    employee_id       uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    requested_by      uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    issued_by         uuid REFERENCES employee (id) ON DELETE RESTRICT,
    issued_at         timestamptz,
    status            issue_status NOT NULL DEFAULT 'created',
    note              text,
    created_at        timestamptz NOT NULL DEFAULT now(),
    idempotency_key   text,
    idempotency_fingerprint text,
    CONSTRAINT uq_issue_idempotency UNIQUE (idempotency_key),
    CONSTRAINT chk_issue_qty CHECK (quantity > 0),
    CONSTRAINT chk_issue_idempotency CHECK (
        idempotency_key IS NULL OR
        char_length(idempotency_key) BETWEEN 8 AND 128)
);
COMMENT ON TABLE issue_request IS
    'Заявка на выдачу; кладовщик видит номер заказа и ФИО получателя, не клиента';
CREATE INDEX idx_issue_order ON issue_request (order_id, status);
CREATE INDEX idx_issue_material ON issue_request (order_material_id);

CREATE TABLE stock_movement (
    id                 bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    material_id        uuid NOT NULL REFERENCES material (id) ON DELETE RESTRICT,
    kind               stock_movement_kind NOT NULL,
    stock_delta        numeric(12, 3) NOT NULL DEFAULT 0,
    reserved_delta     numeric(12, 3) NOT NULL DEFAULT 0,
    order_id           uuid REFERENCES customer_order (id) ON DELETE RESTRICT,
    order_material_id  uuid REFERENCES order_material (id) ON DELETE RESTRICT,
    purchase_request_id uuid REFERENCES purchase_request (id) ON DELETE RESTRICT,
    issue_request_id   uuid REFERENCES issue_request (id) ON DELETE RESTRICT,
    employee_id        uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    basis              text NOT NULL,
    created_at         timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_stock_quantity CHECK (
        (kind = 'receipt' AND stock_delta > 0 AND reserved_delta = 0) OR
        (kind = 'adjustment' AND stock_delta <> 0 AND reserved_delta = 0) OR
        (kind = 'reserve' AND stock_delta = 0 AND reserved_delta > 0) OR
        (kind = 'reserve_release' AND stock_delta = 0 AND reserved_delta < 0) OR
        (kind = 'issue' AND stock_delta < 0 AND reserved_delta <= 0
         AND stock_delta <= reserved_delta)
    ),
    CONSTRAINT chk_stock_basis CHECK (char_length(btrim(basis)) BETWEEN 1 AND 300)
);
COMMENT ON TABLE stock_movement IS
    'Неизменяемый журнал движений: остаток и резерв меняются только здесь';
CREATE INDEX idx_stock_material ON stock_movement (material_id, created_at);
CREATE INDEX idx_stock_order ON stock_movement (order_id);

-- --------------------------------------------------------------- график и записи
CREATE TABLE work_schedule (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    employee_id   uuid NOT NULL REFERENCES employee (id) ON DELETE CASCADE,
    weekday       smallint NOT NULL,
    start_time    time NOT NULL,
    end_time      time NOT NULL,
    slot_minutes  integer NOT NULL DEFAULT 60,
    valid_from    date NOT NULL,
    valid_to      date,
    active        boolean NOT NULL DEFAULT true,
    created_by    uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    created_at    timestamptz NOT NULL DEFAULT now(),
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_schedule_weekday CHECK (weekday BETWEEN 1 AND 7),
    CONSTRAINT chk_schedule_time CHECK (end_time > start_time),
    CONSTRAINT chk_schedule_slot CHECK (slot_minutes BETWEEN 15 AND 480),
    CONSTRAINT chk_schedule_valid CHECK (valid_to IS NULL OR valid_to >= valid_from)
);
COMMENT ON TABLE work_schedule IS 'Рабочие часы и длительность слотов закройщика';
CREATE INDEX idx_schedule_employee ON work_schedule (employee_id, weekday);

CREATE TABLE appointment_slot (
    id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    cutter_id     uuid NOT NULL REFERENCES employee (id) ON DELETE CASCADE,
    schedule_id   uuid REFERENCES work_schedule (id) ON DELETE SET NULL,
    starts_at     timestamptz NOT NULL,
    ends_at       timestamptz NOT NULL,
    status        slot_status NOT NULL DEFAULT 'free',
    created_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_slot_cutter_start UNIQUE (cutter_id, starts_at),
    CONSTRAINT chk_slot_time CHECK (ends_at > starts_at)
);
COMMENT ON TABLE appointment_slot IS
    'Слот одного закройщика: free, booked или unavailable';
CREATE INDEX idx_slot_cutter ON appointment_slot (cutter_id, starts_at, status);

CREATE TABLE appointment (
    id              uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    slot_id         uuid NOT NULL REFERENCES appointment_slot (id) ON DELETE RESTRICT,
    order_id        uuid NOT NULL REFERENCES customer_order (id) ON DELETE RESTRICT,
    client_id       uuid NOT NULL REFERENCES client (id) ON DELETE RESTRICT,
    cutter_id       uuid NOT NULL REFERENCES employee (id) ON DELETE RESTRICT,
    kind            appointment_kind NOT NULL,
    status          appointment_status NOT NULL DEFAULT 'booked',
    created_by      uuid NOT NULL REFERENCES account (id) ON DELETE RESTRICT,
    cancelled_by    uuid REFERENCES account (id) ON DELETE RESTRICT,
    completed_by    uuid REFERENCES employee (id) ON DELETE RESTRICT,
    no_show_by      uuid REFERENCES employee (id) ON DELETE RESTRICT,
    cancelled_at    timestamptz,
    completed_at    timestamptz,
    no_show_at      timestamptz,
    created_at      timestamptz NOT NULL DEFAULT now(),
    idempotency_key text,
    idempotency_fingerprint text,
    CONSTRAINT uq_appointment_idempotency UNIQUE (idempotency_key),
    CONSTRAINT chk_appointment_idempotency CHECK (
        idempotency_key IS NULL OR
        char_length(idempotency_key) BETWEEN 8 AND 128)
);
COMMENT ON TABLE appointment IS
    'Запись на замер/примерку; один активный слот и один активный вид на заказ';
CREATE UNIQUE INDEX uq_appointment_active_slot
    ON appointment (slot_id) WHERE status = 'booked';
CREATE UNIQUE INDEX uq_appointment_active_order_kind
    ON appointment (order_id, kind) WHERE status = 'booked';
CREATE INDEX idx_appointment_order ON appointment (order_id, status);
CREATE INDEX idx_appointment_client ON appointment (client_id, status);

-- --------------------------------------------------------------- уведомления и аудит
CREATE TABLE notification_template (
    id             uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    code           text NOT NULL,
    name           text NOT NULL,
    audience       notification_audience NOT NULL,
    title_template text NOT NULL,
    body_template  text NOT NULL,
    is_manual      boolean NOT NULL DEFAULT false,
    active         boolean NOT NULL DEFAULT true,
    created_at     timestamptz NOT NULL DEFAULT now(),
    updated_at     timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_notification_template_code UNIQUE (code),
    CONSTRAINT chk_notification_template_name
        CHECK (char_length(btrim(name)) BETWEEN 1 AND 200)
);
COMMENT ON TABLE notification_template IS
    'Шаблон уведомления; подстановки вида {{order_number}} заменяет сервер';

CREATE TABLE notification (
    id          uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    account_id  uuid NOT NULL REFERENCES account (id) ON DELETE CASCADE,
    order_id    uuid REFERENCES customer_order (id) ON DELETE SET NULL,
    template_id uuid REFERENCES notification_template (id) ON DELETE SET NULL,
    title       text NOT NULL,
    body        text NOT NULL,
    comment     text,
    action_type text NOT NULL DEFAULT 'none',
    read_at     timestamptz,
    created_at  timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_notification_title
        CHECK (char_length(btrim(title)) BETWEEN 1 AND 200),
    CONSTRAINT chk_notification_action
        CHECK (action_type IN ('none', 'book', 'reschedule'))
);
COMMENT ON TABLE notification IS
    'Уведомление конкретной учётной записи; push в прототип не входит';
CREATE INDEX idx_notification_account ON notification (account_id, read_at, created_at DESC);
CREATE INDEX idx_notification_order ON notification (order_id);

CREATE TABLE audit_log (
    id              bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    account_id      uuid REFERENCES account (id) ON DELETE SET NULL,
    actor_role_code text REFERENCES role (code) ON DELETE SET NULL,
    order_id        uuid REFERENCES customer_order (id) ON DELETE SET NULL,
    action          text NOT NULL,
    entity          text NOT NULL,
    entity_id       text,
    details         jsonb NOT NULL DEFAULT '{}'::jsonb,
    reason          text,
    forced          boolean NOT NULL DEFAULT false,
    created_at      timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT chk_audit_action CHECK (char_length(btrim(action)) BETWEEN 1 AND 100),
    CONSTRAINT chk_audit_entity CHECK (char_length(btrim(entity)) BETWEEN 1 AND 100),
    CONSTRAINT chk_audit_reason CHECK (
        reason IS NULL OR char_length(btrim(reason)) BETWEEN 1 AND 2000)
);
COMMENT ON TABLE audit_log IS
    'Полный журнал изменений; доступен только администратору, содержит diff значений';
COMMENT ON COLUMN audit_log.details IS
    'Для UPDATE — old/new только изменённых полей; для INSERT/DELETE — полная строка';
COMMENT ON COLUMN audit_log.reason IS
    'Основание административного или принудительного действия';
COMMENT ON COLUMN audit_log.forced IS
    'Признак принудительного действия администратора';

-- --------------------------------------------------------------- индексы
CREATE INDEX idx_account_client ON account (client_id);
CREATE INDEX idx_account_employee ON account (employee_id);
CREATE INDEX idx_account_role_role ON account_role (role_id);
CREATE INDEX idx_material_active ON material (active);
CREATE INDEX idx_card_kind ON card (kind, active);
CREATE INDEX idx_card_field_card ON card_measurement_field (card_id, sort_order);
CREATE INDEX idx_card_norm_card ON card_material_norm (card_id);
CREATE INDEX idx_order_garment_order ON order_garment (order_id);
CREATE INDEX idx_order_measurement_order ON order_measurement (order_id);
CREATE INDEX idx_audit_created ON audit_log (created_at DESC);
CREATE INDEX idx_audit_entity ON audit_log (entity, created_at DESC);
CREATE INDEX idx_audit_account ON audit_log (account_id, created_at DESC);
CREATE INDEX idx_audit_order ON audit_log (order_id, created_at DESC)
    WHERE order_id IS NOT NULL;
