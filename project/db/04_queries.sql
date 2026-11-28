-- =====================================================================
-- Файл 4 из 4. Примеры запросов к базе.
-- Выполняйте по одному: выделите запрос и нажмите F5 (pgAdmin)
-- или скопируйте в psql.
-- =====================================================================
SET search_path TO ovz, public;

-- 1. Сколько пассажиров каждой категории и их средний возраст
SELECT c.name AS категория,
       count(*) AS пассажиров,
       round(avg(date_part('year', age(p.birth_date)))) AS средний_возраст
  FROM passengers p JOIN disability_categories c USING (category_code)
 GROUP BY c.name
 ORDER BY пассажиров DESC;

-- 2. Профиль пассажира по коду цифровой карты
SELECT * FROM v_passenger_profile WHERE card_code = 'OVZ-0000005';

-- 3. Сотрудник сканирует карту: видит только поля своей роли, просмотр пишется в журнал
--    (сотрудник 1 из службы сопровождения видит всё, сотрудник 2 на стойке регистрации видит меньше)
SELECT * FROM fn_open_card(1, 'OVZ-0000005');
SELECT * FROM fn_open_card(2, 'OVZ-0000005');

-- 4. Кто и когда открывал профиль пассажира (журнал доступа по ФЗ-152)
SELECT a.accessed_at AS когда, s.full_name AS сотрудник, r.name AS пост, a.fields_shown AS какие_поля
  FROM access_log a
  JOIN staff s USING (staff_id)
  JOIN staff_roles r USING (role_code)
 WHERE a.passenger_id = 5
 ORDER BY a.accessed_at DESC;

-- 5. Кому отправить напоминание о переосвидетельствовании (срок истекает в ближайшие 30 дней)
SELECT * FROM v_expiring_disability ORDER BY days_left LIMIT 50;

-- 6. Профили, которые требуют подтверждения: срок инвалидности уже истёк, новых сведений нет
SELECT data_source AS источник, count(*) AS профилей
  FROM passengers
 WHERE group_valid_until < current_date
 GROUP BY data_source;

-- 7. Откуда получены сведения об инвалидности: ЕМИАС, Федеральный реестр инвалидов или вручную
SELECT data_source AS источник,
       count(*) AS пассажиров,
       round(100.0 * count(*) / sum(count(*)) OVER (), 1) AS процент
  FROM passengers
 GROUP BY data_source
 ORDER BY пассажиров DESC;

-- 8. Пассажиры с ОВЗ на рейсах ближайших 3 часов: кого ждать и какую помощь готовить
SELECT f.departure_at AS вылет, f.flight_number AS рейс, f.gate_code AS выход,
       v.full_name AS пассажир, v.category AS категория, v.help_needed AS помощь
  FROM flights f
  JOIN bookings b USING (flight_id)
  JOIN v_passenger_profile v USING (passenger_id)
 WHERE f.departure_at BETWEEN now() AND now() + interval '3 hours'
   AND f.status <> 'Отменён'
 ORDER BY f.departure_at, f.flight_number
 LIMIT 100;

-- 9. Сколько единиц помощи понадобится в ближайшие сутки по терминалам
SELECT g.terminal_code AS терминал, h.name AS вид_помощи, count(*) AS нужно
  FROM flights f
  JOIN gates g USING (gate_code)
  JOIN bookings b USING (flight_id)
  JOIN passenger_help ph USING (passenger_id)
  JOIN help_types h USING (help_code)
 WHERE f.departure_at BETWEEN now() AND now() + interval '1 day'
   AND f.status <> 'Отменён'
 GROUP BY g.terminal_code, h.name
 ORDER BY g.terminal_code, нужно DESC;

-- 10. Главный показатель проекта: удовлетворённость пассажиров по категориям (цель не менее 80%)
SELECT c.name AS категория,
       count(*) AS оценок,
       round(avg(fb.rating), 2) AS средняя_оценка,
       round(100.0 * avg((fb.rating >= 4)::int), 1) AS процент_довольных
  FROM feedback fb
  JOIN bookings b USING (booking_id)
  JOIN passengers p USING (passenger_id)
  JOIN disability_categories c USING (category_code)
 GROUP BY c.name
 ORDER BY процент_довольных DESC;

-- 11. Время реакции на вызовы SOS по терминалам
SELECT terminal_code AS терминал,
       count(*) AS вызовов,
       round(avg(minutes_to_accept), 1) AS минут_до_принятия,
       round(avg(minutes_to_resolve), 1) AS минут_до_закрытия
  FROM v_sos_reaction
 WHERE status = 'Закрыт'
 GROUP BY terminal_code
 ORDER BY terminal_code;

-- 12. Открытые вызовы SOS прямо сейчас
SELECT s.sos_id, s.created_at AS когда, s.terminal_code AS терминал, s.location AS где,
       p.last_name || ' ' || p.first_name AS пассажир, s.status AS статус,
       coalesce(st.full_name, vo.full_name) AS кто_идёт
  FROM sos_calls s
  JOIN passengers p USING (passenger_id)
  LEFT JOIN staff st USING (staff_id)
  LEFT JOIN volunteers vo USING (volunteer_id)
 WHERE s.status <> 'Закрыт'
 ORDER BY s.created_at;

-- 13. Сотрудники, которые закрыли больше всего вызовов SOS
SELECT st.full_name AS сотрудник, st.terminal_code AS терминал, count(*) AS закрыто_вызовов
  FROM sos_calls s JOIN staff st USING (staff_id)
 WHERE s.status = 'Закрыт'
 GROUP BY st.full_name, st.terminal_code
 ORDER BY закрыто_вызовов DESC
 LIMIT 10;

-- 14. Самые популярные направления у пассажиров с ОВЗ
SELECT f.destination AS направление, count(*) AS перелётов
  FROM bookings b JOIN flights f USING (flight_id)
 GROUP BY f.destination
 ORDER BY перелётов DESC
 LIMIT 10;

-- 15. Сколько места занимает каждая таблица
SELECT relname AS таблица,
       n_live_tup AS строк,
       pg_size_pretty(pg_total_relation_size(relid)) AS размер
  FROM pg_stat_user_tables
 WHERE schemaname = 'ovz'
 ORDER BY pg_total_relation_size(relid) DESC;
