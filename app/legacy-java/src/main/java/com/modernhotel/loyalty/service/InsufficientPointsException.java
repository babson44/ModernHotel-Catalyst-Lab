package com.modernhotel.loyalty.service;

import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.ResponseStatus;

@ResponseStatus(HttpStatus.CONFLICT)
public class InsufficientPointsException extends RuntimeException {

    private static final long serialVersionUID = 1L;

    public InsufficientPointsException(String message) {
        super(message);
    }
}
