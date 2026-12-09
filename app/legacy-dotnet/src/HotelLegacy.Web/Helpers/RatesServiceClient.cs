using System;
using System.Diagnostics;
using System.ServiceModel;
using HotelLegacy.Contracts;

namespace HotelLegacy.Web.Helpers
{
    /// <summary>
    /// Hand-rolled WCF client for the HotelLegacy.Services rates engine (basicHttpBinding / SOAP 1.1).
    /// Synchronous, creates a new ChannelFactory per call - intentionally legacy.
    /// </summary>
    public class RatesServiceClient
    {
        private readonly string _serviceUrl;

        public RatesServiceClient(string serviceUrl)
        {
            _serviceUrl = serviceUrl;
        }

        public string ServiceUrl
        {
            get { return _serviceUrl; }
        }

        /// <summary>
        /// Returns the quote from the rates service, or null if the service is unreachable or faults.
        /// The reason is returned through <paramref name="error"/>.
        /// </summary>
        public RateQuote TryGetRateQuote(string roomNumber, DateTime checkIn, DateTime checkOut, int guests, out string error)
        {
            error = null;
            if (string.IsNullOrEmpty(_serviceUrl))
            {
                error = "RatesServiceUrl is not configured.";
                return null;
            }

            var binding = new BasicHttpBinding(BasicHttpSecurityMode.None);
            binding.OpenTimeout = TimeSpan.FromSeconds(5);
            binding.SendTimeout = TimeSpan.FromSeconds(10);
            binding.ReceiveTimeout = TimeSpan.FromSeconds(10);
            binding.CloseTimeout = TimeSpan.FromSeconds(5);

            ChannelFactory<IReservationService> factory = null;
            IReservationService channel = null;
            try
            {
                factory = new ChannelFactory<IReservationService>(binding, new EndpointAddress(_serviceUrl));
                channel = factory.CreateChannel();
                var quote = channel.GetRateQuote(roomNumber, checkIn, checkOut, guests);
                ((ICommunicationObject)channel).Close();
                factory.Close();
                return quote;
            }
            catch (FaultException<ServiceFault> fault)
            {
                error = fault.Detail != null ? fault.Detail.Message : fault.Message;
                Trace.TraceWarning("Rates service fault: {0}", error);
            }
            catch (Exception ex)
            {
                error = "Rates service unavailable (" + ex.GetType().Name + "): " + ex.Message;
                Trace.TraceWarning("Rates service call to {0} failed: {1}", _serviceUrl, ex);
            }

            Abort(channel as ICommunicationObject);
            Abort(factory);
            return null;
        }

        private static void Abort(ICommunicationObject communicationObject)
        {
            if (communicationObject == null)
            {
                return;
            }
            try
            {
                communicationObject.Abort();
            }
            catch (Exception)
            {
                // best effort
            }
        }
    }
}
