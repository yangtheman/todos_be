package com.example.todos.adapter.web;

import com.example.todos.entity.ValidationException;
import com.example.todos.usecase.TodoNotFoundException;
import org.springframework.http.HttpStatus;
import org.springframework.http.converter.HttpMessageNotReadableException;
import org.springframework.web.bind.annotation.ExceptionHandler;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestControllerAdvice;

/** Maps exceptions from every layer to HTTP status codes and {"error": "..."} bodies. */
@RestControllerAdvice
public class ApiExceptionHandler {

    @ExceptionHandler(HttpMessageNotReadableException.class)
    @ResponseStatus(HttpStatus.BAD_REQUEST)
    public ErrorBody malformedJson(HttpMessageNotReadableException e) {
        return new ErrorBody("request body must be valid JSON");
    }

    @ExceptionHandler({BadRequestException.class, ValidationException.class})
    @ResponseStatus(HttpStatus.BAD_REQUEST)
    public ErrorBody badRequest(RuntimeException e) {
        return new ErrorBody(e.getMessage());
    }

    @ExceptionHandler(TodoNotFoundException.class)
    @ResponseStatus(HttpStatus.NOT_FOUND)
    public ErrorBody notFound(TodoNotFoundException e) {
        return new ErrorBody(e.getMessage());
    }
}
