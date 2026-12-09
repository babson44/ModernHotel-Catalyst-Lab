using System;
using System.Configuration;
using System.IO;

namespace HotelLegacy.Data
{
    /// <summary>
    /// Chooses the repository implementation from appSettings["HotelDataMode"] ("Sql" | "Xml").
    /// </summary>
    public static class HotelRepositoryFactory
    {
        public const string SqlMode = "Sql";
        public const string XmlMode = "Xml";
        public const string SeedFileName = "hotel-seed.xml";

        public static string CurrentMode
        {
            get
            {
                var mode = ConfigurationManager.AppSettings["HotelDataMode"];
                if (string.Equals(mode, XmlMode, StringComparison.OrdinalIgnoreCase))
                {
                    return XmlMode;
                }
                return SqlMode;
            }
        }

        public static IHotelRepository Create()
        {
            if (CurrentMode == XmlMode)
            {
                return new XmlHotelRepository(ResolveSeedPath());
            }

            var connection = ConfigurationManager.ConnectionStrings["HotelDb"];
            if (connection == null || string.IsNullOrEmpty(connection.ConnectionString))
            {
                throw new ConfigurationErrorsException("Connection string 'HotelDb' is missing from Web.config.");
            }
            return new SqlHotelRepository(connection.ConnectionString);
        }

        /// <summary>
        /// Resolves App_Data\hotel-seed.xml. ASP.NET sets the "DataDirectory" AppDomain value to the
        /// physical App_Data folder; outside of IIS we fall back to the application base directory.
        /// </summary>
        public static string ResolveSeedPath()
        {
            var configured = ConfigurationManager.AppSettings["HotelSeedXmlPath"];
            if (!string.IsNullOrEmpty(configured))
            {
                return configured;
            }

            var dataDirectory = AppDomain.CurrentDomain.GetData("DataDirectory") as string;
            if (!string.IsNullOrEmpty(dataDirectory))
            {
                return Path.Combine(dataDirectory, SeedFileName);
            }

            return Path.Combine(AppDomain.CurrentDomain.BaseDirectory, "App_Data", SeedFileName);
        }
    }
}
