// KUI Web / WASM Preview Host (`kui-web`) in pure K.
// Shares the exact `kui` registry & `kui_story` source with desktop native (`preview = source`).
// Supports:
//   - Direct JSON DrawList frame rendering for any of the 397 components + `gallery`
//   - Batch export (`--export-frames <out_dir>`) for instant zero-latency static docs previews
//   - WASI/shared-library build target (`k build --target wasm32-wasip1` or `--shared`)

import std;
import os;
import kgpui from "../../vendor/kgpui";
import kgpui.browser;
import kui from "../../registry";
import kui.components.mod;
import kui.engine.wasm_bridge;
import kui_story from "../story";
import kui_story.gallery;
import kui_story.host;

fn parse_i64_arg(s: const u8[:], fallback: i64) -> i64 {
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

fn render_story_json(
    story_id: const u8[:],
    w: f32,
    h: f32,
    dark: bool,
    zh: bool,
    accent: const u8[:],
    reduced_motion: bool,
    out: u8[>..]&,
) {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    if dark { kui::theme_global_mut().set_mode(kui::ThemeMode.Dark); }
    if accent.len > 0 { kui::theme_global_mut().set_accent(kui::accent_by_name(accent)); }
    kui::theme_global_mut().reduced_motion = reduced_motion;
    kui::sync_theme_to_ui(ui);
    ui.chinese = zh;

    var host = kui_story::story_host_new(story_id, false);
    // Two frames so state & layout settle cleanly
    for _ in 2 {
        ui.begin_frame(w, h, 1.0);
        let root = host.render_story(ui);
        kui_ui::finish_frame(ui, dl, root.idx);
        ui.clear_events();
    }
    out.resize(0);
    kui_ui::drawlist_to_json(dl, out);
}

fn ensure_dir_simple(path: const u8[:]) {
    if is_dir(path) { return; }
    var cur: u8[>..] = [];
    for i in 0..path.len {
        cur.push(path[i]);
        if path[i] == '/' && i > 0 && !is_dir(cur) {
            let _ = make_dir(cur);
        }
    }
    let _ = make_dir(path);
}

fn export_story(out_dir: const u8[:], id: const u8[:], w: f32, h: f32, mobile: bool, buf: u8[>..]&) {
    for zh in [false, true] {
        for dark in [false, true] {
            let suffix = if dark { ".dark.json" } else { ".light.json" };
            let name = str(out_dir, "/", id, if mobile { ".mobile" } else { "" }, if zh { ".zh" } else { "" }, suffix);
            render_story_json(id, w, h, dark, zh, "", true, buf);
            assert(write_file(name, buf));
        }
    }
}

fn export_all_frames(out_dir: const u8[:]) {
    ensure_dir_simple(out_dir);
    let ids = kui::all_component_ids();
    var buf: u8[>..] = [];
    export_story(out_dir, "gallery", 760.0, 360.0, false, buf);
    let showcases: const u8[:][4] = ["kense-gateway", "kense-sandbox", "kense-workbench", "kense-klang"];
    for sc in showcases {
        export_story(out_dir, sc, 1020.0, 580.0, false, buf);
    }

    // Responsive blocks, controllers and library demos reflow at mobile width. Publish the list
    // alongside the frames so the browser never has to duplicate K routing.
    var mobile_ids: u8[>..] = [];
    var count: i64 = 0;
    for id in ids {
        let width: f32 = if id == "mission-control" { 894.0 } else if id == "mission-timeline" || id == "live-session" || id == "revenue-chat" || id == "run-inspector" { 1152.0 } else if kui_story::is_fullbleed_story(id) { 1152.0 } else { 760.0 };
        let height, _ = kui_story::story_geometry(id, width);
        let fw, fh = kui_story::preview_size(id, width, height);
        export_story(out_dir, id, fw, if id == "revenue-chat" { 744.0 } else if id == "run-inspector" { 784.0 } else { fh }, false, buf);
        if id == "agent-permissions" || id == "agent-run-detail" || id == "agent-memory" || id == "agent-inbox-board" || id == "agent-inbox" || id == "inbox" || id == "agent-activity" || id == "glow-keyboard" || id == "integration-flow" || id == "workflow-builder" || id == "kanban" || id == "run-inspector" || id == "revenue-chat" || id == "live-session" || id == "mission-timeline" || id == "mission-control" || id == "client-context" || id == "invoice-credit" || id == "metrics-dashboard" || id == "kpi-board" || id == "agent-gallery" || id == "task-board" || id == "pricing-plans" || id == "app-directory" || kui_story::is_library_story(id) || kui_story::is_control_story(id) || kui_story::is_theme_story(id) {
            let mh, _ = kui_story::story_geometry(id, 390.0);
            export_story(out_dir, id, 390.0, if id == "revenue-chat" { 942.0 } else if id == "run-inspector" { 1460.0 } else { mh }, true, buf);
            mobile_ids.append(id);
            mobile_ids.push('\n');
            count += 1;
        }
    }
    assert(write_file(str(out_dir, "/mobile.txt"), mobile_ids));
    write_stdout(str("ok: exported ", (ids.len + 5 + count) * 4, " KUI frames (EN/ZH, light/dark) to ", out_dir, "\n"));
}

fn main() {
    let argv = args();
    var story_id: const u8[:] = "gallery";
    var export_dir: const u8[:] = "";
    var dark = false;
    var zh = false;
    var reduced = false;
    var accent: const u8[:] = "";
    var w: i64 = 720;
    var h: i64 = 0;

    var i: i64 = 1;
    while i < argv.len {
        let a = argv[i];
        if a == "--export-frames" && i + 1 < argv.len {
            export_dir = argv[i + 1];
            i += 2;
        } else if a == "--render" && i + 1 < argv.len {
            story_id = argv[i + 1];
            i += 2;
        } else if a == "--dark" {
            dark = true;
            i += 1;
        } else if a == "--zh" {
            zh = true;
            i += 1;
        } else if a == "--reduced-motion" {
            reduced = true;
            i += 1;
        } else if a == "--accent" && i + 1 < argv.len {
            accent = argv[i + 1];
            i += 2;
        } else if a == "--width" && i + 1 < argv.len {
            w = parse_i64_arg(argv[i + 1], w);
            i += 2;
        } else if a == "--height" && i + 1 < argv.len {
            h = parse_i64_arg(argv[i + 1], h);
            i += 2;
        } else {
            story_id = a;
            i += 1;
        }
    }

    if export_dir.len > 0 {
        export_all_frames(export_dir);
        return;
    }

    var out: u8[>..] = [];
    let default_h, _ = kui_story::story_geometry(kui_story::story_key(story_id), w);
    render_story_json(story_id, w, if h == 0 { default_h } else { h as f32 }, dark, zh, accent, reduced, out);
    write_stdout(out);
    write_stdout("\n");
}
