/* Comprehensive C-level unit tests for packages/gfx (audio + gfx) and hooks for ui + physics. */
#include "../packages/gfx/src/audio/audio_api.h"
#include "../packages/gfx/src/gfx/gfx_api.h"
#include "../packages/gfx/src/gfx/gfx_blob.h"
#include <SDL3/SDL.h>
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <unistd.h>
#else
#include <io.h>
#include <process.h>
#define setenv(k, v, ov) _putenv_s((k), (v))
#define unsetenv(k) _putenv_s((k), "")
#define unlink _unlink
#define getpid _getpid
#endif

extern void run_ui_package_tests(void);
extern void run_physics_package_tests(void);

static void chk(int ok, const char *what) {
    if (!ok) {
        char gerr[512] = { 0 }, aerr[512] = { 0 };
        k_gfx_error((k_gfx_bytes){ (uint8_t *)gerr, sizeof(gerr) - 1 });
        k_audio_error((k_audio_bytes){ (uint8_t *)aerr, sizeof(aerr) - 1 });
        fprintf(stderr, "packages_unit_test failed: %s (gfx='%s', audio='%s')\n", what, gerr, aerr);
        exit(2);
    }
}

static k_gfx_bytes gbytes(const char *s) {
    return (k_gfx_bytes){ (uint8_t *)s, (int64_t)strlen(s) };
}

/* ---- 1. Audio package tests ---- */
static void run_audio_package_tests(void) {
    chk(k_audio_available() == 1, "audio available");

    /* Bad audio driver exercises audio_sdl_fail */
    SDL_SetHint(SDL_HINT_AUDIO_DRIVER, "klang-no-such-audio-driver");
    chk(k_audio_open(48000, 0) == 0, "audio bad driver fails");

    /* Real online audio via SDL dummy driver -> exercises audio_callback, stream destroy, position, seek */
    SDL_SetHint(SDL_HINT_AUDIO_DRIVER, "dummy");
    chk(k_audio_open(48000, 0) == 1, "audio open dummy online");
    float pcm[9600];
    for (int i = 0; i < 9600; ++i) pcm[i] = 0.25f * sinf((float)i * 0.05f);
    k_audio_sound mono = k_audio_create_sound((k_audio_f32_slice){ pcm, 4800 }, 48000, 1);
    k_audio_sound stereo = k_audio_create_sound((k_audio_f32_slice){ pcm, 9600 }, 48000, 2);
    chk(mono.id != 0 && stereo.id != 0, "audio sounds created");

    /* One-shot voice: seek, position, wait for callback */
    k_audio_voice v1 = k_audio_play(mono, 0.8f, 0.0f, 1.0f, 0);
    chk(v1.id != 0, "audio play v1");
    chk(k_audio_seek(v1, 0.02) == 1, "audio seek v1");
    chk(k_audio_seek(v1, 10.0) == 1, "audio seek v1 clamp past end");
    chk(k_audio_seek(v1, -1.0) == 0, "audio seek negative fails");
    chk(k_audio_seek(v1, NAN) == 0, "audio seek nan fails");

    /* Looping voice: position before/after callback, seek wrap */
    k_audio_voice v2 = k_audio_play(stereo, 0.5f, -0.3f, 1.0f, 1);
    chk(v2.id != 0, "audio play v2 loop");
    double p0 = k_audio_voice_position(v2);
    chk(p0 >= 0.0, "audio position before callback");
#ifdef K_COVERAGE_BUILD
    setenv("K_FAULT_INJECT", "pkg.audio.put_stream", 1);
    SDL_Delay(40);
    unsetenv("K_FAULT_INJECT");
#endif
    /* Wait up to 500ms for dummy audio callback to mix */
    Uint64 deadline = SDL_GetTicks() + 500;
    while (k_audio_playing(v1) && SDL_GetTicks() < deadline) SDL_Delay(2);
    SDL_Delay(20);
    double p1 = k_audio_voice_position(v2);
    chk(p1 >= 0.0, "audio position after callback");
    chk(k_audio_seek(v2, 5.25) == 1, "audio seek loop wraps");
    chk(k_audio_voice_position((k_audio_voice){ 999999 }) < 0.0, "audio invalid voice position -1");
    chk(k_audio_seek((k_audio_voice){ 999999 }, 0.0) == 0, "audio invalid voice seek fails");

    k_audio_close();
    chk(k_audio_playing(v2) == 0, "audio closed stops voices");

    /* Fault-injected audio OOM / SDL stream / ID exhaustion error paths */
#ifdef K_COVERAGE_BUILD
    setenv("K_FAULT_INJECT", "pkg.audio.open_stream", 1);
    chk(k_audio_open(48000, 0) == 0, "audio fi open_stream");
    setenv("K_FAULT_INJECT", "pkg.audio.resume_stream", 1);
    chk(k_audio_open(48000, 0) == 0, "audio fi resume_stream");
    unsetenv("K_FAULT_INJECT");
    chk(k_audio_open(48000, 0) == 1, "audio reopen for fi");
    setenv("K_FAULT_INJECT", "pkg.audio.pcm_oom", 1);
    chk(k_audio_create_sound((k_audio_f32_slice){ pcm, 64 }, 48000, 1).id == 0, "audio fi pcm_oom");
    setenv("K_FAULT_INJECT", "pkg.audio.id_exhaust", 1);
    chk(k_audio_create_sound((k_audio_f32_slice){ pcm, 64 }, 48000, 1).id == 0, "audio fi id_exhaust");
    unsetenv("K_FAULT_INJECT");
    k_audio_close();
#endif
}

/* ---- Helper: construct valid MSL shader blob ---- */
typedef struct {
    uint8_t *data;
    int64_t len;
} OwnedBlob;

static OwnedBlob make_msl_blob(
    uint8_t stage, const char *msl,
    int num_inputs, const k_gfx_blob_input *inputs,
    int num_ubos, const uint32_t *ubo_sizes,
    uint16_t samplers, uint16_t stex_ro, uint16_t stex_rw,
    uint16_t sbuf_ro, uint16_t sbuf_rw,
    uint32_t lx, uint32_t ly, uint32_t lz)
{
    uint32_t msl_len = (uint32_t)strlen(msl);
    size_t hdr_sz = sizeof(k_gfx_blob_header);
    size_t ubo_sz = (size_t)num_ubos * 4;
    size_t inp_sz = (size_t)num_inputs * sizeof(k_gfx_blob_input);
    uint32_t msl_off = (uint32_t)(hdr_sz + ubo_sz + inp_sz);
    uint32_t hlsl_off = msl_off + msl_len + 1;
    size_t total = (size_t)hlsl_off + 1;
    uint8_t *buf = (uint8_t *)calloc(1, total);
    k_gfx_blob_header h;
    memset(&h, 0, sizeof h);
    memcpy(h.magic, K_GFX_BLOB_MAGIC, 4);
    h.version = K_GFX_BLOB_VERSION;
    h.stage = stage;
    h.num_inputs = (uint8_t)num_inputs;
    h.local_size[0] = lx; h.local_size[1] = ly; h.local_size[2] = lz;
    h.num_samplers = samplers;
    h.num_storage_textures_ro = stex_ro;
    h.num_storage_textures_rw = stex_rw;
    h.num_storage_buffers_ro = sbuf_ro;
    h.num_storage_buffers_rw = sbuf_rw;
    h.num_uniform_buffers = (uint16_t)num_ubos;
    h.spirv_offset = msl_off; h.spirv_size = 0;
    h.msl_offset = msl_off; h.msl_size = msl_len;
    h.hlsl_offset = hlsl_off; h.hlsl_size = 0;
    memcpy(buf, &h, hdr_sz);
    if (num_ubos > 0) memcpy(buf + hdr_sz, ubo_sizes, ubo_sz);
    if (num_inputs > 0) memcpy(buf + hdr_sz + ubo_sz, inputs, inp_sz);
    memcpy(buf + msl_off, msl, msl_len + 1);
    return (OwnedBlob){ buf, (int64_t)total };
}

static k_gfx_bytes blob_bytes(OwnedBlob b) { return (k_gfx_bytes){ b.data, b.len }; }

/* ---- 2. Gfx package tests ---- */
static void run_gfx_package_tests(void) {
    chk(k_gfx_available() == 1, "gfx available");

    /* Misuse when gfx is not open */
    chk(k_gfx_frame() == 0, "frame when closed fails");
    k_gfx_flush();
    chk(k_gfx_open_headless(0, 64, 0) == 0, "open_headless 0 width fails");
    /* Nonexistent video driver hits gfx_sdl_fail */
    SDL_SetHint(SDL_HINT_VIDEO_DRIVER, "klang-no-such-video");
    chk(k_gfx_open(gbytes("bad-drv"), 64, 64, K_GFX_WINDOW_HIDDEN) == 0, "bad video driver fails");
    SDL_ResetHint(SDL_HINT_VIDEO_DRIVER);

    /* 2a. WINDOW_ONLY mode with hidden window (requires a native windowing display; skipped on headless Linux) */
    SDL_Event ev;
    SDL_Window **wins = NULL;
    int win_only_ok = k_gfx_open(gbytes("k-win-only"), 128, 96,
                                 K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_RESIZABLE | K_GFX_WINDOW_ONLY | K_GFX_WAIT_WHEN_IDLE);
    #ifdef __APPLE__
    chk(win_only_ok == 1, "gfx open WINDOW_ONLY hidden");
    #endif
    if (win_only_ok) {
        #ifdef __APPLE__
        chk(k_gfx_native_window() != 0, "native_window non-null on macOS");
        #else
        (void)k_gfx_native_window();
        #endif
        (void)k_gfx_native_display();
        (void)k_gfx_native_kind();
        chk(k_gfx_pixel_density() > 0.0f, "pixel_density > 0");
        /* Device-requiring calls fail cleanly in WINDOW_ONLY mode */
        chk(k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 16, (k_gfx_bytes){ NULL, 0 }).id == 0, "create_buffer in WINDOW_ONLY");
        k_gfx_presented(1);
        chk(k_gfx_needs_present() == 0, "needs_present 0 after presented(1)");
        chk(k_gfx_frame() == 1, "WINDOW_ONLY frame 1");
        /* Push exposed + resize + quit events for WINDOW_ONLY */
        memset(&ev, 0, sizeof ev);
        ev.type = SDL_EVENT_WINDOW_EXPOSED;
        ev.window.windowID = SDL_GetWindowID(SDL_GetWindows(NULL)[0]);
        SDL_PushEvent(&ev);
        chk(k_gfx_frame() == 1, "WINDOW_ONLY frame after expose");
        chk(k_gfx_needs_present() == 1, "needs_present 1 after expose");
        k_gfx_presented(0);
        chk(k_gfx_frame() == 1, "WINDOW_ONLY frame unpresented decrements expose");
        /* Resize window via SDL and push pixel_size_changed */
        wins = SDL_GetWindows(NULL);
        if (wins && wins[0]) {
            SDL_SetWindowSize(wins[0], 160, 120);
            memset(&ev, 0, sizeof ev);
            ev.type = SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED;
            ev.window.windowID = SDL_GetWindowID(wins[0]);
            SDL_PushEvent(&ev);
            chk(k_gfx_frame() == 1, "WINDOW_ONLY frame resize");
        }
        SDL_free(wins);
        k_gfx_close();
    } else {
        /* Headless Linux without X11/Wayland: verify dummy video driver rejects WINDOW_ONLY cleanly. */
        SDL_SetHint(SDL_HINT_VIDEO_DRIVER, "dummy");
        chk(k_gfx_open(gbytes("k-win-only"), 128, 96, K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_ONLY) == 0,
            "WINDOW_ONLY rejects dummy video driver");
#if defined(K_COVERAGE_BUILD) && defined(__linux__)
        setenv("K_FAULT_INJECT", "pkg.gfx.winonly_wayland", 1);
        chk(k_gfx_open(gbytes("k-win-only"), 128, 96, K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_ONLY) == 0,
            "WINDOW_ONLY wayland fallback");
        setenv("K_FAULT_INJECT", "pkg.gfx.winonly_x11", 1);
        chk(k_gfx_open(gbytes("k-win-only"), 128, 96, K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_ONLY) == 0,
            "WINDOW_ONLY x11 fallback");
        unsetenv("K_FAULT_INJECT");
#endif
        SDL_ResetHint(SDL_HINT_VIDEO_DRIVER);
    }

    /* Sections 2b..2e test Metal MSL shader compilation and windowed presentation on macOS.
       On headless Linux CI (no display server / Vulkan-only lavapipe) and Windows CI (D3D12 WARP),
       exercise headless GPU resources and Windows FXC HLSL error path cleanly. */
    #ifndef __APPLE__
    if (k_gfx_open_headless(128, 128, 0) == 1) {
        uint8_t hdata[64];
        memset(hdata, 0x33, sizeof hdata);
        k_gfx_buffer hb = k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 64, (k_gfx_bytes){ hdata, 64 });
        chk(hb.id != 0 && k_gfx_buffer_size(hb) == 64, "headless buffer created");
        k_gfx_release_buffer(hb);
        k_gfx_texture_desc htd;
        memset(&htd, 0, sizeof htd);
        htd.kind = K_GFX_TEXTURE_2D; htd.format = K_GFX_RGBA8; htd.usage = K_GFX_SAMPLED | K_GFX_COLOR_TARGET;
        htd.width = 16; htd.height = 16; htd.depth = 1; htd.mips = 1; htd.samples = 1;
        k_gfx_texture ht = k_gfx_create_texture(&htd);
        chk(ht.id != 0, "headless texture created");
        k_gfx_release_texture(ht);
#ifdef _WIN32
        /* Invalid HLSL exercises FXC compile error cleanup (gfx_pipeline.c:51-56). */
        {
            const char *bad_hlsl = "invalid hlsl syntax @@@;";
            uint32_t hlen = (uint32_t)strlen(bad_hlsl);
            size_t hsz = sizeof(k_gfx_blob_header);
            size_t tot = hsz + 1 + hlen + 1;
            uint8_t *hb2 = (uint8_t *)calloc(1, tot);
            k_gfx_blob_header hdr;
            memset(&hdr, 0, sizeof hdr);
            memcpy(hdr.magic, K_GFX_BLOB_MAGIC, 4);
            hdr.version = K_GFX_BLOB_VERSION;
            hdr.stage = 2; /* compute */
            hdr.local_size[0] = 1; hdr.local_size[1] = 1; hdr.local_size[2] = 1;
            hdr.spirv_offset = (uint32_t)hsz; hdr.msl_offset = (uint32_t)hsz;
            hdr.hlsl_offset = (uint32_t)(hsz + 1); hdr.hlsl_size = hlen;
            memcpy(hb2, &hdr, hsz);
            memcpy(hb2 + hdr.hlsl_offset, bad_hlsl, hlen + 1);
            chk(k_gfx_create_compute_pipeline((k_gfx_bytes){ hb2, (int64_t)tot }).id == 0, "win bad hlsl fails");
            free(hb2);
        }
#endif
        k_gfx_close();
    }
    return;
    #endif

    /* 2b. Full hidden windowed Metal GPU + events + virtual gamepad + present + resize + fullscreen */
    chk(k_gfx_open(gbytes("k-gpu-test"), 128, 128,
                   K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_RESIZABLE | K_GFX_NO_VSYNC | K_GFX_WAIT_WHEN_IDLE) == 1,
        "gfx open hidden windowed GPU");
    k_gfx_set_title(gbytes("k-gpu-test-title"));
    chk(k_gfx_pixel_density() > 0.0f, "windowed pixel_density");
    chk(k_gfx_display_scale() > 0.0f, "windowed display_scale");
    chk(k_gfx_set_cursor(K_GFX_CURSOR_TEXT) == 1, "set_cursor TEXT");
    chk(k_gfx_set_cursor(K_GFX_CURSOR_TEXT) == 1, "set_cursor cached TEXT");
    chk(k_gfx_set_cursor(999) == 0, "set_cursor invalid");
    k_gfx_text_input(1);
    k_gfx_text_input(0);
    uint8_t knbuf[32];
    chk(k_gfx_key_name(99999, (k_gfx_bytes){ knbuf, sizeof knbuf }) == 0, "key_name invalid scancode");
    k_gfx_presented(1); /* misuse: not WINDOW_ONLY */
    k_gfx_flush();

    /* Frame 1 & 2 to exercise gfx_present() */
    chk(k_gfx_frame() == 1, "windowed frame 1");
    k_gfx_pass_desc screen_pass;
    memset(&screen_pass, 0, sizeof screen_pass);
    screen_pass.color[0] = k_gfx_screen();
    screen_pass.clear_color = 1;
    screen_pass.color_value = (k_gfx_float4){ 0.2f, 0.4f, 0.6f, 1.0f };
    chk(k_gfx_begin_pass(&screen_pass) == 1, "begin screen pass");
    k_gfx_viewport(0, 0, 16, 16);
    /* Misuse: frame() and flush() inside render pass */
    chk(k_gfx_frame() == 0, "frame inside pass misuse");
    k_gfx_flush();
    k_gfx_end_pass();
    k_gfx_flush();
    chk(k_gfx_frame() == 1, "windowed frame 2 (presents)");

    /* Push SDL events: text input, mouse wheel, enter/leave, focus, resized, pixel_size_changed, exposed, foreground */
    wins = SDL_GetWindows(NULL);
    SDL_WindowID wid = (wins && wins[0]) ? SDL_GetWindowID(wins[0]) : 0;
    if (wins && wins[0]) {
        SDL_SetWindowSize(wins[0], 192, 144);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_FOCUS_GAINED; ev.window.windowID = wid; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_TEXT_INPUT; ev.text.text = "ab"; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_MOUSE_WHEEL; ev.wheel.x = 1.0f; ev.wheel.y = 2.5f; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_MOUSE_ENTER; ev.window.windowID = wid; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_MOUSE_LEAVE; ev.window.windowID = wid; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_RESIZED; ev.window.windowID = wid; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED; ev.window.windowID = wid; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_EXPOSED; ev.window.windowID = wid; SDL_PushEvent(&ev);
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_DID_ENTER_FOREGROUND; SDL_PushEvent(&ev);
        chk(k_gfx_frame() == 1, "windowed frame after events + resize");
        chk(k_gfx_mouse_wheel() > 2.0f, "mouse wheel event recorded");

        /* Focus lost -> regained + mouse relative + cursor visibility + maximize + fullscreen */
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_FOCUS_LOST; ev.window.windowID = wid; SDL_PushEvent(&ev);
        chk(k_gfx_frame() == 1, "frame focus lost");
        memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_WINDOW_FOCUS_GAINED; ev.window.windowID = wid; SDL_PushEvent(&ev);
        chk(k_gfx_frame() == 1, "frame focus gained");
        (void)k_gfx_set_mouse_relative(1);
        (void)k_gfx_set_mouse_relative(0);
        (void)k_gfx_set_cursor_visible(0);
        (void)k_gfx_set_cursor_visible(1);
        k_gfx_maximize();
        (void)k_gfx_set_fullscreen(1);
        (void)k_gfx_set_fullscreen(0);
    }
    SDL_free(wins);

    /* Invalid mouse button misuse */
    chk(k_gfx_mouse_down(99) == 0, "invalid mouse button");

    /* Virtual Gamepad: attach, press/release buttons, read axis/type/rumble, misuse, detach! */
    chk(k_gfx_gamepad_connected(-1) == 0, "gamepad bad slot");
    chk(k_gfx_gamepad_connected(0) == 0, "gamepad 0 disconnected");
    chk(k_gfx_gamepad_type(0) == 0, "gamepad 0 type 0 when disconnected");
    chk(k_gfx_gamepad_axis(0, -1) == 0.0f, "gamepad bad axis");
    chk(k_gfx_gamepad_axis(0, 0) == 0.0f, "gamepad axis disconnected");
    chk(k_gfx_gamepad_down(0, 99) == 0, "gamepad bad button");
    chk(k_gfx_gamepad_rumble(0, 0.5f, 0.5f, 10) == 0, "gamepad rumble disconnected");
    {
        SDL_VirtualJoystickDesc vdesc;
        SDL_INIT_INTERFACE(&vdesc);
        vdesc.type = SDL_JOYSTICK_TYPE_GAMEPAD;
        vdesc.naxes = 6;
        vdesc.nbuttons = 15;
        vdesc.name = "K Virtual Pad";
        SDL_JoystickID vjid = SDL_AttachVirtualJoystick(&vdesc);
        if (vjid != 0) {
            SDL_Joystick *vj = SDL_OpenJoystick(vjid);
            chk(k_gfx_frame() == 1, "frame after gamepad attach");
            /* If SDL queued GAMEPAD_ADDED, verify slot 0 */
            if (k_gfx_gamepad_connected(0)) {
                chk(k_gfx_gamepad_changes() >= 1, "gamepad changes >= 1");
                (void)k_gfx_gamepad_type(0);
                if (vj) {
                    SDL_SetJoystickVirtualAxis(vj, 0, 16384);
                    SDL_SetJoystickVirtualAxis(vj, 1, -16384);
                    SDL_SetJoystickVirtualButton(vj, 0, true);
                }
                /* Also push explicit GAMEPAD_BUTTON_DOWN/UP events for vjid to hit gfx_gamepad_button */
                memset(&ev, 0, sizeof ev);
                ev.type = SDL_EVENT_GAMEPAD_BUTTON_DOWN;
                ev.gbutton.which = vjid; ev.gbutton.button = 0; ev.gbutton.down = true;
                SDL_PushEvent(&ev);
                chk(k_gfx_frame() == 1, "frame after gamepad press");
                chk(k_gfx_gamepad_down(0, 0) == 1 && k_gfx_gamepad_pressed(0, 0) == 1, "gamepad button down+pressed");
                (void)k_gfx_gamepad_axis(0, 0);
                (void)k_gfx_gamepad_axis(0, 1);
                (void)k_gfx_gamepad_rumble(0, -1.0f, 2.0f, 10);
                /* WAIT_WHEN_IDLE with connected gamepad waits only GFX_GAMEPAD_WAIT_MS (16ms) */
                chk(k_gfx_frame() == 1, "idle wait frame with gamepad (16ms)");
                memset(&ev, 0, sizeof ev);
                ev.type = SDL_EVENT_GAMEPAD_BUTTON_UP;
                ev.gbutton.which = vjid; ev.gbutton.button = 0; ev.gbutton.down = false;
                SDL_PushEvent(&ev);
                if (vj) SDL_SetJoystickVirtualButton(vj, 0, false);
                chk(k_gfx_frame() == 1, "frame after gamepad release");
                chk(k_gfx_gamepad_released(0, 0) == 1, "gamepad button released");
            }
            if (vj) SDL_CloseJoystick(vj);
            SDL_DetachVirtualJoystick(vjid);
            chk(k_gfx_frame() == 1, "frame after gamepad detach");
        }
    }

    /* 2c. Resources: ALL texture formats via format_supported, buffers, textures, PNG/BMP save & load, samplers */
    for (int fmt = K_GFX_RGBA8; fmt <= K_GFX_ASTC_8x8; ++fmt) {
        (void)k_gfx_format_supported(fmt, K_GFX_SAMPLED);
    }
    chk(k_gfx_format_supported(999, K_GFX_SAMPLED) == 0, "format_supported invalid fmt");
    chk(k_gfx_format_supported(K_GFX_RGBA8, 0) == 0, "format_supported usage 0");
    chk(k_gfx_format_supported(K_GFX_BC1, K_GFX_COLOR_TARGET) == 0, "format_supported compressed color_target");

    /* Buffer validation + valid create/update/read */
    uint8_t bdata[64];
    memset(bdata, 0x33, sizeof bdata);
    chk(k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 0, (k_gfx_bytes){ NULL, 0 }).id == 0, "buffer 0 size");
    chk(k_gfx_create_buffer(0, 16, (k_gfx_bytes){ NULL, 0 }).id == 0, "buffer 0 usage");
    k_gfx_buffer auto_buf = k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 16, (k_gfx_bytes){ bdata, 64 });
    chk(auto_buf.id != 0 && k_gfx_buffer_size(auto_buf) == 64, "buffer auto-grows to data.len");
    k_gfx_release_buffer(auto_buf);
    /* Null and stale handle misuse in gfx_table_get */
    chk(k_gfx_update_buffer((k_gfx_buffer){ 0 }, 0, (k_gfx_bytes){ bdata, 4 }) == 0, "null buffer handle misuse");
    chk(k_gfx_update_buffer(auto_buf, 0, (k_gfx_bytes){ bdata, 4 }) == 0, "stale buffer handle misuse");
    k_gfx_buffer vbuf = k_gfx_create_buffer(K_GFX_BUFFER_VERTEX | K_GFX_BUFFER_STORAGE, 64, (k_gfx_bytes){ bdata, 64 });
    k_gfx_buffer ibuf = k_gfx_create_buffer(K_GFX_BUFFER_INDEX, 64, (k_gfx_bytes){ bdata, 64 });
    k_gfx_buffer cbuf = k_gfx_create_buffer(K_GFX_BUFFER_COMPUTE_WRITE | K_GFX_BUFFER_COMPUTE_READ, 64, (k_gfx_bytes){ bdata, 64 });
    chk(vbuf.id && ibuf.id && cbuf.id, "buffers created");
    chk(k_gfx_update_buffer(vbuf, 60, (k_gfx_bytes){ bdata, 16 }) == 0, "update_buffer oob");
    chk(k_gfx_read_buffer(vbuf, 60, (k_gfx_bytes){ bdata, 16 }) == 0, "read_buffer oob");
    /* >GFX_STAGING_SIZE upload exercises dedicated transfer buffer (gfx_resources.c:116-118) */
    {
        size_t big_sz = (4u << 20) + 64u;
        uint8_t *big_mem = (uint8_t *)calloc(1, big_sz);
        if (big_mem) {
            k_gfx_buffer big_b = k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, (int64_t)big_sz,
                                                     (k_gfx_bytes){ big_mem, (int64_t)big_sz });
            if (big_b.id) k_gfx_release_buffer(big_b);
            free(big_mem);
        }
    }

    /* Texture validation: bad format, bad kind/depth, bad usage, depth mismatch, MSAA mismatch, compressed misuse */
    k_gfx_texture_desc td;
    memset(&td, 0, sizeof td);
    td.kind = K_GFX_TEXTURE_2D; td.format = 999; td.usage = K_GFX_SAMPLED; td.width = 8; td.height = 8; td.depth = 1; td.mips = 1; td.samples = 1;
    chk(k_gfx_create_texture(&td).id == 0, "tex bad format");
    td.format = K_GFX_RGBA8; td.kind = 99;
    chk(k_gfx_create_texture(&td).id == 0, "tex bad kind");
    td.kind = K_GFX_TEXTURE_2D; td.width = 0;
    chk(k_gfx_create_texture(&td).id == 0, "tex bad width");
    td.width = 8; td.height = 4; td.kind = K_GFX_TEXTURE_CUBE;
    chk(k_gfx_create_texture(&td).id == 0, "tex non-square cube");
    td.height = 8; td.kind = K_GFX_TEXTURE_3D; td.depth = 0;
    chk(k_gfx_create_texture(&td).id == 0, "tex 3d depth 0");
    td.kind = K_GFX_TEXTURE_2D; td.depth = 1; td.usage = 0;
    chk(k_gfx_create_texture(&td).id == 0, "tex usage 0");
    td.usage = K_GFX_COLOR_TARGET; td.format = K_GFX_DEPTH32F;
    chk(k_gfx_create_texture(&td).id == 0, "tex depth format with color usage");
    td.format = K_GFX_RGBA8; td.usage = K_GFX_DEPTH_TARGET;
    chk(k_gfx_create_texture(&td).id == 0, "tex color format with depth usage");
    td.usage = K_GFX_SAMPLED; td.samples = 4;
    chk(k_gfx_create_texture(&td).id == 0, "tex msaa sampled");
    td.samples = 1; td.format = K_GFX_BC1; td.usage = K_GFX_COLOR_TARGET;
    chk(k_gfx_create_texture(&td).id == 0, "tex compressed color_target");

    /* Valid textures: RGBA8, BGRA8, R8, MSAA2, MSAA4, DEPTH, RW storage tex, mipmapped */
    td.kind = K_GFX_TEXTURE_2D; td.format = K_GFX_RGBA8; td.usage = K_GFX_SAMPLED | K_GFX_COLOR_TARGET;
    td.width = 16; td.height = 16; td.depth = 1; td.mips = 1; td.samples = 1;
    k_gfx_texture tex_rgba = k_gfx_create_texture(&td);
    td.format = K_GFX_BGRA8;
    k_gfx_texture tex_bgra = k_gfx_create_texture(&td);
    td.format = K_GFX_R8;
    k_gfx_texture tex_r8 = k_gfx_create_texture(&td);
    td.format = K_GFX_RGBA8; td.usage = K_GFX_COLOR_TARGET; td.samples = 2;
    k_gfx_texture tex_ms2 = k_gfx_create_texture(&td);
    td.samples = 8;
    k_gfx_texture tex_ms8 = k_gfx_create_texture(&td);
    if (tex_ms8.id) k_gfx_release_texture(tex_ms8);
    td.samples = 4;
    k_gfx_texture tex_ms4 = k_gfx_create_texture(&td);
    td.format = K_GFX_DEPTH32F; td.usage = K_GFX_DEPTH_TARGET; td.samples = 4;
    k_gfx_texture tex_depth_ms4 = k_gfx_create_texture(&td);
    /* Unsupported format+usage hits gfx_fail L371; unsupported MSAA hits L377-379 */
    td.samples = 1; td.format = K_GFX_DEPTH24; td.usage = K_GFX_DEPTH_TARGET | K_GFX_COMPUTE_WRITE;
    (void)k_gfx_create_texture(&td);
    td.format = K_GFX_RGBA32F; td.usage = K_GFX_COLOR_TARGET; td.samples = 8;
    { k_gfx_texture t_ms_bad = k_gfx_create_texture(&td); if (t_ms_bad.id) k_gfx_release_texture(t_ms_bad); }
    td.format = K_GFX_R8; td.usage = K_GFX_COLOR_TARGET; td.samples = 8;
    { k_gfx_texture t_ms_bad2 = k_gfx_create_texture(&td); if (t_ms_bad2.id) k_gfx_release_texture(t_ms_bad2); }
#ifdef K_COVERAGE_BUILD
    setenv("K_FAULT_INJECT", "pkg.gfx.msaa_unsup", 1);
    chk(k_gfx_create_texture(&td).id == 0, "gfx fi msaa_unsup");
    unsetenv("K_FAULT_INJECT");
#endif
    td.samples = 1; td.format = K_GFX_DEPTH32F; td.usage = K_GFX_DEPTH_TARGET;
    k_gfx_texture tex_depth = k_gfx_create_texture(&td);
    td.format = K_GFX_RGBA8; td.usage = K_GFX_STORAGE_READ;
    k_gfx_texture tex_ro = k_gfx_create_texture(&td);
    td.format = K_GFX_RGBA8; td.usage = K_GFX_COMPUTE_READ;
    k_gfx_texture tex_comp_ro = k_gfx_create_texture(&td);
    td.format = K_GFX_RGBA8; td.usage = K_GFX_SAMPLED | K_GFX_COMPUTE_WRITE;
    k_gfx_texture tex_rw = k_gfx_create_texture(&td);
    td.usage = K_GFX_SAMPLED; td.mips = 0; td.width = 8; td.height = 8;
    k_gfx_texture tex_small = k_gfx_create_texture(&td);
    chk(tex_rgba.id != 0, "tex_rgba");
    chk(tex_bgra.id != 0, "tex_bgra");
    chk(tex_r8.id != 0, "tex_r8");
    chk(tex_ms4.id != 0, "tex_ms4");
    chk(tex_depth.id != 0, "tex_depth");
    chk(tex_ro.id != 0, "tex_ro");
    chk(tex_rw.id != 0, "tex_rw");
    chk(tex_small.id != 0, "tex_small");

    /* Texture region & bytes validation */
    uint8_t px[16 * 16 * 4];
    memset(px, 0x80, sizeof px);
    k_gfx_region reg;
    memset(&reg, 0, sizeof reg);
    reg.mip = 9;
    chk(k_gfx_update_texture(tex_rgba, &reg, (k_gfx_bytes){ px, sizeof px }) == 0, "update_tex bad mip");
    reg.mip = 0; reg.layer = 5;
    chk(k_gfx_update_texture(tex_rgba, &reg, (k_gfx_bytes){ px, sizeof px }) == 0, "update_tex bad layer");
    reg.layer = 0; reg.x = 12; reg.w = 8; reg.h = 8; reg.d = 1;
    chk(k_gfx_update_texture(tex_rgba, &reg, (k_gfx_bytes){ px, sizeof px }) == 0, "update_tex oob region");
    memset(&reg, 0, sizeof reg);
    chk(k_gfx_update_texture(tex_rgba, &reg, (k_gfx_bytes){ px, 10 }) == 0, "update_tex wrong byte count");
    chk(k_gfx_update_texture(tex_rgba, &reg, (k_gfx_bytes){ px, sizeof px }) == 1, "update_tex rgba ok");
    chk(k_gfx_update_texture(tex_bgra, &reg, (k_gfx_bytes){ px, sizeof px }) == 1, "update_tex bgra ok");
    chk(k_gfx_read_texture(tex_ms4, &reg, (k_gfx_bytes){ px, sizeof px }) == 0, "read_tex msaa misuse");
    chk(k_gfx_read_texture(tex_rgba, &reg, (k_gfx_bytes){ px, 10 }) == 0, "read_tex wrong bytes");

    /* Compressed texture partial update + readback misuse (BC1 supported on Apple Metal) */
    if (k_gfx_format_supported(K_GFX_BC1, K_GFX_SAMPLED)) {
        k_gfx_texture_desc ctd;
        memset(&ctd, 0, sizeof ctd);
        ctd.kind = K_GFX_TEXTURE_2D; ctd.format = K_GFX_BC1; ctd.usage = K_GFX_SAMPLED;
        ctd.width = 8; ctd.height = 8; ctd.depth = 1; ctd.mips = 1; ctd.samples = 1;
        k_gfx_texture tex_bc1 = k_gfx_create_texture(&ctd);
        if (tex_bc1.id) {
            k_gfx_region bad_r = { 0, 0, 1, 0, 4, 4, 1, 0 };
            bad_r.x = 1; bad_r.y = 0; bad_r.w = 4; bad_r.h = 4; bad_r.d = 1;
            chk(k_gfx_update_texture(tex_bc1, &bad_r, (k_gfx_bytes){ px, 8 }) == 0, "bc1 partial misuse");
            chk(k_gfx_read_texture(tex_bc1, &reg, (k_gfx_bytes){ px, 32 }) == 0, "bc1 readback misuse");
            k_gfx_generate_mips(tex_bc1); /* compressed generate_mips misuse */
            k_gfx_release_texture(tex_bc1);
        }
    }

    /* save_png (RGBA8, BGRA8, bad R8) + load_texture (PNG, PNG+MIPS+SRGB, BMP, missing) */
    char png_path[256], bgra_png[256], bmp_path[256];
    snprintf(png_path, sizeof png_path, "/tmp/k_gfx_cov_%d.png", (int)getpid());
    snprintf(bgra_png, sizeof bgra_png, "/tmp/k_gfx_cov_bgra_%d.png", (int)getpid());
    snprintf(bmp_path, sizeof bmp_path, "/tmp/k_gfx_cov_%d.bmp", (int)getpid());
    chk(k_gfx_save_png(tex_rgba, gbytes(png_path)) == 1, "save_png rgba");
    chk(k_gfx_save_png(tex_bgra, gbytes(bgra_png)) == 1, "save_png bgra");
    chk(k_gfx_save_png(tex_r8, gbytes(png_path)) == 0, "save_png r8 misuse");

    k_gfx_texture loaded1 = k_gfx_load_texture(gbytes(png_path), 0);
    k_gfx_texture loaded2 = k_gfx_load_texture(gbytes(png_path), K_GFX_LOAD_MIPS | K_GFX_LOAD_SRGB);
    chk(loaded1.id && loaded2.id, "load_texture png + mips/srgb");
    k_gfx_release_texture(loaded1);
    k_gfx_release_texture(loaded2);

    SDL_Surface *bmp_s = SDL_CreateSurface(8, 8, SDL_PIXELFORMAT_RGBA32);
    if (bmp_s) {
        SDL_SaveBMP(bmp_s, bmp_path);
        SDL_DestroySurface(bmp_s);
        k_gfx_texture loaded_bmp = k_gfx_load_texture(gbytes(bmp_path), 0);
        chk(loaded_bmp.id != 0, "load_texture bmp");
        k_gfx_release_texture(loaded_bmp);
    }
    chk(k_gfx_load_texture(gbytes("/tmp/no_such_k_gfx_file.png"), 0).id == 0, "load_texture missing");
    unlink(png_path); unlink(bgra_png); unlink(bmp_path);

    /* generate_mips misuse (1 mip) + release_texture screen misuse + release_sampler */
    k_gfx_generate_mips(tex_rgba);
    k_gfx_release_texture(k_gfx_screen());
    k_gfx_sampler_desc sd;
    memset(&sd, 0, sizeof sd);
    sd.min_filter = 99;
    chk(k_gfx_create_sampler(&sd).id == 0, "sampler invalid filter");
    sd.min_filter = K_GFX_LINEAR; sd.mag_filter = K_GFX_LINEAR;
    k_gfx_sampler smp = k_gfx_create_sampler(&sd);
    chk(smp.id != 0, "sampler created");

    /* 2d. Pipelines & shader blobs: all blend modes, INT/UINT inputs, sort, errors, compute */
    static const char *msl_vs =
        "#include <metal_stdlib>\nusing namespace metal;\n"
        "struct In { float2 p [[attribute(0)]]; int i1 [[attribute(1)]]; int2 i2 [[attribute(2)]]; "
        "int3 i3 [[attribute(3)]]; int4 i4 [[attribute(4)]]; uint u1 [[attribute(5)]]; "
        "uint2 u2 [[attribute(6)]]; uint3 u3 [[attribute(7)]]; uint4 u4 [[attribute(8)]]; "
        "float f1 [[attribute(9)]]; float3 f3 [[attribute(10)]]; };\n"
        "struct Out { float4 pos [[position]]; };\n"
        "vertex Out main0(In in [[stage_in]]) { Out o; o.pos = float4(in.p, 0.0, 1.0); return o; }\n";
    static const char *msl_vs_simple =
        "#include <metal_stdlib>\nusing namespace metal;\n"
        "struct Out { float4 pos [[position]]; };\n"
        "vertex Out main0(uint vid [[vertex_id]]) { Out o; o.pos = float4(0.0, 0.0, 0.0, 1.0); return o; }\n";
    static const char *msl_fs_simple =
        "#include <metal_stdlib>\nusing namespace metal;\n"
        "fragment float4 main0() { return float4(1.0, 0.0, 0.0, 1.0); }\n";
    static const char *msl_fs_ubo =
        "#include <metal_stdlib>\nusing namespace metal;\n"
        "struct U { float4 c; };\n"
        "fragment float4 main0(constant U& u [[buffer(0)]], texture2d<float> st [[texture(0)]], "
        "const device float4* sb [[buffer(1)]]) { return u.c + sb[0]; }\n";
    static const char *msl_cs =
        "#include <metal_stdlib>\nusing namespace metal;\n"
        "kernel void main0(device uint* out [[buffer(0)]], uint gid [[thread_position_in_grid]]) { out[gid] = gid; }\n";
    static const char *msl_bad = "not valid metal code @@@";

    /* Out-of-order inputs (loc 2 before loc 1) hits insertion sort swap AND every FLOAT/INT/UINT case */
    k_gfx_blob_input all_in[11] = {
        { 0, K_GFX_INPUT_FLOAT2 }, { 2, K_GFX_INPUT_INT2 }, { 1, K_GFX_INPUT_INT },
        { 3, K_GFX_INPUT_INT3 },   { 4, K_GFX_INPUT_INT4 }, { 5, K_GFX_INPUT_UINT },
        { 6, K_GFX_INPUT_UINT2 },  { 7, K_GFX_INPUT_UINT3 }, { 8, K_GFX_INPUT_UINT4 },
        { 9, K_GFX_INPUT_FLOAT },  { 10, K_GFX_INPUT_FLOAT3 }
    };
    OwnedBlob b_vs_all = make_msl_blob(K_GFX_STAGE_VERTEX, msl_vs, 11, all_in, 0, NULL, 0, 0, 0, 0, 0, 0, 0, 0);
    OwnedBlob b_vs = make_msl_blob(K_GFX_STAGE_VERTEX, msl_vs_simple, 0, NULL, 0, NULL, 0, 0, 0, 0, 0, 0, 0, 0);
    OwnedBlob b_fs = make_msl_blob(K_GFX_STAGE_FRAGMENT, msl_fs_simple, 0, NULL, 0, NULL, 0, 0, 0, 0, 0, 0, 0, 0);
    uint32_t ubo16[1] = { 16 };
    OwnedBlob b_fs_ubo = make_msl_blob(K_GFX_STAGE_FRAGMENT, msl_fs_ubo, 0, NULL, 1, ubo16, 0, 1, 0, 1, 0, 0, 0, 0);
    OwnedBlob b_cs = make_msl_blob(K_GFX_STAGE_COMPUTE, msl_cs, 0, NULL, 0, NULL, 0, 0, 0, 0, 1, 1, 1, 1);
    OwnedBlob b_bad_vs = make_msl_blob(K_GFX_STAGE_VERTEX, msl_bad, 0, NULL, 0, NULL, 0, 0, 0, 0, 0, 0, 0, 0);
    OwnedBlob b_bad_cs = make_msl_blob(K_GFX_STAGE_COMPUTE, msl_bad, 0, NULL, 0, NULL, 0, 0, 0, 0, 0, 1, 1, 1);

    k_gfx_pipeline_desc pd;
    memset(&pd, 0, sizeof pd);
    pd.instance_location = -1;

    /* Bad blobs & stage mismatches */
    chk(k_gfx_create_pipeline(gbytes("not-a-blob"), blob_bytes(b_fs), &pd).id == 0, "bad blob magic");
    OwnedBlob b_badver = make_msl_blob(K_GFX_STAGE_VERTEX, msl_vs_simple, 0, NULL, 0, NULL, 0, 0, 0, 0, 0, 0, 0, 0);
    ((k_gfx_blob_header *)b_badver.data)->version = 99;
    chk(k_gfx_create_pipeline(blob_bytes(b_badver), blob_bytes(b_fs), &pd).id == 0, "bad blob version");
    ((k_gfx_blob_header *)b_badver.data)->version = K_GFX_BLOB_VERSION;
    ((k_gfx_blob_header *)b_badver.data)->stage = 9;
    chk(k_gfx_create_pipeline(blob_bytes(b_badver), blob_bytes(b_fs), &pd).id == 0, "damaged blob stage");
    free(b_badver.data);
    chk(k_gfx_create_pipeline(blob_bytes(b_fs), blob_bytes(b_fs), &pd).id == 0, "wrong shader stage");
    chk(k_gfx_create_pipeline(blob_bytes(b_bad_vs), blob_bytes(b_fs), &pd).id == 0, "bad MSL compile");
    chk(k_gfx_create_compute_pipeline(blob_bytes(b_vs)).id == 0, "vertex shader as compute");
    chk(k_gfx_create_compute_pipeline(blob_bytes(b_bad_cs)).id == 0, "bad compute MSL");

    /* Bad PipelineDesc & bad format override */
    pd.primitive = 99;
    chk(k_gfx_create_pipeline(blob_bytes(b_vs), blob_bytes(b_fs), &pd).id == 0, "bad primitive");
    pd.primitive = K_GFX_TRIANGLES;
    pd.formats[1] = K_GFX_VERTEX_FLOAT; /* INT input overridden with FLOAT -> misuse */
    chk(k_gfx_create_pipeline(blob_bytes(b_vs_all), blob_bytes(b_fs), &pd).id == 0, "bad format override");
    pd.formats[1] = K_GFX_VERTEX_INT;
    pd.formats[5] = K_GFX_VERTEX_UINT;
    k_gfx_pipeline p_all = k_gfx_create_pipeline(blob_bytes(b_vs_all), blob_bytes(b_fs), &pd);
    chk(p_all.id != 0, "pipeline with all INT/UINT inputs created");

    /* Create pipelines with ALL 5 blend modes & draw with each */
    memset(&pd, 0, sizeof pd);
    pd.instance_location = -1;
    k_gfx_pipeline p_blends[5];
    for (int m = 0; m < 5; ++m) {
        pd.blend = m;
        p_blends[m] = k_gfx_create_pipeline(blob_bytes(b_vs), blob_bytes(b_fs), &pd);
        chk(p_blends[m].id != 0, "blend pipeline created");
    }
    pd.blend = 0; pd.depth_test = 1; pd.depth_write = 1;
    k_gfx_pipeline p_depth = k_gfx_create_pipeline(blob_bytes(b_vs), blob_bytes(b_fs), &pd);
    pd.depth_test = 0; pd.depth_write = 0;
    k_gfx_pipeline p_ubo = k_gfx_create_pipeline(blob_bytes(b_vs), blob_bytes(b_fs_ubo), &pd);
    k_gfx_compute_pipeline cp = k_gfx_create_compute_pipeline(blob_bytes(b_cs));
    chk(p_depth.id && p_ubo.id && cp.id, "depth, ubo, compute pipelines created");

    /* 2e. Render pass & draw misuse + happy paths (hits all of gfx_draw.c!) */
    k_gfx_end_pass(); /* outside pass */
    k_gfx_bind_pipeline(p_blends[0]);
    k_gfx_bind_vertex_buffer(0, vbuf, 0);
    k_gfx_bind_index_buffer(ibuf, 2, 0);
    k_gfx_bind_texture(99, 0, tex_rgba, smp); /* bad stage */
    k_gfx_bind_texture(K_GFX_FRAGMENT, 0, tex_rgba, smp); /* outside pass */
    k_gfx_bind_storage_texture(K_GFX_FRAGMENT, 0, tex_ro); /* outside pass */
    k_gfx_bind_storage_buffer(K_GFX_FRAGMENT, 0, vbuf); /* outside pass */
    k_gfx_push_uniforms(99, 0, (k_gfx_bytes){ bdata, 16 }); /* bad stage */
    k_gfx_push_uniforms(K_GFX_FRAGMENT, 0, (k_gfx_bytes){ bdata, 16 }); /* outside pass */
    k_gfx_viewport(0, 0, 16, 16); /* outside pass */
    k_gfx_scissor(0, 0, 16, 16); /* outside pass */
    k_gfx_end_compute(); /* outside compute */
    k_gfx_bind_compute_pipeline(cp); /* outside compute */
    k_gfx_dispatch(1, 1, 1); /* outside compute */

    /* begin_pass validation errors */
    k_gfx_pass_desc badp;
    memset(&badp, 0, sizeof badp);
    badp.color[0] = tex_ro; /* not COLOR_TARGET */
    chk(k_gfx_begin_pass(&badp) == 0, "begin_pass non-color target");
    badp.color[0] = tex_rgba; badp.mip = 5;
    chk(k_gfx_begin_pass(&badp) == 0, "begin_pass bad mip");
    badp.mip = 0; badp.color[1] = tex_ms4; /* sample mismatch */
    chk(k_gfx_begin_pass(&badp) == 0, "begin_pass sample mismatch");
    badp.color[1].id = 0; badp.color[0] = tex_ms4; badp.resolve[0] = tex_ms4; /* resolve must be 1 sample */
    chk(k_gfx_begin_pass(&badp) == 0, "begin_pass bad resolve");
    badp.color[0] = tex_rgba; badp.resolve[0].id = 0; badp.depth = tex_rgba; /* not DEPTH_TARGET */
    chk(k_gfx_begin_pass(&badp) == 0, "begin_pass non-depth target");
    badp.color[0] = tex_ms4; badp.depth = tex_depth; /* depth sample mismatch */
    chk(k_gfx_begin_pass(&badp) == 0, "begin_pass depth sample mismatch");

    /* Valid render pass: draw all 5 blend modes, test all in-pass misuses, storage tex/buf, uniforms, draw_indexed */
    k_gfx_pass_desc pass;
    memset(&pass, 0, sizeof pass);
    pass.color[0] = tex_rgba;
    pass.clear_color = 1;
    chk(k_gfx_begin_pass(&pass) == 1, "begin_pass tex_rgba");
    chk(k_gfx_begin_pass(&pass) == 0, "nested begin_pass misuse");
    chk(k_gfx_begin_compute((k_gfx_buffer_slice){ &cbuf, 1 }, (k_gfx_texture_slice){ NULL, 0 }) == 0, "begin_compute inside render pass");
    /* Copy inside pass misuse */
    chk(k_gfx_update_buffer(vbuf, 0, (k_gfx_bytes){ bdata, 16 }) == 0, "update_buffer inside pass");
    /* Depth pipeline on no-depth pass */
    k_gfx_bind_pipeline(p_depth);
    /* Vertex/index/texture/storage/uniform misuses inside pass */
    k_gfx_bind_vertex_buffer(5, vbuf, 0);
    k_gfx_bind_index_buffer(ibuf, 3, 0);
    k_gfx_bind_texture(K_GFX_FRAGMENT, 0, tex_ms4, smp); /* not SAMPLED */
    k_gfx_bind_storage_texture(K_GFX_FRAGMENT, 0, tex_rgba); /* not STORAGE_READ */
    k_gfx_bind_storage_buffer(K_GFX_FRAGMENT, 0, ibuf); /* not STORAGE */
    /* Valid bindings + all 5 blend modes + draw & draw_indexed */
    for (int m = 0; m < 5; ++m) {
        k_gfx_bind_pipeline(p_blends[m]);
        k_gfx_draw(3, 1, 0, 0);
    }
    k_gfx_draw(-1, 1, 0, 0); /* negative count */
    k_gfx_draw_indexed(3, 1, 0, 0, 0); /* no index buffer */
    k_gfx_bind_index_buffer(ibuf, 2, 0);
    k_gfx_draw_indexed(-1, 1, 0, 0, 0); /* negative index count */
    /* UBO + storage texture + storage buffer binding & mismatch + missing vertex buffer + 0-byte uniform */
    k_gfx_bind_pipeline(p_all);
    k_gfx_draw(3, 1, 0, 0); /* hits missing vertex buffer 0 (gfx_draw.c L359-360) */
    k_gfx_bind_pipeline(p_ubo);
    k_gfx_draw(3, 1, 0, 0); /* missing storage/uniform */
    k_gfx_push_uniforms(K_GFX_FRAGMENT, 0, (k_gfx_bytes){ bdata, 0 }); /* 0 bytes (L289-291) */
    k_gfx_push_uniforms(K_GFX_FRAGMENT, 0, (k_gfx_bytes){ bdata, 8 }); /* wrong size (8 vs 16) */
    k_gfx_push_uniforms(K_GFX_FRAGMENT, 0, (k_gfx_bytes){ bdata, 16 });
    k_gfx_bind_storage_texture(K_GFX_FRAGMENT, 0, tex_ro);
    k_gfx_bind_storage_buffer(K_GFX_FRAGMENT, 0, vbuf);
    k_gfx_draw(3, 1, 0, 0);
    k_gfx_end_pass();

    /* MSAA resolve pass -> second MSAA pass without clear_color / clear_depth hits gfx_draw.c L41-42 & L97-98 */
    if (tex_ms4.id && tex_depth_ms4.id) {
        k_gfx_pass_desc mp;
        memset(&mp, 0, sizeof mp);
        mp.color[0] = tex_ms4; mp.resolve[0] = tex_rgba; mp.depth = tex_depth_ms4;
        mp.clear_color = 1; mp.clear_depth = 1;
        if (k_gfx_begin_pass(&mp)) k_gfx_end_pass();
        mp.resolve[0].id = 0; mp.clear_color = 0; mp.clear_depth = 1;
        chk(k_gfx_begin_pass(&mp) == 0, "msaa resolved color without clear");
        mp.clear_color = 1; mp.clear_depth = 0;
        chk(k_gfx_begin_pass(&mp) == 0, "msaa resolved depth without clear");
    }

    /* Draw p_blends[0] into >8 different target format combinations -> hits GFX_MAX_VARIANTS overflow! */
    int32_t var_fmts[] = { K_GFX_BGRA8, K_GFX_RGBA8_SRGB, K_GFX_R8, K_GFX_RG8,
                           K_GFX_RGBA16F, K_GFX_RGBA32F, K_GFX_R16F, K_GFX_RG16F, K_GFX_R32F };
    for (size_t i = 0; i < sizeof(var_fmts) / sizeof(var_fmts[0]); ++i) {
        k_gfx_texture_desc vtd;
        memset(&vtd, 0, sizeof vtd);
        vtd.kind = K_GFX_TEXTURE_2D; vtd.format = var_fmts[i]; vtd.usage = K_GFX_COLOR_TARGET;
        vtd.width = 4; vtd.height = 4; vtd.depth = 1; vtd.mips = 1; vtd.samples = 1;
        k_gfx_texture vt = k_gfx_create_texture(&vtd);
        if (vt.id) {
            k_gfx_pass_desc vp;
            memset(&vp, 0, sizeof vp);
            vp.color[0] = vt;
            if (k_gfx_begin_pass(&vp)) {
                k_gfx_bind_pipeline(p_blends[0]);
                k_gfx_end_pass();
            }
            k_gfx_release_texture(vt);
        }
    }

    /* Compute pass validation + valid dispatch + release_compute_pipeline */
    k_gfx_buffer nine_bufs[9] = { cbuf, cbuf, cbuf, cbuf, cbuf, cbuf, cbuf, cbuf, cbuf };
    chk(k_gfx_begin_compute((k_gfx_buffer_slice){ nine_bufs, 9 }, (k_gfx_texture_slice){ NULL, 0 }) == 0, "compute >8 rw bufs");
    chk(k_gfx_begin_compute((k_gfx_buffer_slice){ &vbuf, 1 }, (k_gfx_texture_slice){ NULL, 0 }) == 0, "compute non-rw buf");
    chk(k_gfx_begin_compute((k_gfx_buffer_slice){ NULL, 0 }, (k_gfx_texture_slice){ &tex_rgba, 1 }) == 0, "compute non-rw tex");
    chk(k_gfx_begin_compute((k_gfx_buffer_slice){ NULL, 0 }, (k_gfx_texture_slice){ &tex_rw, 1 }) == 1, "compute 0 rw_buf 1 rw_tex");
    k_gfx_bind_compute_pipeline(cp); /* mismatch: cp writes 1 buf, 0 tex */
    k_gfx_dispatch(1, 1, 1); /* no compute pipeline bound (L470-472) */
    if (tex_comp_ro.id) k_gfx_bind_storage_texture(K_GFX_COMPUTE, 0, tex_comp_ro); /* L252 */
    k_gfx_end_compute();
    chk(k_gfx_begin_compute((k_gfx_buffer_slice){ &cbuf, 1 }, (k_gfx_texture_slice){ NULL, 0 }) == 1, "compute 1 rw_buf");
    k_gfx_bind_compute_pipeline(cp);
    k_gfx_dispatch(-1, 1, 1); /* negative dispatch misuse (L474-476) */
    k_gfx_dispatch(0, 1, 1); /* zero dispatch */
    k_gfx_dispatch(1, 1, 1);
    k_gfx_end_compute();

    /* Wave C5: exercise assert handler, unknown input format, pipeline/compute/present/cursor/fullscreen/device_lost seams BEFORE QUIT */
    {
        SDL_AssertData ad;
        memset(&ad, 0, sizeof ad);
        ad.condition = "cov_assert";
        ad.filename = __FILE__;
        ad.linenum = __LINE__;
        ad.function = __func__;
        (void)SDL_ReportAssertion(&ad, __func__, __FILE__, __LINE__);

        k_gfx_blob_input bad_in = { 0, 99 };
        OwnedBlob b_vs_badin = make_msl_blob(K_GFX_STAGE_VERTEX, msl_vs, 1, &bad_in, 0, NULL, 0, 0, 0, 0, 0, 0, 0, 0);
        k_gfx_pipeline_desc pd_badin;
        memset(&pd_badin, 0, sizeof pd_badin);
        pd_badin.instance_location = -1;
        k_gfx_pipeline p_badin = k_gfx_create_pipeline(blob_bytes(b_vs_badin), blob_bytes(b_fs), &pd_badin);
        if (p_badin.id) k_gfx_release_pipeline(p_badin);
        free(b_vs_badin.data);
    }
#ifdef K_COVERAGE_BUILD
    {
        /* no_shader_fmt & compute_table & create_pipe (gfx_pipeline.c:120-121, 374-376, 467-469) */
        setenv("K_FAULT_INJECT", "pkg.gfx.no_shader_fmt", 1);
        chk(k_gfx_create_compute_pipeline(blob_bytes(b_cs)).id == 0, "gfx fi no_shader_fmt");
        setenv("K_FAULT_INJECT", "pkg.gfx.compute_table", 1);
        chk(k_gfx_create_compute_pipeline(blob_bytes(b_cs)).id == 0, "gfx fi compute_table");
        unsetenv("K_FAULT_INJECT");

        k_gfx_pipeline_desc pd_fi;
        memset(&pd_fi, 0, sizeof pd_fi);
        pd_fi.instance_location = -1;
        k_gfx_pipeline p_fi = k_gfx_create_pipeline(blob_bytes(b_vs), blob_bytes(b_fs), &pd_fi);
        if (p_fi.id) {
            k_gfx_pass_desc fpass;
            memset(&fpass, 0, sizeof fpass);
            fpass.color[0] = k_gfx_screen();
            if (k_gfx_begin_pass(&fpass)) {
                setenv("K_FAULT_INJECT", "pkg.gfx.create_pipe", 1);
                k_gfx_bind_pipeline(p_fi);
                unsetenv("K_FAULT_INJECT");
                k_gfx_end_pass();
            }
            k_gfx_release_pipeline(p_fi);
        }

        /* Windowed fullscreen_fail, mouse_rel_fail, cursor_vis_fail, win_size_zero, present_fail + expose retries */
        setenv("K_FAULT_INJECT", "pkg.gfx.fullscreen_fail", 1);
        chk(k_gfx_set_fullscreen(1) == 0, "gfx fi fullscreen_fail");
        unsetenv("K_FAULT_INJECT");
        memset(&ev, 0, sizeof ev);
        ev.type = SDL_EVENT_WINDOW_FOCUS_GAINED;
        wins = SDL_GetWindows(NULL);
        if (wins && wins[0]) ev.window.windowID = SDL_GetWindowID(wins[0]);
        SDL_free(wins);
        SDL_PushEvent(&ev);
        (void)k_gfx_frame();
        setenv("K_FAULT_INJECT", "pkg.gfx.mouse_rel_fail", 1);
        chk(k_gfx_set_mouse_relative(1) == 0, "gfx fi mouse_rel_fail");
        setenv("K_FAULT_INJECT", "pkg.gfx.cursor_vis_fail", 1);
        chk(k_gfx_set_cursor_visible(0) == 0, "gfx fi cursor_vis_fail");
        setenv("K_FAULT_INJECT", "pkg.gfx.win_size_zero", 1);
        memset(&ev, 0, sizeof ev);
        ev.type = SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED;
        wins = SDL_GetWindows(NULL);
        if (wins && wins[0]) ev.window.windowID = SDL_GetWindowID(wins[0]);
        SDL_free(wins);
        SDL_PushEvent(&ev);
        (void)k_gfx_frame();
        setenv("K_FAULT_INJECT", "pkg.gfx.present_fail", 1);
        k_gfx_pass_desc pp;
        memset(&pp, 0, sizeof pp);
        pp.color[0] = k_gfx_screen();
        pp.clear_color = 1;
        if (k_gfx_begin_pass(&pp)) k_gfx_end_pass();
        (void)k_gfx_frame();
        (void)k_gfx_frame();
        /* upload_tex inside k_gfx_load_texture (gfx_resources.c:464-467 & 638-640) */
        SDL_Surface *usurf = SDL_CreateSurface(4, 4, SDL_PIXELFORMAT_RGBA32);
        if (usurf) {
            SDL_SaveBMP(usurf, "/tmp/k_gfx_fi_upload.bmp");
            SDL_DestroySurface(usurf);
            setenv("K_FAULT_INJECT", "pkg.gfx.upload_tex", 1);
            chk(k_gfx_load_texture(gbytes("/tmp/k_gfx_fi_upload.bmp"), 0).id == 0, "gfx fi load_tex upload fail");
            unsetenv("K_FAULT_INJECT");
            unlink("/tmp/k_gfx_fi_upload.bmp");
        }
        /* device_lost inside gfx_sdl_fail */
        k_gfx_texture_desc huge_td;
        memset(&huge_td, 0, sizeof huge_td);
        huge_td.kind = K_GFX_TEXTURE_2D; huge_td.format = K_GFX_RGBA8; huge_td.usage = K_GFX_SAMPLED;
        huge_td.width = 1 << 20; huge_td.height = 1 << 20; huge_td.depth = 1; huge_td.mips = 1; huge_td.samples = 1;
        setenv("K_FAULT_INJECT", "pkg.gfx.device_lost", 1);
        chk(k_gfx_create_texture(&huge_td).id == 0, "gfx fi device_lost");
        unsetenv("K_FAULT_INJECT");
    }
#endif

    k_gfx_release_pipeline(p_all);
    for (int m = 0; m < 5; ++m) k_gfx_release_pipeline(p_blends[m]);
    k_gfx_release_pipeline(p_depth);
    k_gfx_release_pipeline(p_ubo);
    k_gfx_release_compute_pipeline(cp);
    k_gfx_release_sampler(smp);
    k_gfx_release_texture(tex_rgba); k_gfx_release_texture(tex_bgra); k_gfx_release_texture(tex_r8);
    if (tex_ms2.id) k_gfx_release_texture(tex_ms2);
    if (tex_depth_ms4.id) k_gfx_release_texture(tex_depth_ms4);
    if (tex_comp_ro.id) k_gfx_release_texture(tex_comp_ro);
    k_gfx_release_texture(tex_ms4); k_gfx_release_texture(tex_depth);
    k_gfx_release_texture(tex_ro); k_gfx_release_texture(tex_rw); k_gfx_release_texture(tex_small);
    k_gfx_release_buffer(vbuf); k_gfx_release_buffer(ibuf); k_gfx_release_buffer(cbuf);
    free(b_vs_all.data); free(b_vs.data); free(b_fs.data); free(b_fs_ubo.data);
    free(b_cs.data); free(b_bad_vs.data); free(b_bad_cs.data);

    /* Push QUIT event and close */
    memset(&ev, 0, sizeof ev); ev.type = SDL_EVENT_QUIT; SDL_PushEvent(&ev);
    chk(k_gfx_frame() == 0, "frame returns 0 on SDL_EVENT_QUIT");

    /* Fault-injected gfx OOM / SDL / handle-table error paths (inside open device, then closed) */
#ifdef K_COVERAGE_BUILD
    k_gfx_texture_desc ftd;
    memset(&ftd, 0, sizeof ftd);
    ftd.kind = K_GFX_TEXTURE_2D; ftd.format = K_GFX_RGBA8; ftd.usage = K_GFX_SAMPLED;
    ftd.width = 4; ftd.height = 4; ftd.depth = 1; ftd.mips = 1; ftd.samples = 1;
    uint8_t px64[64] = { 0 };
    k_gfx_sampler_desc fsd;
    memset(&fsd, 0, sizeof fsd);

    setenv("K_FAULT_INJECT", "pkg.gfx.create_buf", 1);
    chk(k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 16, (k_gfx_bytes){ NULL, 0 }).id == 0, "gfx fi create_buf");
    setenv("K_FAULT_INJECT", "pkg.gfx.buf_table", 1);
    chk(k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 16, (k_gfx_bytes){ NULL, 0 }).id == 0, "gfx fi buf_table");
    setenv("K_FAULT_INJECT", "pkg.gfx.upload_buf", 1);
    chk(k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 16, (k_gfx_bytes){ px64, 16 }).id == 0, "gfx fi upload_buf");
    setenv("K_FAULT_INJECT", "pkg.gfx.create_tex", 1);
    chk(k_gfx_create_texture(&ftd).id == 0, "gfx fi create_tex");
    setenv("K_FAULT_INJECT", "pkg.gfx.tex_table", 1);
    chk(k_gfx_create_texture(&ftd).id == 0, "gfx fi tex_table");
    unsetenv("K_FAULT_INJECT");
    k_gfx_texture ftex = k_gfx_create_texture(&ftd);
    chk(ftex.id != 0, "gfx fi ftex created");
    k_gfx_region freg = { 0, 0, 0, 4, 4, 1, 0, 0 };
    setenv("K_FAULT_INJECT", "pkg.gfx.upload_tex", 1);
    chk(k_gfx_update_texture(ftex, &freg, (k_gfx_bytes){ px64, 64 }) == 0, "gfx fi upload_tex");
    unsetenv("K_FAULT_INJECT");
    k_gfx_release_texture(ftex);
    /* Write a tiny temp BMP for convert_img failure */
    SDL_Surface *fsurf = SDL_CreateSurface(4, 4, SDL_PIXELFORMAT_RGBA32);
    if (fsurf) {
        SDL_SaveBMP(fsurf, "/tmp/k_gfx_fi_test.bmp");
        SDL_DestroySurface(fsurf);
        setenv("K_FAULT_INJECT", "pkg.gfx.convert_img", 1);
        chk(k_gfx_load_texture(gbytes("/tmp/k_gfx_fi_test.bmp"), 0).id == 0, "gfx fi convert_img");
        unsetenv("K_FAULT_INJECT");
        unlink("/tmp/k_gfx_fi_test.bmp");
    }
    setenv("K_FAULT_INJECT", "pkg.gfx.create_smp", 1);
    chk(k_gfx_create_sampler(&fsd).id == 0, "gfx fi create_smp");
    setenv("K_FAULT_INJECT", "pkg.gfx.smp_table", 1);
    chk(k_gfx_create_sampler(&fsd).id == 0, "gfx fi smp_table");
    setenv("K_FAULT_INJECT", "pkg.gfx.device_lost", 1);
    chk(k_gfx_frame() == 0, "gfx fi device_lost");
    unsetenv("K_FAULT_INJECT");
    k_gfx_close();

    /* Fault-injected gfx_open failure paths (window_only + GPU open) */
    setenv("K_FAULT_INJECT", "pkg.gfx.winonly_win", 1);
    chk(k_gfx_open(gbytes("fi"), 64, 64, K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_ONLY) == 0, "gfx fi winonly_win");
    setenv("K_FAULT_INJECT", "pkg.gfx.winonly_native", 1);
    chk(k_gfx_open(gbytes("fi"), 64, 64, K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_ONLY) == 0, "gfx fi winonly_native");
    setenv("K_FAULT_INJECT", "pkg.gfx.open_win", 1);
    chk(k_gfx_open(gbytes("fi"), 64, 64, K_GFX_WINDOW_HIDDEN) == 0, "gfx fi open_win");
    setenv("K_FAULT_INJECT", "pkg.gfx.open_screen", 1);
    chk(k_gfx_open(gbytes("fi"), 64, 64, K_GFX_WINDOW_HIDDEN) == 0, "gfx fi open_screen");
    setenv("K_FAULT_INJECT", "pkg.gfx.no_gpu_device", 1);
    chk(k_gfx_open_headless(32, 32, 0) == 0, "gfx fi no_gpu_device");
    unsetenv("K_FAULT_INJECT");
    if (k_gfx_open(gbytes("clip"), 32, 32, K_GFX_WINDOW_HIDDEN | K_GFX_WINDOW_ONLY)) {
        (void)k_gfx_set_clipboard(gbytes("hello"));
        k_gfx_close();
    }
    /* Fresh headless open with screen_tex_table exercises gfx_device.c:240-242, 270, 295 */
    setenv("K_FAULT_INJECT", "pkg.gfx.screen_tex_table", 1);
    chk(k_gfx_open_headless(32, 32, 0) == 0, "gfx fi screen_tex_table on open");
    unsetenv("K_FAULT_INJECT");
    chk(k_gfx_open_headless(32, 32, 0) == 1, "gfx reopen headless for depth & table_full");
    chk(k_gfx_save_png(k_gfx_screen(), gbytes(png_path)) == 1, "save_png headless screen opaque alpha");
    unlink(png_path);
    setenv("K_FAULT_INJECT", "pkg.gfx.device_lost", 1);
    chk(k_gfx_save_png(k_gfx_screen(), gbytes("/nonexistent_dir_k_gfx/lost.png")) == 0, "gfx fi device_lost via save_png");
    unsetenv("K_FAULT_INJECT");
    setenv("K_FAULT_INJECT", "pkg.gfx.screen_tex_table", 1);
    chk(k_gfx_screen_depth().id == 0, "gfx fi screen_tex_table on depth");
    setenv("K_FAULT_INJECT", "pkg.gfx.table_full", 1);
    chk(k_gfx_create_buffer(K_GFX_BUFFER_VERTEX, 16, (k_gfx_bytes){ NULL, 0 }).id == 0, "gfx fi table_full");
    unsetenv("K_FAULT_INJECT");
#endif
    k_gfx_close();
}

int main(void) {
    run_audio_package_tests();
    run_gfx_package_tests();
    run_ui_package_tests();
    run_physics_package_tests();
    printf("packages_unit_test ok\n");
    return 0;
}
