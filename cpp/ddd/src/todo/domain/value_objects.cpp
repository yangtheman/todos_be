#include "todo/domain/value_objects.hpp"

#include "todo/domain/errors.hpp"

namespace todo::domain {
namespace {

// Counts Unicode code points in UTF-8 text by skipping continuation bytes
// (10xxxxxx), so "é" counts as one character, not two bytes.
std::size_t utf8_length(std::string_view s) {
    std::size_t n = 0;
    for (unsigned char c : s) {
        if ((c & 0xC0) != 0x80) ++n;
    }
    return n;
}

std::string_view trim(std::string_view s) {
    constexpr std::string_view ws = " \t\n\r\f\v";
    const auto first = s.find_first_not_of(ws);
    if (first == std::string_view::npos) return {};
    const auto last = s.find_last_not_of(ws);
    return s.substr(first, last - first + 1);
}

}  // namespace

TodoId::TodoId(std::int64_t value) : value_(value) {
    if (value <= 0) throw DomainError("todo id must be positive");
}

Title::Title(std::string_view raw) : value_(trim(raw)) {
    if (value_.empty()) throw DomainError("title must not be blank");
    if (utf8_length(value_) > kMaxLength) throw DomainError("title must be at most 200 characters");
}

Description::Description(std::string_view raw) : value_(raw) {
    if (utf8_length(value_) > kMaxLength) {
        throw DomainError("description must be at most 2000 characters");
    }
}

}  // namespace todo::domain
