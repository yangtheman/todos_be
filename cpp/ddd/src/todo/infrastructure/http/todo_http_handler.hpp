#pragma once

#include "todo/application/todo_application_service.hpp"
#include "todo/infrastructure/http/http_server.hpp"

namespace todo::infrastructure {

// HTTP interface for the todo context: routes requests to the application
// service, maps JSON to commands, aggregates to JSON, and errors to status codes.
class TodoHttpHandler {
public:
    explicit TodoHttpHandler(application::TodoApplicationService& service) : service_(service) {}

    HttpResponse handle(const HttpRequest& req);

private:
    application::TodoApplicationService& service_;
};

}  // namespace todo::infrastructure
