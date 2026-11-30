import TodoApplication
import Vapor

/// HTTP interface: parses requests, calls the application service, renders JSON.
public struct TodoController: RouteCollection, Sendable {
    let service: TodoApplicationService

    public init(service: TodoApplicationService) { self.service = service }

    public func boot(routes: any RoutesBuilder) throws {
        let todos = routes.grouped("todos")
        todos.get(use: index)
        todos.post(use: create)
        todos.get(":id", use: show)
        todos.patch(":id", use: update)
        todos.delete(":id", use: delete)
    }

    func index(req: Request) async throws -> [TodoJSON] {
        try await service.list().map(TodoJSON.init)
    }

    func show(req: Request) async throws -> TodoJSON {
        TodoJSON(try await service.get(try id(req)))
    }

    func create(req: Request) async throws -> Response {
        let body = try JSONBody(req)
        guard let title = try body.string("title") else {
            throw Abort(.badRequest, reason: "title is required")
        }
        let todo = try await service.create(title: title, description: try body.string("description"))
        return try await TodoJSON(todo).encodeResponse(status: .created, for: req)
    }

    func update(req: Request) async throws -> TodoJSON {
        let id = try id(req)
        let body = try JSONBody(req)
        let changes = TodoChanges(title: try body.string("title"),
                                  description: try body.string("description"),
                                  completed: try body.bool("completed"))
        return TodoJSON(try await service.update(id, changes))
    }

    func delete(req: Request) async throws -> HTTPStatus {
        try await service.delete(try id(req))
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
