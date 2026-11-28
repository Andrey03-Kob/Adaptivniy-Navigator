-- ВСЯ БАЗА ОДНИМ ФАЙЛОМ. Открыть в pgAdmin: Query Tool -> Open File -> этот файл -> F5.
-- Выполнять нужно в базе ovz_airport (пустой). Занимает около минуты.

-- ======== 01_schema.sql ========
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


-- ======== 02_reference_data.sql ========
-- =====================================================================
-- Файл 2 из 4. Справочники, представления и функции.
-- =====================================================================
SET search_path TO ovz, public;

INSERT INTO notify_channels (channel_code, name) VALUES
    ('voice',     'Голосом'),
    ('vibration', 'Вибрацией и вспышкой экрана'),
    ('text',      'Текстом на экране');

INSERT INTO disability_categories (category_code, name, walk_speed, default_channel, route_rules) VALUES
    ('blind',      'Незрячий или слабовидящий',  0.70, 'voice',     'Лифт вместо эскалатора, избегать лестниц и узких проходов, голосовые подсказки'),
    ('deaf',       'Глухой или слабослышащий',   1.20, 'vibration', 'Ограничений по участкам нет, уведомления вибрацией и текстом'),
    ('wheelchair', 'Пассажир на кресле-коляске', 0.90, 'text',      'Только лифты, пандусы и широкие проходы; лестницы, эскалаторы и узкие проходы исключены'),
    ('elderly',    'Пожилой пассажир',           0.60, 'text',      'Избегать лестниц и эскалаторов, учитывать спокойный темп'),
    ('cognitive',  'Когнитивные особенности',    0.80, 'text',      'Простой и тихий маршрут, короткие подсказки по одной');

INSERT INTO terminals (terminal_code, name, flight_type, floors, is_open) VALUES
    ('B', 'Терминал B', 'Внутренние рейсы',              2, true),
    ('C', 'Терминал C', 'Международные рейсы',           3, true),
    ('D', 'Терминал D', 'Внутренние и международные',    3, true),
    ('E', 'Терминал E', 'Международные рейсы',           3, false),
    ('F', 'Терминал F', 'Международные рейсы',           3, false),
    ('S', 'Транспортный узел (Аэроэкспресс)', 'Нет рейсов', 2, true);

INSERT INTO gates (gate_code, terminal_code, is_international) VALUES
    ('B03','B',false), ('B07','B',false), ('B14','B',false), ('B18','B',false),
    ('C31','C',true),  ('C35','C',true),  ('C42','C',true),  ('C47','C',true),
    ('D04','D',false), ('D09','D',false), ('D16','D',true),  ('D22','D',true),
    ('E31','E',true),  ('E36','E',true),  ('F51','F',true),  ('F57','F',true);

INSERT INTO help_types (help_code, name) VALUES
    ('escort',     'Сопровождение по аэропорту'),
    ('wheelchair', 'Кресло-коляска аэропорта'),
    ('ambulift',   'Помощь при посадке (амбулифт)'),
    ('luggage',    'Помощь с багажом'),
    ('security',   'Помощь на досмотре'),
    ('sign',       'Переводчик русского жестового языка');

INSERT INTO staff_roles (role_code, name) VALUES
    ('assist',   'Служба сопровождения'),
    ('checkin',  'Стойка регистрации'),
    ('passport', 'Паспортный контроль'),
    ('security', 'Предполётный досмотр'),
    ('gate',     'Выход на посадку');

-- Ролевая модель доступа: какие поля видит каждая роль
INSERT INTO role_access (role_code, field_name) VALUES
    ('assist','full_name'), ('assist','category'), ('assist','help'), ('assist','channel'),
    ('assist','equipment'), ('assist','companion'), ('assist','notes'), ('assist','disability_group'),
    ('checkin','full_name'), ('checkin','category'), ('checkin','help'), ('checkin','equipment'), ('checkin','companion'),
    ('passport','full_name'), ('passport','category'), ('passport','channel'),
    ('security','full_name'), ('security','category'), ('security','equipment'), ('security','notes'),
    ('gate','full_name'), ('gate','category'), ('gate','help'), ('gate','companion');

-- ---------------------------------------------------------------------
-- ПРЕДСТАВЛЕНИЯ (готовые запросы, к которым можно обращаться как к таблицам)
-- ---------------------------------------------------------------------

-- Полный профиль пассажира в удобном виде
CREATE VIEW v_passenger_profile AS
SELECT p.passenger_id,
       dc.card_code,
       p.last_name || ' ' || p.first_name || coalesce(' ' || p.middle_name, '') AS full_name,
       date_part('year', age(p.birth_date))::int AS age,
       c.name AS category,
       p.disability_group,
       CASE WHEN p.disability_group IS NULL THEN 'не установлена'
            WHEN p.group_valid_until IS NULL THEN 'бессрочно'
            ELSE to_char(p.group_valid_until, 'DD.MM.YYYY') END AS group_valid,
       p.data_source,
       nc.name AS notify_channel,
       (SELECT string_agg(h.name, ', ' ORDER BY h.name)
          FROM passenger_help ph JOIN help_types h USING (help_code)
         WHERE ph.passenger_id = p.passenger_id) AS help_needed,
       p.equipment,
       p.has_companion,
       p.region
  FROM passengers p
  JOIN disability_categories c USING (category_code)
  JOIN notify_channels nc ON nc.channel_code = p.notify_channel
  LEFT JOIN digital_cards dc ON dc.passenger_id = p.passenger_id;

-- Пассажиры, у которых срок инвалидности заканчивается в ближайшие 30 дней (кому отправить напоминание)
CREATE VIEW v_expiring_disability AS
SELECT p.passenger_id,
       p.last_name || ' ' || p.first_name AS full_name,
       p.disability_group,
       p.group_valid_until,
       p.group_valid_until - current_date AS days_left,
       p.data_source
  FROM passengers p
 WHERE p.group_valid_until BETWEEN current_date AND current_date + 30;

-- Время реакции на вызовы SOS
CREATE VIEW v_sos_reaction AS
SELECT s.sos_id,
       s.terminal_code,
       s.created_at,
       round(extract(epoch FROM s.accepted_at - s.created_at) / 60.0, 1) AS minutes_to_accept,
       round(extract(epoch FROM s.resolved_at - s.created_at) / 60.0, 1) AS minutes_to_resolve,
       CASE WHEN s.volunteer_id IS NOT NULL THEN 'Волонтёр' ELSE 'Сотрудник' END AS helper_type,
       s.status
  FROM sos_calls s;

-- ---------------------------------------------------------------------
-- ФУНКЦИИ
-- ---------------------------------------------------------------------

-- Контрольная сумма СНИЛС (для тестовых данных генерируются корректные номера)
CREATE FUNCTION fn_snils(n bigint) RETURNS char(14)
LANGUAGE plpgsql IMMUTABLE AS $$
DECLARE
    d   text := lpad((n % 1000000000)::text, 9, '0');
    s   int  := 0;
    chk int;
BEGIN
    FOR i IN 1..9 LOOP
        s := s + substr(d, i, 1)::int * (10 - i);
    END LOOP;
    IF s < 100 THEN chk := s;
    ELSIF s IN (100, 101) THEN chk := 0;
    ELSE chk := s % 101; IF chk = 100 THEN chk := 0; END IF;
    END IF;
    RETURN substr(d,1,3) || '-' || substr(d,4,3) || '-' || substr(d,7,3) || ' ' || lpad(chk::text, 2, '0');
END $$;

-- Сотрудник сканирует карту пассажира: функция возвращает только разрешённые его роли поля
-- и записывает просмотр в журнал доступа (ФЗ-152).
CREATE FUNCTION fn_open_card(p_staff_id integer, p_card_code varchar)
RETURNS TABLE (field text, value text)
LANGUAGE plpgsql
SET search_path = ovz, public
AS $$
DECLARE
    v_role   varchar;
    v_pid    bigint;
    v_fields text;
BEGIN
    SELECT role_code INTO v_role FROM staff WHERE staff_id = p_staff_id;
    IF v_role IS NULL THEN
        RAISE EXCEPTION 'Сотрудник % не найден', p_staff_id;
    END IF;
    SELECT passenger_id INTO v_pid FROM digital_cards WHERE card_code = upper(p_card_code) AND is_active;
    IF v_pid IS NULL THEN
        RAISE EXCEPTION 'Карта % не найдена или не активна', p_card_code;
    END IF;

    SELECT string_agg(field_name, ', ' ORDER BY field_name) INTO v_fields
      FROM role_access WHERE role_code = v_role;
    INSERT INTO access_log (staff_id, passenger_id, accessed_at, fields_shown)
    VALUES (p_staff_id, v_pid, now(), v_fields);

    RETURN QUERY
    WITH prof AS (SELECT * FROM v_passenger_profile WHERE passenger_id = v_pid),
    allf(field_name, title, val, ord) AS (
        SELECT 'full_name',        'ФИО',                   full_name,                     1 FROM prof UNION ALL
        SELECT 'category',         'Категория',             category,                      2 FROM prof UNION ALL
        SELECT 'disability_group', 'Группа инвалидности',   coalesce(disability_group::text, 'нет') || ' (' || group_valid || ')', 3 FROM prof UNION ALL
        SELECT 'help',             'Нужная помощь',         coalesce(help_needed, 'нет'),  4 FROM prof UNION ALL
        SELECT 'channel',          'Как сообщать',          notify_channel,                5 FROM prof UNION ALL
        SELECT 'equipment',        'Средства реабилитации', coalesce(equipment, 'нет'),    6 FROM prof UNION ALL
        SELECT 'companion',        'Сопровождающий',        CASE WHEN has_companion THEN 'да' ELSE 'нет' END, 7 FROM prof UNION ALL
        SELECT 'notes',            'Примечания',            coalesce((SELECT notes FROM passengers WHERE passenger_id = v_pid), 'нет'), 8 FROM prof
    )
    SELECT a.title::text, a.val::text
      FROM allf a JOIN role_access r ON r.field_name = a.field_name AND r.role_code = v_role
     ORDER BY a.ord;
END $$;


-- ======== 03_generate_data.sql ========
-- =====================================================================
-- Файл 3 из 4. Генерация тестовых данных.
-- Все люди вымышленные: имена собраны случайно, СНИЛС и телефоны ненастоящие.
--
-- Количество пассажиров задаётся в самой последней строке файла:
--     CALL ovz.generate_demo_data(1000);      -- 1 000 пассажиров, несколько секунд
--     CALL ovz.generate_demo_data(1000000);   -- 1 000 000 пассажиров, несколько минут
-- Процедуру можно вызывать повторно: старые тестовые данные удаляются.
-- =====================================================================
SET search_path TO ovz, public;

CREATE OR REPLACE PROCEDURE generate_demo_data(n_passengers integer DEFAULT 1000)
LANGUAGE plpgsql
SET search_path = ovz, public
AS $$
DECLARE
    m_names  text[] := ARRAY['Александр','Алексей','Андрей','Антон','Артём','Борис','Вадим','Валерий','Виктор','Владимир',
                             'Вячеслав','Геннадий','Григорий','Дмитрий','Денис','Евгений','Егор','Иван','Игорь','Илья',
                             'Кирилл','Константин','Леонид','Максим','Михаил','Никита','Николай','Олег','Павел','Пётр',
                             'Роман','Руслан','Сергей','Станислав','Степан','Тимур','Фёдор','Юрий','Ярослав','Анатолий'];
    f_names  text[] := ARRAY['Александра','Алина','Анастасия','Анна','Антонина','Валентина','Валерия','Вера','Виктория','Галина',
                             'Дарья','Евгения','Екатерина','Елена','Елизавета','Жанна','Зоя','Ирина','Кристина','Ксения',
                             'Лариса','Любовь','Людмила','Маргарита','Марина','Мария','Надежда','Наталья','Нина','Ольга',
                             'Полина','Раиса','Светлана','Софья','Тамара','Татьяна','Ульяна','Юлия','Яна','Вероника'];
    surnames text[] := ARRAY['Иванов','Смирнов','Кузнецов','Попов','Васильев','Петров','Соколов','Михайлов','Новиков','Фёдоров',
                             'Морозов','Волков','Алексеев','Лебедев','Семёнов','Егоров','Павлов','Козлов','Степанов','Николаев',
                             'Орлов','Андреев','Макаров','Никитин','Захаров','Зайцев','Соловьёв','Борисов','Яковлев','Григорьев',
                             'Романов','Воробьёв','Сергеев','Кузьмин','Фролов','Александров','Дмитриев','Королёв','Гусев','Киселёв',
                             'Ильин','Максимов','Поляков','Сорокин','Виноградов','Ковалёв','Белов','Медведев','Антонов','Тарасов',
                             'Жуков','Баранов','Филиппов','Комаров','Давыдов','Беляев','Герасимов','Богданов','Осипов','Сидоров'];
    patrons  text[] := ARRAY['Александрович','Алексеевич','Андреевич','Борисович','Викторович','Владимирович','Дмитриевич',
                             'Евгеньевич','Иванович','Игоревич','Михайлович','Николаевич','Олегович','Павлович','Петрович',
                             'Романович','Сергеевич','Юрьевич','Анатольевич','Геннадьевич'];
    regions  text[] := ARRAY['Санкт-Петербург','Республика Татарстан','Краснодарский край','Свердловская область',
                             'Новосибирская область','Нижегородская область','Ростовская область','Самарская область',
                             'Республика Башкортостан','Челябинская область','Красноярский край','Приморский край'];
    n_flights   integer := greatest(300, n_passengers / 20);
    assist_b int[]; assist_c int[]; assist_d int[];
    any_b    int[]; any_c    int[]; any_d    int[];
    n_vol    integer := 200;
    t0       timestamptz := clock_timestamp();
BEGIN
    PERFORM setseed(0.42);   -- одинаковые данные при каждом запуске

    RAISE NOTICE 'Очистка старых данных...';
    TRUNCATE feedback, notifications, sos_calls, access_log, bookings, flights,
             disability_confirmations, digital_cards, passenger_help, passengers,
             staff, volunteers RESTART IDENTITY CASCADE;

    -- ---------------------------------------------------------------- сотрудники
    INSERT INTO staff (full_name, role_code, terminal_code, phone)
    SELECT CASE WHEN i % 2 = 0
                THEN surnames[1 + (i * 7) % 60] || ' ' || m_names[1 + (i * 11) % 40] || ' ' || patrons[1 + (i * 3) % 20]
                ELSE surnames[1 + (i * 7) % 60] || 'а ' || f_names[1 + (i * 11) % 40] || ' ' || regexp_replace(patrons[1 + (i * 3) % 20], 'ич$', 'на')
           END,
           (ARRAY['assist','checkin','passport','security','gate'])[1 + i % 5],
           (ARRAY['B','C','D'])[1 + (i / 5) % 3],
           '+7 (495) ' || lpad((100 + i)::text, 3, '0') || '-' || lpad((i % 100)::text, 2, '0') || '-' || lpad(((i * 7) % 100)::text, 2, '0')
      FROM generate_series(0, 299) AS i;

    SELECT array_agg(staff_id) FILTER (WHERE role_code = 'assist' AND terminal_code = 'B'),
           array_agg(staff_id) FILTER (WHERE role_code = 'assist' AND terminal_code = 'C'),
           array_agg(staff_id) FILTER (WHERE role_code = 'assist' AND terminal_code = 'D'),
           array_agg(staff_id) FILTER (WHERE role_code <> 'assist' AND terminal_code = 'B'),
           array_agg(staff_id) FILTER (WHERE role_code <> 'assist' AND terminal_code = 'C'),
           array_agg(staff_id) FILTER (WHERE role_code <> 'assist' AND terminal_code = 'D')
      INTO assist_b, assist_c, assist_d, any_b, any_c, any_d
      FROM staff;

    -- ---------------------------------------------------------------- волонтёры
    INSERT INTO volunteers (full_name, university, phone, trained_at, nda_signed)
    SELECT CASE WHEN i % 2 = 0
                THEN surnames[1 + (i * 13) % 60] || ' ' || m_names[1 + (i * 17) % 40]
                ELSE surnames[1 + (i * 13) % 60] || 'а ' || f_names[1 + (i * 17) % 40] END,
           (ARRAY['МАДИ','МГТУ им. Н. Э. Баумана','РУДН','МГУ','МАИ','РГСУ'])[1 + i % 6],
           '+7 (9' || lpad((10 + i % 90)::text, 2, '0') || ') ' || lpad((i * 37 % 1000)::text, 3, '0') || '-' || lpad((i % 100)::text, 2, '0') || '-' || lpad((i * 3 % 100)::text, 2, '0'),
           current_date - (30 + i % 300),
           i % 20 <> 0
      FROM generate_series(1, n_vol) AS i;

    -- ---------------------------------------------------------------- пассажиры
    RAISE NOTICE 'Пассажиры: %...', n_passengers;
    INSERT INTO passengers (last_name, first_name, middle_name, gender, birth_date, phone, email, snils, region,
                            category_code, disability_group, group_valid_until, data_source, data_verified_at,
                            notify_channel, equipment, has_companion, notes, consent_pd_at, consent_emias, created_at)
    SELECT CASE WHEN g = 'М' THEN surnames[s] ELSE surnames[s] || 'а' END,
           CASE WHEN g = 'М' THEN m_names[fn] ELSE f_names[fn] END,
           CASE WHEN g = 'М' THEN patrons[pt] ELSE regexp_replace(patrons[pt], 'ич$', 'на') END,
           g,
           current_date - ((CASE WHEN cat = 'elderly' THEN 65 + r_age * 27 ELSE 18 + r_age * 62 END) * 365.25)::int,
           '+7 (9' || lpad((r_ph % 100)::text, 2, '0') || ') ' || lpad(((r_ph / 100) % 1000)::text, 3, '0') || '-'
                   || lpad(((r_ph / 100000) % 100)::text, 2, '0') || '-' || lpad(((r_ph / 10000000) % 100)::text, 2, '0'),
           CASE WHEN r_mail < 0.7 THEN 'passenger' || id || '@example.ru' END,
           CASE WHEN reg <> 'Иностранный гражданин' THEN fn_snils(100000000 + id * 37) END,
           reg,
           cat,
           grp,
           CASE WHEN grp IS NULL THEN NULL
                WHEN r_term < (CASE WHEN grp = 1 THEN 0.25 ELSE 0.15 END) THEN NULL      -- бессрочно
                ELSE current_date + (-20 + r_valid * (CASE WHEN grp = 1 THEN 750 ELSE 385 END))::int END,
           CASE WHEN grp IS NOT NULL AND reg = 'Москва' AND emias THEN 'ЕМИАС'
                WHEN grp IS NOT NULL AND reg <> 'Иностранный гражданин' THEN 'ФРИ'
                ELSE 'Вручную' END,
           CASE WHEN grp IS NOT NULL THEN now() - (r_valid * 300 || ' days')::interval END,
           CASE WHEN r_ch < 0.9 THEN (SELECT default_channel FROM disability_categories d WHERE d.category_code = cat)
                ELSE (ARRAY['voice','vibration','text'])[1 + (r_ch * 1000)::int % 3] END,
           CASE cat
                WHEN 'wheelchair' THEN (ARRAY['Собственная механическая коляска','Собственная электрическая коляска',NULL])[1 + (r_eq * 3)::int % 3]
                WHEN 'blind'      THEN (ARRAY['Белая трость','Собака-проводник','Белая трость'])[1 + (r_eq * 3)::int % 3]
                WHEN 'elderly'    THEN (ARRAY['Трость','Ходунки',NULL])[1 + (r_eq * 3)::int % 3]
                WHEN 'deaf'       THEN (ARRAY['Слуховой аппарат','Кохлеарный имплант',NULL])[1 + (r_eq * 3)::int % 3]
           END,
           r_comp < (CASE cat WHEN 'cognitive' THEN 0.6 WHEN 'blind' THEN 0.3 ELSE 0.15 END),
           CASE WHEN r_note < 0.05 THEN 'Нужен амбулифт при посадке'
                WHEN r_note < 0.08 THEN 'Лучше говорить короткими фразами'
                WHEN r_note < 0.10 THEN 'Копия уведомлений родственнику' END,
           created,
           emias,
           created
      FROM (
        SELECT b.*,
               CASE cat
                    WHEN 'elderly'    THEN CASE WHEN r_grp < 0.5 THEN NULL WHEN r_grp < 0.8 THEN 3 ELSE 2 END
                    WHEN 'wheelchair' THEN CASE WHEN r_grp < 0.35 THEN 1 WHEN r_grp < 0.85 THEN 2 ELSE 3 END
                    WHEN 'blind'      THEN CASE WHEN r_grp < 0.5 THEN 1 WHEN r_grp < 0.9 THEN 2 ELSE 3 END
                    WHEN 'deaf'       THEN CASE WHEN r_grp < 0.6 THEN 3 ELSE 2 END
                    ELSE                   CASE WHEN r_grp < 0.2 THEN NULL WHEN r_grp < 0.6 THEN 2 ELSE 3 END
               END AS grp,
               reg = 'Москва' AND r_em < 0.85 AS emias
          FROM (
            SELECT id,
                   CASE WHEN random() < 0.5 THEN 'М' ELSE 'Ж' END AS g,
                   1 + floor(random() * 60)::int AS s,
                   1 + floor(random() * 40)::int AS fn,
                   1 + floor(random() * 20)::int AS pt,
                   CASE WHEN rc < 0.15 THEN 'blind' WHEN rc < 0.30 THEN 'deaf' WHEN rc < 0.60 THEN 'wheelchair'
                        WHEN rc < 0.90 THEN 'elderly' ELSE 'cognitive' END AS cat,
                   CASE WHEN rr < 0.40 THEN 'Москва' WHEN rr < 0.55 THEN 'Московская область'
                        WHEN rr < 0.97 THEN regions[1 + floor(random() * 12)::int] ELSE 'Иностранный гражданин' END AS reg,
                   random() AS r_age, floor(random() * 1e9)::bigint AS r_ph, random() AS r_mail, random() AS r_grp,
                   random() AS r_term, random() AS r_valid, random() AS r_ch, random() AS r_eq, random() AS r_comp,
                   random() AS r_note, random() AS r_em,
                   now() - (random() * 730 || ' days')::interval AS created
              FROM (SELECT generate_series(1, n_passengers) AS id, random() AS rc, random() AS rr) z
          ) b
      ) x
     ORDER BY id;

    -- ---------------------------------------------------------------- нужная помощь
    INSERT INTO passenger_help (passenger_id, help_code)
    SELECT p.passenger_id, h.help_code
      FROM passengers p
      JOIN (VALUES ('wheelchair','wheelchair',0.7), ('wheelchair','ambulift',0.8), ('wheelchair','escort',0.5), ('wheelchair','luggage',0.6),
                   ('blind','escort',0.9), ('blind','security',0.6), ('blind','luggage',0.4),
                   ('deaf','sign',0.5), ('deaf','escort',0.1),
                   ('elderly','escort',0.6), ('elderly','luggage',0.7), ('elderly','wheelchair',0.3),
                   ('cognitive','escort',0.9), ('cognitive','security',0.3)) AS h(cat, help_code, prob)
        ON h.cat = p.category_code
     WHERE random() < h.prob;

    -- ---------------------------------------------------------------- цифровые карты
    INSERT INTO digital_cards (passenger_id, card_code, nfc_uid, issued_at, is_active)
    SELECT passenger_id,
           'OVZ-' || lpad(passenger_id::text, 7, '0'),
           upper(substr(md5('nfc' || passenger_id), 1, 14)),
           created_at,
           random() > 0.01
      FROM passengers;

    -- ---------------------------------------------------------------- история переосвидетельствований
    RAISE NOTICE 'История подтверждений инвалидности...';
    INSERT INTO disability_confirmations (passenger_id, source, disability_group, valid_until, received_at)
    SELECT passenger_id, data_source, disability_group, group_valid_until, data_verified_at
      FROM passengers WHERE disability_group IS NOT NULL
    UNION ALL
    SELECT passenger_id, data_source, disability_group,
           (data_verified_at - interval '5 days')::date,
           data_verified_at - (CASE WHEN disability_group = 1 THEN 730 ELSE 365 END || ' days')::interval
      FROM passengers
     WHERE disability_group IS NOT NULL AND group_valid_until IS NOT NULL AND passenger_id % 5 < 3;

    -- ---------------------------------------------------------------- рейсы
    RAISE NOTICE 'Рейсы: %...', n_flights;
    INSERT INTO flights (flight_number, airline, destination, gate_code, departure_at, status)
    SELECT al_code || ' ' || (100 + floor(random() * 2900)::int),
           al_name, dest, gate, dep,
           CASE WHEN dep < now() - interval '1 hour' THEN CASE WHEN random() < 0.03 THEN 'Отменён' ELSE 'Вылетел' END
                WHEN dep < now() + interval '40 minutes' THEN 'Посадка'
                WHEN dep < now() + interval '3 hours' THEN CASE WHEN random() < 0.1 THEN 'Задержан' ELSE 'Регистрация' END
                ELSE 'По расписанию' END
      FROM (
        SELECT g.gate_code AS gate,
               CASE WHEN g.terminal_code = 'D' AND NOT g.is_international THEN 'DP' WHEN r_al < 0.85 THEN 'SU' ELSE 'FV' END AS al_code,
               CASE WHEN g.terminal_code = 'D' AND NOT g.is_international THEN 'Победа' WHEN r_al < 0.85 THEN 'Аэрофлот' ELSE 'Россия' END AS al_name,
               CASE WHEN g.is_international
                    THEN (ARRAY['Стамбул','Ереван','Дубай','Ташкент','Баку','Пекин','Анталья','Минск','Алматы','Бишкек'])[1 + floor(r_d * 10)::int]
                    ELSE (ARRAY['Санкт-Петербург','Сочи','Казань','Екатеринбург','Новосибирск','Калининград','Минеральные Воды',
                                'Красноярск','Владивосток','Самара','Уфа','Махачкала'])[1 + floor(r_d * 12)::int] END AS dest,
               CASE WHEN r_t < 0.04 THEN now() + (r_t / 0.04 * 180 || ' minutes')::interval          -- часть рейсов в ближайшие 3 часа
                    ELSE now() - interval '45 days' + (r_t * 75 || ' days')::interval END AS dep
          FROM (SELECT i, random() AS r_al, random() AS r_d, random() AS r_t, 1 + floor(random() * 12)::int AS gi
                  FROM generate_series(1, n_flights) i) f
          JOIN (SELECT gate_code, terminal_code, is_international, row_number() OVER (ORDER BY gate_code) AS gi
                  FROM gates WHERE terminal_code IN ('B','C','D')) g USING (gi)
         ORDER BY dep
      ) q;

    -- ---------------------------------------------------------------- бронирования (1-3 перелёта на пассажира)
    RAISE NOTICE 'Бронирования...';
    INSERT INTO bookings (passenger_id, flight_id, seat, created_at)
    SELECT p.passenger_id,
           fl.flight_id,
           (1 + floor(random() * 30)::int)::text || substr('ABCDEF', 1 + floor(random() * 6)::int, 1),
           fl.departure_at - (1 + random() * 60 || ' days')::interval
      FROM passengers p
      CROSS JOIN LATERAL generate_series(1, 1 + (random() * 1.6)::int + 0 * p.passenger_id::int) AS k
      CROSS JOIN LATERAL (SELECT 1 + floor(random() * n_flights)::int + 0 * k AS fid) r
      JOIN flights fl ON fl.flight_id = r.fid
    ON CONFLICT (passenger_id, flight_id) DO NOTHING;

    -- ---------------------------------------------------------------- отзывы после перелёта
    RAISE NOTICE 'Отзывы...';
    INSERT INTO feedback (booking_id, rating, comment, created_at)
    SELECT b.booking_id, rating,
           CASE WHEN random() < 0.3 THEN
                CASE rating WHEN 5 THEN 'Всё прошло отлично, дошёл сам без помощи'
                            WHEN 4 THEN 'Удобно, но лифт пришлось подождать'
                            WHEN 3 THEN 'Нормально, подсказки иногда запаздывали'
                            WHEN 2 THEN 'Маршрут перестроился с задержкой'
                            ELSE        'Не сработали уведомления' END END,
           f.departure_at + (2 + random() * 48 || ' hours')::interval
      FROM bookings b
      JOIN flights f USING (flight_id)
      CROSS JOIN LATERAL (SELECT CASE WHEN r < 0.55 THEN 5 WHEN r < 0.83 THEN 4 WHEN r < 0.93 THEN 3 WHEN r < 0.97 THEN 2 ELSE 1 END AS rating
                            FROM (SELECT random() + 0 * b.booking_id AS r) z) rt
     WHERE f.status = 'Вылетел' AND random() < 0.6;

    -- ---------------------------------------------------------------- вызовы SOS
    RAISE NOTICE 'Вызовы SOS...';
    INSERT INTO sos_calls (passenger_id, booking_id, terminal_code, location, staff_id, volunteer_id,
                           created_at, accepted_at, resolved_at, status)
    SELECT passenger_id, booking_id, t, loc,
           CASE WHEN by_volunteer THEN NULL
                WHEN t = 'B' THEN assist_b[1 + floor(random() * array_length(assist_b, 1))::int]
                WHEN t = 'C' THEN assist_c[1 + floor(random() * array_length(assist_c, 1))::int]
                ELSE              assist_d[1 + floor(random() * array_length(assist_d, 1))::int] END,
           CASE WHEN by_volunteer THEN 1 + floor(random() * n_vol)::int END,
           created,
           CASE WHEN st <> 'Новый' THEN created + (30 + random() * 210 || ' seconds')::interval END,
           CASE WHEN st = 'Закрыт' THEN created + (6 + random() * 25 || ' minutes')::interval END,
           st
      FROM (
        SELECT b.passenger_id, b.booking_id, g.terminal_code AS t,
               (ARRAY['Зал регистрации','Зона досмотра','У лифта','Галерея','Туалет','Кафе','Выход ' || f.gate_code])[1 + floor(random() * 7)::int] AS loc,
               random() < 0.05 AS by_volunteer,
               f.departure_at - (20 + random() * 130 || ' minutes')::interval AS created,
               CASE WHEN f.departure_at < now() THEN 'Закрыт'
                    WHEN random() < 0.5 THEN 'Принят' ELSE 'Новый' END AS st
          FROM bookings b
          JOIN flights f USING (flight_id)
          JOIN gates g USING (gate_code)
         WHERE f.status <> 'Отменён'
           AND (f.departure_at < now() OR f.departure_at < now() + interval '3 hours')
           AND random() < 0.06
      ) s;

    -- ---------------------------------------------------------------- уведомления
    RAISE NOTICE 'Уведомления...';
    INSERT INTO notifications (passenger_id, flight_id, kind, channel_code, message, sent_at)
    SELECT b.passenger_id, f.flight_id, n.kind, p.notify_channel,
           CASE n.kind
                WHEN 'Посадка'      THEN 'Началась посадка на рейс ' || f.flight_number || ', выход ' || f.gate_code || '. Пассажиров с ОВЗ приглашают первыми.'
                WHEN 'Смена выхода' THEN 'Выход на посадку рейса ' || f.flight_number || ' изменён на ' || f.gate_code || '. Маршрут перестроен автоматически.'
                WHEN 'Задержка'     THEN 'Рейс ' || f.flight_number || ' задержан на 30 минут.'
                ELSE                     'Рейс ' || f.flight_number || ' отменён. Сотрудник поможет с переоформлением.' END,
           f.departure_at - n.before
      FROM bookings b
      JOIN flights f USING (flight_id)
      JOIN passengers p USING (passenger_id)
      JOIN LATERAL (
            SELECT 'Посадка'::varchar AS kind, interval '40 minutes' AS before, 0.5 AS prob WHERE f.status IN ('Вылетел','Посадка')
            UNION ALL SELECT 'Смена выхода', interval '90 minutes', 0.08 WHERE f.status <> 'Отменён'
            UNION ALL SELECT 'Задержка',     interval '60 minutes', 0.05 WHERE f.status IN ('Вылетел','Задержан')
            UNION ALL SELECT 'Отмена',       interval '3 hours',    1.0  WHERE f.status = 'Отменён'
           ) n ON random() < n.prob
     WHERE f.departure_at < now() + interval '3 hours';

    INSERT INTO notifications (passenger_id, kind, channel_code, message, sent_at)
    SELECT passenger_id, 'Профиль', notify_channel,
           'Данные о вашей инвалидности обновлены по сведениям ' || CASE data_source WHEN 'ЕМИАС' THEN 'ЕМИАС' ELSE 'Федерального реестра инвалидов' END || ', проверьте профиль.',
           data_verified_at
      FROM passengers WHERE data_source IN ('ЕМИАС', 'ФРИ');

    INSERT INTO notifications (passenger_id, kind, channel_code, message, sent_at)
    SELECT passenger_id, 'Напоминание', notify_channel,
           'Срок, на который установлена инвалидность, заканчивается ' || to_char(group_valid_until, 'DD.MM.YYYY') || '. Не забудьте пройти переосвидетельствование.',
           now() - (random() * 3 || ' days')::interval
      FROM passengers WHERE group_valid_until BETWEEN current_date AND current_date + 30;

    -- ---------------------------------------------------------------- журнал доступа
    RAISE NOTICE 'Журнал доступа...';
    WITH rf AS (SELECT role_code, string_agg(field_name, ', ' ORDER BY field_name) AS fields FROM role_access GROUP BY role_code),
    picks AS (
        SELECT b.passenger_id, f.departure_at - (30 + k * 25 + random() * 20 || ' minutes')::interval AS at,
               CASE g.terminal_code
                    WHEN 'B' THEN any_b[1 + floor(random() * array_length(any_b, 1))::int]
                    WHEN 'C' THEN any_c[1 + floor(random() * array_length(any_c, 1))::int]
                    ELSE          any_d[1 + floor(random() * array_length(any_d, 1))::int] END AS staff_id
          FROM bookings b
          JOIN flights f USING (flight_id)
          JOIN gates g USING (gate_code)
          CROSS JOIN LATERAL generate_series(1, 1 + (random() + 0 * b.booking_id)::int) AS k
         WHERE f.status = 'Вылетел'
    )
    INSERT INTO access_log (staff_id, passenger_id, accessed_at, fields_shown)
    SELECT pk.staff_id, pk.passenger_id, pk.at, rf.fields
      FROM picks pk JOIN staff s USING (staff_id) JOIN rf USING (role_code);

    ANALYZE;
    RAISE NOTICE 'Готово за % с.', round(extract(epoch FROM clock_timestamp() - t0)::numeric, 1);
END $$;

-- Количество пассажиров меняйте здесь:
CALL ovz.generate_demo_data(1000);


-- ======== 05_accounts.sql ========
-- =====================================================================
-- Файл 5. Личные кабинеты: логин, пароль, сессии, регистрация.
-- Работает и на новой базе (после 01–03), и на уже созданной: файл можно
-- запускать повторно, ничего не теряется.
--
--   passengers      профиль пассажира (уже была)
--   accounts        логин (телефон) + хеш пароля, связь 1:1 с passengers   <- новая
--   account_sessions  вошедшие устройства (сайт и приложение)              <- новая
-- =====================================================================
SET search_path TO ovz, public;

-- ---------------------------------------------------------------------
-- ТАБЛИЦЫ
-- ---------------------------------------------------------------------

-- Аккаунт пассажира. Сам пароль нигде не хранится — только хеш (scrypt + соль).
CREATE TABLE IF NOT EXISTS accounts (
    account_id    bigserial    PRIMARY KEY,
    passenger_id  bigint       NOT NULL UNIQUE REFERENCES passengers (passenger_id) ON DELETE CASCADE,
    login         varchar(11)  NOT NULL UNIQUE CHECK (login ~ '^7[0-9]{10}$'),   -- телефон в виде 79255550011
    password_hash varchar(200) NOT NULL,
    demo_flight   smallint     NOT NULL DEFAULT 1 CHECK (demo_flight BETWEEN 1 AND 5),   -- рейс в демо-приложении
    demo_start    varchar(10)  NOT NULL DEFAULT 'aex_S',                                 -- откуда пассажир приезжает
    created_at    timestamptz  NOT NULL DEFAULT now(),
    last_login_at timestamptz
);
COMMENT ON TABLE  accounts IS 'Аккаунты пассажиров: вход по телефону и паролю на сайте и в приложении';
COMMENT ON COLUMN accounts.login IS 'Телефон только из цифр, всегда начинается с 7';
COMMENT ON COLUMN accounts.password_hash IS 'Хеш пароля: scrypt$N$r$p$соль$хеш. Сам пароль не хранится';

-- Вошедшие устройства. В базе лежит только SHA-256 от токена, а не сам токен.
CREATE TABLE IF NOT EXISTS account_sessions (
    token_hash char(64)    PRIMARY KEY,
    account_id bigint      NOT NULL REFERENCES accounts (account_id) ON DELETE CASCADE,
    created_at timestamptz NOT NULL DEFAULT now(),
    expires_at timestamptz NOT NULL
);
COMMENT ON TABLE account_sessions IS 'Сессии входа (токен хранится в браузере, в базе — только его хеш)';
CREATE INDEX IF NOT EXISTS idx_sessions_account ON account_sessions (account_id);
CREATE INDEX IF NOT EXISTS idx_sessions_expires ON account_sessions (expires_at);

-- ---------------------------------------------------------------------
-- ПРЕДСТАВЛЕНИЕ: всё о пассажире одним запросом (по карте или по аккаунту)
-- Пассажиры без аккаунта (тестовые) тоже попадают сюда, поля аккаунта у них пустые.
-- ---------------------------------------------------------------------
CREATE OR REPLACE VIEW v_card_profile AS
SELECT a.account_id,
       a.login,
       coalesce(a.demo_flight, 1)      AS demo_flight,
       coalesce(a.demo_start, 'aex_S') AS demo_start,
       p.passenger_id,
       dc.card_code,
       p.last_name, p.first_name, p.middle_name,
       p.gender, p.birth_date, p.phone, p.email, p.region,
       p.category_code,
       c.name              AS category_name,
       p.disability_group,
       p.group_valid_until,
       p.data_source,
       p.notify_channel,
       nc.name             AS channel_name,
       coalesce((SELECT array_agg(ph.help_code ORDER BY ph.help_code)
                   FROM passenger_help ph
                  WHERE ph.passenger_id = p.passenger_id), '{}') AS help_codes,
       p.equipment,
       p.has_companion,
       p.notes,
       p.consent_emias,
       p.created_at
  FROM passengers p
  JOIN disability_categories c   USING (category_code)
  JOIN notify_channels nc        ON nc.channel_code = p.notify_channel
  LEFT JOIN accounts a           ON a.passenger_id = p.passenger_id
  LEFT JOIN digital_cards dc     ON dc.passenger_id = p.passenger_id;
COMMENT ON VIEW v_card_profile IS 'Полный профиль пассажира с цифровой картой и (если есть) аккаунтом';

-- ---------------------------------------------------------------------
-- РЕГИСТРАЦИЯ: паспорт + цифровая карта + аккаунт одной транзакцией
-- ---------------------------------------------------------------------
-- Возвращает номер аккаунта. Если телефон уже занят, PostgreSQL выдаёт
-- ошибку unique_violation, и ничего не сохраняется (ни паспорт, ни карта).
CREATE OR REPLACE FUNCTION fn_register_account(
    p_last_name     varchar,
    p_first_name    varchar,
    p_middle_name   varchar,
    p_gender        char,
    p_birth_date    date,
    p_login         varchar,          -- 79255550011
    p_phone         varchar,          -- +7 (925) 555-00-11
    p_email         varchar,
    p_region        varchar,
    p_category      varchar,
    p_group         smallint,
    p_valid_until   date,
    p_channel       varchar,
    p_help          text[],
    p_equipment     varchar,
    p_companion     boolean,
    p_notes         varchar,
    p_consent_emias boolean,
    p_password_hash varchar,
    p_demo_flight   smallint DEFAULT 1,
    p_demo_start    varchar  DEFAULT 'aex_S'
) RETURNS bigint
LANGUAGE plpgsql
SET search_path = ovz, public
AS $$
DECLARE
    v_pid     bigint;
    v_account bigint;
BEGIN
    -- телефон занят? Проверяем явно, чтобы не расходовать номера passenger_id зря
    IF EXISTS (SELECT 1 FROM accounts WHERE login = p_login) THEN
        RAISE EXCEPTION 'Телефон % уже зарегистрирован', p_phone USING ERRCODE = 'unique_violation';
    END IF;

    INSERT INTO passengers (last_name, first_name, middle_name, gender, birth_date, phone, email, region,
                            category_code, disability_group, group_valid_until, data_source, data_verified_at,
                            notify_channel, equipment, has_companion, notes, consent_pd_at, consent_emias)
    VALUES (p_last_name, p_first_name, nullif(p_middle_name, ''), p_gender, p_birth_date, p_phone,
            nullif(p_email, ''), p_region, p_category, p_group, p_valid_until, 'Вручную',
            CASE WHEN p_group IS NOT NULL THEN now() END,
            p_channel, nullif(p_equipment, ''), coalesce(p_companion, false), nullif(p_notes, ''),
            now(), coalesce(p_consent_emias, false))
    RETURNING passenger_id INTO v_pid;

    INSERT INTO passenger_help (passenger_id, help_code)
    SELECT v_pid, h FROM unnest(coalesce(p_help, '{}')) AS h
    ON CONFLICT DO NOTHING;

    -- цифровая карта: код как у сгенерированных пассажиров (OVZ-0005019), NFC-метка — уникальная
    INSERT INTO digital_cards (passenger_id, card_code, nfc_uid)
    VALUES (v_pid, 'OVZ-' || lpad(v_pid::text, 7, '0'),
            upper(substr(md5('nfc' || v_pid::text || clock_timestamp()::text), 1, 14)));

    IF p_group IS NOT NULL THEN
        INSERT INTO disability_confirmations (passenger_id, source, disability_group, valid_until, received_at)
        VALUES (v_pid, 'Вручную', p_group, p_valid_until, now());
    END IF;

    INSERT INTO accounts (passenger_id, login, password_hash, demo_flight, demo_start)
    VALUES (v_pid, p_login, p_password_hash, coalesce(p_demo_flight, 1), coalesce(p_demo_start, 'aex_S'))
    RETURNING account_id INTO v_account;

    RETURN v_account;
END;
$$;
COMMENT ON FUNCTION fn_register_account IS 'Регистрация: создаёт паспорт, цифровую карту, подтверждение инвалидности и аккаунт одной транзакцией';

-- ---------------------------------------------------------------------
-- СЕССИИ
-- ---------------------------------------------------------------------
CREATE OR REPLACE FUNCTION fn_open_session(p_account bigint, p_token_hash char, p_days integer DEFAULT 30)
RETURNS void
LANGUAGE plpgsql
SET search_path = ovz, public
AS $$
BEGIN
    DELETE FROM account_sessions WHERE expires_at < now();     -- заодно убираем просроченные
    INSERT INTO account_sessions (token_hash, account_id, expires_at)
    VALUES (p_token_hash, p_account, now() + make_interval(days => p_days));
    UPDATE accounts SET last_login_at = now() WHERE account_id = p_account;
END;
$$;

-- Чей это токен? Возвращает номер аккаунта или NULL, если токен неизвестен или просрочен.
CREATE OR REPLACE FUNCTION fn_session_account(p_token_hash char)
RETURNS bigint
LANGUAGE sql STABLE
SET search_path = ovz, public
AS $$
    SELECT account_id FROM account_sessions WHERE token_hash = p_token_hash AND expires_at > now();
$$;

CREATE OR REPLACE FUNCTION fn_close_session(p_token_hash char)
RETURNS void
LANGUAGE sql
SET search_path = ovz, public
AS $$
    DELETE FROM account_sessions WHERE token_hash = p_token_hash;
$$;


-- ======== 06_app_role.sql ========
-- =====================================================================
-- Файл 6. Пользователь базы для приложения (бэкенд подключается под ним).
-- В Docker пользователь ovz уже есть, тогда файл ничего не ломает.
-- Пароль: ovz_demo (демо-значение, для настоящей системы его меняют).
-- =====================================================================
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'ovz') THEN
        CREATE ROLE ovz LOGIN PASSWORD 'ovz_demo';
    END IF;
END
$$;

GRANT USAGE ON SCHEMA ovz TO ovz;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA ovz TO ovz;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA ovz TO ovz;
GRANT EXECUTE ON ALL FUNCTIONS IN SCHEMA ovz TO ovz;
GRANT CONNECT ON DATABASE ovz_airport TO ovz;

