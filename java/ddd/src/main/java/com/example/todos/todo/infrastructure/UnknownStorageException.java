package com.example.todos.todo.infrastructure;

/** Thrown at startup when STORAGE is not memory, sqlite, or redis. */
public class UnknownStorageException extends RuntimeException {

    public UnknownStorageException(String value) {
        super("unknown STORAGE value '" + value + "'; expected memory, sqlite, or redis");
    }
}
