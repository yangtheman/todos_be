#pragma once

#include "adapters/http_types.hpp"
#include "usecases/create_todo.hpp"
#include "usecases/delete_todo.hpp"
#include "usecases/get_todo.hpp"
#include "usecases/list_todos.hpp"
#include "usecases/update_todo.hpp"

// Controller: routes an HTTP request to one use case, translating JSON into
// input DTOs and domain errors into status codes.
class TodoController {
public:
    TodoController(ListTodos& list, GetTodo& get, CreateTodo& create, UpdateTodo& update,
                   DeleteTodo& remove)
        : list_(list), get_(get), create_(create), update_(update), remove_(remove) {}

    HttpResponse handle(const HttpRequest& req);

private:
    ListTodos& list_;
    GetTodo& get_;
    CreateTodo& create_;
    UpdateTodo& update_;
    DeleteTodo& remove_;
};
