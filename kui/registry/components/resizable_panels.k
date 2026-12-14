// ResizablePanels — A horizontal split view with draggable and keyboard-operable
// dividers, spring transitions, rubber-band resistance, and collapsible outer panes.
// Source-to-source pure-K port of KUI registry/src/components/resizable_panels.rs
// and apps/story/src/family_story/workspace.rs.

namespace kui_resizable_panels;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;

struct Pane {
    id: const u8[:],
    label: const u8[:],
    share: f32,
    min_px: f32 = 80.0,
    collapsible: bool = false,
}

struct LayoutChanged {
    shares: f32[3] = [0.24, 0.46, 0.30],
    changed: bool = false,
}

struct Handle {
    index: i64 = 0,
    hovered: bool = false,
}

struct Drag {
    active: bool = false,
    index: i64 = -1,
    start_x: f32 = 0.0,
    origin_a: f32 = 0.0,
}

struct ResizablePanels {
    id_str: const u8[:],
    label: const u8[:],
    shares: f32[3] = [0.24, 0.46, 0.30],
    restore: f32[3] = [0.24, 0.46, 0.30],
}

fn rubber(distance: f32) -> f32 {
    if distance <= 0.0 { return 0.0; }
    44.0 * distance * 0.55 / (44.0 + 0.55 * distance)
}

fn new(id: const u8[:] = "workspace-layout", label: const u8[:] = "Three panes") -> ResizablePanels {
    ResizablePanels {
        id_str: id,
        label: label,
        shares: [0.24, 0.46, 0.30],
        restore: [0.24, 0.46, 0.30],
    }
}

fn render_pane_content(
    ui: kui_ui::Ui&,
    idx: i64,
    label_txt: const u8[:],
    width_px: f32,
    is_edge: bool,
) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let px_lbl = str(round(width_px) as i64, " px");

    var body = kui_ui::div(ui)
        .size_full().p(16.0)
        .flex_col()
        .child(kui_ui::text_el(ui, label_txt).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, px_lbl).text_size(12.0).text_color(p.faint).whitespace_nowrap());

    if is_edge {
        body = body.bg(p.stage);
        if idx == 0 { body = body.rounded_tl(r).rounded_bl(r); }
        else { body = body.rounded_tr(r).rounded_br(r); }
    }

    var skel = kui_ui::div(ui).mt(16.0).w_full().flex_col().gap(8.0);
    if idx == 0 {
        let fracs: f32[3] = [0.70, 0.52, 0.64];
        for f in fracs {
            skel = skel.child(kui_ui::div(ui).w_pct(f).h(8.0).rounded(r).bg(p.ink.opacity(0.10)));
        }
    } else if idx == 1 {
        let fracs: f32[4] = [0.88, 0.76, 0.82, 0.54];
        for f in fracs {
            skel = skel.child(kui_ui::div(ui).w_pct(f).h(8.0).rounded(r).bg(p.ink.opacity(0.10)));
        }
    } else {
        let fracs: f32[3] = [0.62, 0.80, 0.46];
        for f in fracs {
            skel = skel.child(kui_ui::div(ui).w_pct(f).h(8.0).rounded(r).bg(p.ink.opacity(0.10)));
        }
    }
    body.child(skel)
}

fn render(rp: ResizablePanels&, ui: kui_ui::Ui&, frame_w: f32, frame_h: f32) -> kui_ui::El, LayoutChanged {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(rp.id_str);
    let div0_id = kui_ui::eid_index(kui_ui::eid_child(base, "divider"), 0);
    let div1_id = kui_ui::eid_index(kui_ui::eid_child(base, "divider"), 1);

    let avail_w = max(220.0, frame_w - 4.0);
    let min_px: f32[3] = [80.0, 120.0, 80.0];
    let collapsible: bool[3] = [true, false, true];
    let pane_labels: const u8[:][3] = [
        kui::tr(ui, "Sidebar", "侧栏"),
        kui::tr(ui, "Content", "内容"),
        kui::tr(ui, "Details", "详情"),
    ];

    var ev = LayoutChanged { shares: rp.shares, changed: false };
    let root_b = ui.bounds_of(base);

    // Handle double-click reset on either divider
    if ui.double_clicked_eid == div0_id || ui.double_clicked_eid == div1_id {
        rp.shares = [0.24, 0.46, 0.30];
        ev = LayoutChanged { shares: rp.shares, changed: true };
    }

    // Handle drag & click & keyboard on both dividers
    let div_ids: u64[2] = [div0_id, div1_id];
    for di in 0..2 {
        let did = div_ids[di];
        let a_i = di;
        let b_i = di + 1;
        let pair_px = (rp.shares[a_i] + rp.shares[b_i]) * avail_w;
        let lo = min(pair_px, min_px[a_i]);
        let hi = max(lo, pair_px - min_px[b_i]);

        if ui.dragging_eid == did && root_b.size.width > 1.0 {
            let base_x: f32 = if di == 0 { 0.0 } else { rp.shares[0] * avail_w + 1.0 };
            let raw = ui.mouse_pos.x - (root_b.origin.x + 1.0 + base_x);
            var next_a: f32 = raw;
            if collapsible[a_i] && raw < lo - 36.0 {
                next_a = 0.0;
            } else if collapsible[b_i] && raw > hi + 36.0 {
                next_a = pair_px;
            } else if raw < lo {
                next_a = lo - rubber(lo - raw);
            } else if raw > hi {
                next_a = hi + rubber(raw - hi);
            }
            next_a = kui_ui::clampf(next_a, 0.0, pair_px);
            if next_a == 0.0 && rp.shares[a_i] > 0.0 { rp.restore[a_i] = rp.shares[a_i]; }
            if next_a == pair_px && rp.shares[b_i] > 0.0 { rp.restore[b_i] = rp.shares[b_i]; }
            rp.shares[a_i] = next_a / avail_w;
            rp.shares[b_i] = (pair_px - next_a) / avail_w;
            ev = LayoutChanged { shares: rp.shares, changed: true };
        } else if ui.was_clicked(did) {
            // Click toggles collapse/restore on outer collapsible pane
            if di == 0 {
                if rp.shares[0] <= 0.001 {
                    let rest = kui_ui::clampf(rp.restore[0] * avail_w, lo, hi);
                    rp.shares[0] = rest / avail_w;
                    rp.shares[1] = (pair_px - rest) / avail_w;
                } else {
                    rp.restore[0] = rp.shares[0];
                    rp.shares[0] = 0.0;
                    rp.shares[1] = pair_px / avail_w;
                }
                ev = LayoutChanged { shares: rp.shares, changed: true };
            } else {
                if rp.shares[2] <= 0.001 {
                    let rest = kui_ui::clampf(rp.restore[2] * avail_w, min_px[2], max(min_px[2], pair_px - min_px[1]));
                    rp.shares[2] = rest / avail_w;
                    rp.shares[1] = (pair_px - rest) / avail_w;
                } else {
                    rp.restore[2] = rp.shares[2];
                    rp.shares[2] = 0.0;
                    rp.shares[1] = pair_px / avail_w;
                }
                ev = LayoutChanged { shares: rp.shares, changed: true };
            }
        } else if ui.is_focused(did) {
            let cur_a = rp.shares[a_i] * avail_w;
            var next_a = cur_a;
            if ui.key_pressed_named("Left") {
                next_a = if cur_a <= lo + 0.5 && collapsible[a_i] { 0.0 } else { kui_ui::clampf(cur_a - 16.0, lo, hi) };
            } else if ui.key_pressed_named("Right") {
                next_a = if cur_a >= hi - 0.5 && collapsible[b_i] { pair_px } else { kui_ui::clampf(cur_a + 16.0, lo, hi) };
            } else if ui.key_pressed_named("Home") {
                next_a = lo;
            } else if ui.key_pressed_named("End") {
                next_a = hi;
            }
            if abs(next_a - cur_a) > 0.1 {
                if next_a == 0.0 && rp.shares[a_i] > 0.0 { rp.restore[a_i] = rp.shares[a_i]; }
                if next_a == pair_px && rp.shares[b_i] > 0.0 { rp.restore[b_i] = rp.shares[b_i]; }
                rp.shares[a_i] = next_a / avail_w;
                rp.shares[b_i] = (pair_px - next_a) / avail_w;
                ev = LayoutChanged { shares: rp.shares, changed: true };
            }
        }
    }

    // Spring smooth animated widths for each pane
    var anim_w: f32[3] = [rp.shares[0] * avail_w, rp.shares[1] * avail_w, rp.shares[2] * avail_w];
    var anim_active = false;
    for i in 0..3 {
        let pid = kui_ui::eid_index(kui_ui::eid_child(base, "pane-anim"), i);
        let target = rp.shares[i] * avail_w;
        {
            let ps .= ui.state_of(pid);
            if !ps.initialized {
                ps.initialized = true;
                ps.primary_slide.reset(target);
            }
            if ui.dragging_eid == div0_id || ui.dragging_eid == div1_id {
                ps.primary_slide.reset(target);
            } else {
                ps.primary_slide.duration(target, 0.28, rm);
            }
            let w_raw, wa = ps.primary_slide.value(rm);
            anim_w[i] = max(0.0, w_raw);
            if wa { anim_active = true; }
        }
    }
    if anim_active { ui.request_animation_frame(); }

    var group = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(rp.label)
        .relative().size_full().overflow_hidden()
        .flex_row();

    var offset_x: f32 = 0.0;
    var grip_x: f32[2] = [0.0, 0.0];

    for i in 0..3 {
        let w_i = anim_w[i];
        var pane_box = kui_ui::div(ui)
            .flex_none().w(w_i).h_full().overflow_hidden();
        if w_i > 1.0 {
            let content_w = max(w_i, min_px[i]);
            let op = kui_ui::clamp01(w_i / max(1.0, min_px[i]));
            pane_box = pane_box.child(
                kui_ui::div(ui).w(content_w).h_full().opacity(op)
                    .child(render_pane_content(ui, i, pane_labels[i], w_i, i != 1))
            );
        }
        group = group.child(pane_box);
        offset_x += w_i;

        if i < 2 {
            grip_x[i] = offset_x;
            let collapsed = rp.shares[i] <= 0.001 || rp.shares[i + 1] <= 0.001;
            var line_el = kui_ui::div(ui).w(1.0).h_full().flex_none();
            if !collapsed { line_el = line_el.bg(p.line); }
            group = group.child(line_el);
            offset_x += 1.0;
        }
    }

    // Floating hit targets & hover pills for the two dividers
    for di in 0..2 {
        let did = div_ids[di];
        let collapsed = rp.shares[di] <= 0.001 || rp.shares[di + 1] <= 0.001;
        let active = ui.dragging_eid == did || ui.is_hovered(did) || ui.is_focused(did);
        let outer: f32 = if collapsed { 24.0 } else { 8.0 };
        let left_pos = kui_ui::clampf(grip_x[di] - outer, 0.0, max(0.0, avail_w - (1.0 + 2.0 * outer)));

        var grip = kui_ui::div(ui)
            .id_u64(did)
            .role(kgpui::Role.Splitter)
            .aria_label(pane_labels[di])
            .tab_index(0)
            .absolute().top(0.0).bottom(0.0).left(left_pos)
            .w(1.0 + 2.0 * outer)
            .flex_row().items_center().justify_center()
            .cursor_ew_resize()
            .focus_ring(p.focus);

        if collapsed {
            let is_left_collapsed = rp.shares[di] <= 0.001;
            grip = grip.child(
                kui_ui::div(ui)
                    .w(18.0).h(40.0).rounded(r).bg(p.panel).hover_bg(p.hover)
                    .border_1().border_color(p.line).shadow_sm()
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, if is_left_collapsed { "›" } else { "‹" }).text_size(14.0).font_medium().text_color(p.ink))
            );
        } else {
            let bar_h: f32 = if active { 32.0 } else { 20.0 };
            let bar_op: f32 = if active { 0.9 } else { 0.25 };
            grip = grip.child(
                kui_ui::div(ui)
                    .w(4.0).h(bar_h).rounded_full()
                    .bg(p.secondary).opacity(bar_op)
            );
        }
        group = group.child(grip);
    }

    let shell = kui_ui::div(ui)
        .w(frame_w).max_w(522.0).h(frame_h)
        .p(1.0).rounded(r).bg(p.panel)
        .border_1().border_color(p.line)
        .overflow_hidden()
        .child(group);

    return shell, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo:resizable-panels");
    let r_sid = kui_ui::eid_child(sid, "restore");

    var rp = new("workspace-layout", kui::tr(ui, "Three panes", "三个面板"));
    {
        let rs .= ui.state_of(sid);
        if rs.initialized {
            let s0 = kui_ui::clampf(rs.float_val, 0.0, 0.80);
            let s2 = kui_ui::clampf(rs.float_val2, 0.0, 0.80);
            let s1 = max(0.15, 1.0 - s0 - s2);
            let sum = s0 + s1 + s2;
            rp.shares = [s0 / sum, s1 / sum, s2 / sum];
        } else {
            rs.initialized = true;
            rs.float_val = 0.24;
            rs.float_val2 = 0.30;
        }
    }
    {
        let rr .= ui.state_of(r_sid);
        if rr.initialized {
            rp.restore[0] = max(0.16, rr.float_val);
            rp.restore[2] = max(0.16, rr.float_val2);
        } else {
            rr.initialized = true;
            rr.float_val = 0.24;
            rr.float_val2 = 0.30;
        }
    }

    let frame_w = min(522.0, max(300.0, ui.viewport_w - 32.0));
    let el, _ = rp.render(ui, frame_w, 320.0);

    {
        let rs .= ui.state_of(sid);
        rs.float_val = rp.shares[0];
        rs.float_val2 = rp.shares[2];
    }
    {
        let rr .= ui.state_of(r_sid);
        rr.float_val = rp.restore[0];
        rr.float_val2 = rp.restore[2];
    }
    el
}
