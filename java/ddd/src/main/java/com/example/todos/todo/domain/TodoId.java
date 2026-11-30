package com.example.todos.todo.domain;

/** Identity of a Todo. Always positive. */
public record TodoId(long value) {

    public TodoId {
        if (value <= 0) {
            throw new DomainValidationException("id must be a positive integer");
        }
    }
}
