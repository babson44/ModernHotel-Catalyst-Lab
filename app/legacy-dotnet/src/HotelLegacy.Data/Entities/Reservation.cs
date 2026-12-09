using System;

namespace HotelLegacy.Data.Entities
{
    public class Reservation
    {
        public Reservation()
        {
            Status = ReservationStatus.Pending;
            Adults = 1;
            CreatedAt = DateTime.Now;
        }

        public int Id { get; set; }
        public int GuestId { get; set; }
        public int RoomId { get; set; }
        public DateTime CheckInDate { get; set; }
        public DateTime CheckOutDate { get; set; }
        public ReservationStatus Status { get; set; }
        public decimal TotalAmount { get; set; }
        public int Adults { get; set; }
        public int Children { get; set; }
        public string SpecialRequests { get; set; }
        public DateTime CreatedAt { get; set; }
        public DateTime? ActualCheckIn { get; set; }
        public DateTime? ActualCheckOut { get; set; }

        // Denormalized display columns populated by the repositories (joined from Guests / Rooms).
        public string GuestName { get; set; }
        public string GuestEmail { get; set; }
        public string RoomNumber { get; set; }
        public RoomType RoomType { get; set; }

        public int Nights
        {
            get { return (CheckOutDate.Date - CheckInDate.Date).Days; }
        }
    }
}
