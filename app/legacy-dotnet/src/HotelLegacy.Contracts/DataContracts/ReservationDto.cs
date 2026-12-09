using System;
using System.Runtime.Serialization;

namespace HotelLegacy.Contracts
{
    [DataContract(Namespace = ContractNamespaces.Reservations)]
    public class ReservationDto
    {
        [DataMember(Order = 1)]
        public int Id { get; set; }

        [DataMember(Order = 2)]
        public int GuestId { get; set; }

        [DataMember(Order = 3)]
        public string GuestName { get; set; }

        [DataMember(Order = 4)]
        public int RoomId { get; set; }

        [DataMember(Order = 5)]
        public string RoomNumber { get; set; }

        [DataMember(Order = 6)]
        public DateTime CheckIn { get; set; }

        [DataMember(Order = 7)]
        public DateTime CheckOut { get; set; }

        [DataMember(Order = 8)]
        public int Nights { get; set; }

        /// <summary>Pending, Confirmed, CheckedIn, CheckedOut, Cancelled or NoShow.</summary>
        [DataMember(Order = 9)]
        public string Status { get; set; }

        [DataMember(Order = 10)]
        public decimal TotalAmount { get; set; }

        [DataMember(Order = 11)]
        public int Adults { get; set; }

        [DataMember(Order = 12)]
        public int Children { get; set; }

        [DataMember(Order = 13)]
        public string SpecialRequests { get; set; }

        [DataMember(Order = 14)]
        public DateTime CreatedAt { get; set; }
    }
}
