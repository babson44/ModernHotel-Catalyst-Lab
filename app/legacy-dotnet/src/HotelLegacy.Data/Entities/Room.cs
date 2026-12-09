namespace HotelLegacy.Data.Entities
{
    public class Room
    {
        public Room()
        {
            IsActive = true;
        }

        public int Id { get; set; }
        public string RoomNumber { get; set; }
        public RoomType Type { get; set; }
        public int Floor { get; set; }
        public int BedCount { get; set; }
        public int MaxOccupancy { get; set; }
        public decimal RatePerNight { get; set; }
        public string Description { get; set; }
        public bool IsActive { get; set; }
    }
}
