import Testing
import TodoDomain
@testable import TodoApplication

actor FakeRepository: TodoRepository {
    var todos: [TodoId: Todo] = [:]
    var lastId = 0
    func nextId() -> TodoId { lastId += 1; return try! TodoId(lastId) }
    func findById(_ id: TodoId) -> Todo? { todos[id] }
    func findAll() -> [Todo] { Array(todos.values) }
    func save(_ todo: Todo) { todos[todo.id] = todo }
    func delete(_ id: TodoId) { todos[id] = nil }
}

actor RecordingPublisher: EventPublisher {
    var published: [TodoEvent] = []
    func publish(_ events: [TodoEvent]) { published += events }
}

@Suite struct TodoApplicationServiceTests {
    let repository = FakeRepository()
    let publisher = RecordingPublisher()
    var service: TodoApplicationService { TodoApplicationService(repository: repository, events: publisher) }

    @Test func patchCompletedTrueCompletesTodoAndPublishesEvent() async throws {
        let created = try await service.create(title: "Buy milk", description: "2% please")

        let updated = try await service.update(created.id.value, TodoChanges(completed: true))

        #expect(updated.isCompleted)
        #expect(updated.title.value == "Buy milk")
        #expect(updated.pendingEvents.isEmpty)
        let published = await publisher.published
        #expect(published.count == 2)
        guard case .completed = published.last else {
            Issue.record("expected TodoCompleted, got \(String(describing: published.last))")
            return
        }
    }

    @Test func invalidPatchSavesAndPublishesNothing() async throws {
        let created = try await service.create(title: "Buy milk", description: nil)

        await #expect(throws: DomainError.blankTitle) {
            try await service.update(created.id.value, TodoChanges(title: " ", completed: true))
        }
        #expect(await repository.findById(created.id)?.isCompleted == false)
        #expect(await publisher.published.count == 1)
    }

    @Test func missingTodoThrowsNotFound() async {
        await #expect(throws: TodoNotFound(id: 42)) {
            try await service.update(42, TodoChanges(completed: true))
        }
    }
}
