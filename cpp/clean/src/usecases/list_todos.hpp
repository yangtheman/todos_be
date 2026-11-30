#pragma once

#include <vector>

#include "usecases/dto.hpp"
#include "usecases/todo_repository.hpp"

class ListTodos {
public:
    explicit ListTodos(const TodoRepository& repo) : repo_(repo) {}

    std::vector<TodoOutput> execute() const {
        std::vector<TodoOutput> out;
        for (const Todo& t : repo_.list()) out.push_back(to_output(t));
        return out;
    }

private:
    const TodoRepository& repo_;
};
