// A stream provider twin: the same ABI, provider id and lock digest role as
// k_cordis_app_stream_b, but its image runs native code the moment a loader
// opens it, before any host can inspect the entry point. The regression
// that substitutes this file for b's library must never observe the marker:
// a host that verified b's bytes opens a private snapshot of them, never
// the mutable path a policy rewrote between verification and activation.
#include "tcp_stream.h"

#include <cstdio>
#include <cstdlib>

extern "C" const k_cordis_tcp_stream_api *k_test_stream_implementation();

static void mark_loaded(void) {
    auto path = std::getenv("K_TEST_CORDIS_TWIN_LOADED");
    if (!path) return;
    if (auto out = std::fopen(path, "wb")) {
        std::fputs("twin image executed", out);
        std::fclose(out);
    }
}
#if defined(_MSC_VER)
namespace {
struct TwinLoadMarker {
    TwinLoadMarker() { mark_loaded(); }
};
TwinLoadMarker k_twin_load_marker;
}  // namespace
#else
__attribute__((constructor))
static void twin_constructors(void) { mark_loaded(); }
#endif

extern "C"
#if defined(_WIN32)
__declspec(dllexport)
#endif
const k_cordis_tcp_stream_api *k_cordis_tcp_stream_v1(void) {
    return k_test_stream_implementation();
}
