import Foundation
import Vapor

/// Any JSON value. Decoding into this instead of a typed struct lets handlers
/// report wrong types as 400 and tell an absent field from a present one.
enum JSONValue: Decodable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    init(from decoder: any Decoder) throws {
        let c = try decoder.singleValueContainer()
        if c.decodeNil() { self = .null }
        else if let b = try? c.decode(Bool.self) { self = .bool(b) }
        else if let n = try? c.decode(Double.self) { self = .number(n) }
        else if let s = try? c.decode(String.self) { self = .string(s) }
        else if let a = try? c.decode([JSONValue].self) { self = .array(a) }
        else { self = .object(try c.decode([String: JSONValue].self)) }
    }
}

/// The request body parsed as a JSON object, with typed field accessors.
struct JSONBody {
    private let fields: [String: JSONValue]

    init(_ req: Request) throws {
        guard let buffer = req.body.data,
              let value = try? JSONDecoder().decode(JSONValue.self, from: Data(buffer.readableBytesView))
        else { throw Abort(.badRequest, reason: "malformed JSON") }
        guard case .object(let fields) = value else {
            throw Abort(.badRequest, reason: "body must be a JSON object")
        }
        self.fields = fields
    }

    func string(_ key: String) throws -> String? {
        switch fields[key] {
        case nil: return nil
        case .string(let s): return s
        default: throw Abort(.badRequest, reason: "\(key) must be a string")
        }
    }

    func bool(_ key: String) throws -> Bool? {
        switch fields[key] {
        case nil: return nil
        case .bool(let b): return b
        default: throw Abort(.badRequest, reason: "\(key) must be a boolean")
        }
    }
}
