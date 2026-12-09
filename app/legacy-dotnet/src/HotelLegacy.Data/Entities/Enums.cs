namespace HotelLegacy.Data.Entities
{
    public enum RoomType
    {
        Standard = 1,
        Deluxe = 2,
        Suite = 3,
        Penthouse = 4
    }

    public enum ReservationStatus
    {
        Pending = 1,
        Confirmed = 2,
        CheckedIn = 3,
        CheckedOut = 4,
        Cancelled = 5,
        NoShow = 6
    }
}
