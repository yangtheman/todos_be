#pragma once

#include <string>
#include <string_view>

#include "entities/todo.hpp"

// Text encodings of a Todo shared by the SQLite and Redis adapters.

// RFC 3339 in UTC with second precision, e.g. 2026-11-26T10:00:00Z.
std::string format_timestamp(Timestamp t);
// Inverse of format_timestamp. Throws StorageError on any other layout.
Timestamp parse_timestamp(std::string_view text);

// The todo as a JSON object with the same fields as the API resource.
std::string todo_to_json(const Todo& todo);
// Throws StorageError if a field is missing or has the wrong type.
Todo todo_from_json(std::string_view text);
