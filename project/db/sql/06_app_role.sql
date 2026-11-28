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
