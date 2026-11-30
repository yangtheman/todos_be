import Foundation
import Testing
@testable import Entities

@Suite struct TodoTests {
    let now = Date()

    @Test func trimsTitleAndDefaultsFields() throws {
        let todo = try Todo(id: 1, title: "  Buy milk  ", createdAt: now, updatedAt: now)
        #expect(todo.title == "Buy milk")
        #expect(todo.description == "")
        #expect(todo.completed == false)
    }

    @Test func rejectsBlankTitle() {
        #expect(throws: ValidationError("title must not be blank")) {
            try Todo(id: 1, title: "   ", createdAt: now, updatedAt: now)
        }
    }

    @Test func titleLengthLimit() throws {
        _ = try Todo(id: 1, title: String(repeating: "a", count: 200), createdAt: now, updatedAt: now)
        #expect(throws: ValidationError.self) {
            try Todo(id: 1, title: String(repeating: "a", count: 201), createdAt: now, updatedAt: now)
        }
    }

    @Test func descriptionLengthLimit() throws {
        var todo = try Todo(id: 1, title: "t", createdAt: now, updatedAt: now)
        #expect(throws: ValidationError.self) {
            try todo.setDescription(String(repeating: "a", count: 2001))
        }
    }
}
