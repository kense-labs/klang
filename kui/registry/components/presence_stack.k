// PresenceStack — A live, keyed presence stack with animated typing pill, hover fan, and roster menu.
// Source-to-source pure-K port of KUI registry/src/components/presence_stack.rs & extra_story/inputs.rs.

namespace kui_presence_stack;

import std;
import math;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.avatar;

enum PresenceStatus {
    Active,
    Idle,
    Typing,
}

enum PresenceSize {
    Small,
    Medium,
    Large,
}

enum PresenceAlign {
    Start,
    End,
}

struct PresencePerson {
    id: const u8[:],
    name: const u8[:],
    status: PresenceStatus = PresenceStatus.Active,
    has_art: bool = false,
    grad_a: u32 = 0x7c53b1,
    grad_b: u32 = 0xe26094,
    grad_c: u32 = 0xffc46a,
    detail: const u8[:] = "",
}

struct PresenceStack {
    id_str: const u8[:],
    max_shown: i64 = 4,
    sz: PresenceSize = PresenceSize.Medium,
    align: PresenceAlign = PresenceAlign.Start,
    self_id: const u8[:] = "",
    open: bool = false,
}

fn new(id: const u8[:] = "presence-stack") -> PresenceStack {
    PresenceStack {
        id_str: id,
        max_shown: 4,
        sz: PresenceSize.Medium,
        align: PresenceAlign.Start,
        self_id: "",
        open: false,
    }
}

fn with_limit(ps: PresenceStack, m: i64) -> PresenceStack {
    PresenceStack { max_shown: max(1, min(20, m)), ..ps }
}

fn with_size(ps: PresenceStack, s: PresenceSize) -> PresenceStack {
    PresenceStack { sz: s, ..ps }
}

fn with_align(ps: PresenceStack, a: PresenceAlign) -> PresenceStack {
    PresenceStack { align: a, ..ps }
}

fn with_self_id(ps: PresenceStack, sid: const u8[:]) -> PresenceStack {
    PresenceStack { self_id: sid, ..ps }
}

fn size_pixels(s: PresenceSize) -> f32 {
    match s { Small => 28.0, Medium => 36.0, Large => 44.0 }
}

fn status_text(ui: const kui_ui::Ui&, st: PresenceStatus) -> const u8[:] {
    match st {
        Active => kui::tr(ui, "Active now", "在线"),
        Idle => kui::tr(ui, "Idle", "暂离"),
        Typing => kui::tr(ui, "Typing", "正在输入"),
    }
}

// Returns (El, selected_person_index: i64 or -1)
fn render(ps: PresenceStack&, ui: kui_ui::Ui&, people: const PresencePerson[:]) -> kui_ui::El, i64 {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let d = size_pixels(ps.sz);
    let base = kui_ui::eid_hash(ps.id_str);
    let trig_id = kui_ui::eid_child(base, "trigger");

    var picked_idx: i64 = -1;
    if ui.was_clicked(trig_id) {
        ps.open = !ps.open;
    }
    if ps.open && ui.key_pressed_named("Escape") {
        ps.open = false;
    }

    let count = min(people.len, ps.max_shown);
    let extra = if people.len > ps.max_shown { people.len - ps.max_shown } else { 0 };
    var hovered_slot: i64 = -1;
    for i in 0..count {
        let sid = kui_ui::eid_child(base, people[i].id);
        if ui.is_hovered(sid) { hovered_slot = i; }
    }
    let expanded = ui.is_hovered(trig_id) || hovered_slot >= 0;

    var fan: f32 = if expanded { 1.0 } else { 0.0 };
    {
        let st .= ui.state_of(base);
        if !st.initialized {
            st.initialized = true;
            st.primary_slide = kui_ui::slide_snappy(0.0);
        }
        st.primary_slide.duration(if expanded { 1.0 } else { 0.0 }, 0.40, rm);
        let fv, fa = st.primary_slide.value(rm);
        fan = kui_ui::clamp01(fv);
        if fa { ui.request_animation_frame(); }
    }

    let step = d * (0.67 + 0.39 * fan);
    let gaps_i = (if count > 0 { count - 1 } else { 0 }) + (if extra > 0 { 1 } else { 0 });
    let reserve = d + gaps_i * d * 1.06;
    let used = d + gaps_i * step;
    let origin: f32 = if ps.align == PresenceAlign.End { reserve - used } else { 0.0 };

    let now = kui_ui::now_secs() as f32;
    var has_typing = false;
    for i in 0..count {
        if people[i].status == PresenceStatus.Typing { has_typing = true; }
    }
    if has_typing && !rm { ui.request_animation_frame(); }

    var stack = kui_ui::div(ui)
        .id_u64(trig_id)
        .role(kgpui::Role.Button)
        .aria_label(kui::tr(ui, "People here now", "当前在线"))
        .expanded(ps.open)
        .tab_index(0)
        .relative().flex_none()
        .w(reserve).h(d + 4.0)
        .cursor_pointer().focus_ring(p.focus);

    for i in 0..count {
        let person = people[i];
        let sid = kui_ui::eid_child(base, person.id);
        let is_act = expanded && hovered_slot == i;
        let left_px = origin + i * step;
        let top_px: f32 = if is_act { -2.0 } else { 0.0 };

        let av_person = if person.has_art {
            kui_avatar::person_with_art(person.name, person.grad_a, person.grad_b, person.grad_c)
        } else {
            kui_avatar::person_new(person.name)
        };

        let disc = kui_ui::div(ui)
            .id_u64(sid)
            .absolute().left(left_px).top(top_px)
            .size(d).rounded_full()
            .border_2().border_color(p.panel)
            .overflow_hidden()
            .flex_row().items_center().justify_center()
            .child(kui_avatar::portrait(ui, av_person, d - 4.0));
        stack = stack.child(disc);

        if person.status == PresenceStatus.Typing {
            // Animated 3-dot dark typing pill (21x12px)
            let d0_y: f32 = if rm { 0.0 } else { -1.6 * max(0.0, sin(now * 5.0)) };
            let d1_y: f32 = if rm { 0.0 } else { -1.6 * max(0.0, sin(now * 5.0 - 1.0)) };
            let d2_y: f32 = if rm { 0.0 } else { -1.6 * max(0.0, sin(now * 5.0 - 2.0)) };
            let typing_pill = kui_ui::div(ui)
                .absolute().top(top_px + d - 10.0).left(left_px + d - 17.0)
                .w(21.0).h(12.0).rounded_full()
                .border_2().border_color(p.stage)
                .bg(p.ink)
                .flex_row().items_center().justify_center().gap(2.0)
                .child(kui_ui::div(ui).relative().top(d0_y).size(3.0).rounded_full().bg(p.inverse))
                .child(kui_ui::div(ui).relative().top(d1_y).size(3.0).rounded_full().bg(p.inverse))
                .child(kui_ui::div(ui).relative().top(d2_y).size(3.0).rounded_full().bg(p.inverse));
            stack = stack.child(typing_pill);
        } else {
            let dot_col = if person.status == PresenceStatus.Active { p.success } else { p.faint };
            let dot = kui_ui::div(ui)
                .absolute().top(top_px + d - 9.0).left(left_px + d - 10.0)
                .size(10.0).rounded_full()
                .border_2().border_color(p.stage)
                .bg(dot_col);
            stack = stack.child(dot);
        }
    }

    if extra > 0 {
        let ov_left = origin + count * step;
        stack = stack.child(
            kui_ui::div(ui)
                .absolute().left(ov_left).top(0.0)
                .size(d).rounded_full()
                .border_2().border_color(p.panel)
                .bg(p.tray)
                .flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, str("+", extra)).text_size(12.0).font_medium().text_color(p.secondary).whitespace_nowrap())
        );
    }

    var wrap = kui_ui::div(ui)
        .id_u64(base)
        .flex_col()
        .items_end()
        .gap(6.0)
        .child(stack);

    if ps.open {
        var menu = kui_ui::div(ui)
            .w(248.0).p(6.0).rounded(r)
            .bg(p.panel).border_1().border_color(p.line).shadow_md()
            .flex_col().gap(2.0)
            .role(kgpui::Role.Menu)
            .child(
                kui_ui::div(ui).px_pad(10.0).pt(6.0).pb(6.0)
                    .flex_row().items_center().justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Here now", "当前在线")).text_size(14.0).font_medium().text_color(p.ink))
                    .child(kui_ui::text_el(ui, str(people.len)).text_size(13.0).text_color(p.faint))
            );
        for i in 0..people.len {
            let person = people[i];
            let mid = kui_ui::eid_child(kui_ui::eid_child(base, "m"), person.id);
            if ui.was_clicked(mid) {
                picked_idx = i;
                ps.open = false;
            }
            let is_self = ps.self_id.len > 0 && ps.self_id == person.id;
            let name_txt: u8[>..] = if is_self {
                str(person.name, kui::tr(ui, " (you)", "（你）"))
            } else {
                str(person.name)
            };
            let det_txt = if person.detail.len > 0 { person.detail } else { status_text(ui, person.status) };
            let initials = kui::person_initials(person.name);
            let st_col = if person.status == PresenceStatus.Idle { p.faint } else { p.success };
            menu = menu.child(
                kui_ui::div(ui)
                    .id_u64(mid).role(kgpui::Role.MenuItem).tab_index(0)
                    .w_full().px_pad(8.0).py_pad(6.0).rounded(max(4.0, r - 2.0))
                    .hover_bg(p.hover).cursor_pointer().focus_ring(p.focus)
                    .flex_row().items_center().gap(10.0)
                    .child(
                        kui_ui::div(ui).flex_none().size(32.0).rounded_full().bg(p.tray)
                            .flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, initials).text_size(12.0).font_medium().text_color(p.secondary))
                    )
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(kui_ui::text_el(ui, name_txt).text_size(13.5).font_medium().text_color(p.ink).truncate())
                            .child(kui_ui::text_el(ui, det_txt).text_size(12.0).text_color(p.faint).truncate())
                    )
                    .child(kui_ui::div(ui).flex_none().size(8.0).rounded_full().bg(st_col))
            );
        }
        wrap = wrap.child(menu);
    }

    return wrap, picked_idx;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:presence-stack");
    let add_id = kui_ui::eid_child(sid, "presence-add");
    let rem_id = kui_ui::eid_child(sid, "presence-remove");
    let st_id = kui_ui::eid_child(sid, "presence-status");

    var count: i64 = 6;
    var emma_status: i64 = 2; // 0=Active, 1=Idle, 2=Typing
    var open = false;
    var selected_i: i64 = -1;
    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 6 | (2 << 4) | (15 << 8); // count=6, emma=Typing, selected=-1 (15)
        }
        count = st.int_val & 15;
        emma_status = (st.int_val >> 4) & 3;
        let raw_sel = (st.int_val >> 8) & 15;
        selected_i = if raw_sel == 15 { -1 } else { raw_sel };
        open = st.bool_val;
    }

    if ui.was_clicked(add_id) && count < 9 { count += 1; }
    if ui.was_clicked(rem_id) && count > 1 { count -= 1; }
    if ui.was_clicked(st_id) {
        if emma_status == 0 { emma_status = 2; }
        else if emma_status == 2 { emma_status = 1; }
        else { emma_status = 0; }
    }

    let em_st = if emma_status == 2 {
        PresenceStatus.Typing
    } else if emma_status == 1 {
        PresenceStatus.Idle
    } else {
        PresenceStatus.Active
    };

    let all_people: PresencePerson[9] = [
        PresencePerson { id: "me", name: "Alex Chen", status: PresenceStatus.Active, has_art: true, grad_a: 0xfa9d6b, grad_b: 0xe8c956, grad_c: 0xb8d686 },
        PresencePerson { id: "em", name: "Emma Lin", status: em_st, has_art: true, grad_a: 0x7c53b1, grad_b: 0xe26094, grad_c: 0xffc46a },
        PresencePerson { id: "sam", name: "Sam Park", status: PresenceStatus.Idle, has_art: true, grad_a: 0x62b39c, grad_b: 0x65d1c2, grad_c: 0xf281ba },
        PresencePerson { id: "lee", name: "Lee Kim", status: PresenceStatus.Active, has_art: true, grad_a: 0xa6c0c9, grad_b: 0xd1cbae, grad_c: 0xa8b8ae },
        PresencePerson { id: "mia", name: "Mia Evans", status: PresenceStatus.Active },
        PresencePerson { id: "kai", name: "Kai Liu", status: PresenceStatus.Active },
        PresencePerson { id: "guest-1", name: kui::tr(ui, "Guest 1", "访客 1"), status: PresenceStatus.Active },
        PresencePerson { id: "guest-2", name: kui::tr(ui, "Guest 2", "访客 2"), status: PresenceStatus.Active },
        PresencePerson { id: "guest-3", name: kui::tr(ui, "Guest 3", "访客 3"), status: PresenceStatus.Active },
    ];
    let visible = all_people[0..count];

    var ps = new("presence-example").with_self_id("me").with_align(PresenceAlign.End);
    ps.open = open;
    let stack_el, picked = ps.render(ui, visible);
    if picked >= 0 { selected_i = picked; }

    {
        let st2 .= ui.state_of(sid);
        let enc_sel: i64 = if selected_i < 0 { 15 } else { selected_i & 15 };
        st2.int_val = (count & 15) | ((emma_status & 3) << 4) | (enc_sel << 8);
        st2.bool_val = ps.open;
    }

    let others = max(0, count - 1);
    let sub_txt: u8[>..] = if ui.chinese {
        str("你和另外 ", others, " 人")
    } else {
        str("You and ", others, " others")
    };

    let card = kui_ui::div(ui)
        .w_full().min_h(104.0)
        .p(16.0).rounded(r).border_1().border_color(p.line).bg(p.panel)
        .flex_row().flex_wrap().items_center().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Project plan", "项目计划")).text_size(14.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, sub_txt).text_size(13.0).text_color(p.secondary))
        )
        .child(stack_el);

    let ctrl_row = kui_ui::div(ui)
        .flex_row().flex_wrap().items_center().gap(8.0)
        .child(
            kui_ui::div(ui).id_u64(add_id).role(kgpui::Role.Button).tab_index(0)
                .flex_none().h(32.0).px_pad(10.0).rounded(r).border_1().border_color(p.line).bg(p.panel).hover_bg(p.hover)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Someone joins", "有人加入")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(rem_id).role(kgpui::Role.Button).tab_index(0)
                .flex_none().h(32.0).px_pad(10.0).rounded(r).border_1().border_color(p.line).bg(p.panel).hover_bg(p.hover)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Someone leaves", "有人离开")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(st_id).role(kgpui::Role.Button).tab_index(0)
                .flex_none().h(32.0).px_pad(10.0).rounded(r).border_1().border_color(p.line).bg(p.panel).hover_bg(p.hover)
                .flex_row().items_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Change status", "切换状态")).text_size(12.0).text_color(p.ink).whitespace_nowrap())
        );

    var root = kui_ui::div(ui)
        .w_full().max_w(520.0)
        .flex_col().gap(16.0)
        .child(card)
        .child(ctrl_row);

    if selected_i >= 0 && selected_i < visible.len {
        let note = str(kui::tr(ui, "Selected", "已选择"), ": ", visible[selected_i].id);
        root = root.child(
            kui_ui::text_el(ui, note).text_size(12.0).text_color(p.secondary).whitespace_nowrap()
        );
    }
    root
}
