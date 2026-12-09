using System.Runtime.Serialization;

namespace HotelLegacy.Contracts
{
    /// <summary>
    /// Health payload. JSON member names are lower camel case so the REST endpoint returns
    /// {"status":"OK","service":"HotelLegacy.Services","dataMode":"Sql",...}.
    /// </summary>
    [DataContract(Namespace = ContractNamespaces.Reservations)]
    public class HealthStatus
    {
        [DataMember(Name = "status", Order = 1)]
        public string Status { get; set; }

        [DataMember(Name = "service", Order = 2)]
        public string Service { get; set; }

        [DataMember(Name = "dataMode", Order = 3)]
        public string DataMode { get; set; }

        [DataMember(Name = "hotelName", Order = 4)]
        public string HotelName { get; set; }

        [DataMember(Name = "version", Order = 5)]
        public string Version { get; set; }

        [DataMember(Name = "machineName", Order = 6)]
        public string MachineName { get; set; }

        [DataMember(Name = "timestampUtc", Order = 7)]
        public string TimestampUtc { get; set; }
    }
}
