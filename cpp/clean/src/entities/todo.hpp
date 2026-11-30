#pragma once

#include <chrono>
#include <cstdint>
#include <stdexcept>
#include <string>
#include <string_view>

// Entity layer: the Todo record and the rules that hold no matter how it is
// stored or delivered. No HTTP, JSON, or storage headers are included here.

using Timestamp = std::chrono::system_clock::time_point;

struct Todo {
    std::int64_t id = 0;  // 0 until the repository assigns one
    std::string title;
    std::string description;
    bool completed = false;
    Timestamp created_at;
    Timestamp updated_at;
};

// Thrown when input breaks an entity rule. Maps to HTTP 400 in the controller.
struct ValidationError : std::runtime_error {
    using std::runtime_error::runtime_error;
};

constexpr std::size_t kMaxTitleLength = 200;
constexpr std::size_t kMaxDescriptionLength = 2000;

// Returns the trimmed title, or throws ValidationError if it is blank or
// longer than kMaxTitleLength characters.
std::string validated_title(std::string_view raw);

// Returns the description unchanged, or throws ValidationError if it is
// longer than kMaxDescriptionLength characters.
std::string validated_description(std::string_view raw);
