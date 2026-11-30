import Foundation
import Entities

public struct ListTodos: Sendable {
    let repository: any TodoRepository
    public init(repository: any TodoRepository) { self.repository = repository }

    public func execute() async throws -> [TodoOutput] {
        try await repository.all().sorted { $0.id < $1.id }.map(TodoOutput.init)
    }
}

public struct GetTodo: Sendable {
    let repository: any TodoRepository
    public init(repository: any TodoRepository) { self.repository = repository }

    public func execute(id: Int) async throws -> TodoOutput {
        guard let todo = try await repository.find(id: id) else { throw TodoNotFound(id: id) }
        return TodoOutput(todo)
    }
}

public struct CreateTodo: Sendable {
    let repository: any TodoRepository
    public init(repository: any TodoRepository) { self.repository = repository }

    public func execute(_ input: CreateTodoInput) async throws -> TodoOutput {
        let now = Date()
        // Validate before reserving an id so rejected requests don't consume ids.
        let title = try Todo.validTitle(input.title)
        let description = try Todo.validDescription(input.description ?? "")
        let todo = try Todo(id: try await repository.nextId(), title: title, description: description,
                            createdAt: now, updatedAt: now)
        try await repository.save(todo)
        return TodoOutput(todo)
    }
}

public struct UpdateTodo: Sendable {
    let repository: any TodoRepository
    public init(repository: any TodoRepository) { self.repository = repository }

    public func execute(id: Int, _ input: UpdateTodoInput) async throws -> TodoOutput {
        guard var todo = try await repository.find(id: id) else { throw TodoNotFound(id: id) }
        // `todo` is a value copy: if a setter throws, nothing is saved.
        if let title = input.title { try todo.setTitle(title) }
        if let description = input.description { try todo.setDescription(description) }
        if let completed = input.completed { todo.completed = completed }
        todo.updatedAt = Date()
        try await repository.save(todo)
        return TodoOutput(todo)
    }
}

public struct DeleteTodo: Sendable {
    let repository: any TodoRepository
    public init(repository: any TodoRepository) { self.repository = repository }

    public func execute(id: Int) async throws {
        guard try await repository.delete(id: id) else { throw TodoNotFound(id: id) }
    }
}
