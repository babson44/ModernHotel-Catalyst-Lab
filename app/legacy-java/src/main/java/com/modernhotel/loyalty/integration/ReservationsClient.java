package com.modernhotel.loyalty.integration;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.http.client.SimpleClientHttpRequestFactory;
import org.springframework.stereotype.Component;
import org.springframework.web.client.RestTemplate;

/**
 * Calls the legacy WCF reservation service (webHttp REST endpoint) on hotel-svc.
 * Legacy pattern: hand-built RestTemplate, plain HTTP, swallow-all try/catch.
 */
@Component
public class ReservationsClient {

    private static final Logger log = LoggerFactory.getLogger(ReservationsClient.class);

    @Value("${hotel.reservations.url}")
    private String reservationsUrl;

    private final RestTemplate restTemplate;

    public ReservationsClient() {
        SimpleClientHttpRequestFactory factory = new SimpleClientHttpRequestFactory();
        factory.setConnectTimeout(2000);
        factory.setReadTimeout(3000);
        this.restTemplate = new RestTemplate(factory);
    }

    /**
     * @return UP, DOWN or UNKNOWN depending on GET {hotel.reservations.url}/health
     */
    public String checkHealth() {
        try {
            String body = restTemplate.getForObject(reservationsUrl + "/health", String.class);
            if (body != null && body.contains("OK")) {
                return "UP";
            }
            return "UNKNOWN";
        } catch (Exception e) {
            log.warn("Reservation service health check failed: {}", e.getMessage());
            return "DOWN";
        }
    }

    public String getReservationsUrl() {
        return reservationsUrl;
    }
}
