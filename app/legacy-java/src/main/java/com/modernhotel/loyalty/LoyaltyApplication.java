package com.modernhotel.loyalty;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;
import org.springframework.boot.builder.SpringApplicationBuilder;
import org.springframework.boot.web.servlet.support.SpringBootServletInitializer;

/**
 * Grand Azure Hotel loyalty program.
 * Deployed as loyalty.war to an external Tomcat 9 (context path /loyalty).
 */
@SpringBootApplication
public class LoyaltyApplication extends SpringBootServletInitializer {

    @Override
    protected SpringApplicationBuilder configure(SpringApplicationBuilder builder) {
        return builder.sources(LoyaltyApplication.class);
    }

    public static void main(String[] args) {
        SpringApplication.run(LoyaltyApplication.class, args);
    }
}
