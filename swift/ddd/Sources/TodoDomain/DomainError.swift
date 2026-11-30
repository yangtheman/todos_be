public enum DomainError: Error, Equatable, Sendable {
    case invalidId
    case blankTitle
    case titleTooLong
    case descriptionTooLong

    public var message: String {
        switch self {
        case .invalidId: "id must be a positive integer"
        case .blankTitle: "title must not be blank"
        case .titleTooLong: "title must be at most \(Title.maxLength) characters"
        case .descriptionTooLong: "description must be at most \(Description.maxLength) characters"
        }
    }
}
