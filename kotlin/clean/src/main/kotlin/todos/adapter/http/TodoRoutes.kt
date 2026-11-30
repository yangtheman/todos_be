package todos.adapter.http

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
import todos.entity.ValidationException
import todos.usecase.CreateTodo
import todos.usecase.CreateTodoInput
import todos.usecase.DeleteTodo
import todos.usecase.GetTodo
import todos.usecase.ListTodos
import todos.usecase.TodoNotFoundException
import todos.usecase.UpdateTodo
import todos.usecase.UpdateTodoInput

/** HTTP controller: translates requests into use-case input and output into JSON. */
fun Route.todoRoutes(
    listTodos: ListTodos,
    getTodo: GetTodo,
    createTodo: CreateTodo,
    updateTodo: UpdateTodo,
    deleteTodo: DeleteTodo,
) {
    route("/todos") {
        get {
            call.handleErrors {
                call.respondJson(HttpStatusCode.OK, presentTodos(listTodos.execute()))
            }
        }
        post {
            call.handleErrors {
                val body = parseObject(call.receiveText())
                val input = CreateTodoInput(
                    title = body.optionalString("title") ?: throw InvalidRequestException("title is required"),
                    description = body.optionalString("description") ?: "",
                )
                call.respondJson(HttpStatusCode.Created, presentTodo(createTodo.execute(input)))
            }
        }
        get("/{id}") {
            call.handleErrors {
                call.respondJson(HttpStatusCode.OK, presentTodo(getTodo.execute(call.todoId())))
            }
        }
        patch("/{id}") {
            call.handleErrors {
                val id = call.todoId()
                val body = parseObject(call.receiveText())
                val input = UpdateTodoInput(
                    id = id,
                    title = body.optionalString("title"),
                    description = body.optionalString("description"),
                    completed = body.optionalBoolean("completed"),
                )
                call.respondJson(HttpStatusCode.OK, presentTodo(updateTodo.execute(input)))
            }
        }
        delete("/{id}") {
            call.handleErrors {
                deleteTodo.execute(call.todoId())
                call.respond(HttpStatusCode.NoContent)
            }
        }
    }
}

/** Maps the exceptions inner layers throw to HTTP status codes. */
private suspend fun ApplicationCall.handleErrors(block: suspend () -> Unit) {
    try {
        block()
    } catch (e: InvalidRequestException) {
        respondError(HttpStatusCode.BadRequest, e.message)
    } catch (e: ValidationException) {
        respondError(HttpStatusCode.BadRequest, e.message)
    } catch (e: TodoNotFoundException) {
        respondError(HttpStatusCode.NotFound, e.message)
    }
}

private suspend fun ApplicationCall.respondJson(status: HttpStatusCode, json: String) =
    respondText(json, ContentType.Application.Json, status)

private suspend fun ApplicationCall.respondError(status: HttpStatusCode, message: String?) =
    respondJson(status, presentError(message ?: status.description))
