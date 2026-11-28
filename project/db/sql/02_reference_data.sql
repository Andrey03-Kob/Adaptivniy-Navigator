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
