package com.example.todos.todo.infrastructure.web;

import com.example.todos.todo.application.CreateTodoCommand;
import com.example.todos.todo.application.TodoApplicationService;
import com.example.todos.todo.application.UpdateTodoCommand;
import com.fasterxml.jackson.databind.JsonNode;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.DeleteMapping;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.PatchMapping;
import org.springframework.web.bind.annotation.PathVariable;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.ResponseStatus;
import org.springframework.web.bind.annotation.RestController;

import java.util.List;

/**
 * HTTP interface of the todo context. Checks JSON shape and types, then hands
 * plain commands to the application service. Bodies are read as JsonNode so
 * absent fields and wrong JSON types can be told apart.
 */
@RestController
@RequestMapping("/todos")
public class TodoController {

    private final TodoApplicationService todos;

    public TodoController(TodoApplicationService todos) {
        this.todos = todos;
    }

    @GetMapping
    public List<TodoResponse> list() {
        return todos.listTodos().stream().map(TodoResponse::from).toList();
    }

    @GetMapping("/{id}")
    public TodoResponse get(@PathVariable("id") String id) {
        return TodoResponse.from(todos.getTodo(parseId(id)));
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public TodoResponse create(@RequestBody JsonNode body) {
        requireObject(body);
        CreateTodoCommand command = new CreateTodoCommand(
                optionalString(body, "title"),
                optionalString(body, "description"));
        return TodoResponse.from(todos.createTodo(command));
    }

    @PatchMapping("/{id}")
    public TodoResponse update(@PathVariable("id") String id, @RequestBody JsonNode body) {
        long todoId = parseId(id);
        requireObject(body);
        UpdateTodoCommand command = new UpdateTodoCommand(
                todoId,
                optionalString(body, "title"),
                optionalString(body, "description"),
                optionalBoolean(body, "completed"));
        return TodoResponse.from(todos.updateTodo(command));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(@PathVariable("id") String id) {
        todos.deleteTodo(parseId(id));
        return ResponseEntity.noContent().build();
    }

    // Only checks that the id is an integer; TodoId rejects zero and negatives.
    private static long parseId(String raw) {
        try {
            return Long.parseLong(raw);
        } catch (NumberFormatException e) {
            throw new BadRequestException("id must be a positive integer");
        }
    }

    private static void requireObject(JsonNode body) {
        if (body == null || !body.isObject()) {
            throw new BadRequestException("request body must be a JSON object");
        }
    }

    /** Returns null when the field is absent; rejects any non-string value, including JSON null. */
    private static String optionalString(JsonNode body, String field) {
        JsonNode node = body.get(field);
        if (node == null) {
            return null;
        }
        if (!node.isTextual()) {
            throw new BadRequestException(field + " must be a string");
        }
        return node.textValue();
    }

    private static Boolean optionalBoolean(JsonNode body, String field) {
        JsonNode node = body.get(field);
        if (node == null) {
            return null;
        }
        if (!node.isBoolean()) {
            throw new BadRequestException(field + " must be a boolean");
        }
        return node.booleanValue();
    }
}
