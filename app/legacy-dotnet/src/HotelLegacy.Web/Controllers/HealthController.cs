using System;
using System.Diagnostics;
using System.Web.Mvc;
using HotelLegacy.Web.Helpers;

namespace HotelLegacy.Web.Controllers
{
    /// <summary>
    /// GET /health          -> "OK mode=Sql" (liveness, never touches the database)
    /// GET /health?deep=true -> also opens the data store; 503 "DEGRADED ..." on failure
    /// </summary>
    [OutputCache(NoStore = true, Duration = 0, Location = System.Web.UI.OutputCacheLocation.None)]
    public class HealthController : Controller
    {
        public ActionResult Index(bool deep = false)
        {
            var mode = LegacyContext.DataMode;
            if (!deep)
            {
                return Content("OK mode=" + mode + " app=HotelLegacy.Web", "text/plain");
            }

            try
            {
                var rooms = LegacyContext.Repository.GetRooms();
                return Content("OK mode=" + mode + " app=HotelLegacy.Web rooms=" + rooms.Count, "text/plain");
            }
            catch (Exception ex)
            {
                Trace.TraceError("Deep health check failed: {0}", ex);
                Response.StatusCode = 503;
                Response.TrySkipIisCustomErrors = true;
                return Content("DEGRADED mode=" + mode + " app=HotelLegacy.Web error=" + ex.GetType().Name, "text/plain");
            }
        }
    }
}
