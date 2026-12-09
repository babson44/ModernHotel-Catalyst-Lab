using System.Linq;
using System.Web.Mvc;
using HotelLegacy.Data.Entities;
using HotelLegacy.Web.Helpers;
using HotelLegacy.Web.Models;

namespace HotelLegacy.Web.Controllers
{
    public class HomeController : HotelControllerBase
    {
        public ActionResult Index()
        {
            var today = LegacyContext.BusinessDate;
            var rooms = Repository.GetRooms();
            var reservations = Repository.GetReservations();
            var occupancy = Repository.GetOccupancy(today);

            var model = new DashboardViewModel
            {
                HotelName = LegacyContext.HotelName,
                DataMode = Repository.DataMode,
                BusinessDate = today,
                TotalRooms = occupancy.TotalRooms,
                OccupiedRooms = occupancy.OccupiedRooms,
                OccupancyPercent = occupancy.OccupancyPercent,
                TotalGuests = Repository.GetGuests().Count,
                TotalReservations = reservations.Count
            };

            var realized = reservations
                .Where(r => r.Status == ReservationStatus.CheckedIn || r.Status == ReservationStatus.CheckedOut)
                .ToList();
            model.RealizedRevenue = realized.Sum(r => r.TotalAmount);
            model.PipelineRevenue = reservations
                .Where(r => r.Status == ReservationStatus.Pending || r.Status == ReservationStatus.Confirmed)
                .Sum(r => r.TotalAmount);

            var soldNights = realized.Sum(r => r.Nights);
            model.AverageDailyRate = soldNights > 0 ? decimal.Round(model.RealizedRevenue / soldNights, 2) : 0m;

            model.UpcomingArrivals = reservations
                .Where(r => (r.Status == ReservationStatus.Pending || r.Status == ReservationStatus.Confirmed)
                            && r.CheckInDate.Date >= today
                            && r.CheckInDate.Date <= today.AddDays(14))
                .OrderBy(r => r.CheckInDate)
                .ThenBy(r => r.RoomNumber)
                .ToList();

            model.InHouse = reservations
                .Where(r => r.Status == ReservationStatus.CheckedIn)
                .OrderBy(r => r.CheckOutDate)
                .ToList();

            foreach (var group in reservations.GroupBy(r => r.Status).OrderBy(g => (int)g.Key))
            {
                model.StatusCounts[group.Key.ToString()] = group.Count();
            }

            ViewBag.ActiveRooms = rooms.Count(r => r.IsActive);
            return View(model);
        }
    }
}
