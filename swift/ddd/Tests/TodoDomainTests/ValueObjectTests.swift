import Testing
@testable import TodoDomain

@Suite struct ValueObjectTests {
    @Test func titleIsTrimmed() throws {
        #expect(try Title("  Buy milk  ").value == "Buy milk")
    }

    @Test func titleRejectsBlankAndTooLong() throws {
        #expect(throws: DomainError.blankTitle) { try Title("   ") }
        _ = try Title(String(repeating: "a", count: 200))
        #expect(throws: DomainError.titleTooLong) { try Title(String(repeating: "a", count: 201)) }
    }

    @Test func descriptionRejectsTooLong() {
        #expect(throws: DomainError.descriptionTooLong) {
            try Description(String(repeating: "a", count: 2001))
        }
    }

    @Test func todoIdMustBePositive() {
        #expect(throws: DomainError.invalidId) { try TodoId(0) }
    }
}
