using System.Runtime.Serialization;

namespace HotelLegacy.Contracts
{
    [DataContract(Namespace = ContractNamespaces.Reservations)]
    public class RoomDto
    {
        [DataMember(Order = 1)]
        public int Id { get; set; }

        [DataMember(Order = 2)]
        public string RoomNumber { get; set; }

        /// <summary>Standard, Deluxe, Suite or Penthouse.</summary>
        [DataMember(Order = 3)]
        public string RoomType { get; set; }

        [DataMember(Order = 4)]
        public int Floor { get; set; }

        [DataMember(Order = 5)]
        public int BedCount { get; set; }

        [DataMember(Order = 6)]
        public int MaxOccupancy { get; set; }

        [DataMember(Order = 7)]
        public decimal RatePerNight { get; set; }

        [DataMember(Order = 8)]
        public string Description { get; set; }

        [DataMember(Order = 9)]
        public bool IsActive { get; set; }
    }
}
