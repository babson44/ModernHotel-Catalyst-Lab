-- =============================================================================
-- Grand Azure Hotel - Loyalty database (PostgreSQL 14)
-- Schema + seed for database "loyalty". Idempotent: safe to run repeatedly.
-- Run as the application role (it must own the schema objects), e.g.:
--   psql -h hotel-pg.modernhotel.lab -U loyalty_app -d loyalty -v ON_ERROR_STOP=1 -f loyalty-db-postgres.sql
-- Table/column names MUST match the JPA mappings in app/legacy-java (snake_case).
-- =============================================================================

CREATE TABLE IF NOT EXISTS members (
    id              BIGSERIAL    PRIMARY KEY,
    email           VARCHAR(200) NOT NULL,
    first_name      VARCHAR(100) NOT NULL,
    last_name       VARCHAR(100) NOT NULL,
    tier            VARCHAR(20)  NOT NULL DEFAULT 'BRONZE',
    points_balance  INTEGER      NOT NULL DEFAULT 0,
    joined_on       TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP,
    CONSTRAINT uq_members_email UNIQUE (email),
    CONSTRAINT ck_members_tier CHECK (tier IN ('BRONZE', 'SILVER', 'GOLD', 'PLATINUM'))
);

CREATE TABLE IF NOT EXISTS points_transactions (
    id          BIGSERIAL    PRIMARY KEY,
    member_id   BIGINT       NOT NULL REFERENCES members (id),
    points      INTEGER      NOT NULL,
    reason      VARCHAR(255) NOT NULL,
    created_at  TIMESTAMP    NOT NULL DEFAULT CURRENT_TIMESTAMP
);

CREATE INDEX IF NOT EXISTS ix_points_transactions_member_id ON points_transactions (member_id);

CREATE TABLE IF NOT EXISTS rewards (
    id          BIGSERIAL    PRIMARY KEY,
    code        VARCHAR(50)  NOT NULL,
    name        VARCHAR(200) NOT NULL,
    points_cost INTEGER      NOT NULL,
    CONSTRAINT uq_rewards_code UNIQUE (code)
);

-- -----------------------------------------------------------------------------
-- Seed: the same 15 guests as the hotel database (HotelDb)
-- Tier thresholds: BRONZE < 5000 <= SILVER < 15000 <= GOLD < 40000 <= PLATINUM
-- -----------------------------------------------------------------------------
INSERT INTO members (email, first_name, last_name, tier, points_balance, joined_on) VALUES
    ('james.mitchell@email.com',   'James',     'Mitchell',  'GOLD',     18250, '2024-01-15 00:00:00'),
    ('sofia.andersson@email.com',  'Sofia',     'Andersson', 'SILVER',    7400, '2024-02-03 00:00:00'),
    ('carlos.rodriguez@email.com', 'Carlos',    'Rodriguez', 'BRONZE',    2100, '2024-02-18 00:00:00'),
    ('yuki.tanaka@email.com',      'Yuki',      'Tanaka',    'PLATINUM', 42800, '2024-03-05 00:00:00'),
    ('emma.thompson@email.com',    'Emma',      'Thompson',  'SILVER',    9650, '2024-03-22 00:00:00'),
    ('marco.ferrari@email.com',    'Marco',     'Ferrari',   'BRONZE',    3300, '2024-04-10 00:00:00'),
    ('aisha.khalil@email.com',     'Aisha',     'Khalil',    'GOLD',     21500, '2024-04-28 00:00:00'),
    ('david.chen@email.com',       'David',     'Chen',      'PLATINUM', 55120, '2024-05-14 00:00:00'),
    ('marie.dubois@email.com',     'Marie',     'Dubois',    'BRONZE',    1250, '2024-05-30 00:00:00'),
    ('lucas.oliveira@email.com',   'Lucas',     'Oliveira',  'SILVER',    5600, '2024-06-07 00:00:00'),
    ('priya.sharma@email.com',     'Priya',     'Sharma',    'GOLD',     16900, '2024-06-20 00:00:00'),
    ('alex.petrov@email.com',      'Alexander', 'Petrov',    'BRONZE',     800, '2024-07-03 00:00:00'),
    ('hannah.mueller@email.com',   'Hannah',    'Müller',    'SILVER',   11200, '2024-07-18 00:00:00'),
    ('omar.hassan@email.com',      'Omar',      'Hassan',    'BRONZE',    4450, '2024-08-01 00:00:00'),
    ('isabella.rossi@email.com',   'Isabella',  'Rossi',     'BRONZE',     500, '2024-08-15 00:00:00')
ON CONFLICT (email) DO NOTHING;

INSERT INTO rewards (code, name, points_cost) VALUES
    ('BREAKFAST',     'Complimentary breakfast for two',  1500),
    ('LATE-CHECKOUT', 'Guaranteed 2 pm late checkout',    2500),
    ('SPA-60',        '60-minute Azure Spa treatment',    6000),
    ('UPGRADE',       'Room upgrade to next category',    8000),
    ('FREE-NIGHT',    'Free night in a Deluxe room',     20000)
ON CONFLICT (code) DO NOTHING;

-- Historical transactions (inserted once: guarded by NOT EXISTS on member + reason + created_at)
INSERT INTO points_transactions (member_id, points, reason, created_at)
SELECT m.id, t.points, t.reason, t.created_at
FROM (VALUES
    ('james.mitchell@email.com',   5000, 'Stay - Deluxe room, 3 nights',        TIMESTAMP '2024-03-12 11:00:00'),
    ('james.mitchell@email.com',  -1500, 'Redeemed reward BREAKFAST',           TIMESTAMP '2024-03-13 08:30:00'),
    ('yuki.tanaka@email.com',     12000, 'Stay - Presidential suite, 4 nights', TIMESTAMP '2024-05-02 12:00:00'),
    ('david.chen@email.com',      15000, 'Stay - Suite, 5 nights',              TIMESTAMP '2024-06-20 10:15:00'),
    ('david.chen@email.com',      -8000, 'Redeemed reward UPGRADE',             TIMESTAMP '2024-09-01 15:45:00'),
    ('aisha.khalil@email.com',     7500, 'Stay - Executive room, 2 nights',     TIMESTAMP '2024-07-15 14:00:00'),
    ('emma.thompson@email.com',    3200, 'Stay - Standard room, 2 nights',      TIMESTAMP '2024-08-09 16:20:00'),
    ('priya.sharma@email.com',     4100, 'Restaurant and spa spend',            TIMESTAMP '2024-09-18 19:05:00'),
    ('lucas.oliveira@email.com',   2600, 'Stay - Standard room, 2 nights',      TIMESTAMP '2024-10-04 09:40:00'),
    ('hannah.mueller@email.com',  -2500, 'Redeemed reward LATE-CHECKOUT',       TIMESTAMP '2024-11-22 07:55:00')
) AS t(email, points, reason, created_at)
JOIN members m ON m.email = t.email
WHERE NOT EXISTS (
    SELECT 1 FROM points_transactions p
    WHERE p.member_id = m.id AND p.reason = t.reason AND p.created_at = t.created_at
);
