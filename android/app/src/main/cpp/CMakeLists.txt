cmake_minimum_required(VERSION 3.22)
project(novellog_git LANGUAGES C)

include(FetchContent)
foreach(dependency IN ITEMS MBEDTLS LIBGIT2)
    if(DEFINED ENV{FETCHCONTENT_SOURCE_DIR_${dependency}})
        set(FETCHCONTENT_SOURCE_DIR_${dependency}
            "$ENV{FETCHCONTENT_SOURCE_DIR_${dependency}}")
    endif()
endforeach()
set(CMAKE_C_STANDARD 99 CACHE STRING "" FORCE)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)
set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(ENABLE_PROGRAMS OFF CACHE BOOL "" FORCE)
set(ENABLE_TESTING OFF CACHE BOOL "" FORCE)
set(USE_STATIC_MBEDTLS_LIBRARY ON CACHE BOOL "" FORCE)
set(USE_SHARED_MBEDTLS_LIBRARY OFF CACHE BOOL "" FORCE)

FetchContent_Declare(mbedtls
    URL https://github.com/Mbed-TLS/mbedtls/releases/download/mbedtls-3.6.8/mbedtls-3.6.8.tar.bz2
    URL_HASH SHA256=bc54b818e87f49c0b3281dd85d24adaede0e63b4e822e3fbd49c005a38b9595b
)
FetchContent_MakeAvailable(mbedtls)
set(NOVELLOG_MBEDTLS_INCLUDE_DIR "${mbedtls_SOURCE_DIR}/include")
set(mbedTLS_DIR "${CMAKE_CURRENT_SOURCE_DIR}/cmake")
set(CMAKE_FIND_PACKAGE_PREFER_CONFIG TRUE)

set(BUILD_TESTS OFF CACHE BOOL "" FORCE)
set(BUILD_CLI OFF CACHE BOOL "" FORCE)
set(USE_HTTPS mbedTLS CACHE STRING "" FORCE)
set(USE_SSH OFF CACHE BOOL "" FORCE)
set(USE_SHA256 builtin CACHE STRING "" FORCE)
set(EXPERIMENTAL_SHA256 ON CACHE BOOL "" FORCE)
set(CERT_LOCATION "${CMAKE_CURRENT_SOURCE_DIR}" CACHE PATH "" FORCE)
FetchContent_Declare(libgit2
    URL https://codeload.github.com/libgit2/libgit2/tar.gz/refs/tags/v1.9.7
    URL_HASH SHA256=1a4fbe7589e814777ae76b64734ad80f4ecad22cd33a22682a2aaea4ae5375e7
)
FetchContent_MakeAvailable(libgit2)

add_library(novellog_clone STATIC git_clone.c)
target_compile_definitions(novellog_clone PRIVATE GIT_EXPERIMENTAL_SHA256=1)
target_include_directories(novellog_clone PRIVATE
    "${libgit2_SOURCE_DIR}/include" "${libgit2_BINARY_DIR}/include")
target_link_libraries(novellog_clone PRIVATE libgit2package)
if(ANDROID)
    add_library(novellog_git SHARED git_bridge.c)
    target_link_libraries(novellog_git PRIVATE novellog_clone)
endif()
