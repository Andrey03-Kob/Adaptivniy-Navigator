-- =====================================================================
-- База данных проекта «Адаптивный навигатор + Цифровой паспорт пассажира с ОВЗ»
-- Файл 1 из 4. Структура базы: таблицы, связи, ограничения, индексы.
-- СУБД: PostgreSQL 14 и новее.
-- =====================================================================

DROP SCHEMA IF EXISTS ovz CASCADE;
CREATE SCHEMA ovz;
SET search_path TO ovz, public;

-- ---------------------------------------------------------------------
-- СПРАВОЧНИКИ
-- ---------------------------------------------------------------------

-- Категории пассажиров с ОВЗ (от них зависят правила маршрута)
CREATE TABLE disability_categories (
    category_code   varchar(20)  PRIMARY KEY,
    name            varchar(100) NOT NULL,
    walk_speed      numeric(3,2) NOT NULL CHECK (walk_speed > 0),   -- средняя скорость, м/с
    default_channel varchar(20)  NOT NULL,
    route_rules     text         NOT NULL
);
COMMENT ON TABLE  disability_categories IS 'Категории пассажиров с ОВЗ';
COMMENT ON COLUMN disability_categories.walk_speed IS 'Средняя скорость движения, метров в секунду (для расчёта времени в пути)';

-- Способы уведомления пассажира
CREATE TABLE notify_channels (
    channel_code varchar(20)  PRIMARY KEY,
    name         varchar(100) NOT NULL
);
COMMENT ON TABLE notify_channels IS 'Способы уведомления: голос, вибрация, текст';

ALTER TABLE disability_categories
    ADD CONSTRAINT fk_category_channel FOREIGN KEY (default_channel) REFERENCES notify_channels (channel_code);

-- Терминалы аэропорта
CREATE TABLE terminals (
    terminal_code char(1)      PRIMARY KEY,
    name          varchar(100) NOT NULL,
    flight_type   varchar(40)  NOT NULL,
    floors        smallint     NOT NULL CHECK (floors BETWEEN 1 AND 5),
    is_open       boolean      NOT NULL DEFAULT true
);
COMMENT ON TABLE terminals IS 'Терминалы аэропорта Шереметьево';

-- Выходы на посадку
CREATE TABLE gates (
    gate_code        varchar(4) PRIMARY KEY,
    terminal_code    char(1)    NOT NULL REFERENCES terminals (terminal_code),
    is_international boolean    NOT NULL
);
COMMENT ON TABLE gates IS 'Выходы на посадку (номера условные, как в демо-версии)';

-- Виды помощи, которые может заказать пассажир
CREATE TABLE help_types (
    help_code varchar(20)  PRIMARY KEY,
    name      varchar(100) NOT NULL
);
COMMENT ON TABLE help_types IS 'Виды помощи пассажиру';

-- Роли сотрудников аэропорта
CREATE TABLE staff_roles (
    role_code varchar(20)  PRIMARY KEY,
    name      varchar(100) NOT NULL
);
COMMENT ON TABLE staff_roles IS 'Должности (посты) сотрудников';

-- Ролевая модель доступа по ФЗ-152: какие поля профиля видит каждая роль
CREATE TABLE role_access (
    role_code  varchar(20) NOT NULL REFERENCES staff_roles (role_code),
    field_name varchar(30) NOT NULL,
    PRIMARY KEY (role_code, field_name)
);
COMMENT ON TABLE role_access IS 'Какие поля цифрового паспорта видит сотрудник каждой роли (ФЗ-152)';

-- ---------------------------------------------------------------------
-- ПАССАЖИРЫ И ЦИФРОВОЙ ПАСПОРТ
-- ---------------------------------------------------------------------

CREATE TABLE passengers (
    passenger_id      bigserial    PRIMARY KEY,
    last_name         varchar(60)  NOT NULL,
    first_name        varchar(60)  NOT NULL,
    middle_name       varchar(60),
    gender            char(1)      NOT NULL CHECK (gender IN ('М', 'Ж')),
    birth_date        date         NOT NULL CHECK (birth_date > DATE '1900-01-01'),
    phone             varchar(20)  NOT NULL,
    email             varchar(120),
    snils             char(14)     UNIQUE,                 -- формат 000-000-000 00
    region            varchar(60)  NOT NULL,
    category_code     varchar(20)  NOT NULL REFERENCES disability_categories (category_code),
    disability_group  smallint     CHECK (disability_group BETWEEN 1 AND 3),
    group_valid_until date,                                -- NULL при наличии группы означает «бессрочно»
    data_source       varchar(10)  NOT NULL CHECK (data_source IN ('ЕМИАС', 'ФРИ', 'Вручную')),
    data_verified_at  timestamptz,
    notify_channel    varchar(20)  NOT NULL REFERENCES notify_channels (channel_code),
    equipment         varchar(200),
    has_companion     boolean      NOT NULL DEFAULT false,
    notes             varchar(300),
    consent_pd_at     timestamptz  NOT NULL,              -- согласие на обработку персональных данных
    consent_emias     boolean      NOT NULL DEFAULT false, -- согласие на получение сведений из ЕМИАС
    created_at        timestamptz  NOT NULL DEFAULT now(),
    CONSTRAINT chk_valid_until_needs_group CHECK (group_valid_until IS NULL OR disability_group IS NOT NULL),
    CONSTRAINT chk_emias_needs_consent     CHECK (data_source <> 'ЕМИАС' OR consent_emias)
);
COMMENT ON TABLE  passengers IS 'Цифровые паспорта пассажиров с ОВЗ';
COMMENT ON COLUMN passengers.group_valid_until IS 'До какой даты установлена инвалидность; NULL при наличии группы означает бессрочно';
COMMENT ON COLUMN passengers.data_source IS 'Откуда получены сведения об инвалидности: ЕМИАС, Федеральный реестр инвалидов или вручную';

-- Какая помощь нужна пассажиру (связь многие ко многим)
CREATE TABLE passenger_help (
    passenger_id bigint      NOT NULL REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    help_code    varchar(20) NOT NULL REFERENCES help_types (help_code),
    PRIMARY KEY (passenger_id, help_code)
);
COMMENT ON TABLE passenger_help IS 'Нужная пассажиру помощь';

-- Цифровая карта: QR-код и NFC-метка
CREATE TABLE digital_cards (
    card_id      bigserial   PRIMARY KEY,
    passenger_id bigint      NOT NULL UNIQUE REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    card_code    varchar(14) NOT NULL UNIQUE,   -- код в QR, например OVZ-0000001
    nfc_uid      char(14)    NOT NULL UNIQUE,
    issued_at    timestamptz NOT NULL DEFAULT now(),
    is_active    boolean     NOT NULL DEFAULT true
);
COMMENT ON TABLE digital_cards IS 'Цифровые карты пассажиров (QR-код и NFC)';

-- История подтверждений инвалидности (переосвидетельствования)
CREATE TABLE disability_confirmations (
    confirmation_id  bigserial   PRIMARY KEY,
    passenger_id     bigint      NOT NULL REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    source           varchar(10) NOT NULL CHECK (source IN ('ЕМИАС', 'ФРИ', 'Вручную')),
    disability_group smallint    NOT NULL CHECK (disability_group BETWEEN 1 AND 3),
    valid_until      date,
    received_at      timestamptz NOT NULL
);
COMMENT ON TABLE disability_confirmations IS 'Сведения о переосвидетельствовании, полученные из ЕМИАС, ФРИ или введённые вручную';

-- ---------------------------------------------------------------------
-- РЕЙСЫ И БРОНИРОВАНИЯ
-- ---------------------------------------------------------------------

CREATE TABLE flights (
    flight_id     bigserial   PRIMARY KEY,
    flight_number varchar(8)  NOT NULL,
    airline       varchar(60) NOT NULL,
    destination   varchar(60) NOT NULL,
    gate_code     varchar(4)  NOT NULL REFERENCES gates (gate_code),
    departure_at  timestamptz NOT NULL,
    status        varchar(20) NOT NULL CHECK (status IN ('По расписанию', 'Регистрация', 'Посадка', 'Задержан', 'Вылетел', 'Отменён'))
);
COMMENT ON TABLE flights IS 'Рейсы (данные системы управления рейсами аэропорта)';

CREATE TABLE bookings (
    booking_id   bigserial   PRIMARY KEY,
    passenger_id bigint      NOT NULL REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    flight_id    bigint      NOT NULL REFERENCES flights (flight_id),
    seat         varchar(4),
    created_at   timestamptz NOT NULL,
    UNIQUE (passenger_id, flight_id)
);
COMMENT ON TABLE bookings IS 'Перелёты пассажиров с ОВЗ';

-- ---------------------------------------------------------------------
-- ПЕРСОНАЛ И ВОЛОНТЁРЫ
-- ---------------------------------------------------------------------

CREATE TABLE staff (
    staff_id      serial       PRIMARY KEY,
    full_name     varchar(150) NOT NULL,
    role_code     varchar(20)  NOT NULL REFERENCES staff_roles (role_code),
    terminal_code char(1)      NOT NULL REFERENCES terminals (terminal_code),
    phone         varchar(20)
);
COMMENT ON TABLE staff IS 'Сотрудники аэропорта';

CREATE TABLE volunteers (
    volunteer_id serial       PRIMARY KEY,
    full_name    varchar(150) NOT NULL,
    university   varchar(100),
    phone        varchar(20)  NOT NULL,
    trained_at   date,
    nda_signed   boolean      NOT NULL DEFAULT false
);
COMMENT ON TABLE volunteers IS 'Волонтёры резервного режима';

-- ---------------------------------------------------------------------
-- РАБОТА СИСТЕМЫ: ЖУРНАЛ ДОСТУПА, SOS, УВЕДОМЛЕНИЯ, ОТЗЫВЫ
-- ---------------------------------------------------------------------

-- Каждый просмотр профиля сотрудником (требование ФЗ-152)
CREATE TABLE access_log (
    log_id       bigserial   PRIMARY KEY,
    staff_id     integer     NOT NULL REFERENCES staff (staff_id),
    passenger_id bigint      NOT NULL REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    accessed_at  timestamptz NOT NULL DEFAULT now(),
    fields_shown text        NOT NULL
);
COMMENT ON TABLE access_log IS 'Журнал доступа сотрудников к цифровым паспортам';

CREATE TABLE sos_calls (
    sos_id        bigserial   PRIMARY KEY,
    passenger_id  bigint      NOT NULL REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    booking_id    bigint      REFERENCES bookings (booking_id) ON DELETE SET NULL,
    terminal_code char(1)     NOT NULL REFERENCES terminals (terminal_code),
    location      varchar(60) NOT NULL,
    staff_id      integer     REFERENCES staff (staff_id),
    volunteer_id  integer     REFERENCES volunteers (volunteer_id),
    created_at    timestamptz NOT NULL,
    accepted_at   timestamptz,
    resolved_at   timestamptz,
    status        varchar(10) NOT NULL CHECK (status IN ('Новый', 'Принят', 'Закрыт')),
    CHECK (accepted_at IS NULL OR accepted_at >= created_at),
    CHECK (resolved_at IS NULL OR resolved_at >= accepted_at),
    CHECK (staff_id IS NOT NULL OR volunteer_id IS NOT NULL)
);
COMMENT ON TABLE sos_calls IS 'Вызовы помощи (SOS)';

CREATE TABLE notifications (
    notification_id bigserial   PRIMARY KEY,
    passenger_id    bigint      NOT NULL REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    flight_id       bigint      REFERENCES flights (flight_id),
    kind            varchar(20) NOT NULL CHECK (kind IN ('Смена выхода', 'Задержка', 'Посадка', 'Отмена', 'SOS', 'Профиль', 'Напоминание')),
    channel_code    varchar(20) NOT NULL REFERENCES notify_channels (channel_code),
    message         text        NOT NULL,
    sent_at         timestamptz NOT NULL
);
COMMENT ON TABLE notifications IS 'Уведомления, отправленные пассажирам';

-- Оценка удовлетворённости после перелёта (главный показатель проекта)
CREATE TABLE feedback (
    feedback_id bigserial   PRIMARY KEY,
    booking_id  bigint      NOT NULL UNIQUE REFERENCES bookings (booking_id) ON DELETE CASCADE,
    rating      smallint    NOT NULL CHECK (rating BETWEEN 1 AND 5),
    comment     varchar(300),
    created_at  timestamptz NOT NULL
);
COMMENT ON TABLE feedback IS 'Оценки пассажиров после перелёта (1..5)';

-- ---------------------------------------------------------------------
-- ИНДЕКСЫ для быстрых запросов на большом объёме данных
-- ---------------------------------------------------------------------
CREATE INDEX idx_passengers_category    ON passengers (category_code);
CREATE INDEX idx_passengers_valid_until ON passengers (group_valid_until) WHERE group_valid_until IS NOT NULL;
CREATE INDEX idx_passengers_region      ON passengers (region);
CREATE INDEX idx_passengers_name        ON passengers (last_name, first_name);
CREATE INDEX idx_confirm_passenger      ON disability_confirmations (passenger_id);
CREATE INDEX idx_flights_departure      ON flights (departure_at);
CREATE INDEX idx_bookings_flight        ON bookings (flight_id);
CREATE INDEX idx_access_passenger       ON access_log (passenger_id);
CREATE INDEX idx_access_staff           ON access_log (staff_id);
CREATE INDEX idx_sos_passenger          ON sos_calls (passenger_id);
CREATE INDEX idx_sos_status             ON sos_calls (status) WHERE status <> 'Закрыт';
CREATE INDEX idx_notif_passenger        ON notifications (passenger_id);
