#pragma once

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    const char *name;
    const void *address;
} KlangJitSymbol;

typedef void (*KlangJitBacktraceHook)(void *fp, void *ip);

const KlangJitSymbol *k_jit_symbols(void);
void k_jit_set_backtrace_hook(KlangJitBacktraceHook hook);
int k_jit_run(int (*entry)(int, char **), void (*cleanup)(void),
                  int argc, char **argv, const char *resource_dir);

#ifdef __cplusplus
}
#endif
