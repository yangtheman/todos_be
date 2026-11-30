#pragma once

#include <cstdint>
#include <string>
#include <string_view>

#include "todo/domain/todo.hpp"

// Text encodings of a Todo shared by the SQLite and Redis repositories.

namespace todo::infrastructure {

// RFC 3339 in UTC with second precision, e.g. 2026-11-26T10:00:00Z.
std::string format_timestamp(domain::Timestamp t);
// Inverse of format_timestamp. Throws StorageError on any other layout.
domain::Timestamp parse_timestamp(std::string_view text);

// Builds the aggregate from stored fields with Todo::reconstitute. Stored
// values that fail value-object validation throw StorageError, not
// DomainError, so bad data in the store is a 500 rather than a 400.
domain::Todo restore_todo(std::int64_t id, const std::string& title, const std::string& description,
                          bool completed, domain::Timestamp created_at,
                          domain::Timestamp updated_at);

// The aggregate as a JSON object with the same fields as the API resource.
std::string todo_to_json(const domain::Todo& todo);
// Throws StorageError if a field is missing or has the wrong type.
domain::Todo todo_from_json(std::string_view text);

}  // namespace todo::infrastructure
