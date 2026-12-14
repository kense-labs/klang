// ModelMenu — Frontier model picker card with gliding warm-rose selection band and soft edge fades.
// Source-to-source pure-K translation of upstream `registry/src/components/model_menu.rs`.

namespace kui_model_menu;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.pro_icons;
import components.pro_chrome;

// ── Upstream Model Catalog & Helpers ─────────────────────────────────────────

struct MenuModel {
    id_str: const u8[:],
    name: const u8[:],
    provider: const u8[:],
}

fn default_menu_model(idx: i64) -> MenuModel {
    if idx == 0 { return MenuModel { id_str: "deepseek", name: "DeepSeek", provider: "deepseek" }; }
    if idx == 1 { return MenuModel { id_str: "gpt", name: "GPT", provider: "gpt" }; }
    if idx == 2 { return MenuModel { id_str: "claude-opus", name: "Claude Opus", provider: "claude" }; }
    if idx == 3 { return MenuModel { id_str: "gemini", name: "Gemini", provider: "gemini" }; }
    if idx == 4 { return MenuModel { id_str: "mistral-large", name: "Mistral Large", provider: "mistral" }; }
    if idx == 5 { return MenuModel { id_str: "qwen", name: "Qwen", provider: "qwen" }; }
    MenuModel { id_str: "llama", name: "Llama", provider: "meta" }
}

fn mm_smoothstep(e0: f32, e1: f32, x: f32) -> f32 {
    let t = max(0.0, min(1.0, (x - e0) / (e1 - e0)));
    t * t * (3.0 - 2.0 * t)
}

fn scene_mask_alpha(sx: f32, sy: f32) -> f32 {
    let mx = 1.0 - mm_smoothstep(384.0 - 62.0, 384.0 - 4.0, sx);
    let my = 1.0 - mm_smoothstep(340.0 * 0.56, 340.0 * 0.95, sy);
    max(0.0, min(1.0, mx * my))
}

fn active_walk_index(selected: i64, walk: i64, row_count: i64, hold_ms: i64, elapsed_ms: i64) -> i64 {
    if row_count <= 0 { return 0; }
    let base = if selected >= row_count { row_count - 1 } else { selected };
    let span = if walk > row_count { row_count } else { walk };
    if span <= 1 || hold_ms <= 0 { return base; }
    let step_period = hold_ms + 520;
    let steps = elapsed_ms / step_period;
    if base < span {
        return (base + steps) % span;
    }
    (base + steps) % row_count
}

fn slide_get(s: kui_ui::Slide&, ui: kui_ui::Ui&) -> f32 {
    let v, act = s.value(ui.reduced_motion);
    if act { ui.request_animation_frame(); }
    v
}

fn render_model_mark(ui: kui_ui::Ui&, provider: const u8[:], dark: bool) -> kui_ui::El {
    if provider == "qwen" {
        let qwen_svg = "<path fill=\"currentColor\" d=\"M23.919 14.545 20.817 9.17l1.47-2.544a.56.56 0 0 0 0-.566l-1.633-2.83a.57.57 0 0 0-.49-.283h-6.207L12.487.402a.57.57 0 0 0-.49-.284H8.732a.56.56 0 0 0-.49.284L5.139 5.775h-2.94a.56.56 0 0 0-.49.284L.077 8.887a.56.56 0 0 0 0 .567L3.18 14.83l-1.47 2.545a.56.56 0 0 0 0 .566l1.634 2.83a.57.57 0 0 0 .49.283h6.205l1.47 2.545a.57.57 0 0 0 .49.284h3.266a.57.57 0 0 0 .49-.284l3.104-5.375h2.94a.57.57 0 0 0 .49-.283l1.634-2.828a.55.55 0 0 0-.004-.568M8.733.686l1.634 2.828-1.634 2.828H21.8L20.164 9.17H7.425L5.63 6.06Zm1.306 19.801-6.205-.002 1.634-2.83h3.265L2.201 6.344h3.267q3.182 5.517 6.367 11.032zm10.124-5.66L18.53 12l-6.532 11.315-1.634-2.83c2.129-3.673 4.25-7.351 6.373-11.028h3.592l3.102 5.374z\"/>";
        let qcol = if dark { kui_ui::rgb(0x8173f3) } else { kui_ui::rgb(0x7c6cf0) };
        return kui_ui::svg_el(ui, qwen_svg, 18.0, 24.0, qcol);
    }
    kui::pro_app_tile(ui, provider, 18.0)
}

// ── State ────────────────────────────────────────────────────────────────────

struct ModelMenu {
    id_str: const u8[:],
    selected: i64 = 1, // "GPT" default
    playing: bool = true,
    hold_ms: i64 = 2200,
    walk: i64 = 3,
    hovered_row: i64 = -1,
    band_slide: kui_ui::Slide = kui_ui::slide_new(35.0),
    row_press: kui_ui::Slide[7] = [
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
        kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0), kui_ui::slide_snappy(0.0),
        kui_ui::slide_snappy(0.0),
    ],
    clock_start: f64 = 0.0,
    inited: bool = false,
}

var g_model_menu: ModelMenu = ModelMenu { id_str: "model-menu" };

fn ensure_init(st: ModelMenu&, now: f64) {
    if !st.inited {
        st.selected = 1;
        st.band_slide = kui_ui::slide_new(35.0);
        st.clock_start = now;
        st.inited = true;
    }
}

fn render(st: ModelMenu&, ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = ui.dark_mode;
    let reduced = ui.reduced_motion;
    let now = kui_ui::now_secs();
    ensure_init(st, now);

    let base = kui_ui::eid_hash(st.id_str);
    let row_count: i64 = 7;

    // Keyboard navigation (`ArrowDown/j`, `ArrowUp/k`, `Space`, `Enter`)
    for ev in ui.events {
        match ev.kind {
            KeyDown => {
                let k = ui.event_key_name(ev);
                if k == "ArrowDown" || k == "j" {
                    st.selected = (st.selected + 1) % row_count;
                    st.clock_start = now;
                } else if k == "ArrowUp" || k == "k" {
                    st.selected = (st.selected + row_count - 1) % row_count;
                    st.clock_start = now;
                } else if k == "Space" || k == " " {
                    st.playing = !st.playing;
                    st.clock_start = now;
                } else if k == "Enter" {
                    let idx = st.selected % row_count;
                    st.row_press[idx].reset(1.0);
                    st.row_press[idx].duration(0.0, 0.16, reduced);
                }
            },
            _ => {},
        }
    }

    // Per-row hover & click interactions
    var new_hov: i64 = -1;
    for idx in 0..row_count {
        let rid = kui_ui::eid_index(base, 20 + idx);
        if ui.is_hovered(rid) { new_hov = idx; }
        st.row_press[idx].duration(if ui.is_pressed(rid) { 1.0 } else { 0.0 }, 0.10, reduced);
        if ui.was_clicked(rid) {
            st.selected = idx;
            st.clock_start = now;
        }
    }
    st.hovered_row = new_hov;

    let auto_animate = st.playing && !reduced && st.hovered_row < 0;
    let elapsed_ms: i64 = if auto_animate { ((now - st.clock_start) * 1000.0) as i64 } else { 0 };
    if auto_animate { ui.request_animation_frame(); }

    let target_row: i64 = if st.hovered_row >= 0 {
        st.hovered_row
    } else if auto_animate {
        active_walk_index(st.selected, st.walk, row_count, st.hold_ms, elapsed_ms)
    } else {
        st.selected
    };

    let row_h: f32 = 35.0;
    let target_y: f32 = target_row * row_h;
    st.band_slide.duration(target_y, if st.hovered_row >= 0 { 0.34 } else { 0.52 }, reduced);
    let band_y = if reduced { target_y } else { slide_get(st.band_slide, ui) };

    let card_left: f32 = 40.0;
    let card_top: f32 = 34.0;
    let card_w: f32 = 340.0;
    let rows_top: f32 = card_top + 12.0 + 20.0;
    let card_h: f32 = 12.0 + 20.0 + row_count * row_h + 56.0;

    // ── Vector Canvas Plate: Card shadow + card body + gliding warm-rose band + 1px hairlines ──
    let card_c = if dark { kui_ui::rgb(0x141416) } else { kgpui::white() };
    let bdr_c = if dark { kgpui::white().with_alpha(0.09) } else { kgpui::black().with_alpha(0.08) };
    let pick_rgb = if dark { kui_ui::rgb(0xcc5a8e) } else { kui_ui::rgb(0xe8368c) };
    let pick_line_rgb = if dark { kui_ui::rgb(0xec7cb0) } else { kui_ui::rgb(0xe22e86) };
    let pick_a0: f32 = if dark { 0.20 } else { 0.11 };
    let pick_a60: f32 = if dark { 0.065 } else { 0.035 };
    let pick_line_a: f32 = if dark { 0.28 } else { 0.20 };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    // Soft multi-pass drop shadow
    for si in 0..4 {
        let frac: f32 = si / 3.0;
        let sp = 2.0 + frac * 11.0;
        let a_sh = (if dark { 0.14 } else { 0.035 }) * (1.0 - frac * 0.65);
        pb.reset();
        pb.add_rounded_rect(card_left - sp * 0.5, card_top + 6.0 - sp * 0.3, card_w + sp, card_h + sp, 14.0, 14.0);
        pb.fill_into(dl, kgpui::black().with_alpha(a_sh));
    }

    // Floating card surface + hairline border
    pb.reset();
    pb.add_rounded_rect(card_left, card_top, card_w, card_h, 12.0, 12.0);
    pb.fill_into(dl, card_c);

    // Gliding warm rose highlight band (0% -> 62% -> 92% horizontal fade + crisp 1px top/bottom hairlines)
    let b_top = rows_top + band_y;
    let b_bot = b_top + row_h;
    let slices: i64 = 18;
    let band_w = card_w * 0.92;
    let sw = band_w / (slices as f32);
    for k in 0..slices {
        let u = (k + 0.5) / (slices as f32) * 0.92;
        let fill_a: f32 = if u <= 0.62 {
            pick_a0 + (pick_a60 - pick_a0) * (u / 0.62)
        } else {
            pick_a60 * (1.0 - (u - 0.62) / 0.30)
        };
        let line_fade: f32 = if u <= 0.58 {
            1.0 - 0.25 * (u / 0.58)
        } else {
            0.75 * max(0.0, 1.0 - (u - 0.58) / 0.34)
        };
        let sx = card_left + k * sw;
        pb.reset();
        pb.add_rect(sx, b_top, sw + 0.4, row_h);
        pb.fill_into(dl, pick_rgb.with_alpha(fill_a));

        pb.reset();
        pb.move_to(kui_ui::point(sx, b_top + 0.5));
        pb.line_to(kui_ui::point(sx + sw + 0.4, b_top + 0.5));
        pb.stroke_into(dl, 1.0, pick_line_rgb.with_alpha(pick_line_a * line_fade));

        pb.reset();
        pb.move_to(kui_ui::point(sx, b_bot - 0.5));
        pb.line_to(kui_ui::point(sx + sw + 0.4, b_bot - 0.5));
        pb.stroke_into(dl, 1.0, pick_line_rgb.with_alpha(pick_line_a * line_fade));
    }

    pb.reset();
    pb.add_rounded_rect(card_left, card_top, card_w, card_h, 12.0, 12.0);
    pb.stroke_into(dl, 1.0, bdr_c);

    // ── Header + Model Rows ──
    let strong_c = if dark { kgpui::white() } else { kgpui::black() };
    let ink_c = if dark { kgpui::white().with_alpha(0.92) } else { kgpui::black().with_alpha(0.88) };
    let muted_c = if dark { kgpui::white().with_alpha(0.45) } else { kgpui::black().with_alpha(0.45) };
    let faint_c = if dark { kgpui::white().with_alpha(0.40) } else { kgpui::black().with_alpha(0.36) };
    let check_ink = if dark { kui_ui::rgb(0xf4f4f5) } else { kui_ui::rgb(0x18181b) };

    var rows_stack = kui_ui::div(ui)
        .absolute()
        .left(card_left + 6.0)
        .top(rows_top)
        .w(264.0)
        .flex_col();

    for idx in 0..row_count {
        let model = default_menu_model(idx);
        let is_last = idx + 1 == row_count;
        let is_target = idx == target_row;
        let is_checked = idx == st.selected;
        let down = max(0.0, min(1.0, slide_get(st.row_press[idx], ui)));
        let r_top = rows_top + idx * row_h;
        let row_alpha = scene_mask_alpha(card_left + 40.0, r_top + row_h * 0.5);
        let check_alpha = scene_mask_alpha(card_left + 244.0, r_top + row_h * 0.5);
        let name_col = if is_last { faint_c } else if is_target || is_checked { strong_c } else { ink_c };

        let rid = kui_ui::eid_index(base, 20 + idx);
        var row_el = kui_ui::div(ui)
            .id_u64(rid)
            .role(kgpui::Role.ListItem)
            .aria_label(model.name)
            .relative()
            .w(264.0)
            .h(row_h)
            .pl(10.0 + 2.2 * down)
            .pr(12.0 + 1.5 * down)
            .top(0.6 * down)
            .rounded(8.0)
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_pointer()
            .opacity(row_alpha)
            .child(
                kui_ui::div(ui)
                    .size(18.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(if is_last { 0.60 } else { 1.0 })
                    .child(render_model_mark(ui, model.provider, dark))
            )
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .overflow_hidden()
                    .child(kui_ui::text_el(ui, model.name).text_size(14.5).text_color(name_col).whitespace_nowrap().truncate())
            );

        if is_checked {
            row_el = row_el.child(
                kui_ui::div(ui)
                    .size(14.0)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .opacity(check_alpha)
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, check_ink))
            );
        }
        rows_stack = rows_stack.child(row_el);
    }

    let fade_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    let header_alpha = scene_mask_alpha(card_left + 20.0, card_top + 20.0);

    let scene = kui_ui::div(ui)
        .relative()
        .w(384.0)
        .h(340.0)
        .flex_none()
        .overflow_hidden()
        .child(kui_ui::canvas_el(ui, 384.0, 340.0, dl.vertices).absolute().left(0.0).top(0.0))
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(card_left + 16.0)
                .top(card_top + 11.0)
                .h(16.0)
                .flex_row()
                .items_center()
                .opacity(header_alpha)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Best models", "精选模型")).text_size(12.0).text_color(muted_c).whitespace_nowrap())
        )
        .child(rows_stack)
        // Right-edge & bottom-edge soft dissolves matching upstream `scene_mask_alpha`
        .child(
            kui_ui::div(ui)
                .absolute()
                .right(0.0)
                .top(0.0)
                .w(66.0)
                .h(340.0)
                .bg_gradient(fade_bg.with_alpha(0.0), fade_bg, 0.0)
        )
        .child(
            kui_ui::div(ui)
                .absolute()
                .left(0.0)
                .bottom(0.0)
                .w(384.0)
                .h(120.0)
                .bg_gradient(fade_bg.with_alpha(0.0), fade_bg, 1.5708)
        );

    let a11y = kui::tr(
        ui,
        "Frontier model picker showing DeepSeek, GPT, Claude Opus, Gemini, Mistral Large, Qwen, and Llama",
        "包含 DeepSeek、GPT、Claude Opus、Gemini、Mistral Large、Qwen 与 Llama 的前沿模型选择菜单场景",
    );

    kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.ListBox)
        .aria_label(a11y)
        .w_full()
        .min_h(340.0)
        .flex_row()
        .items_center()
        .justify_center()
        .child(scene)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let dark = ui.dark_mode;
    let stage_bg = if dark { kui_ui::rgb(0x0c0c0e) } else { kui_ui::rgb(0xf8f8fa) };
    let border_c = if dark { kgpui::white().with_alpha(0.08) } else { kgpui::black().with_alpha(0.06) };

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .rounded(16.0)
        .bg(stage_bg)
        .border_1()
        .border_color(border_c)
        .flex_col()
        .items_center()
        .justify_center()
        .p(16.0)
        .child(render(g_model_menu, ui))
}
