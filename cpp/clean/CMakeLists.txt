cmake_minimum_required(VERSION 3.20)
project(todo_clean CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)

find_package(Threads REQUIRED)
find_package(SQLite3 REQUIRED)

file(GLOB_RECURSE LIB_SOURCES CONFIGURE_DEPENDS src/*.cpp)
list(REMOVE_ITEM LIB_SOURCES ${CMAKE_CURRENT_SOURCE_DIR}/src/frameworks/main.cpp)

add_library(todo_core STATIC ${LIB_SOURCES})
target_include_directories(todo_core PUBLIC src)
target_compile_options(todo_core PUBLIC -Wall -Wextra -pedantic)
target_link_libraries(todo_core PUBLIC Threads::Threads SQLite::SQLite3)

add_executable(todo_server src/frameworks/main.cpp)
target_link_libraries(todo_server PRIVATE todo_core)

add_executable(todo_tests tests/test_main.cpp)
target_link_libraries(todo_tests PRIVATE todo_core)

add_executable(persistence_tests tests/persistence_test.cpp)
target_link_libraries(persistence_tests PRIVATE todo_core)

enable_testing()
add_test(NAME todo_tests COMMAND todo_tests)
add_test(NAME persistence_tests COMMAND persistence_tests)
