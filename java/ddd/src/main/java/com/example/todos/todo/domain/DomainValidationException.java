package com.example.todos.todo.domain;

/** Thrown when a value object or aggregate rejects input. */
public class DomainValidationException extends RuntimeException {

    public DomainValidationException(String message) {
        super(message);
    }
}
