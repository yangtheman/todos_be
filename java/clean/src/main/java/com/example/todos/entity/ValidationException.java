package com.example.todos.entity;

/** Thrown when input breaks a business rule on a todo. */
public class ValidationException extends RuntimeException {

    public ValidationException(String message) {
        super(message);
    }
}
