using System;
using System.ServiceModel;

namespace HotelLegacy.Contracts
{
    /// <summary>
    /// SOAP (basicHttpBinding) contract consumed by HotelLegacy.Web and partner systems.
    /// </summary>
    [ServiceContract(Namespace = ContractNamespaces.Reservations, Name = "ReservationService")]
    public interface IReservationService
    {
        [OperationContract]
        RoomDto[] GetRooms();

        [OperationContract]
        [FaultContract(typeof(ServiceFault))]
        RateQuote GetRateQuote(string roomNumber, DateTime checkIn, DateTime checkOut, int guests);

        [OperationContract]
        ReservationDto[] GetReservations();

        [OperationContract]
        [FaultContract(typeof(ServiceFault))]
        ReservationDto CreateReservation(ReservationRequest request);

        [OperationContract]
        [FaultContract(typeof(ServiceFault))]
        RoomDto[] FindAvailableRooms(AvailabilityRequest request);

        [OperationContract]
        HealthStatus Health();
    }
}
