using System;
using System.Collections.Generic;
using System.Data;
using System.Data.SqlClient;
using HotelLegacy.Data.Entities;

namespace HotelLegacy.Data
{
    /// <summary>
    /// Classic ADO.NET repository against SQL Server (database HotelDb).
    /// All statements are parameterized; schema lives in database/hotel-db-sqlserver.sql.
    /// </summary>
    public class SqlHotelRepository : IHotelRepository
    {
        private const string ReservationSelect =
            "SELECT r.Id, r.GuestId, r.RoomId, r.CheckInDate, r.CheckOutDate, r.Status, r.TotalAmount, " +
            "r.Adults, r.Children, r.SpecialRequests, r.CreatedAt, r.ActualCheckIn, r.ActualCheckOut, " +
            "g.FirstName + N' ' + g.LastName AS GuestName, g.Email AS GuestEmail, rm.RoomNumber, rm.RoomType " +
            "FROM dbo.Reservations r " +
            "INNER JOIN dbo.Guests g ON g.Id = r.GuestId " +
            "INNER JOIN dbo.Rooms rm ON rm.Id = r.RoomId ";

        private const string RoomSelect =
            "SELECT Id, RoomNumber, RoomType, Floor, BedCount, MaxOccupancy, RatePerNight, Description, IsActive FROM dbo.Rooms ";

        private const string GuestSelect =
            "SELECT Id, FirstName, LastName, Email, Phone, Address, Nationality, CreatedAt FROM dbo.Guests ";

        private readonly string _connectionString;

        public SqlHotelRepository(string connectionString)
        {
            if (string.IsNullOrEmpty(connectionString))
            {
                throw new ArgumentNullException("connectionString");
            }
            _connectionString = connectionString;
        }

        public string DataMode
        {
            get { return HotelRepositoryFactory.SqlMode; }
        }

        public bool IsReadOnly
        {
            get { return false; }
        }

        public IList<Room> GetRooms()
        {
            return Query(RoomSelect + "ORDER BY RoomNumber", null, MapRoom);
        }

        public Room GetRoom(int id)
        {
            return Single(RoomSelect + "WHERE Id = @Id", delegate(SqlCommand cmd)
            {
                cmd.Parameters.Add("@Id", SqlDbType.Int).Value = id;
            }, MapRoom);
        }

        public Room GetRoomByNumber(string roomNumber)
        {
            if (string.IsNullOrEmpty(roomNumber))
            {
                return null;
            }
            return Single(RoomSelect + "WHERE RoomNumber = @RoomNumber", delegate(SqlCommand cmd)
            {
                cmd.Parameters.Add("@RoomNumber", SqlDbType.NVarChar, 10).Value = roomNumber.Trim();
            }, MapRoom);
        }

        public IList<Guest> GetGuests()
        {
            return Query(GuestSelect + "ORDER BY LastName, FirstName", null, MapGuest);
        }

        public Guest GetGuest(int id)
        {
            return Single(GuestSelect + "WHERE Id = @Id", delegate(SqlCommand cmd)
            {
                cmd.Parameters.Add("@Id", SqlDbType.Int).Value = id;
            }, MapGuest);
        }

        public IList<Reservation> GetReservations()
        {
            return Query(ReservationSelect + "ORDER BY r.CheckInDate DESC, r.Id DESC", null, MapReservation);
        }

        public IList<Reservation> GetReservationsForGuest(int guestId)
        {
            return Query(ReservationSelect + "WHERE r.GuestId = @GuestId ORDER BY r.CheckInDate DESC", delegate(SqlCommand cmd)
            {
                cmd.Parameters.Add("@GuestId", SqlDbType.Int).Value = guestId;
            }, MapReservation);
        }

        public IList<Reservation> GetReservationsForRoom(int roomId)
        {
            return Query(ReservationSelect + "WHERE r.RoomId = @RoomId ORDER BY r.CheckInDate DESC", delegate(SqlCommand cmd)
            {
                cmd.Parameters.Add("@RoomId", SqlDbType.Int).Value = roomId;
            }, MapReservation);
        }

        public Reservation GetReservation(int id)
        {
            return Single(ReservationSelect + "WHERE r.Id = @Id", delegate(SqlCommand cmd)
            {
                cmd.Parameters.Add("@Id", SqlDbType.Int).Value = id;
            }, MapReservation);
        }

        public IList<RoomRate> GetRoomRates()
        {
            return Query("SELECT RoomType, TypeName, BaseRate, WeekendUpliftPercent FROM dbo.RoomRates ORDER BY RoomType", null, delegate(IDataRecord r)
            {
                return new RoomRate
                {
                    Type = (RoomType)Convert.ToInt32(r["RoomType"]),
                    TypeName = Convert.ToString(r["TypeName"]),
                    BaseRate = Convert.ToDecimal(r["BaseRate"]),
                    WeekendUpliftPercent = Convert.ToDecimal(r["WeekendUpliftPercent"])
                };
            });
        }

        public bool IsRoomAvailable(int roomId, DateTime checkIn, DateTime checkOut)
        {
            const string sql =
                "SELECT COUNT(*) FROM dbo.Reservations " +
                "WHERE RoomId = @RoomId AND Status IN (1, 2, 3) " +
                "AND CheckInDate < @CheckOut AND CheckOutDate > @CheckIn";

            using (var connection = new SqlConnection(_connectionString))
            using (var command = new SqlCommand(sql, connection))
            {
                command.Parameters.Add("@RoomId", SqlDbType.Int).Value = roomId;
                command.Parameters.Add("@CheckIn", SqlDbType.Date).Value = checkIn.Date;
                command.Parameters.Add("@CheckOut", SqlDbType.Date).Value = checkOut.Date;
                connection.Open();
                var overlapping = Convert.ToInt32(command.ExecuteScalar());
                return overlapping == 0;
            }
        }

        public OccupancySummary GetOccupancy(DateTime asOfDate)
        {
            using (var connection = new SqlConnection(_connectionString))
            using (var command = new SqlCommand("dbo.usp_GetOccupancy", connection))
            {
                command.CommandType = CommandType.StoredProcedure;
                command.Parameters.Add("@AsOfDate", SqlDbType.Date).Value = asOfDate.Date;
                connection.Open();
                using (var reader = command.ExecuteReader())
                {
                    if (!reader.Read())
                    {
                        return new OccupancySummary { AsOfDate = asOfDate.Date };
                    }
                    return new OccupancySummary
                    {
                        AsOfDate = Convert.ToDateTime(reader["AsOfDate"]),
                        TotalRooms = Convert.ToInt32(reader["TotalRooms"]),
                        OccupiedRooms = Convert.ToInt32(reader["OccupiedRooms"]),
                        OccupancyPercent = Convert.ToDecimal(reader["OccupancyPercent"])
                    };
                }
            }
        }

        public int CreateReservation(Reservation reservation)
        {
            if (reservation == null)
            {
                throw new ArgumentNullException("reservation");
            }

            const string sql =
                "INSERT INTO dbo.Reservations " +
                "(GuestId, RoomId, CheckInDate, CheckOutDate, Status, TotalAmount, Adults, Children, SpecialRequests, CreatedAt) " +
                "OUTPUT INSERTED.Id " +
                "VALUES (@GuestId, @RoomId, @CheckInDate, @CheckOutDate, @Status, @TotalAmount, @Adults, @Children, @SpecialRequests, @CreatedAt)";

            using (var connection = new SqlConnection(_connectionString))
            using (var command = new SqlCommand(sql, connection))
            {
                command.Parameters.Add("@GuestId", SqlDbType.Int).Value = reservation.GuestId;
                command.Parameters.Add("@RoomId", SqlDbType.Int).Value = reservation.RoomId;
                command.Parameters.Add("@CheckInDate", SqlDbType.Date).Value = reservation.CheckInDate.Date;
                command.Parameters.Add("@CheckOutDate", SqlDbType.Date).Value = reservation.CheckOutDate.Date;
                command.Parameters.Add("@Status", SqlDbType.Int).Value = (int)reservation.Status;
                var amount = command.Parameters.Add("@TotalAmount", SqlDbType.Decimal);
                amount.Precision = 10;
                amount.Scale = 2;
                amount.Value = reservation.TotalAmount;
                command.Parameters.Add("@Adults", SqlDbType.Int).Value = reservation.Adults;
                command.Parameters.Add("@Children", SqlDbType.Int).Value = reservation.Children;
                command.Parameters.Add("@SpecialRequests", SqlDbType.NVarChar, 500).Value =
                    string.IsNullOrEmpty(reservation.SpecialRequests) ? (object)DBNull.Value : reservation.SpecialRequests;
                command.Parameters.Add("@CreatedAt", SqlDbType.DateTime).Value = reservation.CreatedAt;

                connection.Open();
                var id = Convert.ToInt32(command.ExecuteScalar());
                reservation.Id = id;
                return id;
            }
        }

        private IList<T> Query<T>(string sql, Action<SqlCommand> addParameters, Func<IDataRecord, T> map)
        {
            var results = new List<T>();
            using (var connection = new SqlConnection(_connectionString))
            using (var command = new SqlCommand(sql, connection))
            {
                command.CommandType = CommandType.Text;
                if (addParameters != null)
                {
                    addParameters(command);
                }
                connection.Open();
                using (var reader = command.ExecuteReader())
                {
                    while (reader.Read())
                    {
                        results.Add(map(reader));
                    }
                }
            }
            return results;
        }

        private T Single<T>(string sql, Action<SqlCommand> addParameters, Func<IDataRecord, T> map) where T : class
        {
            var results = Query(sql, addParameters, map);
            return results.Count > 0 ? results[0] : null;
        }

        private static Room MapRoom(IDataRecord r)
        {
            return new Room
            {
                Id = Convert.ToInt32(r["Id"]),
                RoomNumber = Convert.ToString(r["RoomNumber"]),
                Type = (RoomType)Convert.ToInt32(r["RoomType"]),
                Floor = Convert.ToInt32(r["Floor"]),
                BedCount = Convert.ToInt32(r["BedCount"]),
                MaxOccupancy = Convert.ToInt32(r["MaxOccupancy"]),
                RatePerNight = Convert.ToDecimal(r["RatePerNight"]),
                Description = r["Description"] == DBNull.Value ? null : Convert.ToString(r["Description"]),
                IsActive = Convert.ToBoolean(r["IsActive"])
            };
        }

        private static Guest MapGuest(IDataRecord r)
        {
            return new Guest
            {
                Id = Convert.ToInt32(r["Id"]),
                FirstName = Convert.ToString(r["FirstName"]),
                LastName = Convert.ToString(r["LastName"]),
                Email = Convert.ToString(r["Email"]),
                Phone = r["Phone"] == DBNull.Value ? null : Convert.ToString(r["Phone"]),
                Address = r["Address"] == DBNull.Value ? null : Convert.ToString(r["Address"]),
                Nationality = r["Nationality"] == DBNull.Value ? null : Convert.ToString(r["Nationality"]),
                CreatedAt = Convert.ToDateTime(r["CreatedAt"])
            };
        }

        private static Reservation MapReservation(IDataRecord r)
        {
            return new Reservation
            {
                Id = Convert.ToInt32(r["Id"]),
                GuestId = Convert.ToInt32(r["GuestId"]),
                RoomId = Convert.ToInt32(r["RoomId"]),
                CheckInDate = Convert.ToDateTime(r["CheckInDate"]),
                CheckOutDate = Convert.ToDateTime(r["CheckOutDate"]),
                Status = (ReservationStatus)Convert.ToInt32(r["Status"]),
                TotalAmount = Convert.ToDecimal(r["TotalAmount"]),
                Adults = Convert.ToInt32(r["Adults"]),
                Children = Convert.ToInt32(r["Children"]),
                SpecialRequests = r["SpecialRequests"] == DBNull.Value ? null : Convert.ToString(r["SpecialRequests"]),
                CreatedAt = Convert.ToDateTime(r["CreatedAt"]),
                ActualCheckIn = r["ActualCheckIn"] == DBNull.Value ? (DateTime?)null : Convert.ToDateTime(r["ActualCheckIn"]),
                ActualCheckOut = r["ActualCheckOut"] == DBNull.Value ? (DateTime?)null : Convert.ToDateTime(r["ActualCheckOut"]),
                GuestName = Convert.ToString(r["GuestName"]),
                GuestEmail = Convert.ToString(r["GuestEmail"]),
                RoomNumber = Convert.ToString(r["RoomNumber"]),
                RoomType = (RoomType)Convert.ToInt32(r["RoomType"])
            };
        }
    }
}
