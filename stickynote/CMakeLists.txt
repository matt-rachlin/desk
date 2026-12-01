cmake_minimum_required(VERSION 3.20)
project(stickynote LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

find_package(PkgConfig REQUIRED)
pkg_check_modules(GTK4 REQUIRED gtk4)
pkg_check_modules(CMARK REQUIRED libcmark)

add_executable(stickynote
    src/main.cpp
    src/markdown.cpp
    src/autosave.cpp
)

target_include_directories(stickynote PRIVATE
    ${GTK4_INCLUDE_DIRS}
    ${CMARK_INCLUDE_DIRS}
    src
)

target_link_libraries(stickynote PRIVATE
    ${GTK4_LIBRARIES}
    ${CMARK_LIBRARIES}
)

target_link_directories(stickynote PRIVATE
    ${GTK4_LIBRARY_DIRS}
    ${CMARK_LIBRARY_DIRS}
)

target_compile_options(stickynote PRIVATE
    ${GTK4_CFLAGS_OTHER}
    ${CMARK_CFLAGS_OTHER}
    -Wall -Wextra
)
