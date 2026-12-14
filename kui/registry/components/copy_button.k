// CopyButton — Write text to the clipboard and acknowledge only successful writes.
// Source-to-source pure-K port of KUI registry/src/components/copy_button.rs & family_story.rs.

namespace kui_copy_button;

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
import foundation.init;
import primitives.control;
import primitives.clipboard;
import primitives.family;
import primitives.glyph;

enum CopyOutcome {
    None,
    Copied,
    Failed,
}

struct CopyResult {
    ok: bool,
}

struct CopyButton {
    id_str: const u8[:],
    text: const u8[:] = "https://example.com/launch",
    label_str: const u8[:] = "Copy link",
    is_icon_only: bool = false,
    result: CopyOutcome = CopyOutcome.None,
    previous: CopyOutcome = CopyOutcome.None,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    reset_at: f32 = 0.0,
    busy: bool = false,
    epoch: i64 = 0,
}

fn new(id: const u8[:], text: const u8[:], label: const u8[:]) -> CopyButton {
    CopyButton {
        id_str: id,
        text: text,
        label_str: label,
        is_icon_only: false,
        result: CopyOutcome.None,
        previous: CopyOutcome.None,
        clock: kui_ui::phase_clock_new(),
        reset_at: 0.0,
    }
}

fn icon_only(cb: CopyButton) -> CopyButton {
    CopyButton { is_icon_only: true, ..cb }
}

fn draw_check_reveal(ui: kui_ui::Ui&, side: f32, reveal: f32, scale: f32, col: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let sc = (side / 24.0) * scale;
    let cx = side * 0.5;
    let cy = side * 0.5;
    let sw = 1.75 * sc;

    let p0x = cx + (3.0 - 12.0) * sc;
    let p0y = cy + (12.0 - 12.0) * sc;
    let p1x = cx + (9.0 - 12.0) * sc;
    let p1y = cy + (18.0 - 12.0) * sc;
    let p2x = cx + (21.0 - 12.0) * sc;
    let p2y = cy + (5.0 - 12.0) * sc;

    let l1 = sqrt((p1x - p0x) * (p1x - p0x) + (p1y - p0y) * (p1y - p0y));
    let l2 = sqrt((p2x - p1x) * (p2x - p1x) + (p2y - p1y) * (p2y - p1y));
    let draw_len = (l1 + l2) * kui_ui::clamp01(reveal);
    if draw_len > 0.01 {
        pb.move_to(kgpui::Point { x: p0x, y: p0y });
        if draw_len <= l1 {
            let f = draw_len / max(0.001, l1);
            pb.line_to(kgpui::Point { x: p0x + (p1x - p0x) * f, y: p0y + (p1y - p0y) * f });
        } else {
            pb.line_to(kgpui::Point { x: p1x, y: p1y });
            let f = min(1.0, (draw_len - l1) / max(0.001, l2));
            pb.line_to(kgpui::Point { x: p1x + (p2x - p1x) * f, y: p1y + (p2y - p1y) * f });
        }
        pb.stroke_into(dl, sw, col, true);
    }
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

// The result belongs to the write that started it. Repeated activations
// during a pending write must not reboot its animation or its reset timer.
fn render_result(cb: CopyButton&, ui: kui_ui::Ui&) -> kui_ui::El, CopyOutcome {
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let now = kui_ui::now_secs() as f32;
    let eid = kui_ui::eid_hash(cb.id_str);
    let start = ui.was_clicked(eid) && !cb.busy;
    if start {
        cb.epoch += 1;
        cb.busy = true;
        cb.reset_at = 0.0;
    }
    var completed = CopyOutcome.None;
    if cb.busy {
        let result = kui::copy_feedback(ui,eid,cb.text,start);
        if result != 0 {
            cb.busy = false;
            completed = if result > 0 { CopyOutcome.Copied } else { CopyOutcome.Failed };
            if cb.result != completed {
                cb.previous = cb.result;
                cb.result = completed;
                cb.clock.restart(rm);
            }
            cb.reset_at = now+1.9;
        } else if ui.clipboard_owner != eid {
            // An unrelated write superseded a pending platform request.
            cb.busy = false;
            cb.reset_at = now;
        }
    }
    if !cb.busy && cb.result != CopyOutcome.None {
        if now >= cb.reset_at {
            cb.previous = cb.result;
            cb.result = CopyOutcome.None;
            cb.clock.restart(rm);
            cb.reset_at = 0.0;
        } else { ui.request_animation_frame(); }
    }

    let p = kui::paint_get();
    let r = kui::surface_radius();

    let lbl: const u8[:] = match cb.result {
        None => cb.label_str,
        Copied => kui::tr(ui, "Copied", "已复制"),
        Failed => kui::tr(ui, "Failed", "失败"),
    };
    let ink = match cb.result {
        None => p.ink,
        Copied => p.success,
        Failed => p.danger,
    };

    let age, age_anim = cb.clock.time(0.26, rm);
    if age_anim { ui.request_animation_frame(); }

    let pressed = ui.control_pressed(eid);
    let hovered = ui.is_hovered(eid);
    var prs_t: f32 = 0.0;
    {
        let st .= ui.state_of(eid);
        if !st.initialized { st.press_slide = kui_ui::slide_snappy(0.0); st.initialized = true; }
        st.press_slide.set(if pressed { 1.0 } else { 0.0 }, rm);
        let pv, pa = st.press_slide.value(rm);
        prs_t = kui_ui::clamp01(pv);
        if pa { ui.request_animation_frame(); }
    }

    let scale = 1.0 - prs_t * (if cb.is_icon_only { 0.04 } else { 0.03 });
    let side = 16.0 * scale;
    let fade_in = kui_ui::standard_ease(kui_ui::clamp01(age / 0.16));
    let glyph_el = match cb.result {
        Copied => {
            let rev = kui_ui::standard_ease(kui_ui::clamp01((age - 0.04) / 0.22));
            draw_check_reveal(ui, side, rev, 0.85 + 0.15 * fade_in, ink.opacity(fade_in))
        },
        Failed => kui::glyph_icon(ui, kui::Glyph.Alert, side * (0.85 + 0.15 * fade_in), ink.opacity(fade_in)),
        None => kui::glyph_icon(ui, kui::Glyph.Copy, side * (0.85 + 0.15 * fade_in), ink.opacity(fade_in)),
    };

    let base_bc = if cb.is_icon_only { kgpui::transparent_black() } else { p.line };
    let bc = if hovered { p.secondary.opacity(0.48) } else { base_bc };
    let bg_c = if cb.is_icon_only { kgpui::transparent_black() } else { p.panel };
    let visible = kui::control_width(ui, eid, kui::label_advance(lbl, 14.0), 0.22, rm);
    let wide = if cb.is_icon_only { 36.0 } else { 50.0 + visible };
    var slot = kui_ui::div(ui).relative().size(side).flex_none().flex_row().items_center().justify_center();
    if age < 0.10 {
        let old = match cb.previous { None => kui::Glyph.Copy, Copied => kui::Glyph.Check, Failed => kui::Glyph.Alert };
        let prev_ink = match cb.previous { None => p.ink, Copied => p.success, Failed => p.danger };
        slot = slot.child(kui_ui::div(ui).absolute().inset_0()
            .child(kui::glyph_icon(ui, old, side, prev_ink.opacity(1.0 - kui_ui::standard_ease(age / 0.10)))));
    }
    slot = slot.child(glyph_el);

    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .role(kgpui::Role.Button)
        .aria_label(cb.label_str)
        .tab_index(0)
        .flex_none()
        .h(36.0 * scale)
        .w(wide * scale)
        .rounded(r)
        .bg(bg_c)
        .border_1().border_color(bc)
        .flex_row().items_center().justify_center().gap(8.0)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(slot);
    if !cb.is_icon_only {
        let prev: const u8[:] = match cb.previous {
            None => cb.label_str,
            Copied => kui::tr(ui, "Copied", "已复制"),
            Failed => kui::tr(ui, "Failed", "失败"),
        };
        btn = btn.child(kui::control_lettering(ui, prev, lbl, 14.0 * scale, p.ink, visible * scale, age));
    }

    let wrap = kui_ui::div(ui)
        .flex_none().h(36.0).w(wide)
        .flex_row().items_center().justify_center()
        .child(btn);
    return wrap,completed;
}

fn render(cb: CopyButton&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let el,outcome = cb.render_result(ui);
    return el,outcome == CopyOutcome.Copied;
}

fn outcome_to_i64(o: CopyOutcome) -> i64 {
    match o { None => 0, Copied => 1, Failed => 2 }
}

fn i64_to_outcome(v: i64) -> CopyOutcome {
    if v == 1 { return CopyOutcome.Copied; }
    if v == 2 { return CopyOutcome.Failed; }
    CopyOutcome.None
}

fn demo_button(cb: CopyButton&, ui: kui_ui::Ui&) -> kui_ui::El {
    let key = kui_ui::eid_child(kui_ui::eid_hash(cb.id_str),"demo:copy-button");
    {
        let st .= ui.state_of(key);
        cb.result = i64_to_outcome(st.int_val & 3);
        cb.previous = i64_to_outcome((st.int_val >> 2) & 3);
        cb.epoch = st.int_val >> 4;
        cb.clock = st.clock;
        cb.reset_at = st.float_val;
        cb.busy = st.bool_val;
    }
    let el,_ = cb.render(ui);
    {
        let st .= ui.state_of(key);
        st.int_val = outcome_to_i64(cb.result) | (outcome_to_i64(cb.previous) << 2) | (cb.epoch << 4);
        st.clock = cb.clock;
        st.float_val = cb.reset_at;
        st.bool_val = cb.busy;
    }
    el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    var link = new("link", "https://example.com/launch", kui::tr(ui, "Copy link", "复制链接"));
    var invite = new("invite", "KUI-4821", kui::tr(ui, "Copy invite code", "复制邀请码")).icon_only();
    let el0 = link.demo_button(ui);
    let el1 = invite.demo_button(ui);

    kui_ui::div(ui)
        .w(min(400.0,ui.viewport_w-16.0)).pb(38.0)
        .flex_col().gap(20.0)
        .child(
            kui_ui::div(ui).flex_col().gap(8.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Share link", "分享链接")).text_size(13.0).text_color(p.secondary))
                .child(
                    kui_ui::div(ui)
                        .w_full().h(44.0).rounded(r).bg(p.panel)
                        .pl(15.0).pr(5.0)
                        .flex_row().items_center()
                        .child(
                            kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden()
                                .child(kui_ui::text_el(ui, "example.com/launch").text_size(13.0).font_mono().text_color(p.ink).truncate())
                        )
                        .child(el0)
                )
        )
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(12.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Invite code", "邀请码")).text_size(13.0).text_color(p.secondary).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0)
                        .child(kui_ui::text_el(ui, "KUI-4821").text_size(13.0).font_mono().text_color(p.ink).whitespace_nowrap())
                )
                .child(el1)
        )
}
