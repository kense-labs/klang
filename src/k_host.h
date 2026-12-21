/* Pure C11 minimal OS/ABI host bridge for the self-hosted K compiler (src/k). */
#pragma once

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct KHostSymbol {
    const char *name;
    const void *addr;
} KHostSymbol;

typedef struct KHostBuiltinPackage {
    const char *name;
    const KHostSymbol *(*symbols)(void);
    const char *srcdir;
    const char *rspdir;
} KHostBuiltinPackage;

const char *k_compiler_version(void);
void k_host_set_blessed_override(const char *table);
const KHostBuiltinPackage *k_host_builtin_packages(void);
void k_host_set_binary_stdio(void);
void k_host_fast_exit(int code);
void k_host_set_argv0(const char *argv0);
void k_host_set_stack_floor(uintptr_t floor);
int k_host_run_on_compiler_stack(int (*fn)(void *), void *arg);
int k_host_execute_pending_jit(void);
void k_host_get_out(const char **data_out, size_t *len_out);
void k_host_clear_out(void);
uint64_t k_host_get_u64(void);
uint64_t k_host_api_table(void);

#ifdef K_COVERAGE_BUILD
int k_host_fi(const char *tag);
#else
#define k_host_fi(tag) 0
#endif

#define K_HOST_RC_RUN_JIT 256

#ifdef __cplusplus
}
#endif
