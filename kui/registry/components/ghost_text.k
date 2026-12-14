// GhostText — Host-driven inline completion drawn seamlessly alongside editable text,
// with animated preview streaming, Tab / Word accept, Escape dismiss, and GitHub PR story card.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/ghost_text.rs
// and apps/story/src/extra_story/ghost.rs.

namespace kui_ghost_text;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.brand_mark;
import primitives.pro_icons;
import components.pro_chrome;

enum GhostStatus {
    Idle,
    Waiting,
    Loading,
    Ready,
    Error,
}

enum GhostTextEvent {
    None,
    Cancel,
    Request,
    Changed,
    Accepted,
    Dismissed,
    PreviewStopped,
}

struct Generation {
    serial: u64 = 0,
    has_active: bool = false,
    active: u64 = 0,
}

fn gen_invalidate(g: Generation&) -> u64, bool {
    g.serial += 1;
    if g.has_active {
        let old = g.active;
        g.has_active = false;
        return old, true;
    }
    return 0, false;
}

fn gen_start(g: Generation&) -> u64 {
    g.serial += 1;
    g.active = g.serial;
    g.has_active = true;
    g.serial
}

fn gen_accepts(g: Generation, id: u64, composing: bool) -> bool {
    !composing && g.has_active && g.active == id
}

struct GhostText {
    initialized: bool = false,
    editor: kui::Editor = kui::Editor { .. },
    model: u8[..48] = [],
    suggestion: u8[..160] = [],
    status: GhostStatus = GhostStatus.Idle,
    generation: Generation = Generation {},
    focus: bool = false,
    preview_allowed: bool = true,
    preview_active: bool = false,
    plain: bool = true,
    content_min_height: f32 = 186.0,
    min_length: i64 = 3,
    user_edited: bool = false,
    last_chinese: bool = false,
    started_at: f64 = 0.0,
    wait_started_at: f64 = 0.0,
    last_event: GhostTextEvent = GhostTextEvent.None,
}

fn set_u8_48(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 48);
    for i in 0..n { dst.push(s[i]); }
}

fn set_u8_160(dst: u8[..160]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 160);
    for i in 0..n { dst.push(s[i]); }
}

fn initial_body(ui: const kui_ui::Ui&) -> const u8[:] {
    kui::tr(
        ui,
        "Customers who upgraded mid-cycle could be charged twice.\n\nThis change keeps the original subscription reference",
        "在账期中途升级的客户可能被重复扣款。\n\n此改动保留原订阅记录",
    )
}

fn preview_suffix(ui: const kui_ui::Ui&) -> const u8[:] {
    kui::tr(ui, " when a billing request is retried.", "，便于重试账单请求。")
}

fn live_completion(ui: const kui_ui::Ui&) -> const u8[:] {
    kui::tr(ui, " when the billing request is retried.", "，便于重试账单请求。")
}

// Slice the first `chars` UTF-8 codepoints safely from `s`.
fn utf8_prefix(s: const u8[:], max_chars: i64) -> u8[..160] {
    var out: u8[..160] = [];
    var i: i64 = 0;
    var count: i64 = 0;
    while i < s.len && count < max_chars {
        let b = s[i];
        var clen: i64 = 1;
        if (b & 0xE0) == 0xC0 { clen = 2; }
        else if (b & 0xF0) == 0xE0 { clen = 3; }
        else if (b & 0xF8) == 0xF0 { clen = 4; }
        if i + clen > s.len { clen = s.len - i; }
        if out.len + clen > 160 { break; }
        for k in 0..clen { out.push(s[i + k]); }
        i += clen;
        count += 1;
    }
    out
}

fn utf8_char_count(s: const u8[:]) -> i64 {
    var i: i64 = 0;
    var count: i64 = 0;
    while i < s.len {
        let b = s[i];
        var clen: i64 = 1;
        if (b & 0xE0) == 0xC0 { clen = 2; }
        else if (b & 0xF0) == 0xE0 { clen = 3; }
        else if (b & 0xF8) == 0xF0 { clen = 4; }
        i += clen;
        count += 1;
    }
    count
}

fn accept_ghost(st: GhostText&, word_only: bool) {
    if st.suggestion.len == 0 { return; }
    var take: i64 = st.suggestion.len;
    if word_only {
        var i: i64 = 0;
        while i < st.suggestion.len && st.suggestion[i] == ' ' { i += 1; }
        while i < st.suggestion.len && st.suggestion[i] != ' ' { i += 1; }
        take = max(1, i);
    }
    for k in 0..take {
        if st.editor.value.len < 256 {
            st.editor.value.push(st.suggestion[k]);
        }
    }
    st.editor.cursor = st.editor.value.len;
    var rem: u8[..160] = [];
    for k in take..st.suggestion.len {
        rem.push(st.suggestion[k]);
    }
    st.suggestion = rem;
    let _, _ = gen_invalidate(st.generation);
    st.status = if st.suggestion.len == 0 { GhostStatus.Idle } else { GhostStatus.Ready };
    st.user_edited = true;
    st.last_event = GhostTextEvent.Accepted;
}

fn stop_preview(st: GhostText&) {
    if !st.preview_allowed { return; }
    st.preview_allowed = false;
    st.preview_active = false;
    st.last_event = GhostTextEvent.PreviewStopped;
}

fn clear_ghost(st: GhostText&) {
    let _, _ = gen_invalidate(st.generation);
    st.suggestion.resize(0);
    st.status = GhostStatus.Idle;
    st.preview_active = false;
}

fn request_completion(st: GhostText&, ui: const kui_ui::Ui&) {
    let _, _ = gen_invalidate(st.generation);
    let id = gen_start(st.generation);
    st.suggestion.resize(0);
    st.status = GhostStatus.Loading;
    st.last_event = GhostTextEvent.Request;
    // Simulated immediate completion delivery matching extra_story/ghost.rs
    if gen_accepts(st.generation, id, false) {
        let comp = live_completion(ui);
        set_u8_160(st.suggestion, comp);
        st.generation.has_active = false;
        st.status = if st.suggestion.len > 0 { GhostStatus.Ready } else { GhostStatus.Idle };
    }
}

fn init_ghost(st: GhostText&, ui: const kui_ui::Ui&) {
    let is_zh = ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese;
    if !st.initialized {
        st.initialized = true;
        st.editor = kui::editor_new("ghost-text-editor", kui::InputMode.Multi, "");
        st.editor.set_text(initial_body(ui));
        set_u8_48(st.model, "Claude Haiku 5.5");
        st.plain = true;
        st.content_min_height = 186.0;
        st.preview_allowed = true;
        st.preview_active = true;
        st.started_at = kui_ui::now_secs();
        st.last_chinese = is_zh;
    } else if !st.user_edited && st.last_chinese != is_zh {
        st.editor.set_text(initial_body(ui));
        st.last_chinese = is_zh;
        if st.status == GhostStatus.Ready {
            set_u8_160(st.suggestion, live_completion(ui));
        }
    }
}

fn render_ghost_text(st: GhostText&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();

    let ed_id = st.editor.id;
    let action_id = kui_ui::eid_hash("ghost-action");

    // Clicking editor focuses it, stops preview, and triggers live completion
    if ui.was_clicked(ed_id) {
        ui.set_focus(ed_id, false);
        stop_preview(st);
        st.focus = true;
        if st.status == GhostStatus.Idle && st.editor.value.len >= st.min_length {
            request_completion(st, ui);
        }
    }

    // Handle action button click ("Tab to accept" / "Retry")
    if ui.was_clicked(action_id) {
        stop_preview(st);
        if st.status == GhostStatus.Ready {
            accept_ghost(st, false);
            ui.set_focus(ed_id, false);
        } else if st.status == GhostStatus.Error {
            ui.set_focus(ed_id, false);
            st.focus = true;
            request_completion(st, ui);
        } else if st.preview_active {
            // Allow clicking preview action chip too
            set_u8_160(st.suggestion, live_completion(ui));
            accept_ghost(st, false);
            ui.set_focus(ed_id, false);
        }
    }

    let is_focused = ui.is_focused(ed_id);
    if is_focused && st.preview_allowed {
        stop_preview(st);
        st.focus = true;
        if st.status == GhostStatus.Idle && st.editor.value.len >= st.min_length {
            request_completion(st, ui);
        }
    }
    st.focus = is_focused;

    // Keyboard shortcuts when editor is focused (Tab accept, Cmd/Ctrl+Right word accept, Escape dismiss)
    if is_focused {
        var handled_key = false;
        for i in 0..ui.events.len {
            let ev = ui.events[i];
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if k == "Tab" && st.status == GhostStatus.Ready {
                    accept_ghost(st, false);
                    handled_key = true;
                    break;
                } else if k == "ArrowRight" && (ev.meta || ev.ctrl) && st.status == GhostStatus.Ready {
                    accept_ghost(st, true);
                    handled_key = true;
                    break;
                } else if k == "Escape" && st.status == GhostStatus.Ready {
                    clear_ghost(st);
                    st.last_event = GhostTextEvent.Dismissed;
                    handled_key = true;
                    break;
                }
            }
        }
        if !handled_key {
            let ev_res = st.editor.handle_input(ui);
            if ev_res == kui::EditEvent.Changed {
                st.user_edited = true;
                stop_preview(st);
                st.last_event = GhostTextEvent.Changed;
                if st.editor.value.len >= st.min_length {
                    request_completion(st, ui);
                } else {
                    clear_ghost(st);
                }
            }
        }
    }

    // Animated visual preview streaming before real user interaction (160ms per 3 chars, matching ghost.rs)
    var display_ghost: u8[..160] = [];
    if st.preview_allowed && !st.focus && st.status == GhostStatus.Idle {
        st.preview_active = true;
        let full_preview = preview_suffix(ui);
        let total_chars = utf8_char_count(full_preview);
        if rm {
            set_u8_160(display_ghost, full_preview);
        } else {
            let elapsed = max(0.0, now - st.started_at);
            let cycle_steps = (total_chars + 2) / 3 + 16;
            let step = ((elapsed / 0.16) as i64) % max(1, cycle_steps);
            let count = min(total_chars, step * 3);
            display_ghost = utf8_prefix(full_preview, count);
            ui.request_animation_frame();
        }
    } else if st.suggestion.len > 0 {
        set_u8_160(display_ghost, st.suggestion);
    }

    let label = kui::tr(ui, "Description", "说明");
    let placeholder = kui::tr(ui, "Write a description…", "输入说明…");

    // Split text on "\n\n" so paragraphs match the upstream multi-line editor cleanly with inline ghost suffix!
    var para1: u8[..256] = [];
    var para2: u8[..256] = [];
    var has_para2 = false;
    var split_at: i64 = -1;
    for i in 0..st.editor.value.len {
        if i + 1 < st.editor.value.len && st.editor.value[i] == '\n' && st.editor.value[i + 1] == '\n' {
            split_at = i;
            break;
        }
    }
    if split_at >= 0 {
        for i in 0..split_at { para1.push(st.editor.value[i]); }
        for i in (split_at + 2)..st.editor.value.len { para2.push(st.editor.value[i]); }
        has_para2 = true;
    } else {
        for i in 0..st.editor.value.len { para1.push(st.editor.value[i]); }
    }

    var editor_content = kui_ui::div(ui)
        .id_u64(ed_id)
        .role(kgpui::Role.TextField)
        .aria_label(label)
        .tab_index(0)
        .w_full()
        .min_h(st.content_min_height)
        .flex_col()
        .gap(14.0)
        .cursor_text();

    if st.editor.value.len == 0 {
        editor_content = editor_content.child(
            kui_ui::text_el(ui, placeholder).text_size(14.0).line_height(22.0).text_color(p.faint)
        );
    } else if has_para2 {
        editor_content = editor_content.child(
            kui_ui::text_el(ui, para1).text_size(14.0).line_height(22.0).text_color(p.ink)
        );
        var second_line = kui_ui::div(ui).w_full().flex_col().gap(2.0);
        if display_ghost.len > 0 {
            second_line = second_line
                .child(kui_ui::text_el(ui, para2).text_size(14.0).line_height(22.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, display_ghost).text_size(14.0).line_height(22.0).text_color(p.faint));
        } else {
            second_line = second_line.child(kui_ui::text_el(ui, para2).text_size(14.0).line_height(22.0).text_color(p.ink));
        }
        editor_content = editor_content.child(second_line);
    } else {
        var single = kui_ui::div(ui).w_full().flex_col().gap(2.0)
            .child(kui_ui::text_el(ui, para1).text_size(14.0).line_height(22.0).text_color(p.ink));
        if display_ghost.len > 0 {
            single = single.child(kui_ui::text_el(ui, display_ghost).text_size(14.0).line_height(22.0).text_color(p.faint));
        }
        editor_content = editor_content.child(single);
    }

    let action_txt: const u8[:] = match st.status {
        Loading => kui::tr(ui, "Thinking…", "思考中…"),
        Ready => kui::tr(ui, "Tab to accept", "点击或按 Tab 接受"),
        Error => kui::tr(ui, "Retry", "重试"),
        _ => st.model,
    };

    let bm, has_bm = kui::infer_app_brand(st.model);
    var status_el = kui_ui::div(ui)
        .id("ghost-status")
        .role(kgpui::Role.Status)
        .flex_row()
        .items_center()
        .gap(6.0);
    if has_bm {
        status_el = status_el.child(kui::brand_mark_el(ui, bm, 14.0, p.secondary));
    }
    status_el = status_el.child(kui_ui::text_el(ui, st.model).text_size(12.0).text_color(p.secondary).whitespace_nowrap());

    var footer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_between()
        .items_center()
        .min_h(if st.plain { 24.0 } else { 30.0 })
        .gap(10.0)
        .child(status_el);

    if st.status == GhostStatus.Ready || st.status == GhostStatus.Error {
        let ready = st.status == GhostStatus.Ready;
        let aria = if ready {
            kui::tr(ui, "Accept suggestion", "接受建议")
        } else {
            kui::tr(ui, "Retry suggestion", "重试建议")
        };
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(action_id)
                .role(kgpui::Role.Button)
                .aria_label(aria)
                .tab_index(0)
                .h(24.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(8.0)
                .bg(kgpui::transparent_black())
                .hover_bg(p.tray)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, action_txt).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    } else if st.status == GhostStatus.Loading {
        footer = footer.child(kui_ui::text_el(ui, action_txt).text_size(12.0).text_color(p.secondary).whitespace_nowrap());
    } else if st.preview_active && display_ghost.len > 0 {
        let hint = kui::tr(ui, "Tab to accept", "点击或按 Tab 接受");
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(action_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Accept suggestion", "接受建议"))
                .tab_index(0)
                .h(24.0)
                .px_pad(8.0)
                .flex_none()
                .rounded(8.0)
                .bg(kgpui::transparent_black())
                .hover_bg(p.tray)
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, hint).text_size(12.0).text_color(p.faint).whitespace_nowrap())
        );
    }

    var root_el = kui_ui::div(ui)
        .id("ghost-text")
        .role(kgpui::Role.Group)
        .aria_label(label)
        .w_full()
        .max_w(680.0)
        .flex_col()
        .gap(8.0);
    if !st.plain {
        root_el = root_el
            .rounded(r)
            .border_1()
            .border_color(if st.focus { p.line.blend(p.ink.opacity(0.5)) } else { p.line })
            .bg(p.panel)
            .p(16.0)
            .child(kui_ui::text_el(ui, label).text_size(12.0).text_color(p.secondary));
    }
    root_el.child(editor_content).child(footer)
}

var preview_states: GhostText[24] = [GhostText { .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:ghost_text:session", true) {
        g_demo = GhostText { .. };
    }
    init_ghost(g_demo, ui);
    let p = kui::paint_get();
    let r = kui::surface_radius();

    kui_ui::div(ui)
        .w_full()
        .p(16.0)
        .flex_col()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(520.0)
                .overflow_hidden()
                .rounded(r)
                .border_1()
                .border_color(p.line)
                .bg(p.panel)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_start()
                        .gap(10.0)
                        .px_pad(16.0)
                        .py_pad(14.0)
                        .border_b_1()
                        .border_color(p.line)
                        .child(
                            kui_ui::div(ui)
                                .mt(2.0)
                                .flex_none()
                                .child(kui::brand_mark_el(ui, kui::BrandMark.GitHub, 16.0, p.ink))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(4.0)
                                .child(
                                    kui_ui::text_el(ui, kui::tr(
                                        ui,
                                        "Fix double charge on mid-cycle upgrades",
                                        "修复账期中途升级时的重复扣款",
                                    )).text_size(13.0).font_medium().text_color(p.ink)
                                )
                                .child(
                                    kui_ui::text_el(ui, kui::tr(
                                        ui,
                                        "Daniel Kim wants to merge 1 commit into main",
                                        "Daniel Kim 请求将 1 个提交合并至 main",
                                    )).text_size(12.0).text_color(p.secondary)
                                )
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .p(16.0)
                        .child(render_ghost_text(g_demo, ui))
                )
        )
}
