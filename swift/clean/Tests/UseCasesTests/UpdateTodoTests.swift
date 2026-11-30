import Foundation
import Testing
import Entities
@testable import UseCases

/// Minimal in-test repository so this target needs no adapter or framework code.
actor FakeRepository: TodoRepository {
    var todos: [Int: Todo] = [:]
    var lastId = 0
    func nextId() -> Int { lastId += 1; return lastId }
    func find(id: Int) -> Todo? { todos[id] }
    func all() -> [Todo] { Array(todos.values) }
    func save(_ todo: Todo) { todos[todo.id] = todo }
    func delete(id: Int) -> Bool { todos.removeValue(forKey: id) != nil }
}

@Suite struct UpdateTodoTests {
    let repository = FakeRepository()

    @Test func appliesOnlyPresentFields() async throws {
        let created = try await CreateTodo(repository: repository)
            .execute(CreateTodoInput(title: "Buy milk", description: "2% please"))

        let updated = try await UpdateTodo(repository: repository)
            .execute(id: created.id, UpdateTodoInput(title: nil, description: nil, completed: true))

        #expect(updated.completed)
        #expect(updated.title == "Buy milk")
        #expect(updated.description == "2% please")
    }

    @Test func invalidPatchLeavesStoredTodoUnchanged() async throws {
        let created = try await CreateTodo(repository: repository)
            .execute(CreateTodoInput(title: "Buy milk", description: nil))

        await #expect(throws: ValidationError.self) {
            try await UpdateTodo(repository: repository)
                .execute(id: created.id, UpdateTodoInput(title: "", description: nil, completed: true))
        }
        #expect(await repository.find(id: created.id)?.completed == false)
    }

    @Test func missingTodoThrowsNotFound() async {
        await #expect(throws: TodoNotFound(id: 99)) {
            try await UpdateTodo(repository: repository)
                .execute(id: 99, UpdateTodoInput(title: nil, description: nil, completed: true))
        }
    }
}
