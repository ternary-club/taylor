cmake_minimum_required(VERSION 3.20)
project(taylor C)

set(CMAKE_C_STANDARD 17)
set(CMAKE_C_STANDARD_REQUIRED ON)
set(CMAKE_C_EXTENSIONS OFF)

if(NOT MSVC)
  add_compile_options(-Wall -Wextra -Wpedantic)
endif()

add_library(ternary
  core/src/big.c
  core/src/trit.c
  core/src/isa.c
  core/src/isa_table.c
  core/src/machine.c
  core/src/ter.c
  core/src/disasm.c)
target_include_directories(ternary PUBLIC core/include)

if(NOT CMAKE_SYSTEM_NAME STREQUAL "WASI" AND NOT EMSCRIPTEN)
  add_executable(taylor cli/taylor.c)
  target_link_libraries(taylor PRIVATE ternary)
  install(TARGETS taylor ternary)
  install(DIRECTORY core/include/ternary DESTINATION include)
endif()
