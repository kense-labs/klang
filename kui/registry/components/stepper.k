// Sequential navigation with controlled advancement and revisitable completed steps.
// Direct pure-K port of upstream KUI `registry/src/components/stepper.rs`
// and `apps/story/src/family_story/insights.rs` ("stepper").

namespace kui_stepper;

import std;
import math;
import kgpui;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.editor;

let MARKER: f32 = 28.0;
let HIT: f32 = 32.0;
let HALO: f32 = 4.0;
let LINE: f32 = 2.0;
let VERTICAL_GAP: f32 = 24.0;
let VERTICAL_CLEARANCE: f32 = 6.0;
let HORIZONTAL_CLEARANCE: f32 = 8.0;

struct Step {
    label: u8[..96],
    description: u8[..192],
}

fn step(label: const u8[:], description: const u8[:]) -> Step {
    var l: u8[..96] = [];
    l.append(label);
    var d: u8[..192] = [];
    d.append(description);
    return Step { label: l, description: d };
}

struct Stepper {
    id: u8[..96],
    initial: i64,
    vertical: bool,
    compact: bool,
    steps: Step[..12],
}

fn new(id: const u8[:], steps: Step[..12], initial: i64 = 0) -> Stepper {
    var sid: u8[..96] = [];
    sid.append(id);
    var init_i = initial;
    if steps.len > 0 && init_i >= steps.len {
        init_i = steps.len - 1;
    }
    if init_i < 0 { init_i = 0; }
    return Stepper {
        id: sid,
        initial: init_i,
        vertical: false,
        compact: false,
        steps: steps,
    };
}

fn with_compact(s: Stepper, compact: bool) -> Stepper {
    var out = s;
    out.compact = compact;
    return out;
}

fn with_vertical(s: Stepper, vertical: bool) -> Stepper {
    var out = s;
    out.vertical = vertical;
    return out;
}

fn slugify(raw: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    var need_dash = false;
    for b in raw {
        let is_lower = b >= 97 && b <= 122;
        let is_upper = b >= 65 && b <= 90;
        let is_digit = b >= 48 && b <= 57;
        if is_lower || is_upper || is_digit {
            if need_dash && out.len > 0 {
                out.append("-");
            }
            need_dash = false;
            var ch: u8 = b;
            if is_upper { ch = b + 32; }
            out.push(ch);
        } else {
            need_dash = true;
        }
    }
    if out.len == 0 {
        out.append("your-workspace");
    }
    return out;
}

fn is_blank(raw: const u8[:]) -> bool {
    for b in raw {
        if b != 32 && b != 9 && b != 10 && b != 13 {
            return false;
        }
    }
    return true;
}

fn render_with_content(
    s: const Stepper&,
    ui: kui_ui::Ui&,
    has_content: bool,
    content_el: kui_ui::El,
    validation_error: const u8[:],
) -> kui_ui::El, i64, bool {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();
    let reduced = kui::disabled_motion();
    let n = s.steps.len;
    if n == 0 {
        return kui_ui::div(ui), 0, false;
    }

    let root_eid = kui_ui::eid_hash(s.id);
    let back_eid = kui_ui::eid_child(root_eid, "back");
    let next_eid = kui_ui::eid_child(root_eid, "next");

    var current: i64 = s.initial;
    var furthest: i64 = s.initial;
    var error_idx: i64 = -1;
    var finished = false;
    {
        let st .= ui.state_of(root_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = s.initial;
            st.float_val = s.initial;
            st.float_val2 = -1.0;
            st.bool_val = false;
        }
        current = st.int_val;
        furthest = (st.float_val + 0.5) as i64;
        error_idx = if st.float_val2 < -0.5 { -1 } else { (st.float_val2 + 0.5) as i64 };
        finished = st.bool_val;
    }
    if current < 0 { current = 0; }
    if current >= n { current = n - 1; }
    if furthest < current { furthest = current; }

    var prev_current = current;
    var select_target: i64 = -1;
    var just_finished = false;

    for i in 0..n {
        if i <= furthest {
            let hid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "stage"), i);
            if ui.was_clicked(hid) {
                select_target = i;
            }
        }
    }
    if current > 0 && ui.was_clicked(back_eid) {
        select_target = current - 1;
    }
    if ui.was_clicked(next_eid) {
        if validation_error.len > 0 {
            error_idx = current;
        } else if current + 1 < n {
            select_target = current + 1;
        } else {
            finished = true;
            just_finished = true;
            error_idx = -1;
        }
    }

    if select_target >= 0 && select_target < n && select_target != current {
        prev_current = current;
        current = select_target;
        if current > furthest { furthest = current; }
        error_idx = -1;
    }

    {
        let st .= ui.state_of(root_eid);
        st.int_val = current;
        st.float_val = furthest;
        st.float_val2 = error_idx;
        st.bool_val = finished;
    }

    let vertical = s.vertical;
    let sidebar = vertical && s.compact;
    var rail = if vertical {
        var c = kui_ui::div(ui).flex_col().items_start();
        if sidebar { c = c.flex_none().w(MARKER); }
        c
    } else {
        kui_ui::div(ui).w_full().flex_row().items_center()
    };

    for i in 0..n {
        let rseid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "step-anim"), i);
        let target_fill: f32 = if i < current { 1.0 } else { 0.0 };
        let target_ring: f32 = if i == current { 1.0 } else { 0.0 };
        var filled: f32 = target_fill;
        var active_ring: f32 = target_ring;
        {
            let st .= ui.state_of(rseid);
            if !st.initialized {
                st.initialized = true;
                st.primary_slide = kui_ui::slide_new(target_fill);
                st.secondary_slide = kui_ui::slide_new(target_ring);
            } else {
                if abs(st.primary_slide.to - target_fill) > 0.001 {
                    let dist: i64 = min(4, abs(i - prev_current));
                    st.primary_slide.delayed(target_fill, 0.4, 0.035 * dist, reduced);
                }
                if abs(st.secondary_slide.to - target_ring) > 0.001 {
                    st.secondary_slide.duration(target_ring, 0.26, reduced);
                }
            }
            let fv, f_act = st.primary_slide.value(reduced);
            let rv, r_act = st.secondary_slide.value(reduced);
            filled = kui_ui::clamp01(fv);
            active_ring = kui_ui::clamp01(rv);
            if f_act || r_act { ui.request_animation_frame(); }
        }

        let is_err = error_idx == i;
        let ink = if is_err { p.danger } else { p.ink };
        let disc_color = p.panel.blend(ink.opacity(filled));
        let ring_size = (MARKER + 2.0 * HALO) * (0.6 + 0.4 * active_ring);
        let bdr_w = 1.0 + active_ring * 0.5;
        let bdr_col = p.line.blend(ink.opacity(max(filled, active_ring)));

        var num_txt: u8[>..] = [];
        if is_err {
            num_txt.append("!");
        } else {
            format(num_txt, i + 1);
        }

        var disc = kui_ui::div(ui)
            .relative()
            .flex_none()
            .size(MARKER)
            .rounded_full()
            .border(bdr_w)
            .border_color(bdr_col)
            .bg(disc_color)
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, num_txt)
                    .text_size(12.0)
                    .font_medium()
                    .text_color(ink)
                    .opacity(1.0 - filled)
            );
        if filled > 0.001 {
            let chk_sz = 14.0 * (0.6 + filled * 0.4);
            disc = disc.child(
                kui_ui::div(ui)
                    .absolute()
                    .inset_0()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(kui::glyph_icon(ui, kui::Glyph.Check, chk_sz, p.neutral_inverse.opacity(filled)))
            );
        }

        var face = kui_ui::div(ui)
            .relative()
            .flex_none()
            .size(MARKER);
        if active_ring > 0.001 {
            let halo_bg = if is_err {
                p.danger.opacity(0.16 * active_ring)
            } else {
                p.hover.opacity(active_ring)
            };
            face = face.child(
                kui_ui::div(ui)
                    .absolute()
                    .left((MARKER - ring_size) * 0.5)
                    .top((MARKER - ring_size) * 0.5)
                    .size(ring_size)
                    .rounded_full()
                    .bg(halo_bg)
            );
        }
        face = face.child(disc);

        var marker = kui_ui::div(ui)
            .relative()
            .flex_none()
            .size(MARKER);
        if i <= furthest {
            let hid = kui_ui::eid_index(kui_ui::eid_child(root_eid, "stage"), i);
            marker = marker.child(
                kui_ui::div(ui)
                    .id_u64(hid)
                    .absolute()
                    .left((MARKER - HIT) * 0.5)
                    .top((MARKER - HIT) * 0.5)
                    .size(HIT)
                    .rounded_full()
                    .cursor_pointer()
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .child(face)
            );
        } else {
            marker = marker.child(face);
        }

        let has_next = i + 1 < n;
        if vertical {
            var item_row = kui_ui::div(ui)
                .w_full()
                .relative()
                .flex_row()
                .items_start()
                .gap(12.0)
                .child(marker);
            if !sidebar {
                item_row = item_row.child(
                    kui_ui::text_el(ui, s.steps[i].label)
                        .flex_1()
                        .min_w(0.0)
                        .pt(4.0)
                        .text_size(13.0)
                        .text_color(p.secondary)
                );
            }
            if has_next {
                item_row = item_row.pb(VERTICAL_GAP).child(
                    kui_ui::div(ui)
                        .absolute()
                        .left((MARKER - LINE) * 0.5)
                        .top(MARKER + VERTICAL_CLEARANCE)
                        .bottom(VERTICAL_CLEARANCE)
                        .w(LINE)
                        .bg(p.line)
                        .child(
                            kui_ui::div(ui)
                                .w_full()
                                .h_pct(filled)
                                .bg(p.ink)
                        )
                );
            }
            rail = rail.child(item_row);
        } else {
            rail = rail.child(marker);
            if has_next {
                rail = rail.child(
                    kui_ui::div(ui)
                        .ml(HORIZONTAL_CLEARANCE)
                        .mr(HORIZONTAL_CLEARANCE)
                        .flex_1()
                        .h(LINE)
                        .bg(p.line)
                        .child(
                            kui_ui::div(ui)
                                .h_full()
                                .w_pct(filled)
                                .bg(p.ink)
                        )
                );
            }
        }
    }

    let show_caption = !sidebar || !has_content;
    let has_err = error_idx == current && validation_error.len > 0;
    let msg_text = if has_err { validation_error } else { s.steps[current].description };

    var body = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(4.0);
    if show_caption {
        body = body.child(
            kui_ui::text_el(ui, s.steps[current].label)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        );
    }
    if show_caption || has_err {
        body = body.child(
            kui_ui::text_el(ui, msg_text)
                .text_size(13.0)
                .text_color(if has_err { p.danger } else { p.secondary })
        );
    }
    if has_content {
        var wrap = kui_ui::div(ui).w_full();
        if show_caption { wrap = wrap.mt(12.0); }
        body = body.child(wrap.child(content_el));
    }

    let next_lbl = if current + 1 == n {
        kui::tr(ui, "Finish", "完成")
    } else {
        kui::tr(ui, "Continue", "继续")
    };
    let prim_bg, prim_fg = kui::tone_colors(p, kui::Tone.Primary);
    let next_bg = if ui.is_hovered(next_eid) { kui::primary_hover(p, 0.1) } else { prim_bg };
    let next_btn = kui_ui::div(ui)
        .id_u64(next_eid)
        .flex_none()
        .h(44.0)
        .px_pad(16.0)
        .rounded(r_surf)
        .bg(next_bg)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::text_el(ui, next_lbl)
                .text_size(13.5)
                .font_medium()
                .text_color(prim_fg)
                .whitespace_nowrap()
        );

    var actions = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .border_t_1()
        .border_color(p.line)
        .pt(16.0);
    if current > 0 {
        let back_btn = kui_ui::div(ui)
            .id_u64(back_eid)
            .flex_none()
            .h(44.0)
            .px_pad(16.0)
            .rounded(r_surf)
            .border_1()
            .border_color(p.line)
            .bg(if ui.is_hovered(back_eid) { p.hover } else { p.panel })
            .cursor_pointer()
            .flex_row()
            .items_center()
            .justify_center()
            .child(
                kui_ui::text_el(ui, kui::tr(ui, "Back", "上一步"))
                    .text_size(13.5)
                    .font_medium()
                    .text_color(p.ink)
                    .whitespace_nowrap()
            );
        actions = actions.child(back_btn);
    } else {
        actions = actions.child(kui_ui::div(ui));
    }
    actions = actions.child(next_btn);

    var root = kui_ui::div(ui)
        .id(s.id)
        .w_full()
        .max_w(470.0)
        .flex_col()
        .gap(16.0);
    if sidebar {
        root = root.child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_stretch()
                .gap(20.0)
                .child(rail)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .justify_between()
                        .gap(16.0)
                        .child(body)
                        .child(actions)
                )
        );
    } else {
        root = root.child(rail).child(body).child(actions);
    }
    return root, current, just_finished;
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r_surf = kui::surface_radius();

    let demo_eid = kui_ui::eid_hash("stepper-demo-state");
    let h_id = "stepper-opt-horiz";
    let v_id = "stepper-opt-vert";
    let h_eid = kui_ui::eid_hash(h_id);
    let v_eid = kui_ui::eid_hash(v_id);

    var is_vert = false;
    var note_done = false;
    {
        let st .= ui.state_of(demo_eid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = false;
            st.int_val = 0;
        }
        is_vert = st.bool_val;
        note_done = st.int_val != 0;
    }
    if ui.was_clicked(h_eid) { is_vert = false; }
    if ui.was_clicked(v_eid) { is_vert = true; }

    let stp_id = "stepper-wizard";
    let stp_eid = kui_ui::eid_hash(stp_id);
    var cur_step: i64 = 1;
    {
        let st .= ui.state_of(stp_eid);
        if st.initialized {
            cur_step = st.int_val;
        }
    }

    let f0_id = "wizard-field-0";
    let f1_id = "wizard-field-1";
    let f2_id = "wizard-field-2";
    let f0_val = ui.read_text_state(kui_ui::eid_hash(f0_id), "Emma");
    let f1_val = ui.read_text_state(kui_ui::eid_hash(f1_id), "");
    let f2_val = ui.read_text_state(kui_ui::eid_hash(f2_id), "studio@example.com");

    var has_content = false;
    var content_el = kui_ui::div(ui);
    var val_err: u8[>..] = [];

    if cur_step == 0 {
        has_content = true;
        var ed = kui::editor_new(f0_id, kui::InputMode.Single, "");
        kui::set_text(ed, f0_val);
        let ed_el, _ = kui::render_editor(ed, ui);
        ui.write_text_state(kui_ui::eid_hash(f0_id), kui::text_value(ed));
        content_el = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Profile name", "姓名")).text_size(12.5).font_medium().text_color(p.secondary))
            .child(ed_el);
    } else if cur_step == 1 {
        has_content = true;
        var ed = kui::editor_new(f1_id, kui::InputMode.Single, "Northwind Studio");
        kui::set_text(ed, f1_val);
        let ed_el, _ = kui::render_editor(ed, ui);
        let latest = kui::text_value(ed);
        ui.write_text_state(kui_ui::eid_hash(f1_id), latest);
        if is_blank(latest) {
            val_err.append(kui::tr(ui, "Enter a workspace name", "请输入工作区名称"));
        }
        var url_hint: u8[>..] = [];
        format(url_hint, "meridian.example/", slugify(latest));
        content_el = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Workspace name", "工作区名称")).text_size(12.5).font_medium().text_color(p.secondary))
            .child(ed_el)
            .child(kui_ui::text_el(ui, url_hint).text_size(12.0).text_color(p.secondary));
    } else if cur_step == 2 {
        has_content = true;
        var ed = kui::editor_new(f2_id, kui::InputMode.Single, "");
        kui::set_text(ed, f2_val);
        let ed_el, _ = kui::render_editor(ed, ui);
        ui.write_text_state(kui_ui::eid_hash(f2_id), kui::text_value(ed));
        content_el = kui_ui::div(ui)
            .w_full()
            .flex_col()
            .gap(6.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Team email", "团队邮箱")).text_size(12.5).font_medium().text_color(p.secondary))
            .child(ed_el);
    }

    var steps: Step[..12] = [];
    steps.push(step(kui::tr(ui, "Profile", "个人资料"), kui::tr(ui, "Your name and photo", "姓名和照片")));
    steps.push(step(kui::tr(ui, "Workspace", "工作区"), kui::tr(ui, "Name and web address", "名称和网址")));
    steps.push(step(kui::tr(ui, "Team", "团队"), kui::tr(ui, "Invite collaborators", "邀请协作者")));
    steps.push(step(kui::tr(ui, "Review", "审阅"), kui::tr(ui, "Confirm and finish", "确认并完成")));

    let stp = with_vertical(with_compact(new(stp_id, steps, 1), true), is_vert);
    let stp_el, _, finished_now = render_with_content(stp, ui, has_content, content_el, val_err);
    if finished_now { note_done = true; }

    {
        let st .= ui.state_of(demo_eid);
        st.bool_val = is_vert;
        st.int_val = if note_done { 1 } else { 0 };
    }

    let seg = kui_ui::div(ui)
        .flex_none()
        .flex_row()
        .items_center()
        .gap(4.0)
        .p(3.0)
        .rounded(r_surf)
        .bg(p.tray)
        .child(
            kui_ui::div(ui)
                .id(h_id)
                .h(28.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .bg(if !is_vert { p.panel } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Horizontal", "横向"))
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        )
        .child(
            kui_ui::div(ui)
                .id(v_id)
                .h(28.0)
                .px_pad(10.0)
                .rounded(r_surf)
                .bg(if is_vert { p.panel } else { kui_ui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(
                    kui_ui::text_el(ui, kui::tr(ui, "Vertical", "纵向"))
                        .text_size(13.0)
                        .text_color(p.ink)
                        .whitespace_nowrap()
                )
        );

    let hdr = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Set up your workspace", "设置工作区"))
                .text_size(15.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(seg);

    var frame_el = kui_ui::div(ui)
        .w_full()
        .max_w(520.0)
        .p(20.0)
        .rounded(r_surf)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .gap(16.0)
        .child(hdr)
        .child(stp_el);

    if note_done {
        frame_el = frame_el.child(
            kui_ui::text_el(ui, kui::tr(ui, "Workspace ready", "工作区已就绪"))
                .text_size(13.0)
                .text_color(p.success)
        );
    }

    return kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(frame_el);
}
