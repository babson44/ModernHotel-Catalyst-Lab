using System;
using System.Collections.Generic;
using System.Globalization;
using System.IO;
using System.Linq;
using System.Xml.Linq;
using HotelLegacy.Data.Entities;

namespace HotelLegacy.Data
{
    /// <summary>
    /// Read-only repository backed by App_Data\hotel-seed.xml ("reporting mode").
    /// Used on the physical server (hotel-legacy-phys) where no SQL Server is reachable.
    /// </summary>
    public class XmlHotelRepository : IHotelRepository
    {
        private readonly List<Room> _rooms;
        private readonly List<Guest> _guests;
        private readonly List<Reservation> _reservations;
        private readonly List<RoomRate> _roomRates;

        public XmlHotelRepository(string seedFilePath)
        {
            if (string.IsNullOrEmpty(seedFilePath))
            {
                throw new ArgumentNullException("seedFilePath");
            }
            if (!File.Exists(seedFilePath))
            {
                throw new FileNotFoundException("Hotel seed file not found. Expected App_Data\\hotel-seed.xml.", seedFilePath);
            }

            var document = XDocument.Load(seedFilePath);
            var root = document.Root;

            _roomRates = root.Elements("roomRates").Elements("roomRate").Select(e => new RoomRate
            {
                Type = ParseEnum<RoomType>(Attr(e, "type")),
                TypeName = Attr(e, "type"),
                BaseRate = ParseDecimal(Attr(e, "baseRate")),
                WeekendUpliftPercent = ParseDecimal(Attr(e, "weekendUpliftPercent"))
            }).ToList();

            _rooms = root.Elements("rooms").Elements("room").Select(e => new Room
            {
                Id = ParseInt(Attr(e, "id")),
                RoomNumber = Attr(e, "number"),
                Type = ParseEnum<RoomType>(Attr(e, "type")),
                Floor = ParseInt(Attr(e, "floor")),
                BedCount = ParseInt(Attr(e, "beds")),
                MaxOccupancy = ParseInt(Attr(e, "maxOccupancy")),
                RatePerNight = ParseDecimal(Attr(e, "ratePerNight")),
                Description = e.Value,
                IsActive = !string.Equals(Attr(e, "isActive"), "false", StringComparison.OrdinalIgnoreCase)
            }).ToList();

            _guests = root.Elements("guests").Elements("guest").Select(e => new Guest
            {
                Id = ParseInt(Attr(e, "id")),
                FirstName = Attr(e, "firstName"),
                LastName = Attr(e, "lastName"),
                Email = Attr(e, "email"),
                Phone = Attr(e, "phone"),
                Address = Attr(e, "address"),
                Nationality = Attr(e, "nationality"),
                CreatedAt = ParseDate(Attr(e, "createdAt")).GetValueOrDefault()
            }).ToList();

            _reservations = root.Elements("reservations").Elements("reservation").Select(e => new Reservation
            {
                Id = ParseInt(Attr(e, "id")),
                GuestId = ParseInt(Attr(e, "guestId")),
                RoomId = ParseInt(Attr(e, "roomId")),
                CheckInDate = ParseDate(Attr(e, "checkIn")).GetValueOrDefault(),
                CheckOutDate = ParseDate(Attr(e, "checkOut")).GetValueOrDefault(),
                Status = ParseEnum<ReservationStatus>(Attr(e, "status")),
                TotalAmount = ParseDecimal(Attr(e, "totalAmount")),
                Adults = ParseInt(Attr(e, "adults")),
                Children = ParseInt(Attr(e, "children")),
                SpecialRequests = Attr(e, "specialRequests"),
                CreatedAt = ParseDate(Attr(e, "createdAt")).GetValueOrDefault(),
                ActualCheckIn = ParseDate(Attr(e, "actualCheckIn")),
                ActualCheckOut = ParseDate(Attr(e, "actualCheckOut"))
            }).ToList();

            foreach (var reservation in _reservations)
            {
                var guest = _guests.FirstOrDefault(g => g.Id == reservation.GuestId);
                var room = _rooms.FirstOrDefault(r => r.Id == reservation.RoomId);
                if (guest != null)
                {
                    reservation.GuestName = guest.FullName;
                    reservation.GuestEmail = guest.Email;
                }
                if (room != null)
                {
                    reservation.RoomNumber = room.RoomNumber;
                    reservation.RoomType = room.Type;
                }
            }
        }

        public string DataMode
        {
            get { return HotelRepositoryFactory.XmlMode; }
        }

        public bool IsReadOnly
        {
            get { return true; }
        }

        public IList<Room> GetRooms()
        {
            return _rooms.OrderBy(r => r.RoomNumber).ToList();
        }

        public Room GetRoom(int id)
        {
            return _rooms.FirstOrDefault(r => r.Id == id);
        }

        public Room GetRoomByNumber(string roomNumber)
        {
            if (string.IsNullOrEmpty(roomNumber))
            {
                return null;
            }
            var trimmed = roomNumber.Trim();
            return _rooms.FirstOrDefault(r => string.Equals(r.RoomNumber, trimmed, StringComparison.OrdinalIgnoreCase));
        }

        public IList<Guest> GetGuests()
        {
            return _guests.OrderBy(g => g.LastName).ThenBy(g => g.FirstName).ToList();
        }

        public Guest GetGuest(int id)
        {
            return _guests.FirstOrDefault(g => g.Id == id);
        }

        public IList<Reservation> GetReservations()
        {
            return _reservations.OrderByDescending(r => r.CheckInDate).ThenByDescending(r => r.Id).ToList();
        }

        public IList<Reservation> GetReservationsForGuest(int guestId)
        {
            return _reservations.Where(r => r.GuestId == guestId).OrderByDescending(r => r.CheckInDate).ToList();
        }

        public IList<Reservation> GetReservationsForRoom(int roomId)
        {
            return _reservations.Where(r => r.RoomId == roomId).OrderByDescending(r => r.CheckInDate).ToList();
        }

        public Reservation GetReservation(int id)
        {
            return _reservations.FirstOrDefault(r => r.Id == id);
        }

        public IList<RoomRate> GetRoomRates()
        {
            return _roomRates.OrderBy(r => (int)r.Type).ToList();
        }

        public bool IsRoomAvailable(int roomId, DateTime checkIn, DateTime checkOut)
        {
            return !_reservations.Any(r =>
                r.RoomId == roomId &&
                (r.Status == ReservationStatus.Pending || r.Status == ReservationStatus.Confirmed || r.Status == ReservationStatus.CheckedIn) &&
                r.CheckInDate.Date < checkOut.Date &&
                r.CheckOutDate.Date > checkIn.Date);
        }

        public OccupancySummary GetOccupancy(DateTime asOfDate)
        {
            var day = asOfDate.Date;
            var totalRooms = _rooms.Count(r => r.IsActive);
            var occupied = _reservations
                .Where(r => (r.Status == ReservationStatus.Confirmed || r.Status == ReservationStatus.CheckedIn) &&
                            r.CheckInDate.Date <= day && r.CheckOutDate.Date > day)
                .Select(r => r.RoomId)
                .Distinct()
                .Count();

            return new OccupancySummary
            {
                AsOfDate = day,
                TotalRooms = totalRooms,
                OccupiedRooms = occupied,
                OccupancyPercent = totalRooms == 0 ? 0m : Math.Round(100m * occupied / totalRooms, 2)
            };
        }

        public int CreateReservation(Reservation reservation)
        {
            throw new NotSupportedException("The hotel is running in Xml (reporting) mode. Reservations cannot be created.");
        }

        private static string Attr(XElement element, string name)
        {
            var attribute = element.Attribute(name);
            return attribute == null ? null : attribute.Value;
        }

        private static int ParseInt(string value)
        {
            return string.IsNullOrEmpty(value) ? 0 : int.Parse(value, NumberStyles.Integer, CultureInfo.InvariantCulture);
        }

        private static decimal ParseDecimal(string value)
        {
            return string.IsNullOrEmpty(value) ? 0m : decimal.Parse(value, NumberStyles.Number, CultureInfo.InvariantCulture);
        }

        private static DateTime? ParseDate(string value)
        {
            if (string.IsNullOrEmpty(value))
            {
                return null;
            }
            return DateTime.ParseExact(value, new[] { "yyyy-MM-dd", "yyyy-MM-ddTHH:mm:ss" }, CultureInfo.InvariantCulture, DateTimeStyles.None);
        }

        private static T ParseEnum<T>(string value) where T : struct
        {
            return (T)Enum.Parse(typeof(T), value, true);
        }
    }
}
