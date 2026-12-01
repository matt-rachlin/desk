cmake_minimum_required(VERSION 3.20)
project(kgview-gui LANGUAGES C CXX)
set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_EXPORT_COMPILE_COMMANDS ON)

find_package(PkgConfig REQUIRED)
find_package(Vulkan REQUIRED)
pkg_check_modules(WAYLAND REQUIRED wayland-client)
pkg_check_modules(XKB REQUIRED xkbcommon)
pkg_check_modules(FREETYPE REQUIRED freetype2)

# wayland-scanner for protocol code generation
find_program(WAYLAND_SCANNER wayland-scanner REQUIRED)
set(WL_PROTOCOLS_DIR "/usr/share/wayland-protocols")

# Generate xdg-shell protocol
set(XDG_SHELL_XML "${WL_PROTOCOLS_DIR}/stable/xdg-shell/xdg-shell.xml")
set(XDG_SHELL_C "${CMAKE_BINARY_DIR}/xdg-shell-protocol.c")
set(XDG_SHELL_H "${CMAKE_BINARY_DIR}/xdg-shell-client-protocol.h")
add_custom_command(
    OUTPUT ${XDG_SHELL_H}
    COMMAND ${WAYLAND_SCANNER} client-header ${XDG_SHELL_XML} ${XDG_SHELL_H}
    DEPENDS ${XDG_SHELL_XML})
add_custom_command(
    OUTPUT ${XDG_SHELL_C}
    COMMAND ${WAYLAND_SCANNER} private-code ${XDG_SHELL_XML} ${XDG_SHELL_C}
    DEPENDS ${XDG_SHELL_XML})

# Generate xdg-decoration protocol
set(XDG_DECO_XML "${WL_PROTOCOLS_DIR}/unstable/xdg-decoration/xdg-decoration-unstable-v1.xml")
set(XDG_DECO_C "${CMAKE_BINARY_DIR}/xdg-decoration-protocol.c")
set(XDG_DECO_H "${CMAKE_BINARY_DIR}/xdg-decoration-client-protocol.h")
add_custom_command(
    OUTPUT ${XDG_DECO_H}
    COMMAND ${WAYLAND_SCANNER} client-header ${XDG_DECO_XML} ${XDG_DECO_H}
    DEPENDS ${XDG_DECO_XML})
add_custom_command(
    OUTPUT ${XDG_DECO_C}
    COMMAND ${WAYLAND_SCANNER} private-code ${XDG_DECO_XML} ${XDG_DECO_C}
    DEPENDS ${XDG_DECO_XML})

# Compile shaders to SPIR-V
find_program(GLSLC glslc REQUIRED)
set(SHADER_DIR "${CMAKE_SOURCE_DIR}/shaders")
set(SPV_DIR "${CMAKE_BINARY_DIR}/shaders")
file(MAKE_DIRECTORY ${SPV_DIR})

set(SHADER_SOURCES
    ${SHADER_DIR}/quad.vert
    ${SHADER_DIR}/quad.frag)

foreach(SHADER ${SHADER_SOURCES})
    get_filename_component(SHADER_NAME ${SHADER} NAME)
    set(SPV_FILE "${SPV_DIR}/${SHADER_NAME}.spv")
    add_custom_command(
        OUTPUT ${SPV_FILE}
        COMMAND ${GLSLC} ${SHADER} -o ${SPV_FILE}
        DEPENDS ${SHADER})
    list(APPEND SPV_FILES ${SPV_FILE})
endforeach()

add_custom_target(shaders DEPENDS ${SPV_FILES})

add_executable(kgview-gui
    src/main.cpp
    src/wayland.cpp
    src/vulkan_ctx.cpp
    src/text.cpp
    src/image_load.cpp
    src/watcher.cpp
    src/app.cpp
    ${XDG_SHELL_C}
    ${XDG_SHELL_H}
    ${XDG_DECO_C}
    ${XDG_DECO_H})

add_dependencies(kgview-gui shaders)

target_include_directories(kgview-gui PRIVATE
    ${CMAKE_BINARY_DIR}
    ${CMAKE_SOURCE_DIR}/src
    ${WAYLAND_INCLUDE_DIRS}
    ${XKB_INCLUDE_DIRS}
    ${FREETYPE_INCLUDE_DIRS}
    ${Vulkan_INCLUDE_DIRS})

target_link_libraries(kgview-gui PRIVATE
    ${WAYLAND_LIBRARIES}
    ${XKB_LIBRARIES}
    ${FREETYPE_LIBRARIES}
    Vulkan::Vulkan)

install(TARGETS kgview-gui DESTINATION bin)

# Tests
enable_testing()
add_executable(test_types tests/test_types.cpp)
target_include_directories(test_types PRIVATE ${CMAKE_SOURCE_DIR}/src)
add_test(NAME types COMMAND test_types)

add_executable(test_text tests/test_text.cpp src/text.cpp)
target_include_directories(test_text PRIVATE ${CMAKE_SOURCE_DIR}/src ${FREETYPE_INCLUDE_DIRS})
target_link_libraries(test_text PRIVATE ${FREETYPE_LIBRARIES})
add_test(NAME text COMMAND test_text)

add_executable(test_app tests/test_app.cpp src/app.cpp)
target_include_directories(test_app PRIVATE ${CMAKE_SOURCE_DIR}/src)
add_test(NAME app COMMAND test_app)
