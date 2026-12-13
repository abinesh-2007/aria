cmake_minimum_required(VERSION 3.18)

project(aria_whisper LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
add_compile_options(-O3 -DNDEBUG)
set(WHISPER_LIB_DIR "${CMAKE_CURRENT_SOURCE_DIR}/whisper.cpp")

set(GGML_OPENMP OFF CACHE BOOL "" FORCE)
set(GGML_LLAMAFILE OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
set(WHISPER_BUILD_SERVER OFF CACHE BOOL "" FORCE)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)

add_subdirectory("${WHISPER_LIB_DIR}" whisper_build EXCLUDE_FROM_ALL)

add_library(
    aria_whisper
    SHARED
    aria_whisper_jni.cpp
)

target_include_directories(
    aria_whisper
    PRIVATE
    "${WHISPER_LIB_DIR}/include"
    "${WHISPER_LIB_DIR}/ggml/include"
)

find_library(LOG_LIB log)

target_link_libraries(
    aria_whisper
    PRIVATE
    whisper
    ${LOG_LIB}
    android
)
