package todos.todo.infrastructure.http

import io.ktor.server.application.ApplicationCall
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull

/** A request the HTTP interface cannot turn into an application command. Maps to 400. */
class InvalidRequestException(message: String) : RuntimeException(message)

/** Ids are positive integers; `abc`, `0` and `-1` are all a 400. */
internal fun ApplicationCall.todoId(): Long =
    parameters["id"]?.toLongOrNull()?.takeIf { it > 0 }
        ?: throw InvalidRequestException("id must be a positive integer")

/**
 * Parses the body as a generic JSON object instead of a typed class, so the HTTP interface
 * can report wrong types precisely and tell an absent field from a present one.
 */
internal fun parseObject(body: String): JsonObject {
    val element = try {
        Json.parseToJsonElement(body)
    } catch (e: SerializationException) {
        throw InvalidRequestException("malformed JSON")
    }
    return element as? JsonObject ?: throw InvalidRequestException("body must be a JSON object")
}

/** Null when the field is absent; throws when it is present but not a string. */
internal fun JsonObject.optionalString(field: String): String? {
    val element = this[field] ?: return null
    val primitive = element as? JsonPrimitive
    if (primitive == null || !primitive.isString) throw InvalidRequestException("$field must be a string")
    return primitive.content
}

/** Null when the field is absent; throws when it is present but not a boolean. */
internal fun JsonObject.optionalBoolean(field: String): Boolean? {
    val element = this[field] ?: return null
    val primitive = element as? JsonPrimitive
    // isString check: booleanOrNull alone would accept the string "true".
    val value = if (primitive != null && !primitive.isString) primitive.booleanOrNull else null
    return value ?: throw InvalidRequestException("$field must be a boolean")
}
