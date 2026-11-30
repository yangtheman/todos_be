package com.example.todos.todo.infrastructure;

import org.springframework.boot.diagnostics.AbstractFailureAnalyzer;
import org.springframework.boot.diagnostics.FailureAnalysis;

/**
 * Turns UnknownStorageException into Spring Boot's short "APPLICATION FAILED TO
 * START" report instead of a bean-creation stack trace. Registered in
 * META-INF/spring.factories.
 */
public class UnknownStorageFailureAnalyzer extends AbstractFailureAnalyzer<UnknownStorageException> {

    @Override
    protected FailureAnalysis analyze(Throwable rootFailure, UnknownStorageException cause) {
        return new FailureAnalysis(cause.getMessage(), "Set STORAGE to memory, sqlite, or redis.", cause);
    }
}
