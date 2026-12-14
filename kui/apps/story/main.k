// KUI Story Host binary (`kui-story`) — native Metal/Vulkan/D3D12 desktop window,
// headless smoke runner, all-397 sweep, and headless GPU PNG screenshot exporter.
// Preview = Source: imports `kui` directly from `../../registry`.

import std;
import os;
import kgpui from "../../vendor/kgpui";
import kgpui.desktop;
import kgpui.browser;
import kui from "../../registry";
import kui.components.mod;
import kui.engine.gpu;
import .gallery;
import .host;

fn parse_i64_str(s: const u8[:], fallback: i64) -> i64 {
    if s.len == 0 { return fallback; }
    var v: i64 = 0;
    for i in 0..s.len {
        let ch = s[i];
        if ch < '0' || ch > '9' { return fallback; }
        v = v * 10 + (ch - '0');
    }
    if v <= 0 { return fallback; }
    v
}

fn run_smoke() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.begin_frame(720.0, 420.0, 1.0);
    var g = kui_story::gallery_new();
    let root = g.render_gallery(ui);
    kui_ui::finish_frame(ui, dl, root.idx);
    assert(dl.ops.len > 10);
    assert(kui_ui::drawlist_has_text(dl, "KUI"));
    write_stdout("kui-story smoke ok\n");
}

fn run_all_smoke() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    let ids = kui::all_component_ids();
    for id in ids {
        ui.begin_frame(800.0, 500.0, 1.0);
        var h = kui_story::story_host_new(id, false);
        let root = h.render_story(ui);
        kui_ui::finish_frame(ui, dl, root.idx);
        assert(dl.ops.len > 0);
        ui.clear_events();
    }
    write_stdout(str("kui-story all-smoke ok (", ids.len, " stories verified)\n"));
}

fn main() {
    let argv = args();
    var mode_native = false;
    var mode_all_smoke = false;
    var mode_screenshot = false;
    var mode_kgpui_scene = false;
    var mode_dump_all = false;
    var dump_dir: u8[..256] = [];
    var story_id: u8[..128] = [];
    story_id.append("gallery");
    var out_png: u8[..256] = [];
    var dark = false;
    var zh = false;
    var accent: u8[..64] = [];
    var width: i64 = 720;
    var height: i64 = 440;

    var i: i64 = 1;
    while i < argv.len {
        let a = argv[i];
        if a == "--native" {
            mode_native = true;
            if i + 1 < argv.len && argv[i + 1][0] != '-' {
                story_id.resize(0);
                story_id.append(argv[i + 1]);
                i += 2;
            } else {
                i += 1;
            }
        } else if a == "--all-smoke" {
            mode_all_smoke = true;
            i += 1;
        } else if a == "--dump-all" && i + 1 < argv.len {
            mode_dump_all = true;
            dump_dir.resize(0);
            dump_dir.append(argv[i + 1]);
            i += 2;
        } else if a == "--screenshot" && i + 2 < argv.len {
            mode_screenshot = true;
            story_id.resize(0);
            story_id.append(argv[i + 1]);
            out_png.resize(0);
            out_png.append(argv[i + 2]);
            i += 3;
        } else if a == "--kgpui-scene" && i + 2 < argv.len {
            mode_kgpui_scene = true;
            story_id.resize(0);
            story_id.append(argv[i + 1]);
            out_png.resize(0);
            out_png.append(argv[i + 2]);
            i += 3;
        } else if a == "--dark" {
            dark = true;
            i += 1;
        } else if a == "--zh" {
            zh = true;
            i += 1;
        } else if a == "--accent" && i + 1 < argv.len {
            accent.resize(0);
            accent.append(argv[i + 1]);
            i += 2;
        } else if (a == "--width" || a == "--w") && i + 1 < argv.len {
            width = parse_i64_str(argv[i + 1], width);
            i += 2;
        } else if (a == "--height" || a == "--h") && i + 1 < argv.len {
            height = parse_i64_str(argv[i + 1], height);
            i += 2;
        } else {
            story_id.resize(0);
            story_id.append(a);
            i += 1;
        }
    }

    if mode_all_smoke {
        run_all_smoke();
        return;
    }

    if mode_dump_all {
        let ids = kui::all_component_ids();
        let ok = kui_ui::render_headless_batch(width, height, 1.0, ids.len) { idx, u, path_buf =>
            let cid = ids[idx];
            kui::reset_theme();
            kui::init(u);
            if dark { kui::theme_global_mut().set_mode(kui::ThemeMode.Dark); }
            if accent.len > 0 { kui::theme_global_mut().set_accent(kui::accent_by_name(accent)); }
            kui::sync_theme_to_ui(u);
            u.chinese = zh;
            if path_buf.len == 0 {
                let d0 = (idx / 100) % 10;
                let d1 = (idx / 10) % 10;
                let d2 = idx % 10;
                path_buf.append(str(dump_dir, "/", d0, d1, d2, "_", cid, ".png"));
            }
            var h = kui_story::story_host_new(cid, false);
            h.render_story(u)
        };
        if !ok { abort("failed batch screenshot render"); }
        write_stdout(str("dumped ", ids.len, " screenshots to ", dump_dir, "\n"));
        return;
    }

    if !mode_native && !mode_screenshot && !mode_kgpui_scene {
        write_stderr("kui-story: use --native [id] for a desktop window, --screenshot <id> <out.png>, or --kgpui-scene <id> <out.png>\n");
        run_smoke();
        return;
    }

    var host = kui_story::story_host_new(story_id, mode_native);

    var ui = kui_ui::Ui { .. };
    kui::reset_theme();
    kui::init(ui);
    if dark {
        kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    }
    if accent.len > 0 {
        kui::theme_global_mut().set_accent(kui::accent_by_name(accent));
    }
    kui::sync_theme_to_ui(ui);
    ui.chinese = zh;

    if mode_kgpui_scene {
        let ok = kui_ui::render_kgpui_desktop_scene_png(ui, width, height, out_png) { u =>
            host.render_story(u)
        };
        if !ok { abort(str("failed to render official kgpui desktop scene to ", out_png)); }
        write_stdout(str("saved official kgpui.desktop scene ", out_png, " (", width, "x", height, ")\n"));
        return;
    }

    if mode_screenshot {
        let ok = kui_ui::render_headless_png(ui, width, height, 2.0, out_png) { u =>
            host.render_story(u)
        };
        if !ok { abort(str("failed to render screenshot to ", out_png)); }
        write_stdout(str("saved ", out_png, " (", width * 2, "x", height * 2, " @2x)\n"));
        return;
    }

    let title = str("KUI — ", story_id);
    let ok = kui_ui::run_native_window(ui, title, width, height) { u =>
        host.render_story(u)
    };
    if !ok { abort("failed to open native KUI window"); }
}
