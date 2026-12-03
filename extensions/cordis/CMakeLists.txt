# Optional Cordis extension for K.
# Completely separated from the K language core: can be built either via the
# root build (`cmake -DK_ENABLE_CORDIS=ON ...`) or completely standalone
# (`cmake -S extensions/cordis -B build-cordis`).
cmake_minimum_required(VERSION 3.27)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
    project(k_cordis C CXX)
    set(CMAKE_CXX_STANDARD 20)
    set(CMAKE_CXX_STANDARD_REQUIRED ON)
    set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded")
    find_package(Threads REQUIRED)
    set(CORDIS_STANDALONE ON)
    get_filename_component(KLANG_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../.." ABSOLUTE)
else()
    set(CORDIS_STANDALONE OFF)
    set(KLANG_ROOT "${CMAKE_SOURCE_DIR}")
endif()

option(K_BUILD_CORDIS_TESTS "Build Cordis extension tests" OFF)
option(K_BUILD_CORDIS_HOST "Build the optional Cordis application host" ${CORDIS_STANDALONE})
option(K_BUILD_CORDIS_SOURCE "Build the optional Cordis source transform driver" ${CORDIS_STANDALONE})
option(K_BUILD_CORDIS_PYTHON "Build the optional Cordis CPython guest adapter" OFF)
option(K_BUILD_CORDIS_TYPESCRIPT "Build the optional Cordis QuickJS and TypeScript guest adapter" OFF)
option(K_BUILD_TCP_READ_PROVIDER "Build the optional Cordis TCP receive and stream providers" ${CORDIS_STANDALONE})
set(K_ONNXRUNTIME_ROOT "" CACHE PATH "ONNX Runtime SDK root for the optional Cordis CPU provider")
set(K_CORE_COMPILER "" CACHE FILEPATH "Optional pure-core k compiler for standalone Cordis interop tests")
option(K_ENABLE_COVERAGE "Enable Clang source-based coverage instrumentation for owned sources" OFF)

function(cordis_enable_coverage target)
    if(COMMAND k_enable_coverage)
        k_enable_coverage(${target})
    elseif(K_ENABLE_COVERAGE AND (CMAKE_CXX_COMPILER_ID MATCHES "Clang" OR CMAKE_C_COMPILER_ID MATCHES "Clang"))
        target_compile_options(${target} PRIVATE -fprofile-instr-generate -fcoverage-mapping)
        target_compile_definitions(${target} PRIVATE K_COVERAGE_BUILD=1)
        get_target_property(_t_type ${target} TYPE)
        if(NOT _t_type STREQUAL "STATIC_LIBRARY" AND NOT _t_type STREQUAL "OBJECT_LIBRARY")
            target_link_options(${target} PRIVATE -fprofile-instr-generate)
        endif()
    endif()
endfunction()

set(KLANG_CORE_SRC "${KLANG_ROOT}/src")
set(CORDIS_SRC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/src")
set(CORDIS_COMPILER_DIR "${CMAKE_CURRENT_SOURCE_DIR}/compiler")
set(CORDIS_TEST_DIR "${CMAKE_CURRENT_SOURCE_DIR}/test")
set(CORDIS_PKG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/pkg")

function(cordis_large_main_stack target)
    if(COMMAND k_large_main_stack)
        k_large_main_stack(${target})
    else()
        set(stack_bytes 67108864)
        if(MSVC)
            target_link_options(${target} PRIVATE "/STACK:${stack_bytes}")
        elseif(MINGW)
            target_link_options(${target} PRIVATE "LINKER:--stack,${stack_bytes}"
                                -static -static-libgcc -static-libstdc++)
        elseif(APPLE)
            math(EXPR stack_hex "${stack_bytes}" OUTPUT_FORMAT HEXADECIMAL)
            target_link_options(${target} PRIVATE "LINKER:-stack_size,${stack_hex}")
        endif()
    endif()
endfunction()

function(cordis_c_string out value)
    string(REPLACE "\\" "\\\\" value "${value}")
    string(REPLACE "\"" "\\\"" value "${value}")
    set(${out} "\"${value}\"" PARENT_SCOPE)
endfunction()

function(cordis_add_digest target)
    target_sources(${target} PRIVATE "${CORDIS_SRC_DIR}/standalone_digest.cpp")
endfunction()

# ---- Standalone `k-cordis` CLI tool (zero dependency on the core `k` compiler) ----
add_executable(k-cordis
    "${CORDIS_SRC_DIR}/cordis_cli.cpp"
    "${CORDIS_SRC_DIR}/graph.cpp")
cordis_add_digest(k-cordis)
target_include_directories(k-cordis PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
target_link_libraries(k-cordis PRIVATE Threads::Threads)
cordis_large_main_stack(k-cordis)
cordis_enable_coverage(k-cordis)
install(TARGETS k-cordis RUNTIME DESTINATION bin COMPONENT cordis EXCLUDE_FROM_ALL)
install(FILES
    "${CORDIS_SRC_DIR}/application.h"
    "${CORDIS_SRC_DIR}/diagnostics.h"
    "${CORDIS_SRC_DIR}/gateway_net.h"
    "${CORDIS_SRC_DIR}/inference.h"
    "${CORDIS_SRC_DIR}/tcp_policy.h"
    "${CORDIS_SRC_DIR}/tcp_read.h"
    "${CORDIS_SRC_DIR}/tcp_stream.h"
    DESTINATION include/cordis COMPONENT cordis EXCLUDE_FROM_ALL)
install(FILES "${CORDIS_PKG_DIR}/cordis.k" "${CORDIS_PKG_DIR}/cordis_cli.k"
    DESTINATION extensions/cordis/pkg COMPONENT cordis EXCLUDE_FROM_ALL)
install(DIRECTORY "${CORDIS_PKG_DIR}/cli"
    DESTINATION extensions/cordis/pkg COMPONENT cordis EXCLUDE_FROM_ALL
    FILES_MATCHING PATTERN "*.k")
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/examples/cli_demo.k"
    DESTINATION extensions/cordis/examples COMPONENT cordis EXCLUDE_FROM_ALL)

# ---- Optional attachment to the `k` compiler via src/compiler_extension.h ----
# Attached ONLY when loaded from a root build (e.g. -DK_ENABLE_CORDIS=ON or
# -DK_EXTENSIONS=cordis).
if(TARGET k)
    set(K_CORDIS_PKG_PATH "${CORDIS_PKG_DIR}" CACHE PATH "Cordis K module directory")
    cordis_c_string(k_cordis_pkg_path "${K_CORDIS_PKG_PATH}")
    file(CONFIGURE OUTPUT "${CMAKE_CURRENT_BINARY_DIR}/generated/cordis_paths.h" CONTENT
         "// Generated by extensions/cordis/CMakeLists.txt.\n#pragma once\n#define K_CORDIS_PKG_PATH @k_cordis_pkg_path@\n"
         @ONLY)
    add_library(k_cordis_compiler_ext OBJECT
        "${CORDIS_COMPILER_DIR}/cordis_compiler_ext.cpp"
        "${CORDIS_SRC_DIR}/graph.cpp"
        "${CORDIS_SRC_DIR}/standalone_digest.cpp"
        "${KLANG_CORE_SRC}/shared_library.cpp")
    target_include_directories(k_cordis_compiler_ext PRIVATE
        "${CORDIS_COMPILER_DIR}" "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}"
        "${CMAKE_CURRENT_BINARY_DIR}/generated")
    cordis_enable_coverage(k_cordis_compiler_ext)
    target_sources(k PRIVATE $<TARGET_OBJECTS:k_cordis_compiler_ext>)
    target_link_libraries(k PRIVATE ${CMAKE_DL_LIBS})
endif()

# ---- Optional Cordis runtime & language providers ----
if(K_BUILD_CORDIS_SOURCE OR K_BUILD_CORDIS_TESTS)
    add_executable(k-cordis-source
        "${CORDIS_SRC_DIR}/source_driver.cpp"
        "${CORDIS_SRC_DIR}/graph.cpp"
        "${KLANG_CORE_SRC}/process.cpp"
        "${KLANG_CORE_SRC}/progress.cpp"
        "${KLANG_CORE_SRC}/shared_library.cpp")
    cordis_add_digest(k-cordis-source)
    target_include_directories(k-cordis-source PRIVATE
        "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}" "${KLANG_ROOT}/third_party/subprocess")
    target_link_libraries(k-cordis-source PRIVATE Threads::Threads ${CMAKE_DL_LIBS})
    cordis_large_main_stack(k-cordis-source)
    cordis_enable_coverage(k-cordis-source)
    if(K_BUILD_CORDIS_SOURCE)
        install(TARGETS k-cordis-source RUNTIME DESTINATION bin COMPONENT cordis-source EXCLUDE_FROM_ALL)
        install(FILES "${CORDIS_SRC_DIR}/source_transform.h" "${CORDIS_SRC_DIR}/diagnostics.h"
                DESTINATION include/cordis COMPONENT cordis-source EXCLUDE_FROM_ALL)
    endif()
endif()

if(K_BUILD_CORDIS_PYTHON)
    find_package(Python3 3.12 REQUIRED COMPONENTS Interpreter Development.Embed)
    cordis_c_string(k_python_executable "${Python3_EXECUTABLE}")
    foreach(part IN ITEMS transform runtime)
        add_library(k_cordis_python_${part} MODULE "${CORDIS_SRC_DIR}/python_${part}.cpp")
        target_include_directories(k_cordis_python_${part} PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
        target_compile_definitions(k_cordis_python_${part} PRIVATE K_CORDIS_PYTHON_EXECUTABLE=${k_python_executable})
        target_link_libraries(k_cordis_python_${part} PRIVATE Python3::Python Threads::Threads ${CMAKE_DL_LIBS})
        cordis_enable_coverage(k_cordis_python_${part})
    endforeach()
    install(TARGETS k_cordis_python_transform k_cordis_python_runtime
            LIBRARY DESTINATION lib/cordis COMPONENT cordis-python EXCLUDE_FROM_ALL
            RUNTIME DESTINATION lib/cordis COMPONENT cordis-python EXCLUDE_FROM_ALL)
endif()

if(K_BUILD_CORDIS_TYPESCRIPT)
    include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/cordis_typescript.cmake")
endif()

if(K_ONNXRUNTIME_ROOT)
    find_path(K_ORT_INCLUDE onnxruntime_c_api.h
        PATHS "${K_ONNXRUNTIME_ROOT}" PATH_SUFFIXES include include/onnxruntime
        NO_DEFAULT_PATH NO_CACHE REQUIRED)
    add_library(k_cordis_onnx MODULE
        "${CORDIS_SRC_DIR}/onnx_inference.cpp"
        "${KLANG_CORE_SRC}/shared_library.cpp")
    cordis_add_digest(k_cordis_onnx)
    target_include_directories(k_cordis_onnx PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}" "${K_ORT_INCLUDE}")
    target_compile_definitions(k_cordis_onnx PRIVATE K_CORDIS_INFERENCE_BUILD)
    target_link_libraries(k_cordis_onnx PRIVATE Threads::Threads ${CMAKE_DL_LIBS})
    cordis_enable_coverage(k_cordis_onnx)
endif()

if(K_BUILD_CORDIS_HOST OR K_BUILD_CORDIS_TESTS)
    add_library(k_cordis_application SHARED
        "${CORDIS_SRC_DIR}/application.cpp"
        "${CORDIS_SRC_DIR}/gateway_net.cpp"
        "${CORDIS_SRC_DIR}/graph.cpp"
        "${CORDIS_SRC_DIR}/memory_budget.cpp"
        "${KLANG_CORE_SRC}/shared_library.cpp")
    cordis_add_digest(k_cordis_application)
    target_include_directories(k_cordis_application PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
    target_compile_definitions(k_cordis_application PRIVATE K_CORDIS_APPLICATION_BUILD)
    target_link_libraries(k_cordis_application PRIVATE Threads::Threads ${CMAKE_DL_LIBS})
    cordis_enable_coverage(k_cordis_application)
    if(WIN32)
        set_target_properties(k_cordis_application PROPERTIES PREFIX "")
        target_link_libraries(k_cordis_application PRIVATE ws2_32)
    endif()
endif()

if(K_BUILD_TCP_READ_PROVIDER OR K_BUILD_CORDIS_TESTS)
    add_library(k_cordis_tcp_read MODULE
        "${CORDIS_SRC_DIR}/tcp_read.cpp"
        "${CORDIS_SRC_DIR}/tcp_stream.cpp")
    target_include_directories(k_cordis_tcp_read PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
    target_compile_definitions(k_cordis_tcp_read PRIVATE K_CORDIS_TCP_READ_SHARED)
    target_link_libraries(k_cordis_tcp_read PRIVATE Threads::Threads)
    cordis_enable_coverage(k_cordis_tcp_read)
    if(WIN32)
        target_link_libraries(k_cordis_tcp_read PRIVATE ws2_32)
    endif()
endif()

if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND K_BUILD_CORDIS_HOST AND
   K_BUILD_TCP_READ_PROVIDER AND K_ONNXRUNTIME_ROOT)
    add_executable(k-inference-supervisor "${CORDIS_SRC_DIR}/gateway_supervisor.cpp")
    target_include_directories(k-inference-supervisor PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
    cordis_enable_coverage(k-inference-supervisor)
    install(TARGETS k-inference-supervisor RUNTIME DESTINATION . COMPONENT cloud EXCLUDE_FROM_ALL)
    install(TARGETS k_cordis_application k_cordis_tcp_read k_cordis_onnx
            LIBRARY DESTINATION lib COMPONENT cloud EXCLUDE_FROM_ALL)
    install(FILES "${K_ONNXRUNTIME_ROOT}/lib/libonnxruntime.so"
                  "${K_ONNXRUNTIME_ROOT}/lib/libonnxruntime_providers_shared.so"
            DESTINATION lib COMPONENT cloud EXCLUDE_FROM_ALL)
    install(FILES "${K_ONNXRUNTIME_ROOT}/LICENSE" "${K_ONNXRUNTIME_ROOT}/ThirdPartyNotices.txt"
            DESTINATION licenses/onnxruntime COMPONENT cloud EXCLUDE_FROM_ALL)
endif()

# ---- Cordis test suite (completely separate from core K tests) ----
if(K_BUILD_CORDIS_TESTS)
    enable_testing()

    foreach(provider IN ITEMS a b failed incompatible)
        set(abi 1)
        set(start_status 0)
        if(provider STREQUAL "failed")
            set(start_status 9)
        elseif(provider STREQUAL "incompatible")
            set(abi 2)
        endif()
        add_library(k_cordis_test_${provider} MODULE "${CORDIS_TEST_DIR}/cordis/diagnostics.c")
        target_include_directories(k_cordis_test_${provider} PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
        target_compile_definitions(k_cordis_test_${provider} PRIVATE
            "K_CORDIS_TEST_PROVIDER=\"${provider}\""
            "K_CORDIS_TEST_ABI=${abi}" "K_CORDIS_TEST_START_STATUS=${start_status}")
    endforeach()

    foreach(provider IN ITEMS shared failed incompatible)
        set(abi 1)
        set(start_status 0)
        if(provider STREQUAL "failed")
            set(start_status 9)
        elseif(provider STREQUAL "incompatible")
            set(abi 2)
        endif()
        add_library(k_cordis_value_${provider} MODULE "${CORDIS_TEST_DIR}/cordis/value.c")
        target_compile_definitions(k_cordis_value_${provider} PRIVATE
            K_CORDIS_TEST_SHARED "K_CORDIS_TEST_PROVIDER=\"${provider}\"" K_CORDIS_TEST_VALUE=29
            "K_CORDIS_TEST_ABI=${abi}" "K_CORDIS_TEST_START_STATUS=${start_status}")
    endforeach()

    add_library(k_cordis_value_linked STATIC "${CORDIS_TEST_DIR}/cordis/value.c")
    target_compile_definitions(k_cordis_value_linked PRIVATE
        K_CORDIS_TEST_PROVIDER=\"linked\" K_CORDIS_TEST_VALUE=17
        K_CORDIS_TEST_ABI=1 K_CORDIS_TEST_START_STATUS=0)

    foreach(mode IN ITEMS static native)
        add_executable(k_cordis_${mode}_test "${CORDIS_TEST_DIR}/cordis/host.cpp")
        target_include_directories(k_cordis_${mode}_test PRIVATE
            "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}" "${CORDIS_TEST_DIR}/cordis")
        target_link_libraries(k_cordis_${mode}_test PRIVATE k_cordis_value_linked)
        cordis_enable_coverage(k_cordis_${mode}_test)
    endforeach()
    target_sources(k_cordis_native_test PRIVATE "${KLANG_CORE_SRC}/shared_library.cpp")
    cordis_add_digest(k_cordis_native_test)
    target_compile_definitions(k_cordis_native_test PRIVATE K_CORDIS_TEST_DYNAMIC)
    target_link_libraries(k_cordis_native_test PRIVATE ${CMAKE_DL_LIBS})
    add_dependencies(k_cordis_native_test k_cordis_value_shared k_cordis_value_failed
        k_cordis_value_incompatible k_cordis_test_a)
    add_test(NAME cordis_static_host COMMAND "${CMAKE_COMMAND}" -E env
        "K_CORDIS_TEST_LOG=${CMAKE_CURRENT_BINARY_DIR}/cordis-static-events.log"
        "$<TARGET_FILE:k_cordis_static_test>")
    add_test(NAME cordis_native_host COMMAND "${CMAKE_COMMAND}" -E env
        "K_CORDIS_TEST_LOG=${CMAKE_CURRENT_BINARY_DIR}/cordis-native-events.log"
        "$<TARGET_FILE:k_cordis_native_test>" "$<TARGET_FILE:k_cordis_value_shared>"
        "$<TARGET_FILE:k_cordis_value_failed>" "$<TARGET_FILE:k_cordis_value_incompatible>"
        "$<TARGET_FILE:k_cordis_test_a>")

    find_package(Python3 COMPONENTS Interpreter)
    if(Python3_Interpreter_FOUND)
        set(_cordis_cli_k_arg "")
        if(TARGET k)
            set(_cordis_cli_k_arg "$<TARGET_FILE:k>")
        endif()
        add_test(NAME cordis_cli_resolve COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_cli.py"
            "$<TARGET_FILE:k-cordis>" "$<TARGET_FILE:k_cordis_test_a>" "$<TARGET_FILE:k_cordis_test_b>"
            ${_cordis_cli_k_arg})
        set_tests_properties(cordis_cli_resolve PROPERTIES TIMEOUT 60)

        if(TARGET k_cordis_application)
            add_library(k_cordis_mock_inference MODULE "${CORDIS_TEST_DIR}/cordis/mock_inference.cpp")
            target_include_directories(k_cordis_mock_inference PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
            target_compile_definitions(k_cordis_mock_inference PRIVATE K_CORDIS_INFERENCE_BUILD)
            add_executable(k_cordis_unit_test "${CORDIS_TEST_DIR}/cordis_unit_test.cpp")
            target_include_directories(k_cordis_unit_test PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
            target_link_libraries(k_cordis_unit_test PRIVATE k_cordis_application Threads::Threads ${CMAKE_DL_LIBS})
            if(WIN32)
                target_sources(k_cordis_unit_test PRIVATE
                    "${CORDIS_SRC_DIR}/graph.cpp"
                    "${KLANG_CORE_SRC}/shared_library.cpp")
                cordis_add_digest(k_cordis_unit_test)
                target_compile_definitions(k_cordis_unit_test PRIVATE _CRT_SECURE_NO_WARNINGS)
                target_link_libraries(k_cordis_unit_test PRIVATE ws2_32)
            endif()
            cordis_enable_coverage(k_cordis_unit_test)
            set(_unit_deps k_cordis_mock_inference k_cordis_test_a k_cordis_test_failed k_cordis_test_incompatible)
            set(_unit_args "$<TARGET_FILE:k_cordis_mock_inference>" "$<TARGET_FILE:k_cordis_test_a>"
                           "$<TARGET_FILE:k_cordis_test_failed>" "$<TARGET_FILE:k_cordis_test_incompatible>")
            if(TARGET k_cordis_tcp_read)
                list(APPEND _unit_deps k_cordis_tcp_read)
                list(APPEND _unit_args "$<TARGET_FILE:k_cordis_tcp_read>")
            else()
                list(APPEND _unit_args "")
            endif()
            if(TARGET k_cordis_python_runtime)
                list(APPEND _unit_deps k_cordis_python_runtime)
                list(APPEND _unit_args "$<TARGET_FILE:k_cordis_python_runtime>")
            else()
                list(APPEND _unit_args "")
            endif()
            if(TARGET k_cordis_typescript_runtime)
                list(APPEND _unit_deps k_cordis_typescript_runtime k_cordis_typescript_project k_cordis_typescript_frontend)
                list(APPEND _unit_args "$<TARGET_FILE:k_cordis_typescript_runtime>"
                                       "$<TARGET_FILE:k_cordis_typescript_project>"
                                       "$<TARGET_FILE:k_cordis_typescript_frontend>")
            else()
                list(APPEND _unit_args "" "" "")
            endif()
            add_dependencies(k_cordis_unit_test ${_unit_deps})
            add_test(NAME cordis_unit_test COMMAND k_cordis_unit_test ${_unit_args})
            set_tests_properties(cordis_unit_test PROPERTIES TIMEOUT 60)
        endif()

        if(TARGET k_cordis_typescript_transform)
            add_test(NAME cordis_typescript_project COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_typescript_project.py"
                "$<TARGET_FILE:k-cordis-ts>" "$<TARGET_FILE:k-cordis>"
                "$<TARGET_FILE:k_cordis_typescript_frontend>" "$<TARGET_FILE:k_cordis_typescript_project>"
                "${K_CORDIS_TYPESCRIPT_COMPILER}")
            set_tests_properties(cordis_typescript_project PROPERTIES TIMEOUT 180)
        endif()
    endif()

    set(_cordis_k_exe "")
    if(TARGET k)
        set(_cordis_k_exe "$<TARGET_FILE:k>")
    elseif(K_CORE_COMPILER AND EXISTS "${K_CORE_COMPILER}")
        set(_cordis_k_exe "${K_CORE_COMPILER}")
    endif()

    # Runtime, source-transform, and pure-core interop tests (work with either
    # integrated `k` or a standalone pure-core `k` via -DK_CORE_COMPILER=...).
    if(Python3_Interpreter_FOUND AND _cordis_k_exe)
        add_test(NAME cordis_cli_framework COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_cli_framework.py" "${_cordis_k_exe}"
            "${CMAKE_CURRENT_SOURCE_DIR}/examples/cli_demo.k" "${CORDIS_STANDALONE}")
        set_tests_properties(cordis_cli_framework PROPERTIES TIMEOUT 120)

        add_library(k_cordis_source_fixture MODULE "${CORDIS_TEST_DIR}/cordis/source_transform.c")
        target_include_directories(k_cordis_source_fixture PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
        add_test(NAME cordis_source_transform COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_source.py"
            "$<TARGET_FILE:k-cordis-source>" "${_cordis_k_exe}" "$<TARGET_FILE:k_cordis_source_fixture>"
            "$<TARGET_FILE:k_cordis_test_incompatible>" "$<TARGET_FILE:k-cordis>")
        set_tests_properties(cordis_source_transform PROPERTIES TIMEOUT 240)

        if(TARGET k_cordis_python_transform)
            add_test(NAME cordis_python_guest COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_python.py"
                "$<TARGET_FILE:k-cordis-source>" "${_cordis_k_exe}"
                "$<TARGET_FILE:k_cordis_python_transform>" "$<TARGET_FILE:k_cordis_python_runtime>"
                "$<TARGET_FILE:k-cordis>")
            set_tests_properties(cordis_python_guest PROPERTIES TIMEOUT 120)
        endif()

        if(TARGET k_cordis_typescript_transform)
            add_test(NAME cordis_typescript_guest COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_typescript.py"
                "$<TARGET_FILE:k-cordis-source>" "${_cordis_k_exe}"
                "$<TARGET_FILE:k_cordis_typescript_transform>" "$<TARGET_FILE:k_cordis_typescript_runtime>"
                "${K_CORDIS_TYPESCRIPT_COMPILER}" "$<TARGET_FILE:k-cordis>")
            set_tests_properties(cordis_typescript_guest PROPERTIES TIMEOUT 180)
        endif()

        add_library(k_cordis_tcp_fixture MODULE
            "${CORDIS_TEST_DIR}/cordis/tcp_read_fixture.cpp"
            "${CORDIS_SRC_DIR}/tcp_read.cpp"
            "${CORDIS_SRC_DIR}/tcp_stream.cpp"
            "${KLANG_CORE_SRC}/shared_library.cpp")
        cordis_add_digest(k_cordis_tcp_fixture)
        target_include_directories(k_cordis_tcp_fixture PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
        target_link_libraries(k_cordis_tcp_fixture PRIVATE Threads::Threads ${CMAKE_DL_LIBS})
        if(WIN32)
            target_link_libraries(k_cordis_tcp_fixture PRIVATE ws2_32)
        endif()

        add_library(k_cordis_test_stream_impl OBJECT "${CORDIS_SRC_DIR}/tcp_stream.cpp")
        target_include_directories(k_cordis_test_stream_impl PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
        target_compile_definitions(k_cordis_test_stream_impl PRIVATE
            k_cordis_tcp_stream_v1=k_test_stream_implementation)
        set_target_properties(k_cordis_test_stream_impl PROPERTIES POSITION_INDEPENDENT_CODE ON)

        foreach(provider IN ITEMS a b)
            set(capacity 1)
            if(provider STREQUAL "b")
                set(capacity 2)
            endif()
            add_library(k_cordis_app_policy_${provider} MODULE "${CORDIS_TEST_DIR}/cordis/tcp_application_policy.c")
            target_include_directories(k_cordis_app_policy_${provider} PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
            target_compile_definitions(k_cordis_app_policy_${provider} PRIVATE K_CORDIS_TCP_POLICY_BUILD
                K_TEST_CORDIS_PROVIDER_ID="${provider}" K_TEST_CORDIS_MAX_CAPACITY=${capacity})
            add_library(k_cordis_app_stream_${provider} MODULE
                "${CORDIS_TEST_DIR}/cordis/tcp_application_provider.cpp" $<TARGET_OBJECTS:k_cordis_test_stream_impl>)
            target_include_directories(k_cordis_app_stream_${provider} PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
            target_compile_definitions(k_cordis_app_stream_${provider} PRIVATE K_CORDIS_TCP_READ_SHARED K_TEST_CORDIS_PROVIDER_ID="${provider}")
            target_link_libraries(k_cordis_app_stream_${provider} PRIVATE Threads::Threads)
            if(WIN32)
                target_link_libraries(k_cordis_app_stream_${provider} PRIVATE ws2_32)
            endif()
        endforeach()

        add_test(NAME cordis_pure_core_interop COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_pure_core_interop.py"
            "${_cordis_k_exe}" "$<TARGET_FILE:k-cordis>" "${CORDIS_PKG_DIR}"
            "$<TARGET_FILE:k_cordis_application>" "$<TARGET_FILE:k_cordis_app_stream_a>"
            "$<TARGET_FILE:k_cordis_app_policy_a>")
        set_tests_properties(cordis_pure_core_interop PROPERTIES TIMEOUT 120)
    endif()

    # Compiler-integrated Cordis tests (require `k` built in the same CMake tree).
    if(TARGET k)
        get_target_property(k_core_sources k SOURCES)
        list(REMOVE_ITEM k_core_sources src/k_main.c "${KLANG_CORE_SRC}/k_main.c")
        set(k_abs_sources)
        foreach(s IN LISTS k_core_sources)
            if(s MATCHES "^\\$<" OR IS_ABSOLUTE "${s}")
                list(APPEND k_abs_sources "${s}")
            else()
                list(APPEND k_abs_sources "${KLANG_ROOT}/${s}")
            endif()
        endforeach()
        add_executable(k_cordis_lsp_test "${CORDIS_COMPILER_DIR}/cordis_lsp_test.cpp" ${k_abs_sources})
        foreach(prop INCLUDE_DIRECTORIES COMPILE_DEFINITIONS COMPILE_OPTIONS LINK_OPTIONS LINK_LIBRARIES)
            set_property(TARGET k_cordis_lsp_test PROPERTY ${prop} "$<TARGET_PROPERTY:k,${prop}>")
        endforeach()
        target_include_directories(k_cordis_lsp_test PRIVATE
            "${KLANG_CORE_SRC}" "${CORDIS_COMPILER_DIR}" "${CORDIS_SRC_DIR}")
        add_dependencies(k_cordis_lsp_test tcc_runtime k_runtime_inline_c
            k_cordis_test_a k_cordis_test_b k_cordis_test_failed k_cordis_test_incompatible)
        if(TARGET k_selfhost_gen)
            add_dependencies(k_cordis_lsp_test k_selfhost_gen)
        endif()
        add_test(NAME lsp_cordis_diagnostics COMMAND "${CMAKE_COMMAND}" -E env
            "K_CORDIS_TEST_LOG=${CMAKE_CURRENT_BINARY_DIR}/cordis-test-events.log"
            "$<TARGET_FILE:k_cordis_lsp_test>"
            "${KLANG_ROOT}/stdlib" "${CMAKE_CURRENT_BINARY_DIR}"
            "$<TARGET_FILE:k_cordis_test_a>" "$<TARGET_FILE:k_cordis_test_b>"
            "$<TARGET_FILE:k_cordis_test_failed>" "$<TARGET_FILE:k_cordis_test_incompatible>")

        if(Python3_Interpreter_FOUND)
            add_library(k_cordis_app_stream_twin MODULE
                "${CORDIS_TEST_DIR}/cordis/tcp_application_twin.cpp" $<TARGET_OBJECTS:k_cordis_test_stream_impl>)
            target_include_directories(k_cordis_app_stream_twin PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
            target_compile_definitions(k_cordis_app_stream_twin PRIVATE K_CORDIS_TCP_READ_SHARED
                K_TEST_CORDIS_PROVIDER_ID="b")
            target_link_libraries(k_cordis_app_stream_twin PRIVATE Threads::Threads)
            if(WIN32)
                target_link_libraries(k_cordis_app_stream_twin PRIVATE ws2_32)
            endif()

            add_test(NAME cordis_application_stream COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_application.py"
                "$<TARGET_FILE:k>" "$<TARGET_FILE:k_cordis_application>" "$<TARGET_FILE:k_cordis_tcp_fixture>"
                "$<TARGET_FILE:k_cordis_app_stream_a>" "$<TARGET_FILE:k_cordis_app_stream_b>"
                "$<TARGET_FILE:k_cordis_app_policy_a>" "$<TARGET_FILE:k_cordis_app_policy_b>"
                "$<TARGET_FILE:k_cordis_test_incompatible>" "$<TARGET_FILE:k_cordis_app_stream_twin>"
                "$<TARGET_FILE:k-cordis>")
            set_tests_properties(cordis_application_stream PROPERTIES TIMEOUT 180)

            if(TARGET k_cordis_onnx)
                find_file(K_ORT_TEST_LIBRARY NAMES "${CMAKE_SHARED_LIBRARY_PREFIX}onnxruntime${CMAKE_SHARED_LIBRARY_SUFFIX}"
                    PATHS "${K_ONNXRUNTIME_ROOT}" PATH_SUFFIXES lib bin NO_DEFAULT_PATH NO_CACHE REQUIRED)
                if(K_ORT_TEST_LIBRARY)
                    add_test(NAME cordis_onnx_inference COMMAND "${Python3_EXECUTABLE}"
                        "${CORDIS_TEST_DIR}/cordis_inference.py"
                        "$<TARGET_FILE:k>" "$<TARGET_FILE:k_cordis_application>"
                        "$<TARGET_FILE:k_cordis_onnx>" "${K_ORT_TEST_LIBRARY}"
                        "$<TARGET_FILE:k_cordis_tcp_read>" "$<TARGET_FILE:k_cordis_tcp_fixture>"
                        "$<TARGET_FILE:k-cordis>")
                    set_tests_properties(cordis_onnx_inference PROPERTIES TIMEOUT 180)
                    add_library(k_cordis_test_gateway_slow MODULE "${CORDIS_TEST_DIR}/cordis/gateway_slow_provider.cpp")
                    target_include_directories(k_cordis_test_gateway_slow PRIVATE "${CORDIS_SRC_DIR}" "${KLANG_CORE_SRC}")
                    target_compile_definitions(k_cordis_test_gateway_slow PRIVATE K_CORDIS_INFERENCE_BUILD)
                    target_link_libraries(k_cordis_test_gateway_slow PRIVATE Threads::Threads)
                    add_test(NAME cordis_inference_gateway COMMAND "${Python3_EXECUTABLE}"
                        "${CORDIS_TEST_DIR}/cordis_gateway.py"
                        "$<TARGET_FILE:k>" "$<TARGET_FILE:k_cordis_application>" "$<TARGET_FILE:k_cordis_onnx>"
                        "${K_ORT_TEST_LIBRARY}" "$<TARGET_FILE:k_cordis_test_gateway_slow>"
                        "$<TARGET_FILE:k-cordis>")
                    set_tests_properties(cordis_inference_gateway PROPERTIES TIMEOUT 180)
                endif()
            endif()

            add_test(NAME cordis_tcp_receive COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_tcp.py"
                "$<TARGET_FILE:k>" "$<TARGET_FILE:k_cordis_tcp_read>" "$<TARGET_FILE:k_cordis_tcp_fixture>"
                "${CMAKE_CURRENT_BINARY_DIR}")
            add_test(NAME cordis_tcp_stream COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_tcp.py"
                "$<TARGET_FILE:k>" "$<TARGET_FILE:k_cordis_tcp_read>" "$<TARGET_FILE:k_cordis_tcp_fixture>"
                "${CMAKE_CURRENT_BINARY_DIR}" stream)
            set_tests_properties(cordis_tcp_receive cordis_tcp_stream PROPERTIES TIMEOUT 120)

            add_test(NAME lsp_cordis_protocol COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_protocol.py"
                "$<TARGET_FILE:k>" "$<TARGET_FILE:k_cordis_test_a>" "$<TARGET_FILE:k_cordis_test_b>")
            set_tests_properties(lsp_cordis_protocol PROPERTIES TIMEOUT 120)

            add_test(NAME cordis_locked_build COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_build.py"
                "$<TARGET_FILE:k>" "$<TARGET_FILE:k_cordis_test_a>" "$<TARGET_FILE:k_cordis_test_b>"
                "$<TARGET_FILE:k_cordis_test_incompatible>" "$<TARGET_FILE:k_cordis_test_failed>")
            set_tests_properties(cordis_locked_build PROPERTIES TIMEOUT 180)
        endif()
    endif()
endif()
