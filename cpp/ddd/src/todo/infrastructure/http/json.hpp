#pragma once

#include <cstddef>
#include <functional>
#include <map>
#include <optional>
#include <stdexcept>
#include <string>
#include <string_view>
#include <variant>

// Minimal JSON support for this API: parse one flat object whose values are
// strings, booleans, numbers, or null, and quote strings for output.
// Stands in for a library such as nlohmann/json.
namespace json {

using Value = std::variant<std::nullptr_t, bool, double, std::string>;
using Object = std::map<std::string, Value, std::less<>>;

// Input is not valid JSON, or not a flat object.
struct ParseError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

// A field is present with the wrong JSON type.
struct TypeError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

Object parse_object(std::string_view text);

// Returns the value as a JSON string literal, including the quotes.
std::string quote(std::string_view text);

// Return std::nullopt if the key is absent; throw TypeError if present with another type.
std::optional<std::string> get_string(const Object& obj, std::string_view key);
std::optional<bool> get_bool(const Object& obj, std::string_view key);

}  // namespace json
