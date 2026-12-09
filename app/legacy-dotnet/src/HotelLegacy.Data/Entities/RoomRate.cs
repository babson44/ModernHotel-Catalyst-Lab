namespace HotelLegacy.Data.Entities
{
    public class RoomRate
    {
        public RoomType Type { get; set; }
        public string TypeName { get; set; }
        public decimal BaseRate { get; set; }
        public decimal WeekendUpliftPercent { get; set; }
    }
}
