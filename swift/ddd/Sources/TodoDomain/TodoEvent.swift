import Foundation

/// Domain events: facts about something that happened to a Todo, named in past tense.
public enum TodoEvent: Equatable, Sendable {
    case created(TodoId, Title, at: Date)
    case renamed(TodoId, from: Title, to: Title, at: Date)
    case completed(TodoId, at: Date)
    case reopened(TodoId, at: Date)
    case deleted(TodoId, at: Date)
}
