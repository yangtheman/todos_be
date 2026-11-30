package todos.todo.infrastructure.http

import io.ktor.http.ContentType
import io.ktor.http.HttpStatusCode
import io.ktor.server.application.ApplicationCall
import io.ktor.server.request.receiveText
import io.ktor.server.response.respond
import io.ktor.server.response.respondText
import io.ktor.server.routing.Route
import io.ktor.server.routing.delete
import io.ktor.server.routing.get
import io.ktor.server.routing.patch
import io.ktor.server.routing.post
import io.ktor.server.routing.route
import todos.todo.application.CreateTodoCommand
import todos.todo.application.TodoApplicationService
import todos.todo.application.UpdateTodoCommand
import todos.todo.domain.InvalidTodoException
import todos.todo.domain.TodoNotFoundException

/** HTTP interface of the todo context: turns requests into commands for the application service. */
fun Route.todoRoutes(service: TodoApplicationService) {
    route("/todos") {
        get {
            call.handleErrors {
                call.respondJson(HttpStatusCode.OK, todosJson(service.listTodos()))
            }
        }
        post {
            call.handleErrors {
                val body = parseObject(call.receiveText())
                val command = CreateTodoCommand(
                    title = body.optionalString("title") ?: throw InvalidRequestException("title is required"),
                    description = body.optionalString("description") ?: "",
                )
                call.respondJson(HttpStatusCode.Created, todoJson(service.createTodo(command)))
            }
        }
        get("/{id}") {
            call.handleErrors {
                call.respondJson(HttpStatusCode.OK, todoJson(service.getTodo(call.todoId())))
            }
        }
        patch("/{id}") {
            call.handleErrors {
                val id = call.todoId()
                val body = parseObject(call.receiveText())
                val command = UpdateTodoCommand(
                    id = id,
                    title = body.optionalString("title"),
                    description = body.optionalString("description"),
                    completed = body.optionalBoolean("completed"),
                )
                call.respondJson(HttpStatusCode.OK, todoJson(service.updateTodo(command)))
            }
        }
        delete("/{id}") {
            call.handleErrors {
                service.deleteTodo(call.todoId())
                call.respond(HttpStatusCode.NoContent)
            }
        }
    }
}

/** Maps domain and request errors to HTTP status codes. */
private suspend fun ApplicationCall.handleErrors(block: suspend () -> Unit) {
    try {
        block()
    } catch (e: InvalidRequestException) {
        respondError(HttpStatusCode.BadRequest, e.message)
    } catch (e: InvalidTodoException) {
        respondError(HttpStatusCode.BadRequest, e.message)
    } catch (e: TodoNotFoundException) {
        respondError(HttpStatusCode.NotFound, e.message)
    }
}

private suspend fun ApplicationCall.respondJson(status: HttpStatusCode, json: String) =
    respondText(json, ContentType.Application.Json, status)

private suspend fun ApplicationCall.respondError(status: HttpStatusCode, message: String?) =
    respondJson(status, errorJson(message ?: status.description))
