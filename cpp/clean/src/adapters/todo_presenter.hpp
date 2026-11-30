#pragma once

#include <string>
#include <string_view>
#include <vector>

#include "usecases/dto.hpp"

// Presenter: turns use case output DTOs into JSON response bodies.

std::string present_todo(const TodoOutput& todo);
std::string present_todos(const std::vector<TodoOutput>& todos);
std::string present_error(std::string_view message);
