using System.Runtime.Serialization;

namespace HotelLegacy.Contracts
{
    [DataContract(Namespace = ContractNamespaces.Reservations)]
    public class ServiceFault
    {
        [DataMember(Order = 1)]
        public string Code { get; set; }

        [DataMember(Order = 2)]
        public string Message { get; set; }
    }
}
