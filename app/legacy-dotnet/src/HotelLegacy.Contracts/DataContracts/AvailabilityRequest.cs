using System;
using System.Runtime.Serialization;

namespace HotelLegacy.Contracts
{
    [DataContract(Namespace = ContractNamespaces.Reservations)]
    public class AvailabilityRequest
    {
        [DataMember(Order = 1)]
        public DateTime CheckIn { get; set; }

        [DataMember(Order = 2)]
        public DateTime CheckOut { get; set; }

        [DataMember(Order = 3)]
        public int Guests { get; set; }

        /// <summary>Optional room type filter: Standard, Deluxe, Suite or Penthouse.</summary>
        [DataMember(Order = 4, IsRequired = false)]
        public string RoomType { get; set; }
    }
}
