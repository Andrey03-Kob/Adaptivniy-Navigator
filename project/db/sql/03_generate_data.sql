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
