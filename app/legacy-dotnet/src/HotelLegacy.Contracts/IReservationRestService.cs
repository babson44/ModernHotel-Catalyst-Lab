using System.ServiceModel;
using System.ServiceModel.Web;

namespace HotelLegacy.Contracts
{
    /// <summary>
    /// REST/JSON (webHttpBinding) contract exposed at ReservationService.svc/rest/*.
    /// Query string values are strings because UriTemplate path variables must be strings.
    /// </summary>
    // Operation names are prefixed "Rest" so the WSDL export does not collide with the SOAP contract's
    // identically-named messages in the same namespace (that collision breaks the .svc help page and ?wsdl).
    // REST URLs come from UriTemplate, so they are unaffected.
    [ServiceContract(Namespace = ContractNamespaces.Reservations, Name = "ReservationRestService")]
    public interface IReservationRestService
    {
        [OperationContract(Name = "RestHealth")]
        [WebGet(UriTemplate = "health", ResponseFormat = WebMessageFormat.Json)]
        HealthStatus Health();

        [OperationContract(Name = "RestGetRooms")]
        [WebGet(UriTemplate = "rooms", ResponseFormat = WebMessageFormat.Json)]
        RoomDto[] GetRooms();

        [OperationContract(Name = "RestGetReservations")]
        [WebGet(UriTemplate = "reservations", ResponseFormat = WebMessageFormat.Json)]
        ReservationDto[] GetReservations();

        [OperationContract(Name = "RestGetRateQuote")]
        [WebGet(UriTemplate = "rates/{roomNumber}?checkIn={checkIn}&checkOut={checkOut}&guests={guests}", ResponseFormat = WebMessageFormat.Json)]
        RateQuote GetRateQuote(string roomNumber, string checkIn, string checkOut, string guests);

        [OperationContract(Name = "RestCreateReservation")]
        [WebInvoke(Method = "POST", UriTemplate = "reservations", RequestFormat = WebMessageFormat.Json, ResponseFormat = WebMessageFormat.Json, BodyStyle = WebMessageBodyStyle.Bare)]
        ReservationDto CreateReservation(ReservationRequest request);

        [OperationContract(Name = "RestFindAvailableRooms")]
        [WebInvoke(Method = "POST", UriTemplate = "availability", RequestFormat = WebMessageFormat.Json, ResponseFormat = WebMessageFormat.Json, BodyStyle = WebMessageBodyStyle.Bare)]
        RoomDto[] FindAvailableRooms(AvailabilityRequest request);
    }
}
