#pragma once

#include <compare>
#include <cstdint>
#include <string>
#include <string_view>

// Value objects: immutable, compared by value, and validated in the
// constructor, so an invalid Title or Description cannot exist.

namespace todo::domain {

class TodoId {
public:
    // Throws DomainError unless value > 0.
    explicit TodoId(std::int64_t value);
    std::int64_t value() const { return value_; }
    auto operator<=>(const TodoId&) const = default;

private:
    std::int64_t value_;
};

class Title {
public:
    static constexpr std::size_t kMaxLength = 200;
    // Trims surrounding whitespace. Throws DomainError if the result is
    // blank or longer than kMaxLength characters.
    explicit Title(std::string_view raw);
    const std::string& value() const { return value_; }
    bool operator==(const Title&) const = default;

private:
    std::string value_;
};

class Description {
public:
    static constexpr std::size_t kMaxLength = 2000;
    // Throws DomainError if longer than kMaxLength characters.
    explicit Description(std::string_view raw = "");
    const std::string& value() const { return value_; }
    bool operator==(const Description&) const = default;

private:
    std::string value_;
};

}  // namespace todo::domain
