CXX      = clang++
CXXFLAGS = -std=c++20 -Wall -Wextra -pedantic -O2 -Isrc -MMD -MP
LDFLAGS  = -pthread
LDLIBS   = -lsqlite3
BUILD    = build

SRCS      := $(shell find src -name '*.cpp')
LIB_SRCS  := $(filter-out src/frameworks/main.cpp,$(SRCS))
LIB_OBJS  := $(LIB_SRCS:%.cpp=$(BUILD)/%.o)
APP_OBJS  := $(SRCS:%.cpp=$(BUILD)/%.o)
TESTS     := todo_tests persistence_tests

.PHONY: all test run clean

all: $(BUILD)/todo_server

$(BUILD)/todo_server: $(APP_OBJS)
	$(CXX) $(LDFLAGS) $^ $(LDLIBS) -o $@

$(BUILD)/todo_tests: $(LIB_OBJS) $(BUILD)/tests/test_main.o
	$(CXX) $(LDFLAGS) $^ $(LDLIBS) -o $@

$(BUILD)/persistence_tests: $(LIB_OBJS) $(BUILD)/tests/persistence_test.o
	$(CXX) $(LDFLAGS) $^ $(LDLIBS) -o $@

$(BUILD)/%.o: %.cpp
	@mkdir -p $(dir $@)
	$(CXX) $(CXXFLAGS) -c $< -o $@

test: $(TESTS:%=$(BUILD)/%)
	./$(BUILD)/todo_tests
	./$(BUILD)/persistence_tests

run: $(BUILD)/todo_server
	./$(BUILD)/todo_server

clean:
	rm -rf $(BUILD)

-include $(APP_OBJS:.o=.d) $(BUILD)/tests/test_main.d $(BUILD)/tests/persistence_test.d
