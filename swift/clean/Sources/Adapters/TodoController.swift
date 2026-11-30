import UseCases
import Vapor

/// HTTP adapter: turns requests into use-case input DTOs and outputs into responses.
public struct TodoController: RouteCollection, Sendable {
    let list: ListTodos
    let get: GetTodo
    let create: CreateTodo
    let update: UpdateTodo
    let delete: DeleteTodo

    public init(list: ListTodos, get: GetTodo, create: CreateTodo, update: UpdateTodo, delete: DeleteTodo) {
        self.list = list
        self.get = get
        self.create = create
        self.update = update
        self.delete = delete
    }

    public func boot(routes: any RoutesBuilder) throws {
        let todos = routes.grouped("todos")
        todos.get(use: index)
        todos.post(use: store)
        todos.get(":id", use: show)
        todos.patch(":id", use: patch)
        todos.delete(":id", use: destroy)
    }

    func index(req: Request) async throws -> [TodoJSON] {
        try await list.execute().map(TodoJSON.init)
    }

    func show(req: Request) async throws -> TodoJSON {
        TodoJSON(try await get.execute(id: try id(req)))
    }

    func store(req: Request) async throws -> Response {
        let body = try JSONBody(req)
        guard let title = try body.string("title") else {
            throw Abort(.badRequest, reason: "title is required")
        }
        let input = CreateTodoInput(title: title, description: try body.string("description"))
        return try await TodoJSON(try await create.execute(input)).encodeResponse(status: .created, for: req)
    }

    func patch(req: Request) async throws -> TodoJSON {
        let id = try id(req)
        let body = try JSONBody(req)
        let input = UpdateTodoInput(title: try body.string("title"),
                                    description: try body.string("description"),
                                    completed: try body.bool("completed"))
        return TodoJSON(try await update.execute(id: id, input))
    }

    func destroy(req: Request) async throws -> HTTPStatus {
        try await delete.execute(id: try id(req))
        return .noContent
    }

    /// Accepts only digit strings naming a positive Int, so `abc`, `0`, `-1`, and `+1` are 400s.
    private func id(_ req: Request) throws -> Int {
        guard let raw = req.parameters.get("id"),
              raw.allSatisfy(\.isASCIIDigit),
              let id = Int(raw), id > 0
        else { throw Abort(.badRequest, reason: "id must be a positive integer") }
        return id
    }
}

extension Character {
    fileprivate var isASCIIDigit: Bool { isASCII && isNumber }
}
