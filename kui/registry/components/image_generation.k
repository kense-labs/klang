// ImageGeneration — Host-controlled AI image studio with procedural artwork tiles,
// 4x4->8x8->16x16 progressive diffusion canvas, Upscale/Vary/Download/Retry actions, and model/aspect selectors.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/image_generation.rs
// and apps/story/src/extra_story/image_generation.rs.

namespace kui_image_generation;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.brand_mark;
import components.pro_chrome;

struct GeneratedImage {
    id: u8[..32] = [],
    scene_idx: i64 = 0,
    alt_en: u8[..48] = [],
    alt_zh: u8[..48] = [],
    width: i64 = 1024,
    height: i64 = 1024,
    upscaled: bool = false,
    variant_seed: i64 = 0,
}

enum ImageGenerationEvent {
    None,
    Generate,
    Cancel,
    Select,
    Upscale,
    Download,
}

enum TileStatus {
    Empty,
    Running,
    Ready,
    Failed,
    Stopped,
    Upscaling,
}

enum TileOperation {
    Generate,
    Variation,
    Upscale,
}

struct Tile {
    status: TileStatus = TileStatus.Empty,
    operation: TileOperation = TileOperation.Generate,
    has_variation_of: bool = false,
    variation_of: u8[..32] = [],
    aspect: f32 = 1.0,
    requested_aspect: f32 = 1.0,
    ticket: u64 = 0,
    progress: f32 = 0.0,
    started_at: f64 = 0.0,
    will_fail: bool = false,
    visual: kui_ui::Slide = kui_ui::Slide {},
    has_image: bool = false,
    image: GeneratedImage = GeneratedImage { .. },
    error_en: u8[..64] = [],
    error_zh: u8[..64] = [],
}

struct ImageGeneration {
    initialized: bool = false,
    editor: kui::Editor = kui::Editor { .. },
    user_edited: bool = false,
    last_chinese: bool = false,
    model_idx: i64 = 0,
    aspect_idx: i64 = 0,
    tiles: Tile[4] = [Tile { .. }; 4],
    has_selected: bool = false,
    selected: i64 = 0,
    cursor: i64 = 0,
    serial: u64 = 0,
    fail_next: bool = false,
    downloaded_at: f64 = -10.0,
    last_event: ImageGenerationEvent = ImageGenerationEvent.None,
}

fn set_u8_32(dst: u8[..32]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 32) { dst.push(s[i]); }
}
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 48) { dst.push(s[i]); }
}
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 64) { dst.push(s[i]); }
}

fn requested_ratio(idx: i64) -> f32 {
    if idx == 1 { return 4.0 / 5.0; }
    if idx == 2 { return 16.0 / 9.0; }
    1.0
}

fn default_prompt(ui: const kui_ui::Ui&) -> const u8[:] {
    kui::tr(
        ui,
        "Quiet interiors in soft morning light, with textured walls, oak, and warm shadows",
        "柔和晨光下的室内，带有纹理墙面、橡木与暖色阴影",
    )
}

fn suggestion_text(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 0 { return kui::tr(ui, "Terracotta architecture under a clear blue sky", "蓝天下的赤陶建筑"); }
    if idx == 1 { return kui::tr(ui, "Glazed cups on a pale table in soft daylight", "柔光下浅色桌面上的釉色茶杯"); }
    kui::tr(ui, "A reading corner with oak and woven linen", "橡木与亚麻布布置的阅读角")
}

fn model_name(idx: i64) -> const u8[:] {
    let names: const u8[:][3] = ["GPT Image", "Gemini", "Grok"];
    names[max(0, min(2, idx))]
}

fn aspect_name(idx: i64) -> const u8[:] {
    let names: const u8[:][3] = ["1:1", "4:5", "16:9"];
    names[max(0, min(2, idx))]
}

fn aspect_dims(idx: i64) -> const u8[:] {
    if idx == 1 { return "1024 × 1280"; }
    if idx == 2 { return "1536 × 864"; }
    "1024 × 1024"
}

fn make_sample_image(ticket: u64, scene_idx: i64, upscaled: bool, vseed: i64) -> GeneratedImage {
    let ws: i64[4] = [338, 460, 460, 354];
    let hs: i64[4] = [460, 366, 313, 460];
    let k = scene_idx % 4;
    var img = GeneratedImage {
        scene_idx: k,
        width: if upscaled { ws[k] * 2 } else { ws[k] },
        height: if upscaled { hs[k] * 2 } else { hs[k] },
        upscaled: upscaled,
        variant_seed: vseed,
        ..
    };
    set_u8_32(img.id, str("sample-", ticket));
    set_u8_48(img.alt_en, "Sample image");
    set_u8_48(img.alt_zh, "样例图片");
    img
}

// Render crisp procedural architectural interior artwork matching the 4 KUI room samples.
fn render_artwork_canvas(ui: kui_ui::Ui&, w: f32, h: f32, img: GeneratedImage) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let idx = img.scene_idx % 4;
    let shift = ((img.variant_seed % 3) as f32) * 0.04;

    // Warm sunlit wall palette per scene
    let wall = if idx == 0 { kui_ui::rgb(0xe8dfd3) }
        else if idx == 1 { kui_ui::rgb(0xdccbb8) }
        else if idx == 2 { kui_ui::rgb(0xe4e0d8) }
        else { kui_ui::rgb(0xd8c8b6) };
    let floor_c = if idx == 0 { kui_ui::rgb(0xc6a98a) }
        else if idx == 1 { kui_ui::rgb(0x9e7d5d) }
        else if idx == 2 { kui_ui::rgb(0xb89f82) }
        else { kui_ui::rgb(0x8e6f52) };
    let sun_c = if idx == 0 { kui_ui::rgb(0xfaf3e4) }
        else if idx == 1 { kui_ui::rgb(0xf5e5cc) }
        else if idx == 2 { kui_ui::rgb(0xf7f4ec) }
        else { kui_ui::rgb(0xf2dfc4) };
    let accent = if idx == 0 { kui_ui::rgb(0xb86a4c) }
        else if idx == 1 { kui_ui::rgb(0x526b5c) }
        else if idx == 2 { kui_ui::rgb(0x7c5c43) }
        else { kui_ui::rgb(0x9a5b44) };
    let shadow_c = kui_ui::rgb(0x3a2d22).opacity(0.16);

    // Background plaster wall
    pb.add_rect(0.0, 0.0, w, h);
    pb.fill_into(dl, wall);

    // Subtle sunlit diagonal light shaft across wall
    pb.reset();
    pb.move_to(kui_ui::point(w * (0.14 + shift), 0.0));
    pb.line_to(kui_ui::point(w * (0.68 + shift), 0.0));
    pb.line_to(kui_ui::point(w * (0.86 + shift), h * 0.72));
    pb.line_to(kui_ui::point(w * (0.32 + shift), h * 0.72));
    pb.close();
    pb.fill_into(dl, sun_c.opacity(0.52));

    // Recessed architectural arch / window frame
    let arch_x = w * (0.18 + shift * 0.5);
    let arch_w = w * 0.34;
    let arch_top = h * 0.14;
    let arch_bot = h * 0.66;
    pb.reset();
    pb.add_rounded_rect(arch_x, arch_top, arch_w, arch_bot - arch_top, arch_w * 0.5, arch_w * 0.5);
    pb.fill_into(dl, shadow_c);
    pb.reset();
    pb.add_rounded_rect(arch_x + 5.0, arch_top + 5.0, arch_w - 10.0, arch_bot - arch_top - 10.0, (arch_w - 10.0) * 0.5, (arch_w - 10.0) * 0.5);
    pb.fill_into(dl, sun_c.opacity(0.85));

    // Warm oak floor plane
    let fy = h * 0.68;
    pb.reset();
    pb.add_rect(0.0, fy, w, h - fy);
    pb.fill_into(dl, floor_c);

    // Floor horizon shadow
    pb.reset();
    pb.add_rect(0.0, fy, w, 3.0);
    pb.fill_into(dl, shadow_c);

    // Minimalist oak table / console
    let tx = w * (0.48 - shift * 0.4);
    let tw = w * 0.38;
    let ty = h * 0.57;
    pb.reset();
    pb.add_rounded_rect(tx, ty, tw, h * 0.045, 2.0, 2.0);
    pb.fill_into(dl, kui_ui::rgb(0x7d5d3f));
    pb.reset();
    pb.add_rect(tx + tw * 0.12, ty + h * 0.045, max(3.0, w * 0.025), h * 0.24);
    pb.add_rect(tx + tw * 0.84, ty + h * 0.045, max(3.0, w * 0.025), h * 0.24);
    pb.fill_into(dl, kui_ui::rgb(0x694c33));

    // Ceramic terracotta vessel / glazed cup on table
    let vx = tx + tw * 0.46;
    let vy = ty - h * 0.11;
    pb.reset();
    pb.add_ellipse(vx, vy + h * 0.06, w * 0.048, h * 0.055, 20);
    pb.fill_into(dl, accent);
    pb.reset();
    pb.add_rounded_rect(vx - w * 0.02, vy - h * 0.015, w * 0.04, h * 0.04, 2.0, 2.0);
    pb.fill_into(dl, accent);

    // Framed minimal artwork on right wall
    if idx == 1 || idx == 3 {
        pb.reset();
        pb.add_rounded_rect(w * 0.62, h * 0.16, w * 0.22, h * 0.28, 2.0, 2.0);
        pb.fill_into(dl, kui_ui::rgb(0xf5f0e6));
        pb.stroke_into(dl, 2.0, kui_ui::rgb(0x6e563f), true);
        pb.reset();
        pb.add_circle(w * 0.73, h * 0.30, min(w, h) * 0.055, 18);
        pb.fill_into(dl, accent.opacity(0.8));
    }

    // Diagonal window mullion shadows
    pb.reset();
    pb.move_to(kui_ui::point(w * 0.24, fy));
    pb.line_to(kui_ui::point(w * 0.62, fy));
    pb.line_to(kui_ui::point(w * 0.78, h));
    pb.line_to(kui_ui::point(w * 0.36, h));
    pb.close();
    pb.fill_into(dl, sun_c.opacity(0.28));

    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn start_one_tile(st: ImageGeneration&, idx: i64, is_variation: bool, now: f64) {
    if idx < 0 || idx >= 4 { return; }
    st.serial += 1;
    let ticket = st.serial;
    let ratio = requested_ratio(st.aspect_idx);
    let fail = (is_variation || idx == 1) && st.fail_next;
    if fail { st.fail_next = false; }

    st.tiles[idx].ticket = ticket;
    st.tiles[idx].status = TileStatus.Running;
    st.tiles[idx].progress = 0.0;
    st.tiles[idx].started_at = now;
    st.tiles[idx].will_fail = fail;
    st.tiles[idx].visual.reset(0.0);
    st.tiles[idx].operation = if is_variation { TileOperation.Variation } else { TileOperation.Generate };
    st.tiles[idx].has_variation_of = is_variation;
    if is_variation && st.tiles[idx].has_image {
        set_u8_32(st.tiles[idx].variation_of, st.tiles[idx].image.id);
    }
    st.tiles[idx].requested_aspect = ratio;
    if !is_variation {
        st.tiles[idx].has_image = false;
        st.tiles[idx].aspect = ratio;
    }
    st.tiles[idx].error_en.resize(0);
    st.tiles[idx].error_zh.resize(0);
    st.last_event = ImageGenerationEvent.Generate;
}

fn generate_all(st: ImageGeneration&, now: f64) {
    if st.editor.value.len == 0 { return; }
    st.has_selected = false;
    for i in 0..4 {
        start_one_tile(st, i, false, now);
    }
}

fn stop_all(st: ImageGeneration&) {
    for i in 0..4 {
        if st.tiles[i].status == TileStatus.Running || st.tiles[i].status == TileStatus.Upscaling {
            st.tiles[i].status = if st.tiles[i].has_image { TileStatus.Ready } else { TileStatus.Stopped };
            st.last_event = ImageGenerationEvent.Cancel;
        }
    }
}

fn upscale_selected(st: ImageGeneration&, now: f64) {
    if !st.has_selected { return; }
    let i = st.selected;
    if !st.tiles[i].has_image { return; }
    st.serial += 1;
    st.tiles[i].ticket = st.serial;
    st.tiles[i].status = TileStatus.Upscaling;
    st.tiles[i].operation = TileOperation.Upscale;
    st.tiles[i].has_variation_of = false;
    st.tiles[i].requested_aspect = st.tiles[i].aspect;
    st.tiles[i].progress = 0.0;
    st.tiles[i].started_at = now;
    st.tiles[i].will_fail = false;
    st.tiles[i].visual.reset(0.0);
    st.last_event = ImageGenerationEvent.Upscale;
}

fn init_image_gen(st: ImageGeneration&, ui: const kui_ui::Ui&) {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    if !st.initialized {
        st.initialized = true;
        st.editor = kui::editor_new("image-gen-prompt", kui::InputMode.Multi, "");
        st.editor.set_text(default_prompt(ui));
        st.last_chinese = is_zh;
        st.model_idx = 0;
        st.aspect_idx = 0;
        st.cursor = 0;
        st.has_selected = true;
        st.selected = 0;
        for i in 0..4 {
            st.serial += 1;
            let img = make_sample_image(st.serial, i, false, 0);
            st.tiles[i].ticket = st.serial;
            st.tiles[i].status = TileStatus.Ready;
            st.tiles[i].progress = 1.0;
            st.tiles[i].visual = kui_ui::slide_new(1.0);
            st.tiles[i].has_image = true;
            st.tiles[i].image = img;
            st.tiles[i].aspect = kui_ui::clampf(img.width / (img.height as f32), 0.72, 1.6);
            st.tiles[i].requested_aspect = 1.0;
        }
    } else if !st.user_edited && st.last_chinese != is_zh {
        st.editor.set_text(default_prompt(ui));
        st.last_chinese = is_zh;
    }
}

fn render(st: ImageGeneration&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash("image-generation");

    // Advance simulated 4-step generation / upscaling progress (960ms total)
    var any_busy = false;
    for i in 0..4 {
        if st.tiles[i].status == TileStatus.Running || st.tiles[i].status == TileStatus.Upscaling {
            let elapsed = max(0.0, now - st.tiles[i].started_at) as f32;
            let step = floor(elapsed / 0.24) + 1.0;
            let frac = kui_ui::clamp01(step / 4.0);
            st.tiles[i].progress = frac;
            st.tiles[i].visual.duration(frac, 0.24, rm);
            if elapsed >= 0.96 || rm {
                if st.tiles[i].will_fail {
                    st.tiles[i].status = TileStatus.Failed;
                    set_u8_64(st.tiles[i].error_en, "Sample failure — retry");
                    set_u8_64(st.tiles[i].error_zh, "样例失败，请重试");
                } else {
                    let is_up = st.tiles[i].status == TileStatus.Upscaling;
                    let vseed = if st.tiles[i].operation == TileOperation.Variation { st.tiles[i].image.variant_seed + 1 } else { 0 };
                    let img = make_sample_image(st.tiles[i].ticket, i, is_up, vseed);
                    st.tiles[i].image = img;
                    st.tiles[i].has_image = true;
                    st.tiles[i].aspect = kui_ui::clampf(img.width / (img.height as f32), 0.72, 1.6);
                    st.tiles[i].status = TileStatus.Ready;
                    st.tiles[i].progress = 1.0;
                    st.tiles[i].visual.duration(1.0, 0.24, rm);
                }
            } else {
                any_busy = true;
            }
        }
    }
    if any_busy { ui.request_animation_frame(); }

    // Handle interactions
    if ui.was_clicked(st.editor.id) { ui.set_focus(st.editor.id, false); }
    if st.editor.handle_input(ui) == kui::EditEvent.Changed { st.user_edited = true; }

    for mi in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 10 + mi)) { st.model_idx = mi; }
    }
    for ai in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 20 + ai)) { st.aspect_idx = ai; }
    }
    let gen_id = kui_ui::eid_hash("image-generate");
    if ui.was_clicked(gen_id) {
        if any_busy { stop_all(st); } else { generate_all(st, now); }
    }
    let fail_id = kui_ui::eid_hash("image-example-fail");
    if ui.was_clicked(fail_id) { st.fail_next = !st.fail_next; }

    let primary = if st.has_selected { st.selected } else { st.cursor };
    let primary_tile_id = kui_ui::eid_index(base, 40 + primary);
    if ui.was_clicked(primary_tile_id) && st.tiles[primary].status == TileStatus.Ready {
        if st.has_selected && st.selected == primary {
            st.has_selected = false;
        } else {
            st.has_selected = true;
            st.selected = primary;
        }
        st.last_event = ImageGenerationEvent.Select;
    }

    for ti in 0..4 {
        let thumb_id = kui_ui::eid_index(base, 60 + ti);
        if ui.was_clicked(thumb_id) {
            st.cursor = ti;
            if st.tiles[ti].status == TileStatus.Ready {
                st.has_selected = true;
                st.selected = ti;
            } else {
                st.has_selected = false;
            }
        }
        let retry_id = kui_ui::eid_index(base, 80 + ti);
        if ui.was_clicked(retry_id) && st.tiles[ti].status == TileStatus.Failed {
            if st.tiles[ti].operation == TileOperation.Upscale {
                st.has_selected = true;
                st.selected = ti;
                upscale_selected(st, now);
            } else {
                start_one_tile(st, ti, st.tiles[ti].has_variation_of, now);
            }
        }
        let restore_id = kui_ui::eid_index(base, 90 + ti);
        if ui.was_clicked(restore_id) && st.tiles[ti].status == TileStatus.Failed && st.tiles[ti].has_image {
            st.tiles[ti].status = TileStatus.Ready;
            st.tiles[ti].error_en.resize(0);
            st.tiles[ti].error_zh.resize(0);
        }
    }

    let up_id = kui_ui::eid_hash("image-upscale");
    if ui.was_clicked(up_id) { upscale_selected(st, now); }
    let vary_id = kui_ui::eid_hash("image-vary");
    if ui.was_clicked(vary_id) && st.has_selected {
        let idx = st.selected;
        st.has_selected = false;
        start_one_tile(st, idx, true, now);
    }
    let dl_id = kui_ui::eid_hash("image-download");
    if ui.was_clicked(dl_id) {
        st.downloaded_at = now;
        st.last_event = ImageGenerationEvent.Download;
    }
    for si in 0..3 {
        let sid = kui_ui::eid_index(base, 110 + si);
        if ui.was_clicked(sid) {
            st.editor.set_text(suggestion_text(ui, si));
            st.user_edited = true;
        }
    }

    let cur_primary = if st.has_selected { st.selected } else { st.cursor };
    let side = min(410.0, max(260.0, ui.viewport_w - 96.0));
    let tile = st.tiles[cur_primary];
    let raw_prog, p_anim = st.tiles[cur_primary].visual.value(rm);
    if p_anim { ui.request_animation_frame(); }
    let prog = kui_ui::clamp01(raw_prog);

    let tile_h = min(280.0, max(180.0, side / max(0.72, tile.aspect)));
    let tile_status_lbl = match tile.status {
        Empty => kui::tr(ui, "Waiting", "等待生成"),
        Running => kui::tr(ui, "Generating", "生成中"),
        Ready => kui::tr(ui, "Image ready", "图片已生成"),
        Failed => kui::tr(ui, "Failed", "生成失败"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
        Upscaling => kui::tr(ui, "Upscaling", "放大中"),
    };

    var tile_view = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(base, 40 + cur_primary))
        .role(kgpui::Role.Button)
        .aria_label(str(tile_status_lbl, " ", cur_primary + 1))
        .tab_index(0)
        .w(side)
        .h(tile_h)
        .relative()
        .overflow_hidden()
        .rounded(r)
        .border(if st.has_selected && st.selected == cur_primary { 2.0 } else { 1.0 })
        .border_color(if st.has_selected && st.selected == cur_primary { p.bright } else { p.line })
        .bg(p.tray)
        .cursor_pointer();

    if tile.has_image {
        tile_view = tile_view.child(render_artwork_canvas(ui, side, tile_h, tile.image));
    }
    if tile.status == TileStatus.Running || tile.status == TileStatus.Upscaling {
        if tile.status == TileStatus.Running {
            let cells: i64 = if prog < 0.33 { 4 } else if prog < 0.66 { 8 } else { 12 };
            var ddl = kui_ui::DrawList { .. };
            var dpb = kui_ui::PathBuilder { .. };
            let cw = side / cells;
            let ch = tile_h / cells;
            for gy in 0..cells {
                for gx in 0..cells {
                    let hash = (gx * 37 + gy * 53 + cur_primary * 17) % 13;
                    let alpha = 0.04 + hash * 0.012;
                    let col = p.tray.blend(p.bright.opacity(alpha));
                    dpb.reset();
                    dpb.add_rect(gx * cw, gy * ch, cw + 0.5, ch + 0.5);
                    dpb.fill_into(ddl, col);
                }
            }
            tile_view = tile_view.child(kui_ui::div(ui).absolute().inset_0().child(kui_ui::canvas_el(ui, side, tile_h, ddl.vertices)));
        } else {
            tile_view = tile_view.child(kui_ui::div(ui).absolute().inset_0().bg(p.panel.opacity(0.35 * (1.0 - prog))));
        }
        let pct_i = (prog * 100.0 + 0.5) as i64;
        tile_view = tile_view.child(
            kui_ui::div(ui)
                .absolute()
                .bottom(8.0)
                .left(8.0)
                .h(24.0)
                .px_pad(8.0)
                .rounded_full()
                .bg(kgpui::black().opacity(0.55))
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, str(tile_status_lbl, " ", pct_i, "%")).text_size(12.0).text_color(kgpui::white()).whitespace_nowrap())
        );
    } else if tile.status == TileStatus.Failed {
        let err_s = kui::tr(ui, tile.error_en, tile.error_zh);
        var fail_box = kui_ui::div(ui)
            .absolute()
            .inset_0()
            .bg(p.panel.opacity(0.88))
            .flex_col()
            .items_center()
            .justify_center()
            .gap(8.0)
            .child(kui_ui::text_el(ui, str(tile_status_lbl, " · ", err_s)).text_size(12.5).text_color(p.danger))
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 80 + cur_primary))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Retry", "重试"))
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(12.0)
                    .rounded(8.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
            );
        if tile.has_image {
            fail_box = fail_box.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_index(base, 90 + cur_primary))
                    .role(kgpui::Role.Button)
                    .aria_label(kui::tr(ui, "Restore original", "恢复原图"))
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(12.0)
                    .rounded(8.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Restore original", "恢复原图")).text_size(12.5).text_color(p.ink).whitespace_nowrap())
            );
        }
        tile_view = tile_view.child(fail_box);
    } else if tile.status != TileStatus.Ready {
        tile_view = tile_view.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, tile_status_lbl).text_size(12.5).text_color(p.secondary))
        );
    }

    // 4 Thumbnail selector strip
    var thumbs = kui_ui::div(ui).w(side).flex_row().items_center().gap(6.0);
    for ti in 0..4 {
        let is_cur = ti == cur_primary;
        let t_lbl = str(kui::tr(ui, "Image", "图片"), " ", ti + 1);
        let t_content = if st.tiles[ti].has_image {
            render_artwork_canvas(ui, 44.0, 44.0, st.tiles[ti].image)
        } else {
            kui_ui::text_el(ui, str(ti + 1)).text_size(12.0).text_color(p.secondary)
        };
        thumbs = thumbs.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 60 + ti))
                .role(kgpui::Role.Button)
                .aria_label(t_lbl)
                .tab_index(0)
                .selected(is_cur)
                .size(44.0)
                .flex_none()
                .overflow_hidden()
                .rounded(r)
                .border_1()
                .border_color(if is_cur { p.ink } else { p.line })
                .bg(p.tray)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(t_content)
        );
    }
    thumbs = thumbs.child(kui_ui::div(ui).flex_1()).child(
        kui_ui::text_el(ui, aspect_dims(st.aspect_idx)).text_size(11.0).text_color(p.faint).whitespace_nowrap()
    );

    // Actions row: Upscale / Vary / Download
    var actions = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(8.0);
    let can_act = st.has_selected && st.tiles[st.selected].status == TileStatus.Ready && !any_busy;
    let dl_recent = (now - st.downloaded_at) < 1.8;
    let dl_lbl = if dl_recent { kui::tr(ui, "Downloaded", "已下载") } else { kui::tr(ui, "Download", "下载") };
    if can_act {
        let act_ids: u64[3] = [up_id, vary_id, dl_id];
        for ai in 0..3 {
            let lbl = if ai == 0 { kui::tr(ui, "Upscale", "放大") } else if ai == 1 { kui::tr(ui, "Vary", "生成变体") } else { dl_lbl };
            actions = actions.child(
                kui_ui::div(ui)
                    .id_u64(act_ids[ai])
                    .role(kgpui::Role.Button)
                    .aria_label(lbl)
                    .tab_index(0)
                    .h(30.0)
                    .px_pad(10.0)
                    .flex_none()
                    .rounded(8.0)
                    .bg(p.panel)
                    .border_1()
                    .border_color(p.line)
                    .hover_bg(p.hover)
                    .flex_row()
                    .items_center()
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(kui_ui::text_el(ui, lbl).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }
    } else if any_busy {
        for ai in 0..3 {
            let lbl = if ai == 0 { kui::tr(ui, "Upscale", "放大") } else if ai == 1 { kui::tr(ui, "Vary", "生成变体") } else { kui::tr(ui, "Download", "下载") };
            actions = actions.child(
                kui_ui::div(ui)
                    .h(30.0)
                    .px_pad(10.0)
                    .flex_none()
                    .rounded(r)
                    .bg(p.tray)
                    .opacity(0.45)
                    .flex_row()
                    .items_center()
                    .child(kui_ui::text_el(ui, lbl).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
            );
        }
    }

    // Prompt editor box
    let ed_focused = ui.is_focused(st.editor.id);
    let ph = kui::tr(ui, "Describe the image you want", "描述你想要的图片");
    let prompt_txt: const u8[:] = if st.editor.value.len > 0 { st.editor.value } else { ph };
    let prompt_box = kui_ui::div(ui)
        .id_u64(st.editor.id)
        .role(kgpui::Role.TextField)
        .aria_label(kui::tr(ui, "Image prompt", "图片描述"))
        .tab_index(0)
        .w_full()
        .min_h(60.0)
        .p(10.0)
        .rounded(r)
        .border_1()
        .border_color(if ed_focused { p.focus } else { p.line })
        .bg(p.tray)
        .cursor_text()
        .child(kui_ui::text_el(ui, prompt_txt).text_size(13.0).line_height(19.0).text_color(if st.editor.value.len > 0 { p.ink } else { p.faint }));

    // Model + aspect + Generate options row
    var options = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(6.0);
    for mi in 0..3 {
        let mname = model_name(mi);
        let active = st.model_idx == mi;
        let bm, has_bm = kui::infer_app_brand(mname);
        var pill = kui_ui::div(ui)
            .id_u64(kui_ui::eid_index(base, 10 + mi))
            .role(kgpui::Role.Button)
            .aria_label(mname)
            .tab_index(0)
            .selected(active)
            .h(30.0)
            .px_pad(9.0)
            .flex_none()
            .rounded(8.0)
            .bg(if active { p.panel } else { kgpui::transparent_black() })
            .hover_bg(if active { p.panel } else { p.hover })
            .when(active) { it.border_1().border_color(p.line) }
            .flex_row()
            .items_center()
            .gap(5.0)
            .cursor_pointer()
            .focus_ring(p.focus);
        if has_bm { pill = pill.child(kui::brand_mark_el(ui, bm, 14.0, if active { p.ink } else { p.secondary })); }
        pill = pill.child(kui_ui::text_el(ui, mname).text_size(12.5).text_color(if active { p.ink } else { p.secondary }).whitespace_nowrap());
        options = options.child(pill);
    }
    for ai in 0..3 {
        let aname = aspect_name(ai);
        let active = st.aspect_idx == ai;
        options = options.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 20 + ai))
                .role(kgpui::Role.Button)
                .aria_label(aname)
                .tab_index(0)
                .selected(active)
                .h(30.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(8.0)
                .bg(if active { p.panel } else { kgpui::transparent_black() })
                .hover_bg(if active { p.panel } else { p.hover })
                .when(active) { it.border_1().border_color(p.line) }
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, aname).text_size(12.5).text_color(if active { p.ink } else { p.secondary }).whitespace_nowrap())
        );
    }
    let gen_lbl = if any_busy { kui::tr(ui, "Stop", "停止") } else { kui::tr(ui, "Generate", "生成") };
    options = options.child(
        kui_ui::div(ui)
            .id_u64(gen_id)
            .role(kgpui::Role.Button)
            .aria_label(gen_lbl)
            .tab_index(0)
            .h(30.0)
            .px_pad(12.0)
            .flex_none()
            .rounded(8.0)
            .bg(p.bright)
            .hover_bg(kui::primary_hover(p, 0.12))
            .flex_row()
            .items_center()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(kui_ui::text_el(ui, gen_lbl).text_size(12.5).font_medium().text_color(p.inverse).whitespace_nowrap())
    );

    let card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Image generation", "图片生成"))
        .w_full()
        .max_w(522.0)
        .p(14.0)
        .rounded(r)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(tile_view)
        .child(thumbs)
        .child(actions)
        .child(prompt_box)
        .child(options);

    let fail_lbl = kui::tr(ui, "Fail one image", "模拟一张图片失败");
    let fail_toggle = kui_ui::div(ui)
        .id_u64(fail_id)
        .role(kgpui::Role.Switch)
        .aria_label(fail_lbl)
        .tab_index(0)
        .checked(st.fail_next)
        .h(30.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(r)
        .bg(if st.fail_next { p.panel } else { kgpui::transparent_black() })
        .when(st.fail_next) { it.border_1().border_color(p.line) }
        .hover_bg(p.hover)
        .flex_row()
        .items_center()
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, fail_lbl).text_size(12.5).text_color(if st.fail_next { p.ink } else { p.secondary }).whitespace_nowrap());

    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(8.0)
        .child(card)
        .child(fail_toggle)
}

var preview_states: ImageGeneration[24] = [ImageGeneration { .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:image_generation:session", true) {
        g_demo = ImageGeneration { .. };
    }
    init_image_gen(g_demo, ui);
    render(g_demo, ui)
}
