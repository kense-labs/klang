// AvatarGroup — Overlapping profile portraits with spring hover fan-out and expandable roster.
// Source-to-source pure-K port of KUI registry/src/components/avatar_group.rs & family_story/insights.rs.

namespace kui_avatar_group;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import components.avatar;

struct AvatarGroup {
    id_str: const u8[:],
    limit: i64 = 4,
    roster_open: bool = false,
}

fn new(id: const u8[:] = "avatar-group", limit: i64 = 4) -> AvatarGroup {
    AvatarGroup { id_str: id, limit: max(1, limit), roster_open: false }
}

fn render(ag: AvatarGroup&, ui: kui_ui::Ui&, people: const kui_avatar::Person[:]) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(ag.id_str);
    let stack_id = kui_ui::eid_child(base, "member-stack");
    let roster_btn_id = kui_ui::eid_child(base, "roster");

    let shown_count = min(people.len, ag.limit);
    let extra = if people.len > ag.limit { people.len - ag.limit } else { 0 };
    let total_vis = shown_count + (if extra > 0 { 1 } else { 0 });
    let middle: f32 = if total_vis > 0 { (total_vis - 1) * 0.5 } else { 0.0 };

    if extra == 0 { ag.roster_open = false; }
    if extra > 0 && ui.was_clicked(roster_btn_id) {
        ag.roster_open = !ag.roster_open;
    }

    var focused_idx: i64 = -1;
    for i in 0..shown_count {
        let slot_id = kui_ui::eid_index(stack_id, i);
        if ui.is_hovered(slot_id) { focused_idx = i; }
    }
    let over = ui.is_hovered(stack_id) || focused_idx >= 0;

    var faces = kui_ui::div(ui)
        .id_u64(stack_id)
        .flex_none().flex_row().items_center();

    for i in 0..shown_count {
        let person = people[i];
        let slot_id = kui_ui::eid_index(stack_id, i);
        let near: f32 = if focused_idx == i + 1 { -3.0 } else if focused_idx >= 0 && focused_idx + 1 == i { 3.0 } else { 0.0 };
        let goal_x: f32 = if over { (i - middle) * 4.0 + near } else { 0.0 };
        let is_sel = over && focused_idx == i;
        let goal_y: f32 = if is_sel { -2.0 } else { 0.0 };

        var ox: f32 = goal_x;
        var oy: f32 = goal_y;
        {
            let st .= ui.state_of(slot_id);
            if !st.initialized {
                st.initialized = true;
                st.primary_slide.reset(0.0);
                st.secondary_slide.reset(0.0);
            }
            st.primary_slide.duration(goal_x, 0.26, rm);
            st.secondary_slide.duration(goal_y, 0.18, rm);
            let xv, xa = st.primary_slide.value(rm);
            let yv, ya = st.secondary_slide.value(rm);
            ox = xv;
            oy = yv;
            if xa || ya { ui.request_animation_frame(); }
        }

        let face = kui_ui::div(ui)
            .id_u64(slot_id)
            .relative().left(ox).top(oy)
            .size(40.0).flex_none().p(2.0)
            .bg(p.stage).rounded_full()
            .flex_row().items_center().justify_center()
            .child(kui_avatar::portrait(ui, person, 36.0));

        let is_last = (i + 1 == shown_count) && (extra == 0);
        let slot_w: f32 = if is_last { 40.0 } else { 33.0 };
        faces = faces.child(
            kui_ui::div(ui).w(slot_w).flex_none().relative().child(face)
        );
    }

    if extra > 0 {
        let ov_goal: f32 = if over { middle * 4.0 } else { 0.0 };
        var ov_x: f32 = ov_goal;
        {
            let ost .= ui.state_of(roster_btn_id);
            if !ost.initialized {
                ost.initialized = true;
                ost.primary_slide.reset(0.0);
            }
            ost.primary_slide.duration(ov_goal, 0.26, rm);
            let xv, xa = ost.primary_slide.value(rm);
            ov_x = xv;
            if xa { ui.request_animation_frame(); }
        }
        faces = faces.child(
            kui_ui::div(ui).relative().left(ov_x).flex_none()
                .child(
                    kui_ui::div(ui)
                        .id_u64(roster_btn_id)
                        .role(kgpui::Role.Button)
                        .aria_label(kui::tr(ui, "Show members", "显示成员"))
                        .expanded(ag.roster_open)
                        .tab_index(0)
                        .size(36.0).rounded_full()
                        .bg(p.panel).hover_bg(p.hover)
                        .border_1().border_color(p.line)
                        .flex_row().items_center().justify_center()
                        .cursor_pointer().focus_ring(p.focus)
                        .child(kui_ui::text_el(ui, str("+", extra)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .flex_col().items_center().gap(10.0)
        .child(faces);

    if focused_idx >= 0 && focused_idx < shown_count {
        root = root.child(
            kui_ui::div(ui)
                .px_pad(8.0).py_pad(4.0).rounded(r).bg(p.panel).border_1().border_color(p.line)
                .child(kui_ui::text_el(ui, people[focused_idx].name).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    }

    if ag.roster_open && people.len > 0 {
        var roster = kui_ui::div(ui)
            .w(220.0).p(10.0).rounded(r)
            .bg(p.panel).border_1().border_color(p.line).shadow_sm()
            .flex_col().gap(8.0);
        for i in 0..people.len {
            roster = roster.child(
                kui_ui::div(ui).flex_row().items_center().gap(8.0)
                    .child(kui_avatar::portrait(ui, people[i], 24.0))
                    .child(kui_ui::text_el(ui, people[i].name).text_size(12.5).text_color(p.secondary).whitespace_nowrap())
            );
        }
        root = root.child(roster);
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:avatar-group");
    let minus_id = kui_ui::eid_child(sid, "minus");
    let plus_id = kui_ui::eid_child(sid, "plus");

    var count: i64 = 5;
    var roster_open = false;
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 5;
        }
        count = st.int_val;
        roster_open = st.bool_val;
    }

    if ui.was_clicked(minus_id) && count > 1 { count -= 1; }
    if ui.was_clicked(plus_id) && count < 8 { count += 1; }

    let pool: kui_avatar::Person[8] = [
        kui_avatar::person_with_art("Emma Collins", 0x7c53b1, 0xe26094, 0xffc46a),
        kui_avatar::person_with_art("Marcus Johnson", 0x62b39c, 0x65d1c2, 0xf281ba),
        kui_avatar::person_with_art("Ava Mitchell", 0xfa9d6b, 0xe8c956, 0xb8d686),
        kui_avatar::person_new("Ari Singh"),
        kui_avatar::person_with_art("Sofia Ramirez", 0x7c53b1, 0xe26094, 0xffc46a),
        kui_avatar::person_new("Taylor Li"),
        kui_avatar::person_new("Daniel Park"),
        kui_avatar::person_new("Zoe Yang"),
    ];
    let active_people = pool[0..count];

    var ag = new("avatar-group", 4);
    ag.roster_open = roster_open;
    let group_el = ag.render(ui, active_people);

    {
        let st2 .= ui.state_of(sid);
        st2.int_val = count;
        st2.bool_val = ag.roster_open;
    }

    let controls = kui_ui::div(ui)
        .flex_row().items_center().gap(6.0)
        .child(
            kui_ui::div(ui).id_u64(minus_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Remove member", "减少成员")).tab_index(0)
                .flex_none().h(32.0).min_w(36.0).px_pad(10.0).rounded(r)
                .bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, "−").text_size(14.0).font_medium().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).id_u64(plus_id).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Add member", "添加成员")).tab_index(0)
                .flex_none().h(32.0).min_w(36.0).px_pad(10.0).rounded(r)
                .bg(p.panel).hover_bg(p.hover).border_1().border_color(p.line)
                .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, "+").text_size(14.0).font_medium().text_color(p.ink))
        );

    kui_ui::div(ui)
        .flex_col().items_center().gap(16.0)
        .child(group_el)
        .child(controls)
}
