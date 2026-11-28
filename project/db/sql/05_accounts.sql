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
