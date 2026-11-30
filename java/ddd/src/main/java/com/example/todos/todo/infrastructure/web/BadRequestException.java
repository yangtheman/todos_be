package com.example.todos.todo.infrastructure.web;

/** Request is syntactically valid JSON but has the wrong shape or types, or a bad path id. */
class BadRequestException extends RuntimeException {

    BadRequestException(String message) {
        super(message);
    }
}
