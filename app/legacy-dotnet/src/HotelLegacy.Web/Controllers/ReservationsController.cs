using System;
using System.Collections.Generic;
using System.Globalization;
using System.Linq;
using System.Web.Mvc;
using HotelLegacy.Contracts;
using HotelLegacy.Data.Entities;
using HotelLegacy.Web.Helpers;
using HotelLegacy.Web.Models;
using Newtonsoft.Json;

namespace HotelLegacy.Web.Controllers
{
    public class ReservationsController : HotelControllerBase
    {
        private const string ReportingModeMessage =
            "Reporting mode: this site is running from the read-only XML snapshot (HotelDataMode=Xml). Creating reservations is disabled.";

        public ActionResult Index(string status)
        {
            IEnumerable<Reservation> reservations = Repository.GetReservations();

            ReservationStatus parsedStatus;
            if (!string.IsNullOrEmpty(status) && Enum.TryParse(status, true, out parsedStatus))
            {
                reservations = reservations.Where(r => r.Status == parsedStatus);
            }

            ViewBag.Status = status;
            ViewBag.Statuses = Enum.GetNames(typeof(ReservationStatus));
            return View(reservations.OrderByDescending(r => r.CheckInDate).ThenBy(r => r.RoomNumber).ToList());
        }

        public ActionResult Details(int id)
        {
            var reservation = Repository.GetReservation(id);
            if (reservation == null)
            {
                return HttpNotFound();
            }
            return View(reservation);
        }

        [HttpGet]
        public ActionResult Create(int? roomId)
        {
            if (IsReadOnly)
            {
                SetWarning(ReportingModeMessage);
                return RedirectToAction("Index");
            }

            var today = LegacyContext.BusinessDate;
            var model = new ReservationCreateViewModel
            {
                RoomId = roomId,
                CheckInDate = today.AddDays(1),
                CheckOutDate = today.AddDays(3)
            };
            PopulateLists(model);
            return View(model);
        }

        [HttpPost]
        [ValidateAntiForgeryToken]
        public ActionResult Create(ReservationCreateViewModel model, string command)
        {
            if (IsReadOnly)
            {
                SetWarning(ReportingModeMessage);
                return RedirectToAction("Index");
            }

            if (model.CheckInDate.HasValue && model.CheckOutDate.HasValue &&
                model.CheckOutDate.Value.Date <= model.CheckInDate.Value.Date)
            {
                ModelState.AddModelError("CheckOutDate", "Check-out must be after check-in.");
            }

            Room room = null;
            if (model.RoomId.HasValue)
            {
                room = Repository.GetRoom(model.RoomId.Value);
                if (room == null)
                {
                    ModelState.AddModelError("RoomId", "Unknown room.");
                }
                else if (model.Adults + model.Children > room.MaxOccupancy)
                {
                    ModelState.AddModelError("Adults", "Room " + room.RoomNumber + " sleeps at most " + room.MaxOccupancy + " guests.");
                }
            }

            if (model.GuestId.HasValue && Repository.GetGuest(model.GuestId.Value) == null)
            {
                ModelState.AddModelError("GuestId", "Unknown guest.");
            }

            if (!ModelState.IsValid || room == null)
            {
                PopulateLists(model);
                return View(model);
            }

            var checkIn = model.CheckInDate.Value.Date;
            var checkOut = model.CheckOutDate.Value.Date;

            if (!Repository.IsRoomAvailable(room.Id, checkIn, checkOut))
            {
                ModelState.AddModelError("RoomId", "Room " + room.RoomNumber + " is already booked for those dates.");
                PopulateLists(model);
                return View(model);
            }

            string quoteWarning;
            var quote = GetQuoteWithFallback(room, checkIn, checkOut, model.Adults + model.Children, out quoteWarning);
            model.Quote = quote;
            model.QuoteWarning = quoteWarning;

            if (string.Equals(command, "quote", StringComparison.OrdinalIgnoreCase))
            {
                PopulateLists(model);
                return View(model);
            }

            var reservation = new Reservation
            {
                GuestId = model.GuestId.Value,
                RoomId = room.Id,
                CheckInDate = checkIn,
                CheckOutDate = checkOut,
                Status = ReservationStatus.Pending,
                TotalAmount = quote.TotalAmount,
                Adults = model.Adults,
                Children = model.Children,
                SpecialRequests = model.SpecialRequests,
                CreatedAt = DateTime.Now
            };

            var newId = Repository.CreateReservation(reservation);

            if (!string.IsNullOrEmpty(quoteWarning))
            {
                SetWarning(quoteWarning);
            }
            SetSuccess("Reservation #" + newId + " created for room " + room.RoomNumber + " (" +
                       LegacyContext.FormatMoney(reservation.TotalAmount) + ").");
            return RedirectToAction("Details", new { id = newId });
        }

        /// <summary>
        /// AJAX endpoint used by Scripts/hotel-legacy.js for the live quote preview.
        /// GET /Reservations/QuoteJson?roomId=4&amp;checkIn=2025-07-24&amp;checkOut=2025-07-27&amp;guests=2
        /// </summary>
        [HttpGet]
        public ActionResult QuoteJson(int roomId, string checkIn, string checkOut, int guests = 1)
        {
            DateTime inDate;
            DateTime outDate;
            if (!DateTime.TryParseExact(checkIn, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out inDate) ||
                !DateTime.TryParseExact(checkOut, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out outDate) ||
                outDate <= inDate)
            {
                Response.StatusCode = 400;
                return Content(JsonConvert.SerializeObject(new { error = "Invalid dates (expected yyyy-MM-dd, check-out after check-in)." }), "application/json");
            }

            var room = Repository.GetRoom(roomId);
            if (room == null)
            {
                Response.StatusCode = 404;
                return Content(JsonConvert.SerializeObject(new { error = "Room not found." }), "application/json");
            }

            string warning;
            var quote = GetQuoteWithFallback(room, inDate, outDate, guests, out warning);
            var payload = new
            {
                quote = quote,
                warning = warning,
                available = Repository.IsRoomAvailable(room.Id, inDate, outDate)
            };
            return Content(JsonConvert.SerializeObject(payload), "application/json");
        }

        private RateQuote GetQuoteWithFallback(Room room, DateTime checkIn, DateTime checkOut, int guests, out string warning)
        {
            warning = null;
            string error;
            var client = new RatesServiceClient(LegacyContext.RatesServiceUrl);
            var quote = client.TryGetRateQuote(room.RoomNumber, checkIn, checkOut, guests, out error);
            if (quote != null)
            {
                return quote;
            }

            // Graceful degradation: flat rack rate x nights when the rates service is unreachable.
            var nights = (checkOut - checkIn).Days;
            var total = room.RatePerNight * nights;
            warning = "The rates service could not be reached, so the standard nightly rate was used (" + error + ").";
            return new RateQuote
            {
                RoomNumber = room.RoomNumber,
                RoomType = room.Type.ToString(),
                CheckIn = checkIn,
                CheckOut = checkOut,
                Nights = nights,
                Guests = guests,
                BaseNightlyRate = room.RatePerNight,
                Subtotal = total,
                TotalAmount = total,
                Currency = "USD",
                IsAvailable = room.IsActive && guests <= room.MaxOccupancy,
                Message = "Fallback quote (rates service unavailable)",
                QuotedAtUtc = DateTime.UtcNow
            };
        }

        private void PopulateLists(ReservationCreateViewModel model)
        {
            model.Guests = Repository.GetGuests()
                .OrderBy(g => g.LastName)
                .Select(g => new SelectListItem
                {
                    Value = g.Id.ToString(CultureInfo.InvariantCulture),
                    Text = g.FullName + " <" + g.Email + ">",
                    Selected = model.GuestId.HasValue && model.GuestId.Value == g.Id
                })
                .ToList();

            model.Rooms = Repository.GetRooms()
                .Where(r => r.IsActive)
                .OrderBy(r => r.RoomNumber)
                .Select(r => new SelectListItem
                {
                    Value = r.Id.ToString(CultureInfo.InvariantCulture),
                    Text = r.RoomNumber + " - " + r.Type + " (sleeps " + r.MaxOccupancy + ", " + LegacyContext.FormatMoney(r.RatePerNight) + "/night)",
                    Selected = model.RoomId.HasValue && model.RoomId.Value == r.Id
                })
                .ToList();
        }
    }
}
