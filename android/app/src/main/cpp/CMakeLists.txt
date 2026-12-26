cmake_minimum_required(VERSION 3.22.1)
project(priocar_can LANGUAGES C CXX)

add_library(priocar_can SHARED socket_can.c)
target_compile_features(priocar_can PRIVATE c_std_11)
target_compile_options(priocar_can PRIVATE -Wall -Wextra -Werror -fvisibility=hidden)
# NDK r27 needs explicit alignment for Android devices with 16 KiB pages.
target_link_options(priocar_can PRIVATE
    "-Wl,-z,max-page-size=16384"
    "-Wl,-z,common-page-size=16384")

# Same custom-layer ABI as the pinned MapLibre OpenGL AAR (android-v13.8.0).
add_library(priocar_city SHARED city.cpp district.cpp terrain.cpp earth.cpp vehicle.cpp signal.cpp)
target_compile_features(priocar_city PRIVATE cxx_std_17)
target_compile_definitions(priocar_city PRIVATE $<$<CONFIG:Debug>:PRIOCAR_DEBUG>)
target_compile_options(priocar_city PRIVATE -Wall -Wextra -Werror -fvisibility=hidden)
target_include_directories(priocar_city PRIVATE vendor)
target_link_libraries(priocar_city PRIVATE android GLESv3 log z)
target_link_options(priocar_city PRIVATE
    "-Wl,-z,max-page-size=16384"
    "-Wl,-z,common-page-size=16384")
