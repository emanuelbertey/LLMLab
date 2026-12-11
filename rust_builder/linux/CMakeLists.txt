# The Flutter tooling requires that developers have CMake 3.10 or later
# installed. You should not increase this version, as doing so will cause
# the plugin to fail to compile for some customers of the plugin.
cmake_minimum_required(VERSION 3.10)

# Project-level configuration.
set(PROJECT_NAME "rust_lib_lmmlab")
project(${PROJECT_NAME} LANGUAGES CXX)

# RUST_PREBUILT=1: build-app NO compila Rust; empaqueta el .so que
# dejo rust-lib en linux/prebuilt/.
if(DEFINED ENV{RUST_PREBUILT} AND "$ENV{RUST_PREBUILT}" STREQUAL "1")
  set(PREBUILT_LIB "${CMAKE_CURRENT_SOURCE_DIR}/prebuilt/librust_lib_lmmlab.so")
  if(NOT EXISTS "${PREBUILT_LIB}")
    message(FATAL_ERROR
      "RUST_PREBUILT=1 pero falta ${PREBUILT_LIB}. "
      "Corre primero el workflow 'rust-lib'.")
  endif()
  set(rust_lib_lmmlab_bundled_libraries
    "${PREBUILT_LIB}"
    PARENT_SCOPE
  )
else()
  include("../cargokit/cmake/cargokit.cmake")
  apply_cargokit(${PROJECT_NAME} ../../rust rust_lib_lmmlab "")
  set(rust_lib_lmmlab_bundled_libraries
    "${${PROJECT_NAME}_cargokit_lib}"
    PARENT_SCOPE
  )
endif()
