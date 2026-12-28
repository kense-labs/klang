cmake_minimum_required(VERSION 3.27)
project(klang C)

# One C runtime for the compiler, TinyCC, SDL and the gfx library, and the
# one `cl game.c` links by default, so a program can link the same archives.
# The non-debug variant even in Debug builds: a /MTd archive does not link
# cleanly into a plain /MT program.
set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded")

# Visual Studio 18 (MSVC 19.52) /RTC1 intermittently false-positives on
# address-never-taken struct locals inside the huge 13k-line generated functions
# of k_selfhost.c (which have zero C stack arrays and pass Linux Clang ASan+UBSan).
# Strip /RTC1 from the global Debug flags and re-enable it explicitly on hand-written
# C targets so k_stage0_selfhost and k_selfhost compile cleanly without false aborts.
if(MSVC AND NOT CMAKE_C_COMPILER_ID MATCHES "Clang")
    string(REGEX REPLACE "/RTC[1csu]+" "" CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG}")
endif()

# Pure-C11 + pure-K compiler executable (`k`): zero C++ sources, zero C++ stdlib.
add_executable(k
    src/k_main.c
    src/k_host.c
    src/k_host.h
    src/version.c
    src/runtime/runtime.h
    src/runtime/runtime_impl.h
    src/runtime/runtime_threads.h
    src/runtime/runtime_tasks.h
    src/runtime/runtime_ext.h
    src/runtime/runtime_os.h
    src/runtime/klang.h
)
target_compile_definitions(k PRIVATE K_PURE_C_HOST=1)

# Keep argv, CRT file access, filesystem paths and Win32's narrow APIs in
# the same encoding as K strings. Windows 10 1903+ applies this before
# the C runtime constructs argv; setlocale() in main would be too late.
if(MSVC)
    target_sources(k PRIVATE src/klang.manifest)
elseif(WIN32)
    enable_language(RC)
    target_sources(k PRIVATE src/klang.rc)
    set_property(SOURCE src/klang.rc APPEND PROPERTY OBJECT_DEPENDS
                 "${CMAKE_CURRENT_SOURCE_DIR}/src/klang.manifest")
endif()

# The compiler's version (src/version.cpp): K_VERSION where given, as a
# release gives its tag, else `git describe` of this tree at each build.
set(K_VERSION "" CACHE STRING "The compiler's version; empty for git describe")
set(k_version_h "${CMAKE_CURRENT_BINARY_DIR}/version/k_version.h")
add_custom_target(k_version
    COMMAND "${CMAKE_COMMAND}" "-DSRC=${CMAKE_CURRENT_SOURCE_DIR}" "-DOUT=${k_version_h}"
            "-DVERSION=${K_VERSION}" -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/version.cmake"
    BYPRODUCTS "${k_version_h}")
add_dependencies(k k_version)
target_include_directories(k PRIVATE "${CMAKE_CURRENT_BINARY_DIR}/version")

# The compile runs on a thread of its own, with a larger stack (main.cpp).
find_package(Threads REQUIRED)
target_link_libraries(k PRIVATE Threads::Threads ${CMAKE_DL_LIBS})
# The library the process runner (process.cpp) is built on.
target_include_directories(k PRIVATE third_party/subprocess)

# A program run in-process runs on the main thread (main.cpp), whose stack the
# executable sets: 64 MB reserved, as for the compile thread, where Windows
# would give it 1 MB and macOS 8 MB. Only what a program's depth reaches is
# committed. On Windows this is also the reserve of every thread started
# without a size of its own (SDL's, a GPU driver's). A Linux main thread's
# stack comes from the RLIMIT_STACK the process starts with (`ulimit -s`,
# commonly 8 MB), which no link option sets.
set(k_main_stack 67108864)
function(k_large_main_stack target)
    if(MSVC)
        target_link_options(${target} PRIVATE "/STACK:${k_main_stack}")
    elseif(MINGW)
        # Statically link the C runtime to avoid shipping libgcc and libwinpthread DLLs.
        target_link_options(${target} PRIVATE "LINKER:--stack,${k_main_stack}"
                            -static -static-libgcc)
    elseif(APPLE)
        math(EXPR k_main_stack_hex "${k_main_stack}" OUTPUT_FORMAT HEXADECIMAL)
        target_link_options(${target} PRIVATE "LINKER:-stack_size,${k_main_stack_hex}")
    endif()
endfunction()
option(K_ENABLE_COVERAGE "Enable Clang source-based coverage instrumentation for owned sources" OFF)
function(k_enable_coverage target)
    if(NOT K_ENABLE_COVERAGE)
        return()
    endif()
    if(CMAKE_CXX_COMPILER_ID MATCHES "Clang" OR CMAKE_C_COMPILER_ID MATCHES "Clang")
        target_compile_options(${target} PRIVATE -fprofile-instr-generate -fcoverage-mapping)
        target_compile_definitions(${target} PRIVATE K_COVERAGE_BUILD=1)
        get_target_property(_t_type ${target} TYPE)
        if(NOT _t_type STREQUAL "STATIC_LIBRARY" AND NOT _t_type STREQUAL "OBJECT_LIBRARY")
            if(WIN32 AND MSVC)
                # Under clang-cl + Ninja, CMake invokes lld-link/link.exe directly, so
                # link clang_rt.profile explicitly and disable /INCREMENTAL (whose
                # .lprfn$M section padding corrupts .profraw symbol tables).
                if(NOT DEFINED K_CLANG_PROFILE_LIB)
                    execute_process(
                        COMMAND "${CMAKE_C_COMPILER}" --print-resource-dir
                        OUTPUT_VARIABLE _k_res_dir
                        OUTPUT_STRIP_TRAILING_WHITESPACE
                    )
                    if(CMAKE_SYSTEM_PROCESSOR MATCHES "ARM64|aarch64")
                        set(_k_prof_arch "aarch64")
                    else()
                        set(_k_prof_arch "x86_64")
                    endif()
                    set(_k_prof_cand "${_k_res_dir}/lib/windows/clang_rt.profile-${_k_prof_arch}.lib")
                    if(EXISTS "${_k_prof_cand}")
                        set(K_CLANG_PROFILE_LIB "${_k_prof_cand}" CACHE FILEPATH "Clang profile runtime library")
                    else()
                        set(K_CLANG_PROFILE_LIB "" CACHE FILEPATH "Clang profile runtime library")
                    endif()
                endif()
                if(K_CLANG_PROFILE_LIB)
                    target_link_libraries(${target} PRIVATE "${K_CLANG_PROFILE_LIB}")
                endif()
                target_link_options(${target} PRIVATE
                    "LINKER:/INCREMENTAL:NO"
                    "LINKER:/OPT:NOREF"
                    "LINKER:/INCLUDE:__llvm_profile_runtime"
                )
            else()
                target_link_options(${target} PRIVATE -fprofile-instr-generate)
            endif()
        endif()
    endif()
endfunction()

k_large_main_stack(k)
k_enable_coverage(k)

# The shader compiler behind embed_shader: third-party C (third_party/
# cute_spirv), always built, so a gfx program typechecks and emits the same C
# with or without SDL.
add_library(k_shaderc STATIC src/shaderc.c src/shaderc.h src/gfx_blob.h)
k_enable_coverage(k_shaderc)
target_include_directories(k_shaderc PRIVATE third_party/cute_spirv)
if(MSVC)
    # ckit.h uses typeof and C11 atomics, which MSVC has only in its latest C
    # mode. /W0 as for TinyCC: third-party warnings are not ours to act on.
    target_compile_options(k_shaderc PRIVATE /W0 /std:clatest /experimental:c11atomics)
else()
    set_target_properties(k_shaderc PROPERTIES C_STANDARD 11 C_EXTENSIONS ON)
    target_compile_options(k_shaderc PRIVATE -w)
endif()
target_link_libraries(k PRIVATE k_shaderc)

# The in-process C backend: TinyCC, vendored under third_party/tinycc and
# built into every compiler (cmake/libtcc.cmake).
include(cmake/libtcc.cmake)
target_link_libraries(k PRIVATE libtcc)
add_dependencies(k tcc_runtime)

# `value` as a C string literal in `out`. Paths reach the compiler as such
# literals in generated headers rather than as -D definitions, which CMake
# drops when they hold a '#' (a checkout under ~/#projects, say).
function(k_c_string out value)
    string(REPLACE "\\" "\\\\" value "${value}")
    string(REPLACE "\"" "\\\"" value "${value}")
    set(${out} "\"${value}\"" PARENT_SCOPE)
endfunction()

# A packager sets this to where it installs tcclib/, so the binary names no
# build directory. A tcclib/ beside the compiler still wins (src/jit.h).
set(K_TCC_LIB_PATH "${TCC_STAGE}" CACHE PATH "TinyCC's runtime directory")
# Likewise where it installs stdlib/. The compiler looks there after the
# directories around its executable (StdlibDirs in src/main.cpp); empty, it
# names no such directory.
set(K_STDLIB_PATH "${CMAKE_CURRENT_SOURCE_DIR}/stdlib" CACHE PATH "The standard library's directory")
k_c_string(k_tcc_lib_path "${K_TCC_LIB_PATH}")
k_c_string(k_stdlib_path "${K_STDLIB_PATH}")
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/generated/build_paths.h" CONTENT
     "// Generated by CMakeLists.txt: the paths this compiler was configured with.\n#pragma once\n\n#define K_TCC_LIB_PATH @k_tcc_lib_path@\n#define K_STDLIB_PATH @k_stdlib_path@\n"
     @ONLY)
set(K_RUNTIME_INLINE_C "${CMAKE_BINARY_DIR}/generated/runtime_inline_c.inc")
set(K_RUNTIME_SOURCE_FILES
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/runtime.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/runtime_impl.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/runtime_threads.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/runtime_ext.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/runtime_os.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/klang.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/jit_c.h"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/runtime_tasks.h"
)
add_custom_command(
    OUTPUT "${K_RUNTIME_INLINE_C}"
    COMMAND "${CMAKE_COMMAND}" "-DRT_DIR=${CMAKE_CURRENT_SOURCE_DIR}/src/runtime"
            "-DOUT=${K_RUNTIME_INLINE_C}" -P "${CMAKE_CURRENT_SOURCE_DIR}/cmake/gen_runtime_c.cmake"
    DEPENDS ${K_RUNTIME_SOURCE_FILES} "${CMAKE_CURRENT_SOURCE_DIR}/cmake/gen_runtime_c.cmake"
    COMMENT "Generating pure-C11 embedded runtime header"
    VERBATIM
)
add_custom_target(k_runtime_inline_c DEPENDS "${K_RUNTIME_INLINE_C}")
add_dependencies(k k_runtime_inline_c)
target_include_directories(k PRIVATE "${CMAKE_BINARY_DIR}/generated")

# C headers included explicitly by a program see the same small host interface
# as generated C. These paths precede TinyCC's own compiler headers.
foreach(header stdint.h string.h stdlib.h math.h)
    configure_file(src/runtime/jit_c.h "${TCC_STAGE}/klang/include/${header}" COPYONLY)
endforeach()

# Register the functions declared by the separate-runtime interface. Reading
# the headers at configure time keeps this table in step with that interface.
set(jit_symbols "")
foreach(header runtime.h runtime_ext.h)
    set(path "${CMAKE_CURRENT_SOURCE_DIR}/src/runtime/${header}")
    set_property(DIRECTORY APPEND PROPERTY CMAKE_CONFIGURE_DEPENDS "${path}")
    file(STRINGS "${path}" declarations REGEX "^K_API ")
    foreach(declaration IN LISTS declarations)
        if(declaration MATCHES "(k_[A-Za-z0-9_]+)\\(")
            string(APPEND jit_symbols "K_JIT_SYMBOL(${CMAKE_MATCH_1})\n")
        endif()
    endforeach()
endforeach()
file(CONFIGURE OUTPUT "${CMAKE_BINARY_DIR}/jit_symbols.inc" CONTENT "${jit_symbols}" @ONLY)
target_sources(k PRIVATE src/jit_runtime.c src/jit_runtime.h)
if(NOT MSVC)
    # Keep frame pointers in the hosted JIT runtime so `k run --debug` can walk
    # from k_fail/k_panic back into the JIT caller frames even in release builds.
    set_source_files_properties(src/jit_runtime.c PROPERTIES
        COMPILE_OPTIONS "-fno-omit-frame-pointer")
endif()
target_include_directories(k PRIVATE "${CMAKE_BINARY_DIR}")
set_property(TARGET k PROPERTY C_STANDARD 11)

# The blessed packages K_BUILTIN_LIBS names (src/blessed.txt; `all`, or
# a list of their names), compiled into the compiler (cmake/package.cmake),
# so that their programs run with nothing else installed. Empty by default:
# the compiler builds alone, and a program importing one of them builds its
# native part into K_HOME on first use.
set(K_BUILTIN_LIBS "" CACHE STRING
    "Blessed packages to compile into the compiler: all, or a list of their names")
option(K_BUILTIN_INSTALLED_ONLY
    "Resolve compiled-in packages beside the installed compiler" OFF)
include(cmake/package.cmake)
k_builtin_packages("${K_BUILTIN_LIBS}")
if(MSVC AND TARGET k_gfx)
    # The system DLLs static SDL brings into klang with the gfx package:
    # delay-loaded, so that a compiler run which never opens a window does
    # not load them.
    foreach(dll IN ITEMS user32 gdi32 winmm imm32 ole32 oleaut32 version setupapi shell32)
        target_link_options(k PRIVATE "/DELAYLOAD:${dll}.dll")
    endforeach()
    target_link_libraries(k PRIVATE delayimp)
endif()

if(MSVC)
    target_compile_options(k PRIVATE /W4 /utf-8)
    if(NOT CMAKE_C_COMPILER_ID MATCHES "Clang")
        target_compile_options(k PRIVATE $<$<CONFIG:Debug>:/RTC1>)
    endif()
    target_compile_definitions(k PRIVATE _CRT_SECURE_NO_WARNINGS)
else()
    # -Wmissing-field-initializers (in -Wextra) fires on every aggregate
    # initialised with a prefix of its fields, which is deliberate throughout:
    # the rest are value-initialised.
    target_compile_options(k PRIVATE -Wall -Wextra -Wno-missing-field-initializers)
endif()

# Stage-0 -> Stage-1 self-hosting bootstrap: compile the pure-C11 sharded seed
# under `bootstrap/k_selfhost_{common.h,h,00..07.c}` into `k_stage0`, compile the
# K-authored compiler and toolchain under `src/k/*.k` into 8 parallel Stage-1
# `k_selfhost` shards, and link them directly into `k` and its test executables.
# Cross-builds may pass `-DK_BOOTSTRAP_EXE`.
set(K_BOOTSTRAP_EXE "" CACHE FILEPATH "Optional prebuilt Stage-0 k compiler for compiling src/k/*.k")
if(K_BOOTSTRAP_EXE)
    set(k_bootstrap_cmd "${K_BOOTSTRAP_EXE}")
    set(k_bootstrap_dep "${K_BOOTSTRAP_EXE}")
else()
    set(K_STAGE0_SHARDS
        bootstrap/k_selfhost_00.c
        bootstrap/k_selfhost_01.c
        bootstrap/k_selfhost_02.c
        bootstrap/k_selfhost_03.c
        bootstrap/k_selfhost_04.c
        bootstrap/k_selfhost_05.c
        bootstrap/k_selfhost_06.c
        bootstrap/k_selfhost_07.c
    )
    add_library(k_stage0_selfhost STATIC ${K_STAGE0_SHARDS})
    set_target_properties(k_stage0_selfhost PROPERTIES C_STANDARD 11 POSITION_INDEPENDENT_CODE ON)
    target_compile_definitions(k_stage0_selfhost PRIVATE K_RUNTIME_PRESERVE_STDIO)
    target_include_directories(k_stage0_selfhost PUBLIC "${CMAKE_CURRENT_SOURCE_DIR}/bootstrap")
    if(UNIX)
        target_link_libraries(k_stage0_selfhost PUBLIC m)
    endif()
    if(MSVC)
        target_compile_options(k_stage0_selfhost PRIVATE /W0)
    else()
        target_compile_options(k_stage0_selfhost PRIVATE -w)
    endif()

    add_executable(k_stage0
        src/k_main.c
        src/k_host.c
        src/version.c
        src/jit_runtime.c
    )
    if(MSVC)
        target_sources(k_stage0 PRIVATE src/klang.manifest)
        target_compile_options(k_stage0 PRIVATE /W4 /utf-8)
        if(NOT CMAKE_C_COMPILER_ID MATCHES "Clang")
            target_compile_options(k_stage0 PRIVATE $<$<CONFIG:Debug>:/RTC1>)
        endif()
        target_compile_definitions(k_stage0 PRIVATE _CRT_SECURE_NO_WARNINGS)
    elseif(WIN32)
        target_sources(k_stage0 PRIVATE src/klang.rc)
        target_compile_options(k_stage0 PRIVATE -Wall -Wextra -Wno-missing-field-initializers)
    else()
        target_compile_options(k_stage0 PRIVATE -Wall -Wextra -Wno-missing-field-initializers)
    endif()
    target_compile_definitions(k_stage0 PRIVATE K_STAGE0_SEED=1 K_PURE_C_HOST=1)
    add_dependencies(k_stage0 k_version tcc_runtime k_runtime_inline_c)
    target_include_directories(k_stage0 PRIVATE
        "${CMAKE_CURRENT_BINARY_DIR}/version"
        third_party/subprocess
        "${CMAKE_BINARY_DIR}/generated"
        "${CMAKE_BINARY_DIR}"
    )
    if(K_ENABLE_COVERAGE)
        add_library(k_shaderc_bootstrap STATIC src/shaderc.c src/shaderc.h src/gfx_blob.h)
        target_include_directories(k_shaderc_bootstrap PRIVATE third_party/cute_spirv)
        if(MSVC)
            target_compile_options(k_shaderc_bootstrap PRIVATE /W0 /std:clatest /experimental:c11atomics)
        else()
            set_target_properties(k_shaderc_bootstrap PROPERTIES C_STANDARD 11 C_EXTENSIONS ON)
            target_compile_options(k_shaderc_bootstrap PRIVATE -w)
        endif()
        set(_k_bootstrap_shaderc k_shaderc_bootstrap)
    else()
        set(_k_bootstrap_shaderc k_shaderc)
    endif()
    target_link_libraries(k_stage0 PRIVATE Threads::Threads ${CMAKE_DL_LIBS} ${_k_bootstrap_shaderc} libtcc k_stage0_selfhost)
    k_large_main_stack(k_stage0)
    set_property(TARGET k_stage0 PROPERTY C_STANDARD 11)
    set(k_bootstrap_cmd "$<TARGET_FILE:k_stage0>")
    set(k_bootstrap_dep k_stage0)
endif()

set(K_SELFHOST_SOURCES
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/selfhost.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/strutil.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/host_hooks.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/progress.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/lsp_io.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/fsutil.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/buildfile.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/builtin.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/artifact_cache.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_shader.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_help.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_completion.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_project.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/project_manifest.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/project_graph.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/project_cli.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/project_tasks.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_api.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_ide.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_fix.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_mcp.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_doc.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_doctor.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_test.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_update.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_diag.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/diff.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/format.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/sha256.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/lsp_rpc.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/dap_helpers.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/dap_map.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/dap_io.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/dap_host.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/dap_decode.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/dap_eval.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/dap_session.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/toolchain.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/packages.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/program_load.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/build_driver.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/embed_pack.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_main.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/native_tools.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/natvis.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/lsp_features.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/build_flags.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/stacks_report.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/verify_native.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/def_store.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/cli_query.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/verify_smt.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/token.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lexer.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/ast.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/parser_core.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/parser.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/dump.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/resolve.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/builtins.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/clone.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/derive_lower.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/fails_lower.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/async_lower.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/program.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_state.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_types.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_scope.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_flow.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_safety.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_shrink.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_ownership.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_task_liveness.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/tc_check.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/opt.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/bce_domain.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/bce_terms.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/bce.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/cg_state.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/cg_types.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/cg_frames.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/cg_values.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/cg_body.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/cg_emit.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/mc_arm64.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/mc_x64.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/mc_isa.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/mc_macho.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/mc_elf.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/mc_pe.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/mc_lower.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lsp_builtins.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lsp_analysis.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lsp_meta.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lsp_finalize.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lsp_workspace.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lsp_queries.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/src/k/compiler/lsp_server.k"
)
set(K_SELFHOST_STDLIB_DEPS
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/std.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/json.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/binary.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/os.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/ffi.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/hash.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/hex.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/crypto.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/crypto/ed25519.k"
    "${CMAKE_CURRENT_SOURCE_DIR}/stdlib/archive/zip.k"
)
file(MAKE_DIRECTORY "${CMAKE_BINARY_DIR}/generated/stage1")
set(k_selfhost_stem "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost.c")
set(k_selfhost_common_h "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_common.h")
set(k_selfhost_shards
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_00.c"
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_01.c"
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_02.c"
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_03.c"
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_04.c"
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_05.c"
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_06.c"
    "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost_07.c"
)
set(k_selfhost_h "${CMAKE_BINARY_DIR}/generated/stage1/k_selfhost.h")
add_custom_command(
    OUTPUT "${k_selfhost_common_h}" ${k_selfhost_shards} "${k_selfhost_h}"
    # K records source names in generated C. Keep them independent of checkout paths.
    COMMAND "${k_bootstrap_cmd}" -o "${k_selfhost_stem}" --split-c 8 --standalone --header "${k_selfhost_h}"
            --stdlib stdlib -O2 src/k/selfhost.k
    DEPENDS ${k_bootstrap_dep} ${K_SELFHOST_SOURCES} ${K_SELFHOST_STDLIB_DEPS}
    WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
    COMMENT "Stage-1 self-hosting: compiling src/k/*.k into 8 k_selfhost shards"
    VERBATIM
)
add_custom_target(k_selfhost_gen DEPENDS "${k_selfhost_common_h}" ${k_selfhost_shards} "${k_selfhost_h}")
add_library(k_selfhost STATIC ${k_selfhost_shards})
add_dependencies(k_selfhost k_selfhost_gen)
set_target_properties(k_selfhost PROPERTIES C_STANDARD 11 POSITION_INDEPENDENT_CODE ON)
# The host owns its streams, including stdin while the LSP reader is blocked.
target_compile_definitions(k_selfhost PRIVATE K_RUNTIME_PRESERVE_STDIO)
target_include_directories(k_selfhost PUBLIC "${CMAKE_BINARY_DIR}/generated/stage1")
if(UNIX)
    target_link_libraries(k_selfhost PUBLIC m)
endif()
if(MSVC)
    target_compile_options(k_selfhost PRIVATE /W0)
else()
    target_compile_options(k_selfhost PRIVATE -w)
endif()
target_link_libraries(k PRIVATE k_selfhost)
add_dependencies(k k_selfhost_gen)

option(K_BUILD_LSP_TESTS "Build deterministic core language server tests" OFF)
if(K_BUILD_LSP_TESTS)
    get_target_property(k_lsp_sources k SOURCES)
    list(REMOVE_ITEM k_lsp_sources src/k_main.c)
    add_executable(k_lsp_test test/lsp_server.c ${k_lsp_sources})
    foreach(prop INCLUDE_DIRECTORIES COMPILE_DEFINITIONS COMPILE_OPTIONS LINK_OPTIONS LINK_LIBRARIES)
        set_property(TARGET k_lsp_test PROPERTY ${prop} "$<TARGET_PROPERTY:k,${prop}>")
    endforeach()
    set_property(TARGET k_lsp_test PROPERTY C_STANDARD 11)
    add_dependencies(k_lsp_test tcc_runtime k_selfhost_gen k_runtime_inline_c)
    enable_testing()
    add_test(NAME lsp_call_hierarchy COMMAND k_lsp_test
        "${CMAKE_CURRENT_SOURCE_DIR}/stdlib" "${CMAKE_CURRENT_BINARY_DIR}/lsp_calls.k")
    add_executable(k_core_unit_test test/core_unit_test.c ${k_lsp_sources})
    foreach(prop INCLUDE_DIRECTORIES COMPILE_DEFINITIONS COMPILE_OPTIONS LINK_OPTIONS LINK_LIBRARIES)
        set_property(TARGET k_core_unit_test PROPERTY ${prop} "$<TARGET_PROPERTY:k,${prop}>")
    endforeach()
    set_property(TARGET k_core_unit_test PROPERTY C_STANDARD 11)
    add_dependencies(k_core_unit_test tcc_runtime k_selfhost_gen k_runtime_inline_c)
    add_test(NAME core_unit_test COMMAND k_core_unit_test)
    add_test(NAME selfhost_k_test
        COMMAND "$<TARGET_FILE:k>" test "${CMAKE_CURRENT_SOURCE_DIR}/src/k/selfhost_test.k")
    find_program(K_TEST_PYTHON NAMES python3.12 python3.13 python3.14 python3 python)
    if(K_TEST_PYTHON)
        add_test(NAME compiler_core_cov_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/compiler_core_cov_test.py" "$<TARGET_FILE:k>")
        add_test(NAME cli_commands_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/cli_commands_test.py" "$<TARGET_FILE:k>")
        add_test(NAME claims_and_restrict_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/claims_and_restrict.py" "$<TARGET_FILE:k>")
        add_test(NAME diff_backends_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/diff_backends.py" "$<TARGET_FILE:k>")
        add_test(NAME native_verify_cache_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/native_verify_cache.py" "$<TARGET_FILE:k>")
        add_test(NAME stdlib_verify_gate_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/stdlib_verify_gate.py" "$<TARGET_FILE:k>")
        add_test(NAME blood_m1_store_query_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/blood_m1_store_query_test.py" "$<TARGET_FILE:k>")
        add_test(NAME blood_m2_fails_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/blood_m2_fails_test.py" "$<TARGET_FILE:k>")
        add_test(NAME blood_m3_caps_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/blood_m3_caps_test.py" "$<TARGET_FILE:k>")
        add_test(NAME blood_m4_refinement_testing_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/blood_m4_refinement_testing_test.py" "$<TARGET_FILE:k>")
        find_program(K_Z3_EXE NAMES z3 PATHS /opt/homebrew/bin /usr/local/bin)
        if(K_Z3_EXE)
            add_test(NAME formal_verification_test
                COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/verification/verify_all.py")
            add_test(NAME blood_soundness_z3_test
                COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/formal/blood_optimization_soundness.py")
        endif()
        add_test(NAME term_pty_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/term_pty_test.py" "$<TARGET_FILE:k>")
        set_tests_properties(term_pty_test PROPERTIES TIMEOUT 90)
        add_test(NAME cli_split_c_e2e_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/cli_split_c_e2e.py" "$<TARGET_FILE:k>")
        add_test(NAME cli_fix_e2e_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/cli_fix_e2e.py" "$<TARGET_FILE:k>")
        add_test(NAME jit_tls_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/jit_tls_test.py" "$<TARGET_FILE:k>")
        set_tests_properties(jit_tls_test PROPERTIES TIMEOUT 180)
        add_test(NAME runtime_kend_stdin_deadlock_test
            COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/runtime_kend_stdin_deadlock_test.py" "$<TARGET_FILE:k>")
        set_tests_properties(runtime_kend_stdin_deadlock_test PROPERTIES TIMEOUT 30)
        if(NOT WIN32)
            add_test(NAME scripts_test
                COMMAND ${K_TEST_PYTHON} "${CMAKE_CURRENT_SOURCE_DIR}/test/scripts_test.py" --enforce-min 100.0)
        endif()
    endif()
    add_executable(k_runtime_unit_test test/runtime_unit_test.c test/runtime_unit_inline.c test/runtime_unit_debug.c)
    if(WIN32)
        target_compile_definitions(k_runtime_unit_test PRIVATE _CRT_SECURE_NO_WARNINGS)
        target_link_libraries(k_runtime_unit_test PRIVATE Threads::Threads)
    else()
        target_link_libraries(k_runtime_unit_test PRIVATE Threads::Threads m)
    endif()
    k_enable_coverage(k_runtime_unit_test)
    add_test(NAME runtime_unit_test COMMAND k_runtime_unit_test)
    set_tests_properties(runtime_unit_test PROPERTIES TIMEOUT 60)
    if(TARGET k_gfx_package AND TARGET k_physics)
        add_executable(k_packages_unit_test test/packages_gfx_audio_test.c test/packages_ui_phys_test.c)
        if(WIN32)
            target_compile_definitions(k_packages_unit_test PRIVATE _CRT_SECURE_NO_WARNINGS)
            target_link_libraries(k_packages_unit_test PRIVATE k_gfx_package k_physics SDL3::SDL3-static Threads::Threads)
        else()
            target_link_libraries(k_packages_unit_test PRIVATE k_gfx_package k_physics SDL3::SDL3-static Threads::Threads m)
        endif()
        k_enable_coverage(k_packages_unit_test)
        add_test(NAME packages_unit_test COMMAND k_packages_unit_test)
    endif()
endif()

# Optional extensions under extensions/<name>/ are never loaded unless
# explicitly requested. Default builds stay 100% pure K language core.
set(K_EXTENSIONS "" CACHE STRING "Semicolon-separated optional extensions under extensions/ to build")
option(K_ENABLE_CORDIS "Enable the optional Cordis extension (extensions/cordis)" OFF)
set(_k_extensions ${K_EXTENSIONS})
if(K_ENABLE_CORDIS)
    list(APPEND _k_extensions cordis)
endif()
list(REMOVE_DUPLICATES _k_extensions)
if(_k_extensions)
    enable_testing()
endif()
foreach(_k_ext IN LISTS _k_extensions)
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/extensions/${_k_ext}/CMakeLists.txt")
        add_subdirectory("extensions/${_k_ext}")
    else()
        message(FATAL_ERROR "Unknown K extension '${_k_ext}' (missing extensions/${_k_ext}/CMakeLists.txt)")
    endif()
endforeach()
