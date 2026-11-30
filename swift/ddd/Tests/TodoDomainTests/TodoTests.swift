import Foundation
import Testing
@testable import TodoDomain

@Suite struct TodoTests {
    let id = try! TodoId(1)

    @Test func createRecordsCreatedEvent() throws {
        var todo = Todo.create(id: id, title: try Title("Buy milk"))
        #expect(!todo.isCompleted)
        #expect(todo.description == .empty)
        #expect(todo.pullEvents().count == 1)
        #expect(todo.pendingEvents.isEmpty)
    }

    @Test func completeAndReopenRecordEventsOnlyOnChange() throws {
        var todo = Todo.create(id: id, title: try Title("Buy milk"))
        _ = todo.pullEvents()
        let now = Date()

        todo.complete(at: now)
        todo.complete(at: now)
        #expect(todo.isCompleted)
        #expect(todo.pullEvents() == [.completed(id, at: now)])

        todo.reopen(at: now)
        #expect(!todo.isCompleted)
        #expect(todo.pullEvents() == [.reopened(id, at: now)])
    }

    @Test func renameRecordsRenamedEvent() throws {
        var todo = Todo.create(id: id, title: try Title("Buy milk"))
        _ = todo.pullEvents()
        let now = Date()
        todo.rename(to: try Title("Buy oat milk"), at: now)
        #expect(todo.title.value == "Buy oat milk")
        #expect(todo.pullEvents() == [.renamed(id, from: try Title("Buy milk"), to: try Title("Buy oat milk"), at: now)])
    }
}
