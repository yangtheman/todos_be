package com.example.todos.config;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

// This class lives in config/, so component scanning is widened to the root
// package to pick up the controller and exception handler in adapter/web.
@SpringBootApplication(scanBasePackages = "com.example.todos")
public class TodosApplication {

    public static void main(String[] args) {
        SpringApplication.run(TodosApplication.class, args);
    }
}
