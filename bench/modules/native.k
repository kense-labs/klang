// Benchmarks for the delivered native packages. Each trial opens and closes its resources.
import std;
import os;
import vec;
import audio;
import gfx;
import physics;
import ui;

fn audio_frames(blocks: i64) -> i64 {
    assert(audio::open_offline(48000));
    var pcm: f32[>..] = [];
    for i in 4096 { pcm.push((i % 31) / 64.0); }
    let sound = audio::create_sound(pcm);
    assert(sound.id != 0);
    for i in 32 { assert(audio::play(sound, 0.03125, 0.0, 1.0, true).id != 0); }
    var output: f32[>..] = [];
    output.resize(2048, 0.0);
    var checksum: i64 = 0;
    for i in blocks {
        assert(audio::render(output));
        for v in output { checksum += (v * 64.0) as! i64; }
    }
    audio::close();
    checksum
}

fn gpu_frames(blocks: i64) -> i64 {
    assert(gfx::open_headless(128, 128));
    let target = gfx::screen();
    var checksum: i64 = 0;
    for frame in blocks {
        let shade: f32 = if frame % 2 == 0 { 0.0 } else { 1.0 };
        assert(gfx::begin_screen(float4 { shade, shade, shade, 1.0 }));
        gfx::end_pass();
        let pixels = gfx::read_pixels(target);
        assert(pixels.len == 128 * 128 * 4 && pixels[pixels.len - 1] == 255);
        checksum += pixels[0] as i64 + pixels[pixels.len - 4];
    }
    gfx::close();
    checksum
}

fn physics_steps(steps: i64) -> i64 {
    let world = physics::create_world(physics::WorldDef { workers: 1 });
    assert(physics::is_valid(world));
    let floor = physics::create_body(world, physics::BodyDef { position: float3 { 0.0, -1.0, 0.0 } });
    assert(physics::create_box_shape(floor, physics::ShapeDef {}, float3 { 30.0, 1.0, 30.0 }).id != 0);
    var bodies: physics::Body[>..] = [];
    for i in 64 {
        let body = physics::create_body(world, physics::BodyDef {
            body_type: physics::DYNAMIC,
            position: float3 { 1.1 * (i % 8), 1.0 + 1.05 * (i / 8), 0.0 }
        });
        assert(physics::create_box_shape(body, physics::ShapeDef {}, float3 { 0.5, 0.5, 0.5 }).id != 0);
        bodies.push(body);
    }
    for i in steps { physics::step(world, 1.0 / 60.0, 4); }
    var checksum: i64 = 0;
    for b in bodies { checksum += (physics::position(b).y * 1000.0) as! i64; }
    physics::destroy(world);
    checksum
}

fn ui_frames(frames: i64) -> i64 {
    let ctx = ui::create(13.0);
    var checksum: i64 = 0;
    for frame in frames {
        ui::input_begin(ctx);
        ui::input_motion(ctx, 12 + frame % 50, 30);
        ui::input_end(ctx);
        if ui::begin(ctx, "Perf", ui::rect(0, 0, 640, 480), ui::WINDOW_NO_SCROLLBAR) {
            ui::layout_row_dynamic(ctx, 18.0, 4);
            for i in 80 {
                if i % 2 == 0 { ui::label(ctx, "row", ui::TEXT_LEFT); }
                else { let _ = ui::button_label(ctx, "action"); }
            }
        }
        ui::end(ctx);
        let commands = ui::commands(ctx);
        assert(commands.len >= 80);
        checksum += commands.len;
        ui::clear(ctx);
    }
    ui::destroy(ctx);
    checksum
}

fn main() {
    let argv = args();
    assert(argv.len == 3);
    let n, ok = parse_int(argv[2]);
    assert(ok && n > 0);
    if argv[1] == "audio" { print(audio_frames(n)); }
    else if argv[1] == "gpu" { print(gpu_frames(n)); }
    else if argv[1] == "physics" { print(physics_steps(n)); }
    else if argv[1] == "ui" { print(ui_frames(n)); }
    else { exit(2); }
}
