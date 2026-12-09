using System;
using System.Runtime.Serialization;

namespace HotelLegacy.Contracts
{
    [DataContract(Namespace = ContractNamespaces.Reservations)]
    public class RateQuote
    {
        [DataMember(Order = 1)]
        public string RoomNumber { get; set; }

        [DataMember(Order = 2)]
        public string RoomType { get; set; }

        [DataMember(Order = 3)]
        public DateTime CheckIn { get; set; }

        [DataMember(Order = 4)]
        public DateTime CheckOut { get; set; }

        [DataMember(Order = 5)]
        public int Nights { get; set; }

        [DataMember(Order = 6)]
        public int Guests { get; set; }

        [DataMember(Order = 7)]
        public decimal BaseNightlyRate { get; set; }

        [DataMember(Order = 8)]
        public int WeekendNights { get; set; }

        [DataMember(Order = 9)]
        public decimal WeekendUpliftPercent { get; set; }

        [DataMember(Order = 10)]
        public decimal Subtotal { get; set; }

        [DataMember(Order = 11)]
        public decimal LengthOfStayDiscountPercent { get; set; }

        [DataMember(Order = 12)]
        public decimal DiscountAmount { get; set; }

        [DataMember(Order = 13)]
        public decimal TotalAmount { get; set; }

        [DataMember(Order = 14)]
        public string Currency { get; set; }

        [DataMember(Order = 15)]
        public bool IsAvailable { get; set; }

        [DataMember(Order = 16)]
        public string Message { get; set; }

        [DataMember(Order = 17)]
        public DateTime QuotedAtUtc { get; set; }
    }
}
