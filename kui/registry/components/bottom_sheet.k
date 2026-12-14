// BottomSheet — A bottom-anchored sheet with adjustable snap detents (45% / 92%),
// interactive drag handle, dimmed scrim, and Lisbon offsite browser frame stage.
// Source-to-source pure-K port of KUI registry/src/components/bottom_sheet.rs
// and apps/story/src/extra_story/media.rs.

namespace kui_bottom_sheet;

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

enum BottomSheetEvent {
    None,
    Opened,
    Closed,
    Snapped,
}

struct Drag {
    active: bool = false,
    origin_frac: f32 = 0.45,
}

struct BottomSheet {
    id_str: const u8[:],
    trigger: const u8[:],
    title: const u8[:],
    open: bool = false,
    snap: i64 = 0, // 0 = 0.45, 1 = 0.92
    detents: f32[2] = [0.45, 0.92],
}

fn new(
    id: const u8[:] = "bottom-sheet",
    trigger: const u8[:] = "View trip details",
    title: const u8[:] = "Lisbon, 3 nights",
) -> BottomSheet {
    BottomSheet {
        id_str: id,
        trigger: trigger,
        title: title,
        open: false,
        snap: 0,
        detents: [0.45, 0.92],
    }
}

fn render(bs: BottomSheet&, ui: kui_ui::Ui&, stage_w: f32, stage_h: f32, body: kui_ui::El) -> kui_ui::El, BottomSheetEvent {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(bs.id_str);
    let launch_id = kui_ui::eid_child(base, "sheet-launch");
    let scrim_id = kui_ui::eid_child(base, "sheet-scrim");
    let sheet_id = kui_ui::eid_child(base, "bottom-sheet");
    let handle_id = kui_ui::eid_child(base, "sheet-drag");
    let close_id = kui_ui::eid_child(base, "sheet-close");
    let anim_id = kui_ui::eid_child(base, "anim");

    var ev = BottomSheetEvent.None;

    if !bs.open && ui.was_clicked(launch_id) {
        bs.open = true;
        bs.snap = 0;
        ev = BottomSheetEvent.Opened;
    } else if bs.open {
        if ui.was_clicked(close_id) || ui.was_clicked(scrim_id) || ui.key_pressed_named("Escape") {
            bs.open = false;
            ev = BottomSheetEvent.Closed;
        } else if ui.was_clicked(handle_id) {
            bs.snap = if bs.snap == 0 { 1 } else { 0 };
            ev = BottomSheetEvent.Snapped;
        } else if ui.key_pressed_named("Up") {
            bs.snap = 1;
            ev = BottomSheetEvent.Snapped;
        } else if ui.key_pressed_named("Down") {
            bs.snap = 0;
            ev = BottomSheetEvent.Snapped;
        }
    }

    let target_frac: f32 = if bs.open { bs.detents[bs.snap % 2] } else { 0.0 };
    var cur_frac: f32 = target_frac;
    var fade_t: f32 = if bs.open { 1.0 } else { 0.0 };
    var anim_active = false;
    {
        let rs .= ui.state_of(anim_id);
        if !rs.initialized {
            rs.initialized = true;
            rs.primary_slide.reset(cur_frac);
            rs.secondary_slide.reset(fade_t);
        }
        rs.primary_slide.duration(target_frac, if bs.open { 0.38 } else { 0.28 }, rm);
        rs.secondary_slide.duration(if bs.open { 1.0 } else { 0.0 }, 0.16, rm);
        let h_raw, ha = rs.primary_slide.value(rm);
        let f_raw, fa = rs.secondary_slide.value(rm);
        cur_frac = kui_ui::clamp01(h_raw);
        fade_t = kui_ui::clamp01(f_raw);
        anim_active = ha || fa;
    }
    if anim_active { ui.request_animation_frame(); }

    // Contained Lisbon trip browser stage matching upstream extra_story/media.rs
    let top_bar = kui_ui::div(ui)
        .w_full().h(36.0).px_pad(14.0).flex_none()
        .bg(p.panel).border_b_1().border_color(p.line)
        .flex_row().items_center().justify_between()
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(6.0)
                .child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.line))
                .child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.line))
                .child(kui_ui::div(ui).size(7.0).rounded_full().bg(p.line))
        )
        .child(
            kui_ui::div(ui).px_pad(10.0).py_pad(2.0).rounded_full().bg(p.stage.opacity(0.75))
                .child(kui_ui::text_el(ui, "trips.kense.dev/lisbon").text_size(11.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(kui_ui::div(ui).w(33.0));

    let hero = kui_ui::div(ui)
        .w_full().p(20.0)
        .flex_col().gap(6.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "TEAM OFFSITE · OCT 14–17", "团队出行 · 10 月 14–17 日")).text_size(11.5).text_color(p.faint))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Lisbon autumn studio", "里斯本秋季工坊")).text_size(18.0).font_semibold().text_color(p.ink))
        .child(kui_ui::text_el(ui, kui::tr(ui, "18 confirmed · Alfama & riverside loft", "18 人已确认 · 阿尔法玛与河畔阁楼")).text_size(13.0).text_color(p.secondary));

    let launch_btn = kui_ui::div(ui)
        .id_u64(launch_id)
        .role(kgpui::Role.Button)
        .aria_label(bs.trigger)
        .expanded(bs.open)
        .tab_index(0)
        .h(38.0).px_pad(16.0).flex_none()
        .rounded(r).bg(p.panel).hover_bg(p.hover)
        .border_1().border_color(p.line)
        .flex_row().items_center().justify_center()
        .cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::text_el(ui, bs.trigger).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());

    var stage_inner = kui_ui::div(ui)
        .size_full()
        .flex_col().justify_between()
        .child(kui_ui::div(ui).w_full().flex_col().child(top_bar).child(hero));

    // Prevent launch button from bleeding behind the open bottom sheet
    if !bs.open && cur_frac <= 0.02 {
        stage_inner = stage_inner.child(
            kui_ui::div(ui).w_full().pb(28.0).flex_row().items_center().justify_center()
                .child(launch_btn)
        );
    }

    var stage = kui_ui::div(ui)
        .id_u64(base)
        .relative()
        .w(stage_w).max_w(522.0).h(stage_h)
        .rounded(r).border_1().border_color(p.line)
        .bg(p.panel.blend(p.stage.opacity(0.35)))
        .overflow_hidden()
        .child(stage_inner);

    if bs.open || cur_frac > 0.01 || fade_t > 0.01 {
        let sheet_h = max(44.0, stage_h * cur_frac);
        let handle_hov = ui.is_hovered(handle_id);
        let snap_lbl = kui::tr(ui, "Adjust sheet height", "调整面板高度");

        let handle = kui_ui::div(ui)
            .id_u64(handle_id)
            .role(kgpui::Role.Slider)
            .aria_label(snap_lbl)
            .tab_index(0)
            .w_full().h(20.0).mb(4.0).flex_none()
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus)
            .child(
                kui_ui::div(ui).w(36.0).h(5.0).rounded_full()
                    .bg(if handle_hov { p.secondary } else { p.faint })
            );

        let close_btn = kui_ui::div(ui)
            .id_u64(close_id)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Close", "关闭"))
            .tab_index(0)
            .size(32.0).flex_none().rounded(r).hover_bg(p.hover)
            .flex_row().items_center().justify_center()
            .cursor_pointer().focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Close, 16.0, p.secondary));

        let sheet = kui_ui::div(ui)
            .id_u64(sheet_id)
            .role(kgpui::Role.Dialog)
            .aria_label(bs.title)
            .absolute().left(0.0).right(0.0).bottom(0.0)
            .h(sheet_h)
            .rounded_tl(r + 4.0).rounded_tr(r + 4.0)
            .bg(p.panel).border_t_1().border_color(p.line).shadow_lg()
            .overflow_y_scroll()
            .flex_col()
            .child(
                kui_ui::div(ui).w_full().pt(8.0).px_pad(24.0).pb(14.0)
                    .flex_col()
                    .child(handle)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(12.0)
                            .child(kui_ui::text_el(ui, bs.title).text_size(18.0).font_medium().text_color(p.ink))
                            .child(close_btn)
                    )
            )
            .child(kui_ui::div(ui).w_full().px_pad(24.0).pb(20.0).child(body));

        let scrim_alpha: f32 = if ui.dark_mode { 0.52 } else { 0.30 };
        let shade = kui_ui::div(ui)
            .id_u64(scrim_id)
            .overlay()
            .absolute().inset_0()
            .rounded(r)
            .bg(kgpui::black().opacity(scrim_alpha * fade_t))
            .overflow_hidden()
            .child(sheet);

        stage = stage.child(shade);
    }

    return stage, ev;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let sid = kui_ui::eid_hash("demo:bottom-sheet");

    var bs = new(
        "lisbon-sheet",
        kui::tr(ui, "View trip details", "查看行程详情"),
        kui::tr(ui, "Lisbon, 3 nights", "里斯本，3 晚"),
    );
    {
        let rs .= ui.state_of(sid);
        bs.open = rs.bool_val;
        bs.snap = rs.int_val & 1;
    }

    let keys: const u8[:][3] = [
        kui::tr(ui, "Flight", "航班"),
        kui::tr(ui, "Hotel", "酒店"),
        kui::tr(ui, "Workshop", "工坊"),
    ];
    let vals: const u8[:][3] = [
        kui::tr(ui, "Berlin → Lisbon · 09:15", "柏林 → 里斯本 · 09:15"),
        kui::tr(ui, "Santa Clara 1728 · Check-in 15:00", "Santa Clara 1728 · 15:00 入住"),
        kui::tr(ui, "Riverside Studio · 18 seats", "河畔工作室 · 18 个席位"),
    ];

    var body = kui_ui::div(ui).w_full().flex_col().gap(4.0);
    for i in 0..3 {
        var r_el = kui_ui::div(ui)
            .w_full().py_pad(8.0)
            .flex_row().items_center().justify_between().gap(12.0)
            .child(kui_ui::text_el(ui, keys[i]).text_size(13.0).text_color(p.secondary).flex_none())
            .child(kui_ui::text_el(ui, vals[i]).text_size(13.0).font_medium().text_color(p.ink).flex_1().min_w(0.0).text_right());
        if i > 0 { r_el = r_el.border_t_1().border_color(p.line); }
        body = body.child(r_el);
    }

    let stage_w = min(522.0, max(300.0, ui.viewport_w - 32.0));
    let el, _ = bs.render(ui, stage_w, 420.0, body);

    {
        let rs .= ui.state_of(sid);
        rs.bool_val = bs.open;
        rs.int_val = bs.snap & 1;
    }
    el
}
