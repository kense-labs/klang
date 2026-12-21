# Optional 100% Pure-K Cordis extension for K (zero C++, zero custom C).
# Completely separated from the K language core: can be built either via the
# root build (`cmake -DK_ENABLE_CORDIS=ON ...`) or completely standalone
# (`cmake -S extensions/cordis -B build-cordis -DK_CORE_COMPILER=/path/to/k`).
cmake_minimum_required(VERSION 3.27)

if(CMAKE_SOURCE_DIR STREQUAL CMAKE_CURRENT_SOURCE_DIR)
    project(k_cordis C)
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
set(K_CORE_COMPILER "" CACHE FILEPATH "Pure-core k compiler executable for standalone Cordis builds")

set(CORDIS_SRC_DIR "${CMAKE_CURRENT_SOURCE_DIR}/src")
set(CORDIS_COMPILER_DIR "${CMAKE_CURRENT_SOURCE_DIR}/compiler")
set(CORDIS_TEST_DIR "${CMAKE_CURRENT_SOURCE_DIR}/test")
set(CORDIS_PKG_DIR "${CMAKE_CURRENT_SOURCE_DIR}/pkg")

function(cordis_c_string out value)
    string(REPLACE "\\" "\\\\" value "${value}")
    string(REPLACE "\"" "\\\"" value "${value}")
    set(${out} "\"${value}\"" PARENT_SCOPE)
endfunction()

# Locate the `k` compiler (integrated `k` target, -DK_CORE_COMPILER, or PATH/build dir).
set(_cordis_k_exe "")
set(_cordis_k_dep "")
if(TARGET k)
    set(_cordis_k_exe "$<TARGET_FILE:k>")
    set(_cordis_k_dep k)
elseif(K_CORE_COMPILER AND EXISTS "${K_CORE_COMPILER}")
    set(_cordis_k_exe "${K_CORE_COMPILER}")
else()
    find_program(_cordis_found_k NAMES k HINTS "${KLANG_ROOT}/build-release" "${KLANG_ROOT}/build")
    if(_cordis_found_k)
        set(_cordis_k_exe "${_cordis_found_k}")
    endif()
endif()
if(NOT _cordis_k_exe)
    message(FATAL_ERROR
        "Pure-K Cordis requires the `k` compiler. Build integrated (`-DK_ENABLE_CORDIS=ON`) "
        "or pass `-DK_CORE_COMPILER=/path/to/k`.")
endif()

set(_cordis_k_env "${CMAKE_COMMAND}" -E env "K_HOME=${CMAKE_BINARY_DIR}/k_cordis_home")
if(TARGET k)
    list(APPEND _cordis_k_env "K_TCCLIB=${CMAKE_BINARY_DIR}/tcclib")
endif()
if(K_ENABLE_COVERAGE)
    list(APPEND _cordis_k_env "K_INSTRUMENT_RUNTIME_DIR=${KLANG_ROOT}/src/runtime")
    if(WIN32)
        list(APPEND _cordis_k_env "K_CC=clang")
    endif()
endif()
set(_cordis_cc_args)
if(NOT WIN32 AND CMAKE_C_COMPILER)
    set(_cordis_cc_args --cc "${CMAKE_C_COMPILER}")
endif()
set(_cordis_cov_args)
if(K_ENABLE_COVERAGE)
    set(_cordis_cov_args --coverage)
endif()

function(cordis_add_k_exe target_name out_name source_file)
    set(_out "${CMAKE_CURRENT_BINARY_DIR}/${out_name}${CMAKE_EXECUTABLE_SUFFIX}")
    string(FIND "${source_file}" "${KLANG_ROOT}/" _in_root)
    if(_in_root EQUAL 0)
        set(_wd "${KLANG_ROOT}")
        file(RELATIVE_PATH _rel_src "${KLANG_ROOT}" "${source_file}")
        set(_rel_stdlib "stdlib")
    else()
        set(_wd "${CMAKE_CURRENT_BINARY_DIR}")
        file(RELATIVE_PATH _rel_src "${CMAKE_CURRENT_BINARY_DIR}" "${source_file}")
        file(RELATIVE_PATH _rel_stdlib "${CMAKE_CURRENT_BINARY_DIR}" "${KLANG_ROOT}/stdlib")
    endif()
    add_custom_command(
        OUTPUT "${_out}"
        COMMAND ${_cordis_k_env} "${_cordis_k_exe}" build --offline --stdlib "${_rel_stdlib}"
                ${_cordis_cc_args} ${_cordis_cov_args} -o "${_out}" "${_rel_src}"
        WORKING_DIRECTORY "${_wd}"
        DEPENDS ${_cordis_k_dep} "${source_file}" ${ARGN}
        COMMENT "Building pure-K ${out_name}"
        VERBATIM)
    add_custom_target(${target_name} ALL DEPENDS "${_out}")
    set(${target_name}_FILE "${_out}" PARENT_SCOPE)
endfunction()

function(cordis_add_k_lib target_name base_name source_file)
    if(WIN32)
        set(_lib_prefix "")
    else()
        set(_lib_prefix "${CMAKE_SHARED_LIBRARY_PREFIX}")
    endif()
    set(_out "${CMAKE_CURRENT_BINARY_DIR}/${_lib_prefix}${base_name}${CMAKE_SHARED_LIBRARY_SUFFIX}")
    string(FIND "${source_file}" "${KLANG_ROOT}/" _in_root)
    if(_in_root EQUAL 0)
        set(_wd "${KLANG_ROOT}")
        file(RELATIVE_PATH _rel_src "${KLANG_ROOT}" "${source_file}")
        set(_rel_stdlib "stdlib")
    else()
        set(_wd "${CMAKE_CURRENT_BINARY_DIR}")
        file(RELATIVE_PATH _rel_src "${CMAKE_CURRENT_BINARY_DIR}" "${source_file}")
        file(RELATIVE_PATH _rel_stdlib "${CMAKE_CURRENT_BINARY_DIR}" "${KLANG_ROOT}/stdlib")
    endif()
    add_custom_command(
        OUTPUT "${_out}"
        COMMAND ${_cordis_k_env} "${_cordis_k_exe}" build --offline --stdlib "${_rel_stdlib}"
                --shared ${_cordis_cc_args} ${_cordis_cov_args} -o "${_out}" "${_rel_src}"
        WORKING_DIRECTORY "${_wd}"
        DEPENDS ${_cordis_k_dep} "${source_file}" ${ARGN}
        COMMENT "Building pure-K ${base_name}"
        VERBATIM)
    add_custom_target(${target_name} ALL DEPENDS "${_out}")
    set(${target_name}_FILE "${_out}" PARENT_SCOPE)
endfunction()

set(_cordis_graph_deps "${CORDIS_PKG_DIR}/cordis_graph.k")
set(_cordis_service_deps "${CORDIS_PKG_DIR}/cordis_service.k" "${CORDIS_PKG_DIR}/cordis_graph.k")
set(_cordis_tcp_deps "${CORDIS_PKG_DIR}/cordis_tcp.k" ${_cordis_service_deps})
set(_cordis_host_deps
    "${CORDIS_PKG_DIR}/cordis_host_pkg.k"
    "${CORDIS_PKG_DIR}/cordis_gateway_net.k"
    "${CORDIS_PKG_DIR}/cordis_memory_budget.k"
    ${_cordis_tcp_deps})
set(_cordis_guest_deps "${CORDIS_PKG_DIR}/cordis_guest.k" ${_cordis_service_deps})

# ---- Optional pure-K attachment to the `k` compiler via K_COMPILER_EXT_LIB ----
if(TARGET k)
    set(K_CORDIS_PKG_PATH "${CORDIS_PKG_DIR}" CACHE PATH "Cordis K module directory")
    cordis_add_k_lib(k_cordis_compiler_ext k_cordis_ext "${CORDIS_COMPILER_DIR}/cordis_compiler_ext.k"
        ${_cordis_service_deps})
    set(_k_cordis_ext_lib "${k_cordis_compiler_ext_FILE}")
    file(RELATIVE_PATH _k_cordis_ext_rel "${CMAKE_BINARY_DIR}" "${_k_cordis_ext_lib}")
    cordis_c_string(k_cordis_pkg_path "${K_CORDIS_PKG_PATH}")
    cordis_c_string(k_cordis_ext_lib_str "${_k_cordis_ext_rel}")
    target_compile_definitions(k PRIVATE
        K_COMPILER_EXT_LIB=${k_cordis_ext_lib_str}
        K_COMPILER_EXT_SYM="k_cordis_ext_dispatch"
        K_COMPILER_EXT_PKG_DIR=${k_cordis_pkg_path})
    target_link_libraries(k PRIVATE ${CMAKE_DL_LIBS})
    install(PROGRAMS "${_k_cordis_ext_lib}" DESTINATION lib COMPONENT cordis EXCLUDE_FROM_ALL)
    # Build libk_cordis_ext before any other pure-K target runs `k`, avoiding parallel dlopen races.
    list(APPEND _cordis_k_dep k_cordis_compiler_ext)
endif()

# ---- Standalone pure-K `k-cordis` CLI tool ----
cordis_add_k_exe(k_cordis_cli_build k-cordis "${CORDIS_SRC_DIR}/cordis_cli.k" ${_cordis_graph_deps})
set(_k_cordis_exe "${k_cordis_cli_build_FILE}")
install(PROGRAMS "${_k_cordis_exe}" DESTINATION bin COMPONENT cordis EXCLUDE_FROM_ALL)
install(FILES
    "${CORDIS_SRC_DIR}/application.h"
    "${CORDIS_SRC_DIR}/diagnostics.h"
    "${CORDIS_SRC_DIR}/gateway_net.h"
    "${CORDIS_SRC_DIR}/inference.h"
    "${CORDIS_SRC_DIR}/tcp_policy.h"
    "${CORDIS_SRC_DIR}/tcp_read.h"
    "${CORDIS_SRC_DIR}/tcp_stream.h"
    DESTINATION include/cordis COMPONENT cordis EXCLUDE_FROM_ALL)
install(FILES
    "${CORDIS_PKG_DIR}/cordis.k"
    "${CORDIS_PKG_DIR}/cordis_cli.k"
    "${CORDIS_PKG_DIR}/cordis_graph.k"
    "${CORDIS_PKG_DIR}/cordis_service.k"
    "${CORDIS_PKG_DIR}/cordis_tcp.k"
    "${CORDIS_PKG_DIR}/cordis_memory_budget.k"
    "${CORDIS_PKG_DIR}/cordis_gateway_net.k"
    "${CORDIS_PKG_DIR}/cordis_host_pkg.k"
    DESTINATION extensions/cordis/pkg COMPONENT cordis EXCLUDE_FROM_ALL)
install(DIRECTORY "${CORDIS_PKG_DIR}/cli"
    DESTINATION extensions/cordis/pkg COMPONENT cordis EXCLUDE_FROM_ALL
    FILES_MATCHING PATTERN "*.k")
install(FILES "${CMAKE_CURRENT_SOURCE_DIR}/examples/cli_demo.k"
    DESTINATION extensions/cordis/examples COMPONENT cordis EXCLUDE_FROM_ALL)

# ---- Optional pure-K Cordis source-transform driver ----
if(K_BUILD_CORDIS_SOURCE OR K_BUILD_CORDIS_TESTS)
    cordis_add_k_exe(k_cordis_source_build k-cordis-source "${CORDIS_SRC_DIR}/source_driver.k"
        ${_cordis_service_deps})
    set(_k_cordis_source_exe "${k_cordis_source_build_FILE}")
    if(K_BUILD_CORDIS_SOURCE)
        install(PROGRAMS "${_k_cordis_source_exe}" DESTINATION bin COMPONENT cordis-source EXCLUDE_FROM_ALL)
        install(FILES "${CORDIS_SRC_DIR}/source_transform.h" "${CORDIS_SRC_DIR}/diagnostics.h"
                DESTINATION include/cordis COMPONENT cordis-source EXCLUDE_FROM_ALL)
    endif()
endif()

# ---- Optional pure-K CPython guest adapter ----
if(K_BUILD_CORDIS_PYTHON)
    find_package(Python3 3.12 REQUIRED COMPONENTS Interpreter Development.Embed)
    find_file(K_PY_INITCONFIG_H NAMES cpython/initconfig.h
        PATHS ${Python3_INCLUDE_DIRS} NO_DEFAULT_PATH REQUIRED)
    if(WIN32)
        get_filename_component(_py_exe_dir "${Python3_EXECUTABLE}" DIRECTORY)
        set(_py_dll_name "python${Python3_VERSION_MAJOR}${Python3_VERSION_MINOR}.dll")
        find_file(_k_py_runtime_lib NAMES "${_py_dll_name}"
            PATHS ${Python3_RUNTIME_LIBRARY_DIRS} "${_py_exe_dir}" NO_DEFAULT_PATH)
        if(NOT _k_py_runtime_lib)
            set(_k_py_runtime_lib "${_py_dll_name}")
        endif()
    else()
        list(GET Python3_LIBRARIES 0 _k_py_runtime_lib)
    endif()
    file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/generated/cordis-py")
    foreach(part IN ITEMS transform runtime)
        set(_gen_k "${CMAKE_CURRENT_BINARY_DIR}/generated/cordis-py/py_${part}_entry.k")
        add_custom_command(
            OUTPUT "${_gen_k}"
            COMMAND ${_cordis_k_env} "${_cordis_k_exe}" run --offline --stdlib stdlib
                    extensions/cordis/src/gen_py_abi.k --
                    "${part}" "${K_PY_INITCONFIG_H}" "${_k_py_runtime_lib}" "${Python3_EXECUTABLE}"
                    "${_gen_k}" "${CORDIS_PKG_DIR}" "${CORDIS_SRC_DIR}"
            WORKING_DIRECTORY "${KLANG_ROOT}"
            DEPENDS ${_cordis_k_dep} "${CORDIS_SRC_DIR}/gen_py_abi.k" "${K_PY_INITCONFIG_H}"
            COMMENT "Generating pure-K CPython ABI entry for python_${part}"
            VERBATIM)
        cordis_add_k_lib(k_cordis_python_${part} k_cordis_python_${part} "${_gen_k}"
            "${CORDIS_SRC_DIR}/python_${part}.k" "${CORDIS_PKG_DIR}/cordis_python.k" ${_cordis_guest_deps})
    endforeach()
    install(PROGRAMS "${k_cordis_python_transform_FILE}" "${k_cordis_python_runtime_FILE}"
            DESTINATION lib/cordis COMPONENT cordis-python EXCLUDE_FROM_ALL)
endif()

# ---- Optional pure-K TypeScript + QuickJS guest adapter ----
if(K_BUILD_CORDIS_TYPESCRIPT)
    include("${CMAKE_CURRENT_SOURCE_DIR}/cmake/cordis_typescript.cmake")
endif()

# ---- Optional pure-K ONNX Runtime CPU inference provider ----
if(K_ONNXRUNTIME_ROOT)
    find_path(K_ORT_INCLUDE onnxruntime_c_api.h
        PATHS "${K_ONNXRUNTIME_ROOT}" PATH_SUFFIXES include include/onnxruntime
        NO_DEFAULT_PATH NO_CACHE REQUIRED)
    set(_gen_ort_dir "${CMAKE_CURRENT_BINARY_DIR}/generated/cordis-ort")
    file(MAKE_DIRECTORY "${_gen_ort_dir}")
    set(_gen_ort_k "${_gen_ort_dir}/onnx_entry.k")
    file(RELATIVE_PATH _ort_rel_pkg "${_gen_ort_dir}" "${CORDIS_PKG_DIR}")
    file(RELATIVE_PATH _ort_rel_src "${_gen_ort_dir}" "${CORDIS_SRC_DIR}")
    add_custom_command(
        OUTPUT "${_gen_ort_k}"
        COMMAND ${_cordis_k_env} "${_cordis_k_exe}" run --offline --stdlib stdlib
                extensions/cordis/src/gen_ort_offsets.k --
                "${K_ORT_INCLUDE}/onnxruntime_c_api.h" "${_gen_ort_k}" "${_ort_rel_pkg}" "${_ort_rel_src}"
        WORKING_DIRECTORY "${KLANG_ROOT}"
        DEPENDS ${_cordis_k_dep} "${CORDIS_SRC_DIR}/gen_ort_offsets.k" "${K_ORT_INCLUDE}/onnxruntime_c_api.h"
        COMMENT "Generating pure-K ONNX Runtime C-API offset entry"
        VERBATIM)
    cordis_add_k_lib(k_cordis_onnx k_cordis_onnx "${_gen_ort_k}"
        "${CORDIS_SRC_DIR}/onnx_inference.k" ${_cordis_service_deps})
endif()

# ---- Optional pure-K Cordis application host ----
if(K_BUILD_CORDIS_HOST OR K_BUILD_CORDIS_TESTS)
    cordis_add_k_lib(k_cordis_application k_cordis_application "${CORDIS_SRC_DIR}/application.k"
        ${_cordis_host_deps})
endif()

# ---- Optional pure-K TCP receive & stream providers ----
if(K_BUILD_TCP_READ_PROVIDER OR K_BUILD_CORDIS_TESTS)
    cordis_add_k_lib(k_cordis_tcp_read k_cordis_tcp_read "${CORDIS_SRC_DIR}/tcp_read.k"
        ${_cordis_tcp_deps})
endif()

# ---- Optional pure-K Linux cgroup v2 gateway supervisor ----
if(CMAKE_SYSTEM_NAME STREQUAL "Linux" AND K_BUILD_CORDIS_HOST AND
   K_BUILD_TCP_READ_PROVIDER AND K_ONNXRUNTIME_ROOT)
    cordis_add_k_exe(k_inference_supervisor_build k-inference-supervisor
        "${CORDIS_SRC_DIR}/gateway_supervisor.k")
    install(PROGRAMS "${k_inference_supervisor_build_FILE}" DESTINATION . COMPONENT cloud EXCLUDE_FROM_ALL)
    install(PROGRAMS "${k_cordis_application_FILE}" "${k_cordis_tcp_read_FILE}" "${k_cordis_onnx_FILE}"
            DESTINATION lib COMPONENT cloud EXCLUDE_FROM_ALL)
    if(TARGET k)
        install(PROGRAMS "${_k_cordis_ext_lib}" DESTINATION lib COMPONENT cloud EXCLUDE_FROM_ALL)
    endif()
    install(FILES "${K_ONNXRUNTIME_ROOT}/lib/libonnxruntime.so"
                  "${K_ONNXRUNTIME_ROOT}/lib/libonnxruntime_providers_shared.so"
            DESTINATION lib COMPONENT cloud EXCLUDE_FROM_ALL)
    install(FILES "${K_ONNXRUNTIME_ROOT}/LICENSE" "${K_ONNXRUNTIME_ROOT}/ThirdPartyNotices.txt"
            DESTINATION licenses/onnxruntime COMPONENT cloud EXCLUDE_FROM_ALL)
endif()

# ---- Pure-K Cordis test suite (completely separate from core K tests) ----
if(K_BUILD_CORDIS_TESTS)
    enable_testing()

    foreach(provider IN ITEMS a b failed incompatible)
        cordis_add_k_lib(k_cordis_test_${provider} k_cordis_test_${provider}
            "${CORDIS_TEST_DIR}/cordis/diagnostics_${provider}.k"
            "${CORDIS_TEST_DIR}/cordis/diagnostics_impl.k")
    endforeach()

    foreach(provider IN ITEMS shared failed incompatible)
        cordis_add_k_lib(k_cordis_value_${provider} k_cordis_value_${provider}
            "${CORDIS_TEST_DIR}/cordis/value_${provider}.k"
            "${CORDIS_TEST_DIR}/cordis/value_impl.k")
    endforeach()

    cordis_add_k_exe(k_cordis_host_test_build k_cordis_host_test
        "${CORDIS_TEST_DIR}/cordis/host_test.k"
        "${CORDIS_TEST_DIR}/cordis/value_impl.k" ${_cordis_service_deps})
    add_dependencies(k_cordis_host_test_build
        k_cordis_value_shared k_cordis_value_failed k_cordis_value_incompatible k_cordis_test_a)
    add_test(NAME cordis_static_host COMMAND "${CMAKE_COMMAND}" -E env
        "K_CORDIS_TEST_LOG=${CMAKE_CURRENT_BINARY_DIR}/cordis-static-events.log"
        "${k_cordis_host_test_build_FILE}")
    add_test(NAME cordis_native_host COMMAND "${CMAKE_COMMAND}" -E env
        "K_CORDIS_TEST_LOG=${CMAKE_CURRENT_BINARY_DIR}/cordis-native-events.log"
        "${k_cordis_host_test_build_FILE}"
        "${k_cordis_value_shared_FILE}" "${k_cordis_value_failed_FILE}"
        "${k_cordis_value_incompatible_FILE}" "${k_cordis_test_a_FILE}")

    add_test(NAME cordis_graph_k COMMAND "${_cordis_k_exe}" run --offline "${CORDIS_TEST_DIR}/cordis_graph_test.k")
    set_tests_properties(cordis_graph_k PROPERTIES TIMEOUT 60)

    find_package(Python3 COMPONENTS Interpreter)
    if(Python3_Interpreter_FOUND)
        set(_cordis_cli_k_arg "")
        if(TARGET k)
            set(_cordis_cli_k_arg "$<TARGET_FILE:k>")
        endif()
        add_test(NAME cordis_cli_resolve COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_cli.py"
            "${_k_cordis_exe}" "${k_cordis_test_a_FILE}" "${k_cordis_test_b_FILE}"
            ${_cordis_cli_k_arg})
        set_tests_properties(cordis_cli_resolve PROPERTIES TIMEOUT 60)

        if(TARGET k_cordis_application)
            cordis_add_k_lib(k_cordis_mock_inference k_cordis_mock_inference
                "${CORDIS_TEST_DIR}/cordis/mock_inference.k" ${_cordis_service_deps})
            cordis_add_k_exe(k_cordis_unit_test_build k_cordis_unit_test
                "${CORDIS_TEST_DIR}/cordis_unit_test.k" ${_cordis_host_deps})
            set(_unit_deps k_cordis_application k_cordis_mock_inference
                k_cordis_test_a k_cordis_test_failed k_cordis_test_incompatible)
            set(_unit_args "${k_cordis_application_FILE}" "${k_cordis_mock_inference_FILE}"
                           "${k_cordis_test_a_FILE}" "${k_cordis_test_failed_FILE}"
                           "${k_cordis_test_incompatible_FILE}")
            if(TARGET k_cordis_tcp_read)
                list(APPEND _unit_deps k_cordis_tcp_read)
                list(APPEND _unit_args "${k_cordis_tcp_read_FILE}")
            else()
                list(APPEND _unit_args "")
            endif()
            if(TARGET k_cordis_python_runtime)
                list(APPEND _unit_deps k_cordis_python_runtime)
                list(APPEND _unit_args "${k_cordis_python_runtime_FILE}")
            else()
                list(APPEND _unit_args "")
            endif()
            if(TARGET k_cordis_typescript_runtime)
                list(APPEND _unit_deps k_cordis_typescript_runtime k_cordis_typescript_project k_cordis_typescript_frontend)
                list(APPEND _unit_args "${k_cordis_typescript_runtime_FILE}"
                                       "${k_cordis_typescript_project_FILE}"
                                       "${k_cordis_typescript_frontend_FILE}")
            else()
                list(APPEND _unit_args "" "" "")
            endif()
            add_dependencies(k_cordis_unit_test_build ${_unit_deps})
            add_test(NAME cordis_unit_test COMMAND "${k_cordis_unit_test_build_FILE}" ${_unit_args})
            set_tests_properties(cordis_unit_test PROPERTIES TIMEOUT 60)
        endif()

        if(TARGET k_cordis_typescript_transform)
            add_test(NAME cordis_typescript_project COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_typescript_project.py"
                "${_k_cordis_ts_exe}" "${_k_cordis_exe}"
                "${k_cordis_typescript_frontend_FILE}" "${k_cordis_typescript_project_FILE}"
                "${K_CORDIS_TYPESCRIPT_COMPILER}")
            set_tests_properties(cordis_typescript_project PROPERTIES TIMEOUT 420)
        endif()

        add_test(NAME cordis_cli_framework COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_cli_framework.py" "${_cordis_k_exe}"
            "${CMAKE_CURRENT_SOURCE_DIR}/examples/cli_demo.k" "${CORDIS_STANDALONE}")
        set_tests_properties(cordis_cli_framework PROPERTIES TIMEOUT 120)

        cordis_add_k_lib(k_cordis_source_fixture_build k_cordis_source_fixture
            "${CORDIS_TEST_DIR}/cordis/source_transform.k")
        add_test(NAME cordis_source_transform COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_source.py"
            "${_k_cordis_source_exe}" "${_cordis_k_exe}" "${k_cordis_source_fixture_build_FILE}"
            "${k_cordis_test_incompatible_FILE}" "${_k_cordis_exe}")
        set_tests_properties(cordis_source_transform PROPERTIES TIMEOUT 420)

        if(TARGET k_cordis_python_transform)
            add_test(NAME cordis_python_guest COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_python.py"
                "${_k_cordis_source_exe}" "${_cordis_k_exe}"
                "${k_cordis_python_transform_FILE}" "${k_cordis_python_runtime_FILE}"
                "${_k_cordis_exe}")
            set_tests_properties(cordis_python_guest PROPERTIES TIMEOUT 120)
        endif()

        if(TARGET k_cordis_typescript_transform)
            add_test(NAME cordis_typescript_guest COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_typescript.py"
                "${_k_cordis_source_exe}" "${_cordis_k_exe}"
                "${k_cordis_typescript_transform_FILE}" "${k_cordis_typescript_runtime_FILE}"
                "${K_CORDIS_TYPESCRIPT_COMPILER}" "${_k_cordis_exe}")
            set_tests_properties(cordis_typescript_guest PROPERTIES TIMEOUT 180)
        endif()

        cordis_add_k_lib(k_cordis_tcp_fixture k_cordis_tcp_fixture
            "${CORDIS_TEST_DIR}/cordis/tcp_read_fixture.k" ${_cordis_tcp_deps})

        foreach(provider IN ITEMS a b)
            cordis_add_k_lib(k_cordis_app_policy_${provider} k_cordis_app_policy_${provider}
                "${CORDIS_TEST_DIR}/cordis/tcp_application_policy_${provider}.k"
                "${CORDIS_TEST_DIR}/cordis/tcp_application_policy_impl.k")
            cordis_add_k_lib(k_cordis_app_stream_${provider} k_cordis_app_stream_${provider}
                "${CORDIS_TEST_DIR}/cordis/tcp_application_provider_${provider}.k"
                "${CORDIS_TEST_DIR}/cordis/tcp_application_provider_impl.k" ${_cordis_tcp_deps})
        endforeach()

        add_test(NAME cordis_pure_core_interop COMMAND "${Python3_EXECUTABLE}"
            "${CORDIS_TEST_DIR}/cordis_pure_core_interop.py"
            "${_cordis_k_exe}" "${_k_cordis_exe}" "${CORDIS_PKG_DIR}"
            "${k_cordis_application_FILE}" "${k_cordis_app_stream_a_FILE}"
            "${k_cordis_app_policy_a_FILE}")
        set_tests_properties(cordis_pure_core_interop PROPERTIES TIMEOUT 120)
    endif()

    # Compiler-integrated Cordis tests (require `k` built in the same CMake tree).
    if(TARGET k)
        cordis_add_k_exe(k_cordis_lsp_test_build k_cordis_lsp_test
            "${CORDIS_COMPILER_DIR}/cordis_lsp_test.k" ${_cordis_graph_deps})
        add_dependencies(k_cordis_lsp_test_build
            k_cordis_compiler_ext k_cordis_test_a k_cordis_test_b k_cordis_test_failed k_cordis_test_incompatible)
        add_test(NAME lsp_cordis_diagnostics COMMAND "${CMAKE_COMMAND}" -E env
            "K_CORDIS_TEST_LOG=${CMAKE_CURRENT_BINARY_DIR}/cordis-test-events.log"
            "${k_cordis_lsp_test_build_FILE}"
            "${_k_cordis_ext_lib}" "${CMAKE_CURRENT_BINARY_DIR}"
            "${k_cordis_test_a_FILE}" "${k_cordis_test_b_FILE}"
            "${k_cordis_test_failed_FILE}" "${k_cordis_test_incompatible_FILE}")

        if(Python3_Interpreter_FOUND)
            cordis_add_k_lib(k_cordis_app_stream_twin k_cordis_app_stream_twin
                "${CORDIS_TEST_DIR}/cordis/tcp_application_twin.k"
                "${CORDIS_TEST_DIR}/cordis/tcp_application_provider_impl.k" ${_cordis_tcp_deps})

            add_test(NAME cordis_application_stream COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_application.py"
                "$<TARGET_FILE:k>" "${k_cordis_application_FILE}" "${k_cordis_tcp_fixture_FILE}"
                "${k_cordis_app_stream_a_FILE}" "${k_cordis_app_stream_b_FILE}"
                "${k_cordis_app_policy_a_FILE}" "${k_cordis_app_policy_b_FILE}"
                "${k_cordis_test_incompatible_FILE}" "${k_cordis_app_stream_twin_FILE}"
                "${_k_cordis_exe}")
            set_tests_properties(cordis_application_stream PROPERTIES TIMEOUT 180)

            if(TARGET k_cordis_onnx)
                find_file(K_ORT_TEST_LIBRARY NAMES "${CMAKE_SHARED_LIBRARY_PREFIX}onnxruntime${CMAKE_SHARED_LIBRARY_SUFFIX}"
                    PATHS "${K_ONNXRUNTIME_ROOT}" PATH_SUFFIXES lib bin NO_DEFAULT_PATH NO_CACHE REQUIRED)
                if(K_ORT_TEST_LIBRARY)
                    add_test(NAME cordis_onnx_inference COMMAND "${Python3_EXECUTABLE}"
                        "${CORDIS_TEST_DIR}/cordis_inference.py"
                        "$<TARGET_FILE:k>" "${k_cordis_application_FILE}"
                        "${k_cordis_onnx_FILE}" "${K_ORT_TEST_LIBRARY}"
                        "${k_cordis_tcp_read_FILE}" "${k_cordis_tcp_fixture_FILE}"
                        "${_k_cordis_exe}")
                    set_tests_properties(cordis_onnx_inference PROPERTIES TIMEOUT 180)
                    cordis_add_k_lib(k_cordis_test_gateway_slow k_cordis_test_gateway_slow
                        "${CORDIS_TEST_DIR}/cordis/gateway_slow_provider.k" ${_cordis_service_deps})
                    add_test(NAME cordis_inference_gateway COMMAND "${Python3_EXECUTABLE}"
                        "${CORDIS_TEST_DIR}/cordis_gateway.py"
                        "$<TARGET_FILE:k>" "${k_cordis_application_FILE}" "${k_cordis_onnx_FILE}"
                        "${K_ORT_TEST_LIBRARY}" "${k_cordis_test_gateway_slow_FILE}"
                        "${_k_cordis_exe}")
                    set_tests_properties(cordis_inference_gateway PROPERTIES TIMEOUT 180)
                endif()
            endif()

            add_test(NAME cordis_tcp_receive COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_tcp.py"
                "$<TARGET_FILE:k>" "${k_cordis_tcp_read_FILE}" "${k_cordis_tcp_fixture_FILE}"
                "${CMAKE_CURRENT_BINARY_DIR}")
            add_test(NAME cordis_tcp_stream COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_tcp.py"
                "$<TARGET_FILE:k>" "${k_cordis_tcp_read_FILE}" "${k_cordis_tcp_fixture_FILE}"
                "${CMAKE_CURRENT_BINARY_DIR}" stream)
            set_tests_properties(cordis_tcp_receive cordis_tcp_stream PROPERTIES TIMEOUT 120)

            add_test(NAME lsp_cordis_protocol COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_protocol.py"
                "$<TARGET_FILE:k>" "${k_cordis_test_a_FILE}" "${k_cordis_test_b_FILE}")
            set_tests_properties(lsp_cordis_protocol PROPERTIES TIMEOUT 120)

            add_test(NAME cordis_locked_build COMMAND "${Python3_EXECUTABLE}"
                "${CORDIS_TEST_DIR}/cordis_build.py"
                "$<TARGET_FILE:k>" "${k_cordis_test_a_FILE}" "${k_cordis_test_b_FILE}"
                "${k_cordis_test_incompatible_FILE}" "${k_cordis_test_failed_FILE}")
            set_tests_properties(cordis_locked_build PROPERTIES TIMEOUT 180)
        endif()
    endif()
endif()
