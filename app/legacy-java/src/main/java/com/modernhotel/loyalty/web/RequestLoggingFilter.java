package com.modernhotel.loyalty.web;

import java.io.IOException;

import javax.servlet.Filter;
import javax.servlet.FilterChain;
import javax.servlet.ServletException;
import javax.servlet.ServletRequest;
import javax.servlet.ServletResponse;
import javax.servlet.http.HttpServletRequest;
import javax.servlet.http.HttpServletResponse;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Component;

/**
 * Legacy javax.servlet request logging filter (becomes jakarta.servlet after the upgrade).
 */
@Component
public class RequestLoggingFilter implements Filter {

    private static final Logger log = LoggerFactory.getLogger(RequestLoggingFilter.class);

    @Override
    public void doFilter(ServletRequest request, ServletResponse response, FilterChain chain)
            throws IOException, ServletException {
        long start = System.currentTimeMillis();
        try {
            chain.doFilter(request, response);
        } finally {
            if (request instanceof HttpServletRequest && response instanceof HttpServletResponse) {
                HttpServletRequest http = (HttpServletRequest) request;
                log.info("{} {} -> {} ({} ms)", http.getMethod(), http.getRequestURI(),
                        ((HttpServletResponse) response).getStatus(), System.currentTimeMillis() - start);
            }
        }
    }
}
