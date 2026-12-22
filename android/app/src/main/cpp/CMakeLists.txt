cmake_minimum_required(VERSION 3.22.1)
project(priocar_can LANGUAGES C)

add_library(priocar_can SHARED socket_can.c)
target_compile_features(priocar_can PRIVATE c_std_11)
target_compile_options(priocar_can PRIVATE -Wall -Wextra -Werror -fvisibility=hidden)
# NDK r27 needs explicit alignment for Android devices with 16 KiB pages.
target_link_options(priocar_can PRIVATE
    "-Wl,-z,max-page-size=16384"
    "-Wl,-z,common-page-size=16384")
