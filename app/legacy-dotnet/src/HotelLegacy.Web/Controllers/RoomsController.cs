using System.Linq;
using System.Web.Mvc;
using HotelLegacy.Web.Helpers;

namespace HotelLegacy.Web.Controllers
{
    public class RoomsController : HotelControllerBase
    {
        public ActionResult Index()
        {
            var rooms = Repository.GetRooms()
                .OrderBy(r => r.Floor)
                .ThenBy(r => r.RoomNumber)
                .ToList();
            ViewBag.RoomRates = Repository.GetRoomRates();
            return View(rooms);
        }

        public ActionResult Details(int id)
        {
            var room = Repository.GetRoom(id);
            if (room == null)
            {
                return HttpNotFound();
            }

            // Legacy smell: "recently viewed" kept in InProc Session state.
            Session["LastViewedRoom"] = room.RoomNumber;
            ViewBag.LastViewedRoom = room.RoomNumber;

            ViewBag.Reservations = Repository.GetReservationsForRoom(id)
                .OrderByDescending(r => r.CheckInDate)
                .ToList();
            ViewBag.IsAvailableToday = Repository.IsRoomAvailable(id, LegacyContext.BusinessDate, LegacyContext.BusinessDate.AddDays(1));
            return View(room);
        }
    }
}
