-- H2 seed data for local runs and tests only (same data as database/loyalty-db-postgres.sql)
INSERT INTO members (email, first_name, last_name, tier, points_balance, joined_on) VALUES
    ('james.mitchell@email.com',   'James',     'Mitchell',  'GOLD',     18250, TIMESTAMP '2024-01-15 00:00:00'),
    ('sofia.andersson@email.com',  'Sofia',     'Andersson', 'SILVER',    7400, TIMESTAMP '2024-02-03 00:00:00'),
    ('carlos.rodriguez@email.com', 'Carlos',    'Rodriguez', 'BRONZE',    2100, TIMESTAMP '2024-02-18 00:00:00'),
    ('yuki.tanaka@email.com',      'Yuki',      'Tanaka',    'PLATINUM', 42800, TIMESTAMP '2024-03-05 00:00:00'),
    ('emma.thompson@email.com',    'Emma',      'Thompson',  'SILVER',    9650, TIMESTAMP '2024-03-22 00:00:00'),
    ('marco.ferrari@email.com',    'Marco',     'Ferrari',   'BRONZE',    3300, TIMESTAMP '2024-04-10 00:00:00'),
    ('aisha.khalil@email.com',     'Aisha',     'Khalil',    'GOLD',     21500, TIMESTAMP '2024-04-28 00:00:00'),
    ('david.chen@email.com',       'David',     'Chen',      'PLATINUM', 55120, TIMESTAMP '2024-05-14 00:00:00'),
    ('marie.dubois@email.com',     'Marie',     'Dubois',    'BRONZE',    1250, TIMESTAMP '2024-05-30 00:00:00'),
    ('lucas.oliveira@email.com',   'Lucas',     'Oliveira',  'SILVER',    5600, TIMESTAMP '2024-06-07 00:00:00'),
    ('priya.sharma@email.com',     'Priya',     'Sharma',    'GOLD',     16900, TIMESTAMP '2024-06-20 00:00:00'),
    ('alex.petrov@email.com',      'Alexander', 'Petrov',    'BRONZE',     800, TIMESTAMP '2024-07-03 00:00:00'),
    ('hannah.mueller@email.com',   'Hannah',    'Müller',    'SILVER',   11200, TIMESTAMP '2024-07-18 00:00:00'),
    ('omar.hassan@email.com',      'Omar',      'Hassan',    'BRONZE',    4450, TIMESTAMP '2024-08-01 00:00:00'),
    ('isabella.rossi@email.com',   'Isabella',  'Rossi',     'BRONZE',     500, TIMESTAMP '2024-08-15 00:00:00');

INSERT INTO rewards (code, name, points_cost) VALUES
    ('BREAKFAST',     'Complimentary breakfast for two',  1500),
    ('LATE-CHECKOUT', 'Guaranteed 2 pm late checkout',    2500),
    ('SPA-60',        '60-minute Azure Spa treatment',    6000),
    ('UPGRADE',       'Room upgrade to next category',    8000),
    ('FREE-NIGHT',    'Free night in a Deluxe room',     20000);

INSERT INTO points_transactions (member_id, points, reason, created_at)
    SELECT id, 5000, 'Stay - Deluxe room, 3 nights', TIMESTAMP '2024-03-12 11:00:00' FROM members WHERE email = 'james.mitchell@email.com';
INSERT INTO points_transactions (member_id, points, reason, created_at)
    SELECT id, -1500, 'Redeemed reward BREAKFAST', TIMESTAMP '2024-03-13 08:30:00' FROM members WHERE email = 'james.mitchell@email.com';
INSERT INTO points_transactions (member_id, points, reason, created_at)
    SELECT id, 12000, 'Stay - Presidential suite, 4 nights', TIMESTAMP '2024-05-02 12:00:00' FROM members WHERE email = 'yuki.tanaka@email.com';
INSERT INTO points_transactions (member_id, points, reason, created_at)
    SELECT id, 15000, 'Stay - Suite, 5 nights', TIMESTAMP '2024-06-20 10:15:00' FROM members WHERE email = 'david.chen@email.com';
INSERT INTO points_transactions (member_id, points, reason, created_at)
    SELECT id, -8000, 'Redeemed reward UPGRADE', TIMESTAMP '2024-09-01 15:45:00' FROM members WHERE email = 'david.chen@email.com';
