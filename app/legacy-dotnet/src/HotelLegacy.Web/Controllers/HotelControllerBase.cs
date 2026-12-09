using System.Web.Mvc;
using HotelLegacy.Data;
using HotelLegacy.Web.Helpers;

namespace HotelLegacy.Web.Controllers
{
    public abstract class HotelControllerBase : Controller
    {
        private IHotelRepository _repository;

        /// <summary>Lazily resolved so that pages which don't touch data still render if the DB is down.</summary>
        protected IHotelRepository Repository
        {
            get
            {
                if (_repository == null)
                {
                    _repository = LegacyContext.Repository;
                }
                return _repository;
            }
        }

        protected bool IsReadOnly
        {
            get { return LegacyContext.IsReportingMode; }
        }

        protected override void OnActionExecuting(ActionExecutingContext filterContext)
        {
            ViewBag.HotelName = LegacyContext.HotelName;
            ViewBag.DataMode = LegacyContext.DataMode;
            ViewBag.ReadOnly = LegacyContext.IsReportingMode;
            ViewBag.LastViewedRoom = LegacyContext.LastViewedRoom;
            base.OnActionExecuting(filterContext);
        }

        protected void SetWarning(string message)
        {
            TempData["Warning"] = message;
        }

        protected void SetSuccess(string message)
        {
            TempData["Success"] = message;
        }
    }
}
