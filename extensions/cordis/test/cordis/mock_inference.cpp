#include "foreign_task.h"
#include "inference.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifdef _WIN32
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#endif

static int mock_env_get(const char *name, char *buf, size_t cap) {
#ifdef _WIN32
    DWORD n = GetEnvironmentVariableA(name, buf, (DWORD)cap);
    return n > 0 && n < (DWORD)cap;
#else
    const char *v = getenv(name);
    if (!v || !*v) return 0;
    size_t n = strlen(v);
    if (n >= cap) return 0;
    memcpy(buf, v, n + 1);
    return 1;
#endif
}

struct k_inference_request {
    float value;
    int null_task;
    k_foreign_task task;
    int completed;
};

typedef struct {
    int ready;
    const char *err;
    uint64_t arena_bytes;
} mock_state;

static k_task_poll mock_task_poll(void *frame, void *result) {
    struct k_inference_request *r = (struct k_inference_request *)frame;
    r->completed = 1;
    if (result) {
        k_inference_result res = { K_INFERENCE_OK, 1 };
        memcpy(result, &res, sizeof res);
    }
    return K_TASK_POLL_READY;
}

static void mock_task_cancel(void *frame) { (void)frame; }
static bool mock_task_drain(void *frame) { (void)frame; return true; }

static void mock_task_finish(void *frame, k_task_state status, bool started) {
    (void)frame;
    (void)status;
    (void)started;
}

static int32_t mock_start(void **state) {
    char env_buf[1024];
    if (mock_env_get("K_MOCK_INF_FAIL_START", env_buf, sizeof env_buf)) return 1;
    if (mock_env_get("K_MOCK_INF_MUTATE_MODEL", env_buf, sizeof env_buf)) {
        if (FILE *f = fopen(env_buf, "ab")) { fputc('!', f); fclose(f); }
    }
    mock_state *s = (mock_state *)calloc(1, sizeof(mock_state));
    if (!s) return 1;
    s->arena_bytes = 4096;
    *state = s;
    return 0;
}

static void mock_stop(void *state) {
    free(state);
}

static int32_t mock_init_model(void *state, const uint8_t *data, size_t length, const char *runtime_path) {
    mock_state *s = (mock_state *)state;
    (void)runtime_path;
    if (length == 10 && memcmp(data, "FAIL_MODEL", 10) == 0) {
        s->err = "mock rejected model";
        return K_INFERENCE_FAILED;
    }
    s->ready = 1;
    s->err = NULL;
    return K_INFERENCE_OK;
}

static const char *mock_model_error(void *state) {
    mock_state *s = (mock_state *)state;
    return s->err;
}

static k_inference_layout mock_layout(void *state) {
    (void)state;
    k_inference_layout l;
    memset(&l, 0, sizeof l);
    l.input.rank = 1;
    l.input.elements = 1;
    l.input.dimensions[0] = 1;
    l.output.rank = 1;
    l.output.elements = 1;
    l.output.dimensions[0] = 1;
    return l;
}

static int32_t mock_request(void *state, const float *input, size_t elements, k_inference_request **out) {
    (void)state;
    if (elements != 1) return K_INFERENCE_INVALID_INPUT;
    if (input[0] == -1.0f) return K_INFERENCE_BUSY;
    if (input[0] == -2.0f) return K_INFERENCE_INVALID_INPUT;
    if (input[0] == -3.0f) return K_INFERENCE_FAILED;
    if (input[0] == -4.0f) { *out = NULL; return K_INFERENCE_OK; }
    struct k_inference_request *r = (struct k_inference_request *)calloc(1, sizeof(*r));
    if (!r) return K_INFERENCE_FAILED;
    r->value = input[0] * 2.0f;
    r->null_task = (input[0] == -5.0f);
    r->task.abi_version = K_FOREIGN_TASK_ABI_VERSION;
    r->task.struct_size = sizeof(k_foreign_task);
    r->task.result_size = sizeof(k_inference_result);
    r->task.frame = r;
    r->task.poll = mock_task_poll;
    r->task.request_cancel = mock_task_cancel;
    r->task.drain = mock_task_drain;
    r->task.finish = mock_task_finish;
    *out = r;
    return K_INFERENCE_OK;
}

static const struct k_foreign_task *mock_task(void *state, k_inference_request *request) {
    (void)state;
    if (!request || request->null_task) return NULL;
    return &request->task;
}

static uint32_t mock_output(void *state, k_inference_request *request, float *out, size_t elements) {
    (void)state;
    if (!request || !out || elements < 1) return 0;
    out[0] = request->value;
    return 1;
}

static void mock_close(void *state, k_inference_request *request) {
    (void)state;
    free(request);
}

static int32_t mock_arena(void *state, k_inference_arena *out) {
    mock_state *s = (mock_state *)state;
    if (!out) return 0;
    out->reserved_bytes = s->arena_bytes;
    out->in_use_bytes = 1024;
    out->peak_in_use_bytes = 2048;
    return 1;
}

static const k_cordis_inference_api api = {
    K_CORDIS_INFERENCE_ABI,
    sizeof(k_cordis_inference_api),
    mock_start,
    mock_stop,
    mock_init_model,
    mock_model_error,
    mock_layout,
    mock_request,
    mock_task,
    mock_output,
    mock_close,
    mock_arena,
};

extern "C"
#if defined(_WIN32)
__declspec(dllexport)
#endif
const k_cordis_inference_api *k_cordis_inference_v1(void) {
    return &api;
}
