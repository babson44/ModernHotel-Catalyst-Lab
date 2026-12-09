using System;
using System.Collections.Generic;
using HotelLegacy.Data.Entities;

namespace HotelLegacy.Web.Models
{
    public class DashboardViewModel
    {
        public DashboardViewModel()
        {
            UpcomingArrivals = new List<Reservation>();
            InHouse = new List<Reservation>();
            StatusCounts = new Dictionary<string, int>();
        }

        public string HotelName { get; set; }
        public string DataMode { get; set; }
        public DateTime BusinessDate { get; set; }

        public int TotalRooms { get; set; }
        public int OccupiedRooms { get; set; }
        public decimal OccupancyPercent { get; set; }

        public int TotalGuests { get; set; }
        public int TotalReservations { get; set; }

        /// <summary>Sum of TotalAmount for CheckedIn + CheckedOut reservations.</summary>
        public decimal RealizedRevenue { get; set; }

        /// <summary>Sum of TotalAmount for Pending + Confirmed reservations.</summary>
        public decimal PipelineRevenue { get; set; }

        public decimal AverageDailyRate { get; set; }

        public IList<Reservation> UpcomingArrivals { get; set; }
        public IList<Reservation> InHouse { get; set; }
        public IDictionary<string, int> StatusCounts { get; set; }
    }
}
