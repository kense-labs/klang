/* Rust's calls into the same C package builds used by the K executable. */
#include "audio_api.h"
#include "gfx_api.h"
#include "physics_api.h"
#include "ui_api.h"
#include <assert.h>
#include <stdlib.h>

void perf_gpu_open(void) {
    assert(k_gfx_open_headless(128, 128, 0));
}
int64_t perf_gpu_frame(int64_t frame) {
    uint8_t px[128 * 128 * 4];
    float shade = frame % 2 == 0 ? 0.0f : 1.0f;
    k_gfx_texture target = k_gfx_screen();
    k_gfx_pass_desc pass = {
        .color = {target}, .depth = k_gfx_screen_depth(),
        .clear_color = 1, .clear_depth = 1,
        .color_value = {shade, shade, shade, 1.0f}, .depth_value = 1.0f
    };
    assert(k_gfx_begin_pass(&pass));
    k_gfx_end_pass();
    k_gfx_region region = {0};
    assert(k_gfx_read_texture(target, &region, (k_gfx_bytes){px, sizeof(px)}));
    assert(px[sizeof(px) - 1] == 255);
    return px[0] + px[sizeof(px) - 4];
}
void perf_gpu_close(void) { k_gfx_close(); }

static k_phys_world world;
static k_phys_body bodies[64];
void perf_physics_open(void) {
    k_phys_world_def wd = k_phys_default_world_def();
    wd.workers = 1;
    world = k_phys_create_world(wd);
    assert(k_phys_world_is_valid(world));
    k_phys_body_def bd = k_phys_default_body_def();
    bd.position = (k_phys_float3){0.0f, -1.0f, 0.0f};
    k_phys_body floor = k_phys_create_body(world, bd);
    k_phys_transform frame = {.q = {0, 0, 0, 1}};
    k_phys_shape_def sd = k_phys_default_shape_def();
    assert(k_phys_create_box_shape(floor, sd, (k_phys_float3){30, 1, 30}, frame).id);
    for (int i = 0; i < 64; i++) {
        bd.body_type = K_PHYS_DYNAMIC;
        bd.position = (k_phys_float3){1.1f * (i % 8), 1.0f + 1.05f * (i / 8), 0.0f};
        bodies[i] = k_phys_create_body(world, bd);
        assert(k_phys_create_box_shape(bodies[i], sd, (k_phys_float3){.5f, .5f, .5f}, frame).id);
    }
}
void perf_physics_step(void) { k_phys_world_step(world, 1.0f / 60.0f, 4); }
int64_t perf_physics_close(void) {
    int64_t sum = 0;
    for (int i = 0; i < 64; i++) sum += (int64_t)(k_phys_body_position(bodies[i]).y * 1000.0f);
    k_phys_world_destroy(world);
    return sum;
}

static k_ui_context ui_context;
void perf_ui_open(void) { ui_context = k_ui_create_default_context(13.0f); }
int64_t perf_ui_frame(int64_t frame) {
    static uint8_t title[] = "Perf", row[] = "row", action[] = "action";
    k_ui_input_begin(ui_context);
    k_ui_input_motion(ui_context, 12 + frame % 50, 30);
    k_ui_input_end(ui_context);
    if (k_ui_begin(ui_context, (k_ui_bytes){title, 4}, (k_ui_rect){0, 0, 640, 480}, 32)) {
        k_ui_layout_row_dynamic(ui_context, 18.0f, 4);
        for (int i = 0; i < 80; i++) {
            if (i % 2 == 0) k_ui_label(ui_context, (k_ui_bytes){row, 3}, 17);
            else k_ui_button_label(ui_context, (k_ui_bytes){action, 6});
        }
    }
    k_ui_end(ui_context);
    k_ui_command commands[512] = {0};
    int64_t count = k_ui_commands(ui_context, (k_ui_command_slice){NULL, 0});
    assert(count >= 80 && count <= 512);
    assert(k_ui_commands(ui_context, (k_ui_command_slice){commands, count}) == count);
    k_ui_clear(ui_context);
    return count;
}
void perf_ui_close(void) { k_ui_destroy_context(ui_context); }

void perf_audio_open(void) {
    float pcm[4096];
    assert(k_audio_open(48000, 1));
    for (int i = 0; i < 4096; i++) pcm[i] = (i % 31) / 64.0f;
    k_audio_sound snd = k_audio_create_sound((k_audio_f32_slice){pcm, 4096}, 48000, 1);
    assert(snd.id);
    for (int i = 0; i < 32; i++) assert(k_audio_play(snd, .03125f, 0, 1, 1).id);
}
int64_t perf_audio_block(void) {
    float out[2048];
    assert(k_audio_render((k_audio_f32_slice){out, 2048}));
    int64_t sum = 0;
    for (int i = 0; i < 2048; i++) sum += (int64_t)(out[i] * 64.0f);
    return sum;
}
void perf_audio_close(void) { k_audio_close(); }
