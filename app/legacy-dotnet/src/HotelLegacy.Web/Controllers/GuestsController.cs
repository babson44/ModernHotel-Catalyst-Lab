using System.Linq;
using System.Web.Mvc;

namespace HotelLegacy.Web.Controllers
{
    public class GuestsController : HotelControllerBase
    {
        public ActionResult Index(string search)
        {
            var guests = Repository.GetGuests().AsEnumerable();
            if (!string.IsNullOrWhiteSpace(search))
            {
                var term = search.Trim();
                guests = guests.Where(g =>
                    (g.FullName != null && g.FullName.IndexOf(term, System.StringComparison.OrdinalIgnoreCase) >= 0) ||
                    (g.Email != null && g.Email.IndexOf(term, System.StringComparison.OrdinalIgnoreCase) >= 0) ||
                    (g.Nationality != null && g.Nationality.IndexOf(term, System.StringComparison.OrdinalIgnoreCase) >= 0));
            }
            ViewBag.Search = search;
            return View(guests.OrderBy(g => g.LastName).ThenBy(g => g.FirstName).ToList());
        }

        public ActionResult Details(int id)
        {
            var guest = Repository.GetGuest(id);
            if (guest == null)
            {
                return HttpNotFound();
            }
            ViewBag.Reservations = Repository.GetReservationsForGuest(id)
                .OrderByDescending(r => r.CheckInDate)
                .ToList();
            return View(guest);
        }
    }
}
