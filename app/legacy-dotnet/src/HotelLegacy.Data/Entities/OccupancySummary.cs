using System;

namespace HotelLegacy.Data.Entities
{
    public class OccupancySummary
    {
        public DateTime AsOfDate { get; set; }
        public int TotalRooms { get; set; }
        public int OccupiedRooms { get; set; }
        public decimal OccupancyPercent { get; set; }
    }
}
