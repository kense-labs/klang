include(FetchContent)

FetchContent_Declare(k_quickjs
    URL https://bellard.org/quickjs/quickjs-2026-06-04.tar.xz
    URL_HASH SHA256=b376e839b322978313d929fd20663b11ba58b75df5a46c126dd19ea2fa70ad2a)
FetchContent_Declare(k_typescript
    URL https://registry.npmjs.org/typescript/-/typescript-5.9.3.tgz
    URL_HASH SHA256=10e108c9cf7d5f2879053dff18515fb405abf2ccef63eaaf017d9c571687a1d3)
FetchContent_MakeAvailable(k_quickjs k_typescript)

# Upstream 3rd-party QuickJS C engine built as a shared library so the pure-K
# Cordis TypeScript providers load it dynamically via stdlib/ffi (zero C++).
add_library(k_cordis_quickjs SHARED
    "${k_quickjs_SOURCE_DIR}/quickjs.c"
    "${k_quickjs_SOURCE_DIR}/dtoa.c"
    "${k_quickjs_SOURCE_DIR}/libregexp.c"
    "${k_quickjs_SOURCE_DIR}/libunicode.c"
    "${k_quickjs_SOURCE_DIR}/cutils.c")
set_target_properties(k_cordis_quickjs PROPERTIES
    C_STANDARD 11
    C_EXTENSIONS ON
    POSITION_INDEPENDENT_CODE ON
    WINDOWS_EXPORT_ALL_SYMBOLS ON)
target_compile_definitions(k_cordis_quickjs PRIVATE _GNU_SOURCE CONFIG_VERSION="2026-06-04")
target_link_libraries(k_cordis_quickjs PRIVATE Threads::Threads)
if(UNIX)
    target_link_libraries(k_cordis_quickjs PRIVATE m)
endif()

file(MAKE_DIRECTORY "${CMAKE_CURRENT_BINARY_DIR}/generated/cordis-ts")
set(_qjs_pkg_deps
    "${CORDIS_PKG_DIR}/cordis_qjs.k"
    "${CORDIS_PKG_DIR}/cordis_guest.k"
    "${CORDIS_PKG_DIR}/cordis_service.k"
    "${CORDIS_PKG_DIR}/cordis_graph.k")

foreach(part IN ITEMS transform runtime frontend project)
    set(_gen_k "${CMAKE_CURRENT_BINARY_DIR}/generated/cordis-ts/ts_${part}_entry.k")
    add_custom_command(
        OUTPUT "${_gen_k}"
        COMMAND ${_cordis_k_env} "${_cordis_k_exe}" run --offline --stdlib stdlib
                extensions/cordis/src/gen_qjs_abi.k --
                "${part}" "$<TARGET_FILE:k_cordis_quickjs>" "${k_quickjs_SOURCE_DIR}/LICENSE"
                "${_gen_k}" "${CORDIS_PKG_DIR}" "${CORDIS_SRC_DIR}"
        WORKING_DIRECTORY "${KLANG_ROOT}"
        DEPENDS ${_cordis_k_dep} k_cordis_quickjs "${CORDIS_SRC_DIR}/gen_qjs_abi.k" "${k_quickjs_SOURCE_DIR}/LICENSE"
        COMMENT "Generating pure-K QuickJS ABI entry for typescript_${part}"
        VERBATIM)
    cordis_add_k_lib(k_cordis_typescript_${part} k_cordis_typescript_${part} "${_gen_k}"
        "${CORDIS_SRC_DIR}/typescript_${part}.k" ${_qjs_pkg_deps} k_cordis_quickjs)
endforeach()

cordis_add_k_exe(k_cordis_ts_build k-cordis-ts "${CORDIS_SRC_DIR}/typescript_driver.k" ${_qjs_pkg_deps})
set(_k_cordis_ts_exe "${k_cordis_ts_build_FILE}")

add_custom_target(cordis-typescript DEPENDS
    k_cordis_quickjs
    k_cordis_ts_build
    k_cordis_typescript_frontend
    k_cordis_typescript_project
    k_cordis_typescript_transform
    k_cordis_typescript_runtime)

set(K_CORDIS_TYPESCRIPT_COMPILER "${k_typescript_SOURCE_DIR}/lib/typescript.js")
install(TARGETS k_cordis_quickjs
        LIBRARY DESTINATION lib/cordis COMPONENT cordis-typescript EXCLUDE_FROM_ALL
        RUNTIME DESTINATION lib/cordis COMPONENT cordis-typescript EXCLUDE_FROM_ALL)
install(PROGRAMS
        "${k_cordis_typescript_transform_FILE}"
        "${k_cordis_typescript_runtime_FILE}"
        "${k_cordis_typescript_frontend_FILE}"
        "${k_cordis_typescript_project_FILE}"
        DESTINATION lib/cordis COMPONENT cordis-typescript EXCLUDE_FROM_ALL)
install(PROGRAMS "${_k_cordis_ts_exe}" DESTINATION bin COMPONENT cordis-typescript EXCLUDE_FROM_ALL)
install(FILES "${CORDIS_SRC_DIR}/typescript_project.h" "${CORDIS_SRC_DIR}/diagnostics.h"
        DESTINATION include/cordis COMPONENT cordis-typescript EXCLUDE_FROM_ALL)
install(FILES "${K_CORDIS_TYPESCRIPT_COMPILER}" "${k_typescript_SOURCE_DIR}/LICENSE.txt"
              "${k_typescript_SOURCE_DIR}/ThirdPartyNoticeText.txt"
        DESTINATION share/cordis/typescript COMPONENT cordis-typescript EXCLUDE_FROM_ALL)
install(FILES "${k_quickjs_SOURCE_DIR}/LICENSE"
        DESTINATION share/cordis/quickjs COMPONENT cordis-typescript EXCLUDE_FROM_ALL)
