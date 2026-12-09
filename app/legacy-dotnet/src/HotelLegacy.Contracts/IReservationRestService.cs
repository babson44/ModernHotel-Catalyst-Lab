using System.ServiceModel;
using System.ServiceModel.Web;

namespace HotelLegacy.Contracts
{
    /// <summary>
    /// REST/JSON (webHttpBinding) contract exposed at ReservationService.svc/rest/*.
    /// Query string values are strings because UriTemplate path variables must be strings.
    /// </summary>
    [ServiceContract(Namespace = ContractNamespaces.Reservations, Name = "ReservationRestService")]
    public interface IReservationRestService
    {
        [OperationContract]
        [WebGet(UriTemplate = "health", ResponseFormat = WebMessageFormat.Json)]
        HealthStatus Health();

        [OperationContract]
        [WebGet(UriTemplate = "rooms", ResponseFormat = WebMessageFormat.Json)]
        RoomDto[] GetRooms();

        [OperationContract]
        [WebGet(UriTemplate = "reservations", ResponseFormat = WebMessageFormat.Json)]
        ReservationDto[] GetReservations();

        [OperationContract]
        [WebGet(UriTemplate = "rates/{roomNumber}?checkIn={checkIn}&checkOut={checkOut}&guests={guests}", ResponseFormat = WebMessageFormat.Json)]
        RateQuote GetRateQuote(string roomNumber, string checkIn, string checkOut, string guests);

        [OperationContract]
        [WebInvoke(Method = "POST", UriTemplate = "reservations", RequestFormat = WebMessageFormat.Json, ResponseFormat = WebMessageFormat.Json, BodyStyle = WebMessageBodyStyle.Bare)]
        ReservationDto CreateReservation(ReservationRequest request);

        [OperationContract]
        [WebInvoke(Method = "POST", UriTemplate = "availability", RequestFormat = WebMessageFormat.Json, ResponseFormat = WebMessageFormat.Json, BodyStyle = WebMessageBodyStyle.Bare)]
        RoomDto[] FindAvailableRooms(AvailabilityRequest request);
    }
}
