using System;
using System.Collections.Generic;
using System.Configuration;
using System.Diagnostics;
using System.Globalization;
using System.Linq;
using System.Net;
using System.ServiceModel;
using System.ServiceModel.Web;
using HotelLegacy.Contracts;
using HotelLegacy.Data;
using HotelLegacy.Data.Entities;

namespace HotelLegacy.Services
{
    /// <summary>
    /// Grand Azure Hotel reservation service.
    ///   SOAP: /ReservationService.svc       (basicHttpBinding, contract IReservationService)
    ///   REST: /ReservationService.svc/rest/* (webHttpBinding,  contract IReservationRestService)
    /// </summary>
    [ServiceBehavior(Namespace = ContractNamespaces.Reservations,
        InstanceContextMode = InstanceContextMode.PerCall,
        ConcurrencyMode = ConcurrencyMode.Single,
        IncludeExceptionDetailInFaults = false)]
    public class ReservationService : IReservationService, IReservationRestService
    {
        private const string ServiceName = "HotelLegacy.Services";
        private IHotelRepository _repository;

        public ReservationService()
        {
        }

        public ReservationService(IHotelRepository repository)
        {
            _repository = repository;
        }

        private IHotelRepository Repository
        {
            get
            {
                if (_repository == null)
                {
                    _repository = HotelRepositoryFactory.Create();
                }
                return _repository;
            }
        }

        public HealthStatus Health()
        {
            return new HealthStatus
            {
                Status = "OK",
                Service = ServiceName,
                DataMode = HotelRepositoryFactory.CurrentMode,
                HotelName = ConfigurationManager.AppSettings["HotelName"] ?? "Grand Azure Hotel",
                Version = typeof(ReservationService).Assembly.GetName().Version.ToString(),
                MachineName = Environment.MachineName,
                TimestampUtc = DateTime.UtcNow.ToString("o", CultureInfo.InvariantCulture)
            };
        }

        public RoomDto[] GetRooms()
        {
            return Repository.GetRooms().Select(r => DtoMapper.ToDto(r)).ToArray();
        }

        public ReservationDto[] GetReservations()
        {
            return Repository.GetReservations().Select(r => DtoMapper.ToDto(r)).ToArray();
        }

        public RateQuote GetRateQuote(string roomNumber, DateTime checkIn, DateTime checkOut, int guests)
        {
            if (checkOut.Date <= checkIn.Date)
            {
                throw Fault("InvalidDates", "Check-out must be after check-in.");
            }
            if (guests <= 0)
            {
                guests = 1;
            }

            var room = Repository.GetRoomByNumber(roomNumber);
            if (room == null)
            {
                throw Fault("RoomNotFound", "Room '" + roomNumber + "' does not exist.");
            }

            var rate = RateCalculator.FindRate(Repository.GetRoomRates(), room.Type);
            var quote = RateCalculator.Calculate(room, rate, checkIn, checkOut, guests);

            if (quote.IsAvailable && !Repository.IsRoomAvailable(room.Id, checkIn, checkOut))
            {
                quote.IsAvailable = false;
                quote.Message = string.Format("Room {0} is already booked between {1:yyyy-MM-dd} and {2:yyyy-MM-dd}.",
                    room.RoomNumber, checkIn, checkOut);
            }

            Trace.TraceInformation("Rate quote room={0} in={1:yyyy-MM-dd} out={2:yyyy-MM-dd} total={3}",
                room.RoomNumber, checkIn, checkOut, quote.TotalAmount);
            return quote;
        }

        public ReservationDto CreateReservation(ReservationRequest request)
        {
            if (request == null)
            {
                throw Fault("InvalidRequest", "A reservation request is required.");
            }
            if (Repository.IsReadOnly)
            {
                throw Fault("ReadOnly", "The service is running in Xml (reporting) mode; reservations cannot be created.");
            }

            var guest = Repository.GetGuest(request.GuestId);
            if (guest == null)
            {
                throw Fault("GuestNotFound", "Guest " + request.GuestId + " does not exist.");
            }

            var adults = Math.Max(1, request.Adults);
            var children = Math.Max(0, request.Children);
            var quote = GetRateQuote(request.RoomNumber, request.CheckIn, request.CheckOut, adults + children);
            if (!quote.IsAvailable)
            {
                throw Fault("NotAvailable", quote.Message);
            }

            var room = Repository.GetRoomByNumber(request.RoomNumber);
            var reservation = new Reservation
            {
                GuestId = guest.Id,
                RoomId = room.Id,
                CheckInDate = request.CheckIn.Date,
                CheckOutDate = request.CheckOut.Date,
                Status = ReservationStatus.Confirmed,
                TotalAmount = quote.TotalAmount,
                Adults = adults,
                Children = children,
                SpecialRequests = request.SpecialRequests,
                CreatedAt = DateTime.Now
            };

            var id = Repository.CreateReservation(reservation);
            return DtoMapper.ToDto(Repository.GetReservation(id));
        }

        public RoomDto[] FindAvailableRooms(AvailabilityRequest request)
        {
            if (request == null || request.CheckOut.Date <= request.CheckIn.Date)
            {
                throw Fault("InvalidDates", "Check-out must be after check-in.");
            }

            RoomType? typeFilter = null;
            if (!string.IsNullOrEmpty(request.RoomType))
            {
                RoomType parsed;
                if (!Enum.TryParse(request.RoomType, true, out parsed))
                {
                    throw Fault("InvalidRoomType", "Unknown room type '" + request.RoomType + "'.");
                }
                typeFilter = parsed;
            }

            var guests = Math.Max(1, request.Guests);
            var available = new List<RoomDto>();
            foreach (var room in Repository.GetRooms())
            {
                if (!room.IsActive || room.MaxOccupancy < guests)
                {
                    continue;
                }
                if (typeFilter.HasValue && room.Type != typeFilter.Value)
                {
                    continue;
                }
                // One query per room - a classic N+1 pattern kept intentionally for the modernization exercise.
                if (Repository.IsRoomAvailable(room.Id, request.CheckIn, request.CheckOut))
                {
                    available.Add(DtoMapper.ToDto(room));
                }
            }
            return available.ToArray();
        }

        RateQuote IReservationRestService.GetRateQuote(string roomNumber, string checkIn, string checkOut, string guests)
        {
            DateTime checkInDate;
            DateTime checkOutDate;
            if (!TryParseDate(checkIn, out checkInDate) || !TryParseDate(checkOut, out checkOutDate))
            {
                throw new WebFaultException<ServiceFault>(
                    new ServiceFault { Code = "InvalidDates", Message = "checkIn and checkOut must be yyyy-MM-dd." },
                    HttpStatusCode.BadRequest);
            }

            int guestCount;
            if (!int.TryParse(guests, NumberStyles.Integer, CultureInfo.InvariantCulture, out guestCount))
            {
                guestCount = 1;
            }

            try
            {
                return GetRateQuote(roomNumber, checkInDate, checkOutDate, guestCount);
            }
            catch (FaultException<ServiceFault> fault)
            {
                var status = fault.Detail.Code == "RoomNotFound" ? HttpStatusCode.NotFound : HttpStatusCode.BadRequest;
                throw new WebFaultException<ServiceFault>(fault.Detail, status);
            }
        }

        private static bool TryParseDate(string value, out DateTime result)
        {
            return DateTime.TryParseExact(value, new[] { "yyyy-MM-dd", "yyyy-MM-ddTHH:mm:ss" },
                CultureInfo.InvariantCulture, DateTimeStyles.None, out result);
        }

        private static FaultException<ServiceFault> Fault(string code, string message)
        {
            Trace.TraceWarning("ReservationService fault {0}: {1}", code, message);
            return new FaultException<ServiceFault>(new ServiceFault { Code = code, Message = message }, new FaultReason(message));
        }
    }
}
