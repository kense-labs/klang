// Deterministic fault-injection seam active ONLY in coverage builds
// (`K_COVERAGE_BUILD`). Matches comma-separated tags in `K_TEST_FAULT_INJECT`
// (optionally `tag:N` to fire on the N-th 1-based hit). Compiles away to
// `0` with zero runtime or code-size overhead in normal builds.
#pragma once

#ifdef K_COVERAGE_BUILD
#include <stdlib.h>
#include <string.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifdef _WIN32
#ifndef GetEnvironmentVariable
__declspec(dllimport) unsigned long __stdcall GetEnvironmentVariableA(
    const char *lpName, char *lpBuffer, unsigned long nSize);
#endif
#endif

static inline int k_fault_inject_match(const char *tag) {
    static char last_spec[512];
    static struct { char name[96]; int hits; } slots[64];
    static int slot_count = 0;
#ifdef _WIN32
    char env_buf[512];
    unsigned long env_len = GetEnvironmentVariableA("K_TEST_FAULT_INJECT", env_buf,
                                                    (unsigned long)sizeof(env_buf));
    const char *spec = (env_len > 0 && env_len < (unsigned long)sizeof(env_buf)) ? env_buf : NULL;
#else
    const char *spec = getenv("K_TEST_FAULT_INJECT");
#endif
    if (!spec || !*spec) {
        last_spec[0] = '\0';
        slot_count = 0;
        return 0;
    }
    if (!tag || !*tag) return 0;
    if (strcmp(last_spec, spec) != 0) {
        size_t slen = strlen(spec);
        if (slen >= sizeof(last_spec)) slen = sizeof(last_spec) - 1;
        memcpy(last_spec, spec, slen);
        last_spec[slen] = '\0';
        slot_count = 0;
    }
    size_t tlen = strlen(tag);
    const char *p = spec;
    while (*p) {
        const char *comma = strchr(p, ',');
        size_t len = comma ? (size_t)(comma - p) : strlen(p);
        const char *colon = (const char *)memchr(p, ':', len);
        size_t nlen = colon ? (size_t)(colon - p) : len;
        if (nlen == tlen && memcmp(p, tag, tlen) == 0) {
            if (!colon) return 1;
            int want = atoi(colon + 1);
            for (int i = 0; i < slot_count; ++i) {
                if (strcmp(slots[i].name, tag) == 0)
                    return ++slots[i].hits == want;
            }
            if (slot_count < 64 && tlen < sizeof(slots[0].name)) {
                int idx = slot_count++;
                memcpy(slots[idx].name, tag, tlen + 1);
                slots[idx].hits = 1;
                return want == 1;
            }
            return 0;
        }
        p = comma ? comma + 1 : p + len;
    }
    return 0;
}

#ifdef __cplusplus
}
#endif

#define K_FAULT_INJECT(tag) (k_fault_inject_match(tag) != 0)
#else
#define K_FAULT_INJECT(tag) (0)
#endif
