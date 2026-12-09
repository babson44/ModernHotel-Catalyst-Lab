using System;
using System.Configuration;
using System.Globalization;
using System.Web;
using HotelLegacy.Data;

namespace HotelLegacy.Web.Helpers
{
    /// <summary>
    /// Ambient "god object" used all over the site. Classic System.Web pattern:
    /// static members reaching into HttpContext.Current and ConfigurationManager.
    /// (Modernization opportunity: replace with DI + IOptions + IHttpContextAccessor.)
    /// </summary>
    public static class LegacyContext
    {
        private const string LastViewedRoomKey = "LastViewedRoom";
        private const string RepositoryKey = "__HotelRepository";

        public static string HotelName
        {
            get
            {
                var name = ConfigurationManager.AppSettings["HotelName"];
                return string.IsNullOrEmpty(name) ? "Grand Azure Hotel" : name;
            }
        }

        public static string DataMode
        {
            get { return HotelRepositoryFactory.CurrentMode; }
        }

        public static bool IsReportingMode
        {
            get { return DataMode == HotelRepositoryFactory.XmlMode; }
        }

        public static string RatesServiceUrl
        {
            get { return ConfigurationManager.AppSettings["RatesServiceUrl"]; }
        }

        /// <summary>
        /// "Today" for the dashboard. The lab seed data is centred on 2025-07-23, so the
        /// BusinessDate appSetting pins the date; blank means DateTime.Today.
        /// </summary>
        public static DateTime BusinessDate
        {
            get
            {
                var configured = ConfigurationManager.AppSettings["BusinessDate"];
                DateTime parsed;
                if (!string.IsNullOrEmpty(configured) &&
                    DateTime.TryParseExact(configured, "yyyy-MM-dd", CultureInfo.InvariantCulture, DateTimeStyles.None, out parsed))
                {
                    return parsed.Date;
                }
                return DateTime.Today;
            }
        }

        /// <summary>One repository per request, cached in HttpContext.Current.Items.</summary>
        public static IHotelRepository Repository
        {
            get
            {
                var context = HttpContext.Current;
                if (context == null)
                {
                    return HotelRepositoryFactory.Create();
                }

                var repository = context.Items[RepositoryKey] as IHotelRepository;
                if (repository == null)
                {
                    repository = HotelRepositoryFactory.Create();
                    context.Items[RepositoryKey] = repository;
                }
                return repository;
            }
        }

        /// <summary>Stored in InProc session state - breaks on web farms / container scale-out.</summary>
        public static string LastViewedRoom
        {
            get
            {
                var context = HttpContext.Current;
                if (context == null || context.Session == null)
                {
                    return null;
                }
                return context.Session[LastViewedRoomKey] as string;
            }
            set
            {
                var context = HttpContext.Current;
                if (context != null && context.Session != null)
                {
                    context.Session[LastViewedRoomKey] = value;
                }
            }
        }

        public static string FormatMoney(decimal amount)
        {
            return amount.ToString("C", CultureInfo.GetCultureInfo("en-US"));
        }
    }
}
