/*
    Grand Azure Hotel - HotelDb schema and seed data (SQL Server 2016+).

    * Idempotent: safe to run repeatedly (objects are created only when missing; seed rows are
      inserted only when their Id is missing - existing rows are never updated or deleted).
    * Run with sqlcmd as a sysadmin, e.g.:
        sqlcmd -S hotel-sql.modernhotel.lab -E -b -i hotel-db-sqlserver.sql
    * Logins/users are NOT created here. The lab installer creates the SQL login and the
      HotelDb user [hotel_app] (db_datareader, db_datawriter, EXECUTE) with a generated password.
    * Seed data is centred on business date 2025-07-23 (occupancy 60% on that date).
*/
SET NOCOUNT ON;
SET DATEFORMAT ymd;   -- seed literals are yyyy-MM-dd regardless of the server login language
GO

IF DB_ID(N'HotelDb') IS NULL
BEGIN
    PRINT 'Creating database HotelDb...';
    CREATE DATABASE [HotelDb];
END
GO

USE [HotelDb];
GO

/* ------------------------------------------------------------------ */
/* Tables                                                              */
/* ------------------------------------------------------------------ */

IF OBJECT_ID(N'dbo.RoomRates', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.RoomRates
    (
        RoomType              INT            NOT NULL CONSTRAINT PK_RoomRates PRIMARY KEY,
        TypeName              NVARCHAR(50)   NOT NULL,
        BaseRate              DECIMAL(10, 2) NOT NULL,
        WeekendUpliftPercent  DECIMAL(5, 2)  NOT NULL CONSTRAINT DF_RoomRates_WeekendUplift DEFAULT (0)
    );
END
GO

IF OBJECT_ID(N'dbo.Rooms', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Rooms
    (
        Id            INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Rooms PRIMARY KEY,
        RoomNumber    NVARCHAR(10)   NOT NULL,
        RoomType      INT            NOT NULL,
        Floor         INT            NOT NULL,
        BedCount      INT            NOT NULL,
        MaxOccupancy  INT            NOT NULL,
        RatePerNight  DECIMAL(10, 2) NOT NULL,
        Description   NVARCHAR(500)  NULL,
        IsActive      BIT            NOT NULL CONSTRAINT DF_Rooms_IsActive DEFAULT (1),
        CONSTRAINT UQ_Rooms_RoomNumber UNIQUE (RoomNumber),
        CONSTRAINT FK_Rooms_RoomRates FOREIGN KEY (RoomType) REFERENCES dbo.RoomRates (RoomType)
    );
END
GO

IF OBJECT_ID(N'dbo.Guests', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Guests
    (
        Id           INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Guests PRIMARY KEY,
        FirstName    NVARCHAR(100) NOT NULL,
        LastName     NVARCHAR(100) NOT NULL,
        Email        NVARCHAR(200) NOT NULL,
        Phone        NVARCHAR(30)  NULL,
        Address      NVARCHAR(300) NULL,
        Nationality  NVARCHAR(50)  NULL,
        CreatedAt    DATETIME      NOT NULL CONSTRAINT DF_Guests_CreatedAt DEFAULT (GETDATE()),
        CONSTRAINT UQ_Guests_Email UNIQUE (Email)
    );
END
GO

IF OBJECT_ID(N'dbo.Reservations', N'U') IS NULL
BEGIN
    CREATE TABLE dbo.Reservations
    (
        Id               INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_Reservations PRIMARY KEY,
        GuestId          INT            NOT NULL,
        RoomId           INT            NOT NULL,
        CheckInDate      DATE           NOT NULL,
        CheckOutDate     DATE           NOT NULL,
        Status           INT            NOT NULL CONSTRAINT DF_Reservations_Status DEFAULT (1),
        TotalAmount      DECIMAL(10, 2) NOT NULL,
        Adults           INT            NOT NULL CONSTRAINT DF_Reservations_Adults DEFAULT (1),
        Children         INT            NOT NULL CONSTRAINT DF_Reservations_Children DEFAULT (0),
        SpecialRequests  NVARCHAR(500)  NULL,
        CreatedAt        DATETIME       NOT NULL CONSTRAINT DF_Reservations_CreatedAt DEFAULT (GETDATE()),
        ActualCheckIn    DATETIME       NULL,
        ActualCheckOut   DATETIME       NULL,
        CONSTRAINT FK_Reservations_Guests FOREIGN KEY (GuestId) REFERENCES dbo.Guests (Id),
        CONSTRAINT FK_Reservations_Rooms FOREIGN KEY (RoomId) REFERENCES dbo.Rooms (Id),
        CONSTRAINT CK_Reservations_Dates CHECK (CheckOutDate > CheckInDate),
        CONSTRAINT CK_Reservations_Status CHECK (Status BETWEEN 1 AND 6)
    );
END
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Reservations_RoomId_Dates' AND object_id = OBJECT_ID(N'dbo.Reservations'))
    CREATE NONCLUSTERED INDEX IX_Reservations_RoomId_Dates ON dbo.Reservations (RoomId, CheckInDate, CheckOutDate) INCLUDE (Status);
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE name = N'IX_Reservations_GuestId' AND object_id = OBJECT_ID(N'dbo.Reservations'))
    CREATE NONCLUSTERED INDEX IX_Reservations_GuestId ON dbo.Reservations (GuestId);
GO

/* ------------------------------------------------------------------ */
/* Seed: room rates (RoomType 1=Standard 2=Deluxe 3=Suite 4=Penthouse) */
/* ------------------------------------------------------------------ */

MERGE dbo.RoomRates AS target
USING (VALUES
    (1, N'Standard',  129.00, 10.00),
    (2, N'Deluxe',    199.00, 15.00),
    (3, N'Suite',     349.00, 20.00),
    (4, N'Penthouse', 799.00, 25.00)
) AS source (RoomType, TypeName, BaseRate, WeekendUpliftPercent)
ON target.RoomType = source.RoomType
WHEN NOT MATCHED BY TARGET THEN
    INSERT (RoomType, TypeName, BaseRate, WeekendUpliftPercent)
    VALUES (source.RoomType, source.TypeName, source.BaseRate, source.WeekendUpliftPercent);
GO

/* ------------------------------------------------------------------ */
/* Seed: rooms                                                         */
/* ------------------------------------------------------------------ */

SET IDENTITY_INSERT dbo.Rooms ON;

MERGE dbo.Rooms AS target
USING (VALUES
    (1,  N'101', 1, 1, 1, 2, 129.00, N'Cozy standard room with garden view'),
    (2,  N'102', 1, 1, 2, 4, 149.00, N'Spacious standard double room'),
    (3,  N'201', 2, 2, 1, 2, 199.00, N'Deluxe room with city view'),
    (4,  N'202', 2, 2, 2, 4, 229.00, N'Deluxe double room with balcony'),
    (5,  N'203', 2, 2, 1, 2, 199.00, N'Deluxe room with pool view'),
    (6,  N'301', 3, 3, 1, 3, 349.00, N'Junior suite with separate living area'),
    (7,  N'302', 3, 3, 2, 4, 449.00, N'Executive suite with panoramic view'),
    (8,  N'303', 3, 3, 2, 4, 499.00, N'Presidential suite with private terrace'),
    (9,  N'401', 4, 4, 2, 4, 799.00, N'Penthouse with full-floor panoramic views'),
    (10, N'402', 4, 4, 3, 6, 999.00, N'Grand penthouse with private pool access')
) AS source (Id, RoomNumber, RoomType, Floor, BedCount, MaxOccupancy, RatePerNight, Description)
ON target.Id = source.Id
WHEN NOT MATCHED BY TARGET THEN
    INSERT (Id, RoomNumber, RoomType, Floor, BedCount, MaxOccupancy, RatePerNight, Description, IsActive)
    VALUES (source.Id, source.RoomNumber, source.RoomType, source.Floor, source.BedCount, source.MaxOccupancy, source.RatePerNight, source.Description, 1);

SET IDENTITY_INSERT dbo.Rooms OFF;
GO

/* ------------------------------------------------------------------ */
/* Seed: guests (NCHAR() keeps the script ASCII-safe for sqlcmd)       */
/* ------------------------------------------------------------------ */

SET IDENTITY_INSERT dbo.Guests ON;

MERGE dbo.Guests AS target
USING (VALUES
    (1,  N'James',     N'Mitchell',                      N'james.mitchell@email.com',   N'+1-555-0101',      N'123 Oak Street, New York, NY',                          N'American',  CAST('2024-01-15' AS DATETIME)),
    (2,  N'Sofia',     N'Andersson',                     N'sofia.andersson@email.com',  N'+46-70-123456',    N'Storgatan 5, Stockholm',                                N'Swedish',   CAST('2024-02-03' AS DATETIME)),
    (3,  N'Carlos',    N'Rodriguez',                     N'carlos.rodriguez@email.com', N'+34-91-234567',    N'Calle Mayor 42, Madrid',                                N'Spanish',   CAST('2024-02-18' AS DATETIME)),
    (4,  N'Yuki',      N'Tanaka',                        N'yuki.tanaka@email.com',      N'+81-3-12345678',   N'1-2-3 Shinjuku, Tokyo',                                 N'Japanese',  CAST('2024-03-05' AS DATETIME)),
    (5,  N'Emma',      N'Thompson',                      N'emma.thompson@email.com',    N'+44-20-987654',    N'15 Baker Street, London',                               N'British',   CAST('2024-03-22' AS DATETIME)),
    (6,  N'Marco',     N'Ferrari',                       N'marco.ferrari@email.com',    N'+39-02-345678',    N'Via Roma 88, Milan',                                    N'Italian',   CAST('2024-04-10' AS DATETIME)),
    (7,  N'Aisha',     N'Khalil',                        N'aisha.khalil@email.com',     N'+971-50-123456',   N'DIFC Tower, Dubai',                                     N'Emirati',   CAST('2024-04-28' AS DATETIME)),
    (8,  N'David',     N'Chen',                          N'david.chen@email.com',       N'+1-650-555-0199',  N'500 Sand Hill Rd, Palo Alto',                           N'American',  CAST('2024-05-14' AS DATETIME)),
    (9,  N'Marie',     N'Dubois',                        N'marie.dubois@email.com',     N'+33-1-23456789',   N'12 Rue de Rivoli, Paris',                               N'French',    CAST('2024-05-30' AS DATETIME)),
    (10, N'Lucas',     N'Oliveira',                      N'lucas.oliveira@email.com',   N'+55-11-98765432',  N'Av Paulista 1500, S' + NCHAR(227) + N'o Paulo',         N'Brazilian', CAST('2024-06-07' AS DATETIME)),
    (11, N'Priya',     N'Sharma',                        N'priya.sharma@email.com',     N'+91-98765-43210',  N'MG Road, Bangalore',                                    N'Indian',    CAST('2024-06-20' AS DATETIME)),
    (12, N'Alexander', N'Petrov',                        N'alex.petrov@email.com',      N'+7-495-123456',    N'Tverskaya 10, Moscow',                                  N'Russian',   CAST('2024-07-03' AS DATETIME)),
    (13, N'Hannah',    N'M' + NCHAR(252) + N'ller',      N'hannah.mueller@email.com',   N'+49-30-123456',    N'Kurf' + NCHAR(252) + N'rstendamm 100, Berlin',          N'German',    CAST('2024-07-18' AS DATETIME)),
    (14, N'Omar',      N'Hassan',                        N'omar.hassan@email.com',      N'+20-2-12345678',   N'Tahrir Square 5, Cairo',                                N'Egyptian',  CAST('2024-08-01' AS DATETIME)),
    (15, N'Isabella',  N'Rossi',                         N'isabella.rossi@email.com',   N'+39-06-456789',    N'Piazza Navona 3, Rome',                                 N'Italian',   CAST('2024-08-15' AS DATETIME))
) AS source (Id, FirstName, LastName, Email, Phone, Address, Nationality, CreatedAt)
ON target.Id = source.Id
WHEN NOT MATCHED BY TARGET THEN
    INSERT (Id, FirstName, LastName, Email, Phone, Address, Nationality, CreatedAt)
    VALUES (source.Id, source.FirstName, source.LastName, source.Email, source.Phone, source.Address, source.Nationality, source.CreatedAt);

SET IDENTITY_INSERT dbo.Guests OFF;
GO

/* ------------------------------------------------------------------ */
/* Seed: reservations (Status 1=Pending 2=Confirmed 3=CheckedIn        */
/*                     4=CheckedOut 5=Cancelled 6=NoShow)              */
/* ------------------------------------------------------------------ */

SET IDENTITY_INSERT dbo.Reservations ON;

MERGE dbo.Reservations AS target
USING (VALUES
    (1,  1,  3,  CAST('2025-07-13' AS DATE), CAST('2025-07-16' AS DATE), 4,  597.00, 2, 0, CAST('2025-07-03' AS DATETIME), CAST('2025-07-13T15:00:00' AS DATETIME), CAST('2025-07-16T11:00:00' AS DATETIME)),
    (2,  2,  6,  CAST('2025-07-15' AS DATE), CAST('2025-07-18' AS DATE), 4, 1047.00, 1, 0, CAST('2025-07-08' AS DATETIME), CAST('2025-07-15T15:00:00' AS DATETIME), CAST('2025-07-18T11:00:00' AS DATETIME)),
    (3,  5,  1,  CAST('2025-07-17' AS DATE), CAST('2025-07-19' AS DATE), 4,  258.00, 1, 0, CAST('2025-07-09' AS DATETIME), CAST('2025-07-17T15:00:00' AS DATETIME), CAST('2025-07-19T11:00:00' AS DATETIME)),
    (4,  9,  9,  CAST('2025-07-18' AS DATE), CAST('2025-07-21' AS DATE), 4, 2397.00, 2, 1, CAST('2025-07-05' AS DATETIME), CAST('2025-07-18T15:00:00' AS DATETIME), CAST('2025-07-21T11:00:00' AS DATETIME)),
    (5,  3,  4,  CAST('2025-07-21' AS DATE), CAST('2025-07-25' AS DATE), 3,  916.00, 2, 2, CAST('2025-07-03' AS DATETIME), CAST('2025-07-21T15:00:00' AS DATETIME), CAST(NULL AS DATETIME)),
    (6,  4,  7,  CAST('2025-07-22' AS DATE), CAST('2025-07-26' AS DATE), 3, 1796.00, 2, 0, CAST('2025-07-11' AS DATETIME), CAST('2025-07-22T15:00:00' AS DATETIME), CAST(NULL AS DATETIME)),
    (7,  7,  10, CAST('2025-07-23' AS DATE), CAST('2025-07-27' AS DATE), 3, 3996.00, 2, 2, CAST('2025-06-23' AS DATETIME), CAST('2025-07-23T15:00:00' AS DATETIME), CAST(NULL AS DATETIME)),
    (8,  8,  5,  CAST('2025-07-20' AS DATE), CAST('2025-07-24' AS DATE), 3,  796.00, 1, 0, CAST('2025-07-13' AS DATETIME), CAST('2025-07-20T15:00:00' AS DATETIME), CAST(NULL AS DATETIME)),
    (9,  6,  8,  CAST('2025-07-23' AS DATE), CAST('2025-07-26' AS DATE), 2, 1497.00, 2, 0, CAST('2025-06-28' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (10, 11, 2,  CAST('2025-07-23' AS DATE), CAST('2025-07-25' AS DATE), 2,  298.00, 2, 1, CAST('2025-07-16' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (11, 10, 6,  CAST('2025-07-25' AS DATE), CAST('2025-07-28' AS DATE), 2, 1047.00, 2, 0, CAST('2025-07-09' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (12, 12, 3,  CAST('2025-07-26' AS DATE), CAST('2025-07-29' AS DATE), 2,  597.00, 1, 0, CAST('2025-07-18' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (13, 13, 9,  CAST('2025-07-28' AS DATE), CAST('2025-08-01' AS DATE), 2, 3196.00, 2, 0, CAST('2025-07-03' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (14, 14, 1,  CAST('2025-07-30' AS DATE), CAST('2025-08-02' AS DATE), 1,  387.00, 1, 0, CAST('2025-07-21' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (15, 15, 7,  CAST('2025-08-02' AS DATE), CAST('2025-08-06' AS DATE), 1, 1796.00, 2, 0, CAST('2025-07-22' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (16, 1,  2,  CAST('2025-07-08' AS DATE), CAST('2025-07-11' AS DATE), 5,  447.00, 2, 0, CAST('2025-06-23' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (17, 5,  8,  CAST('2025-07-27' AS DATE), CAST('2025-07-30' AS DATE), 5, 1497.00, 1, 0, CAST('2025-07-13' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (18, 12, 5,  CAST('2025-07-20' AS DATE), CAST('2025-07-22' AS DATE), 6,  398.00, 1, 0, CAST('2025-07-11' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (19, 2,  4,  CAST('2025-08-06' AS DATE), CAST('2025-08-09' AS DATE), 2,  687.00, 2, 2, CAST('2025-07-20' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME)),
    (20, 8,  10, CAST('2025-08-12' AS DATE), CAST('2025-08-17' AS DATE), 1, 4995.00, 2, 0, CAST('2025-07-23' AS DATETIME), CAST(NULL AS DATETIME), CAST(NULL AS DATETIME))
) AS source (Id, GuestId, RoomId, CheckInDate, CheckOutDate, Status, TotalAmount, Adults, Children, CreatedAt, ActualCheckIn, ActualCheckOut)
ON target.Id = source.Id
WHEN NOT MATCHED BY TARGET THEN
    INSERT (Id, GuestId, RoomId, CheckInDate, CheckOutDate, Status, TotalAmount, Adults, Children, SpecialRequests, CreatedAt, ActualCheckIn, ActualCheckOut)
    VALUES (source.Id, source.GuestId, source.RoomId, source.CheckInDate, source.CheckOutDate, source.Status, source.TotalAmount, source.Adults, source.Children, NULL, source.CreatedAt, source.ActualCheckIn, source.ActualCheckOut);

SET IDENTITY_INSERT dbo.Reservations OFF;
GO

/* ------------------------------------------------------------------ */
/* Legacy reporting procedure used by the HotelLegacy.Web dashboard    */
/* ------------------------------------------------------------------ */

IF OBJECT_ID(N'dbo.usp_GetOccupancy', N'P') IS NULL
    EXEC (N'CREATE PROCEDURE dbo.usp_GetOccupancy AS SELECT 1;');
GO

ALTER PROCEDURE dbo.usp_GetOccupancy
    @AsOfDate DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;

    IF @AsOfDate IS NULL
        SET @AsOfDate = CAST(GETDATE() AS DATE);

    DECLARE @TotalRooms INT, @OccupiedRooms INT;

    SELECT @TotalRooms = COUNT(*) FROM dbo.Rooms WHERE IsActive = 1;

    SELECT @OccupiedRooms = COUNT(DISTINCT r.RoomId)
    FROM dbo.Reservations r
    WHERE r.Status IN (2, 3)            -- Confirmed, CheckedIn
      AND r.CheckInDate <= @AsOfDate
      AND r.CheckOutDate > @AsOfDate;

    SELECT
        @AsOfDate AS AsOfDate,
        @TotalRooms AS TotalRooms,
        @OccupiedRooms AS OccupiedRooms,
        CAST(CASE WHEN @TotalRooms = 0 THEN 0
                  ELSE ROUND(100.0 * @OccupiedRooms / @TotalRooms, 2) END AS DECIMAL(5, 2)) AS OccupancyPercent;
END
GO

PRINT 'HotelDb schema and seed data are up to date.';
SELECT
    (SELECT COUNT(*) FROM dbo.Rooms)        AS Rooms,
    (SELECT COUNT(*) FROM dbo.Guests)       AS Guests,
    (SELECT COUNT(*) FROM dbo.Reservations) AS Reservations;
GO
