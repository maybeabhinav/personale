package com.abhinavgpt.server.controller;

import org.springframework.dao.DataIntegrityViolationException;
import org.springframework.http.HttpStatus;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestControllerAdvice;

import java.sql.SQLException;
import java.time.format.DateTimeParseException;

/** Input that only the parser or the database can refuse is a bad request, not a broken server. */
@RestControllerAdvice
public class BadInput {

    private static final String DATA_EXCEPTION = "22";

    @ExceptionHandler
    @ResponseStatus(value = HttpStatus.BAD_REQUEST, reason = "a date is not valid")
    public void wrongDate(DateTimeParseException problem) {}

    @ExceptionHandler
    @ResponseStatus(value = HttpStatus.BAD_REQUEST, reason = "a text, a date or a number cannot be stored")
    public void wrongValue(DataIntegrityViolationException problem) {
        boolean isInput = problem.getMostSpecificCause() instanceof SQLException cause && cause.getSQLState() != null
            && cause.getSQLState().startsWith(DATA_EXCEPTION);
        if (!isInput) throw problem;
    }
}
