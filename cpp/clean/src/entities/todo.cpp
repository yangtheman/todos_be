#include "entities/todo.hpp"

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

std::string validated_title(std::string_view raw) {
    const std::string_view title = trim(raw);
    if (title.empty()) throw ValidationError("title must not be blank");
    if (utf8_length(title) > kMaxTitleLength) {
        throw ValidationError("title must be at most 200 characters");
    }
    return std::string(title);
}

std::string validated_description(std::string_view raw) {
    if (utf8_length(raw) > kMaxDescriptionLength) {
        throw ValidationError("description must be at most 2000 characters");
    }
    return std::string(raw);
}
