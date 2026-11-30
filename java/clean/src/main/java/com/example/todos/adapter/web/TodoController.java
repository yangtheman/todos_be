package com.example.todos.adapter.web;

import com.example.todos.usecase.CreateTodo;
import com.example.todos.usecase.CreateTodoInput;
import com.example.todos.usecase.DeleteTodo;
import com.example.todos.usecase.GetTodo;
import com.example.todos.usecase.ListTodos;
import com.example.todos.usecase.UpdateTodo;
import com.example.todos.usecase.UpdateTodoInput;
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
 * Translates HTTP requests into use-case input DTOs and use-case output into JSON.
 * Bodies are read as JsonNode so absent fields and wrong JSON types can be told apart.
 */
@RestController
@RequestMapping("/todos")
public class TodoController {

    private final ListTodos listTodos;
    private final GetTodo getTodo;
    private final CreateTodo createTodo;
    private final UpdateTodo updateTodo;
    private final DeleteTodo deleteTodo;

    public TodoController(
            ListTodos listTodos,
            GetTodo getTodo,
            CreateTodo createTodo,
            UpdateTodo updateTodo,
            DeleteTodo deleteTodo) {
        this.listTodos = listTodos;
        this.getTodo = getTodo;
        this.createTodo = createTodo;
        this.updateTodo = updateTodo;
        this.deleteTodo = deleteTodo;
    }

    @GetMapping
    public List<TodoResponse> list() {
        return listTodos.execute().stream().map(TodoResponse::from).toList();
    }

    @GetMapping("/{id}")
    public TodoResponse get(@PathVariable("id") String id) {
        return TodoResponse.from(getTodo.execute(parseId(id)));
    }

    @PostMapping
    @ResponseStatus(HttpStatus.CREATED)
    public TodoResponse create(@RequestBody JsonNode body) {
        requireObject(body);
        CreateTodoInput input = new CreateTodoInput(
                optionalString(body, "title"),
                optionalString(body, "description"));
        return TodoResponse.from(createTodo.execute(input));
    }

    @PatchMapping("/{id}")
    public TodoResponse update(@PathVariable("id") String id, @RequestBody JsonNode body) {
        long todoId = parseId(id);
        requireObject(body);
        UpdateTodoInput input = new UpdateTodoInput(
                todoId,
                optionalString(body, "title"),
                optionalString(body, "description"),
                optionalBoolean(body, "completed"));
        return TodoResponse.from(updateTodo.execute(input));
    }

    @DeleteMapping("/{id}")
    public ResponseEntity<Void> delete(@PathVariable("id") String id) {
        deleteTodo.execute(parseId(id));
        return ResponseEntity.noContent().build();
    }

    private static long parseId(String raw) {
        try {
            long id = Long.parseLong(raw);
            if (id > 0) {
                return id;
            }
        } catch (NumberFormatException ignored) {
            // fall through to the error below
        }
        throw new BadRequestException("id must be a positive integer");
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
