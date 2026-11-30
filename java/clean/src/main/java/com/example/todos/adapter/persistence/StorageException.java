package com.example.todos.adapter.persistence;

/**
 * Wraps a driver error (SQLException, JedisException, bad stored JSON) so the
 * TodoRepository port can stay free of checked exceptions. The web layer has no
 * handler for it, so Spring answers 500.
 */
public class StorageException extends RuntimeException {

    public StorageException(String message, Throwable cause) {
        super(message, cause);
    }
}
