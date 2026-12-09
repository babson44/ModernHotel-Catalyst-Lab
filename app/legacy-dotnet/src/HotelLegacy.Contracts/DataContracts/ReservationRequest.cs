using System;
using System.Runtime.Serialization;

namespace HotelLegacy.Contracts
{
    [DataContract(Namespace = ContractNamespaces.Reservations)]
    public class ReservationRequest
    {
        [DataMember(Order = 1)]
        public int GuestId { get; set; }

        [DataMember(Order = 2)]
        public string RoomNumber { get; set; }

        [DataMember(Order = 3)]
        public DateTime CheckIn { get; set; }

        [DataMember(Order = 4)]
        public DateTime CheckOut { get; set; }

        [DataMember(Order = 5)]
        public int Adults { get; set; }

        [DataMember(Order = 6)]
        public int Children { get; set; }

        [DataMember(Order = 7, IsRequired = false)]
        public string SpecialRequests { get; set; }
    }
}
