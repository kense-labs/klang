# Unoptimized generated C gives recursive compiler passes much larger frames.
# Keep debug symbols and optimize the generated C in Debug builds. This
# directory keeps its MSVC flag changes local to the two self-host libraries.
if(MSVC AND NOT POLICY CMP0184)
    # CMake 3.x adds /RTC1 to the default Debug flags. MSVC cannot combine
    # runtime checks with optimization.
    string(REGEX REPLACE "(^|[ \t])[-/]RTC[1csu]+([ \t]|$)" " "
           CMAKE_C_FLAGS_DEBUG "${CMAKE_C_FLAGS_DEBUG}")
endif()

function(k_add_selfhost_library target source headers)
    add_library(${target} STATIC "${source}")
    set_target_properties(${target} PROPERTIES C_STANDARD 11 POSITION_INDEPENDENT_CODE ON)
    # The host owns its streams, including stdin while the LSP reader is blocked.
    target_compile_definitions(${target} PRIVATE K_RUNTIME_PRESERVE_STDIO)
    target_include_directories(${target} PUBLIC "${headers}")
    if(UNIX)
        target_link_libraries(${target} PUBLIC m)
    endif()
    if(NOT CMAKE_CONFIGURATION_TYPES AND NOT CMAKE_BUILD_TYPE AND NOT K_ENABLE_COVERAGE)
        if(MSVC)
            target_compile_options(${target} PRIVATE /O2)
        elseif(CMAKE_C_COMPILER_ID MATCHES "Clang|GNU")
            target_compile_options(${target} PRIVATE -O2)
        endif()
    endif()
    if(MSVC)
        if(POLICY CMP0184)
            set_property(TARGET ${target} PROPERTY MSVC_RUNTIME_CHECKS "")
        endif()
        target_compile_options(${target} PRIVATE /W0 "$<$<CONFIG:Debug>:/O1>")
    else()
        target_compile_options(${target} PRIVATE -w "$<$<CONFIG:Debug>:-O1>")
    endif()
endfunction()

if(NOT K_BOOTSTRAP_EXE)
    set(seed_dir "${CMAKE_CURRENT_SOURCE_DIR}/../../bootstrap")
    k_add_selfhost_library(k_stage0_selfhost "${seed_dir}/k_selfhost.c" "${seed_dir}")
endif()
k_add_selfhost_library(k_selfhost "${k_selfhost_c}" "${CMAKE_BINARY_DIR}/generated/stage1")
k_enable_coverage(k_selfhost)
add_dependencies(k_selfhost k_selfhost_gen)
