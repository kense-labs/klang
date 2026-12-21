#include <stdint.h>

#if defined(_MSC_VER)
__declspec(noinline)
#elif defined(__GNUC__) || defined(__clang__)
__attribute__((noinline))
#endif
int64_t perf_mix(int64_t state, int64_t sample) {
    return (state * 31 + sample * 17) & 0xfffffff;
}
