// ActionMorph — Floating create FAB that morphs with overshoot springs into a shortcut-driven
// action menu and inline composer with validation, segmented choices, and save confirmation.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/action_morph.rs
// and apps/story/src/extra_story/action_morph.rs.

namespace kui_action_morph;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.text;
import foundation.theme;
import primitives.control;
import primitives.editor;
import primitives.family;
import primitives.glyph;

let REST: f32 = 56.0;
let PAD_PX: f32 = 6.0;
let FACE_SECONDS: f32 = 0.22;

enum ActionMorphCorner {
    Start,
    End,
}

struct ActionMorphChoice {
    value: const u8[:],
    label: const u8[:],
}

struct ActionMorphComposer {
    title: const u8[:],
    placeholder: const u8[:],
    submit_label: const u8[:],
    success_label: const u8[:],
    empty_hint: const u8[:] = "",
    multiline: bool = false,
    choices_label: const u8[:] = "",
    choice_count: i64 = 0,
    default_choice: i64 = 0,
}

struct ActionMorphAction {
    id: const u8[:],
    label: const u8[:],
    description: const u8[:] = "",
    icon: kui::Glyph,
    shortcut: const u8[:] = "",
    composer: ActionMorphComposer,
}

struct ActionMorphSubmit {
    ticket: i64,
    action: const u8[:],
    text: const u8[:],
    choice: const u8[:] = "",
}

struct ActionMorphFailure {
    message: const u8[:],
}

enum Face {
    Rest,
    Menu,
    Compose,
}

struct Spring {
    start: f32 = 56.0,
    target: f32 = 56.0,
    velocity: f32 = 0.0,
    opens: bool = false,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

struct Skin {
    paint: kui::Paint,
    surface: kgpui::Hsla,
    field: kgpui::Hsla,
    primary: kgpui::Hsla,
    inverse: kgpui::Hsla,
    hover: kgpui::Hsla,
}

enum Kind {
    Task,
    Note,
    Reminder,
}

struct Entry {
    kind: Kind,
    text: const u8[:],
    time: const u8[:],
    done: bool = false,
}

struct ActionMorph {
    id_str: const u8[:],
    label: const u8[:],
    corner: ActionMorphCorner = ActionMorphCorner.End,
    face: Face = Face.Rest,
    compose_idx: i64 = 0,
    active_menu: i64 = 0,
    choice_idx: i64 = 0,
    problem: const u8[:] = "",
    success: const u8[:] = "",
}

fn skin_new() -> Skin {
    let theme = kui::theme_global();
    let p = kui::paint_get();
    let dark = theme.mode == kui::ThemeMode.Dark;
    let neutral = kui_ui::rgb(if dark { 0xbebebe } else { 0x383838 });
    let accent = theme.accent.for_mode(theme.mode);
    let primary = neutral.blend(accent);
    Skin {
        paint: p,
        surface: kui_ui::rgb(if dark { 0x1f1f1f } else { 0xffffff }),
        field: kui_ui::rgb(if dark { 0x242424 } else { 0xf4f4f4 }),
        primary: primary,
        inverse: theme.accent.on_fill(primary, p.inverse),
        hover: p.ink.opacity(if dark { 0.065 } else { 0.06 }),
    }
}

// Damped overshoot spring on expand / critically damped on collapse (exact match to action_morph.rs `Spring::sample`)
fn spring_sample_val(start: f32, target: f32, velocity: f32, opens: bool, age: f32, rm: bool) -> f32, f32, bool {
    if rm || age >= 0.68 {
        return target, 0.0, false;
    }
    let delta = start - target;
    var x: f32 = 0.0;
    var spd: f32 = 0.0;
    if opens {
        let decay: f32 = 16.0;
        let freq: f32 = 10.4;
        let coef = (velocity + decay * delta) / freq;
        let s = sin(freq * age);
        let c = cos(freq * age);
        let env = exp(-decay * age);
        let wave = delta * c + coef * s;
        x = wave * env;
        spd = (freq * (coef * c - delta * s) - decay * wave) * env;
    } else {
        let decay: f32 = 17.6;
        let coef = velocity + decay * delta;
        let wave = delta + coef * age;
        let env = exp(-decay * age);
        x = wave * env;
        spd = (coef - decay * wave) * env;
    }
    if (abs(x) < 0.045 && abs(spd) < 0.8) || (!opens && x * delta < 0.0) {
        return target, 0.0, false;
    }
    return target + x, spd, true;
}

fn step_spring(ui: kui_ui::Ui&, eid: u64, target: f32, growing: bool, rm: bool) -> f32, bool {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide.inner.from = target;
        st.primary_slide.to = target;
        st.primary_slide.inner.velocity = 0.0;
        st.bool_val = growing;
        st.clock.stop();
        return target, false;
    }
    let age = st.clock.age(rm);
    let cur, spd, _ = spring_sample_val(st.primary_slide.inner.from, st.primary_slide.to, st.primary_slide.inner.velocity, st.bool_val, age, rm);
    if abs(target - st.primary_slide.to) > 0.01 {
        if rm {
            st.primary_slide.inner.from = target;
            st.primary_slide.to = target;
            st.primary_slide.inner.velocity = 0.0;
            st.clock.stop();
            return target, false;
        }
        st.primary_slide.inner.from = cur;
        st.primary_slide.to = target;
        st.primary_slide.inner.velocity = spd;
        st.bool_val = growing;
        st.clock.restart(rm);
        return cur, true;
    }
    let val, _, active = spring_sample_val(st.primary_slide.inner.from, st.primary_slide.to, st.primary_slide.inner.velocity, st.bool_val, age, rm);
    return val, active;
}

// Vector return-key glyph matching action_morph.rs `return_key`
fn render_return_key(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(10.0, 2.0));
    pb.line_to(kui_ui::point(10.0, 7.0));
    pb.line_to(kui_ui::point(2.0, 7.0));
    pb.move_to(kui_ui::point(5.0, 4.0));
    pb.line_to(kui_ui::point(2.0, 7.0));
    pb.line_to(kui_ui::point(5.0, 10.0));
    pb.stroke_into(dl, 1.15, color, true);
    kui_ui::canvas_el(ui, 12.0, 12.0, dl.vertices)
}

// Vector animated checkmark stroke matching action_morph.rs `check`
fn render_check_mark(ui: kui_ui::Ui&, progress: f32, color: kgpui::Hsla) -> kui_ui::El {
    let t = kui_ui::clamp01(progress);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let ax: f32 = 3.0; let ay: f32 = 10.5;
    let bx: f32 = 8.0; let by: f32 = 15.5;
    let ex: f32 = 18.0; let ey: f32 = 5.5;
    pb.move_to(kui_ui::point(ax, ay));
    if t < 0.3333 {
        let f = t * 3.0;
        pb.line_to(kui_ui::point(ax + (bx - ax) * f, ay + (by - ay) * f));
    } else {
        pb.line_to(kui_ui::point(bx, by));
        let f = (t - 0.3333) * 1.5;
        pb.line_to(kui_ui::point(bx + (ex - bx) * f, by + (ey - by) * f));
    }
    pb.stroke_into(dl, 2.0, color, true);
    kui_ui::canvas_el(ui, 21.0, 21.0, dl.vertices)
}

// Vector inline alert badge matching action_morph.rs `error_mark`
fn render_error_mark(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.add_circle(6.5, 6.5, 5.2, 18);
    pb.move_to(kui_ui::point(6.5, 3.6));
    pb.line_to(kui_ui::point(6.5, 7.0));
    pb.move_to(kui_ui::point(6.5, 8.6));
    pb.line_to(kui_ui::point(6.5, 9.6));
    pb.stroke_into(dl, 1.15, color, true);
    kui_ui::canvas_el(ui, 13.0, 13.0, dl.vertices)
}

// Upstream extra_story/action_morph.rs exact demo:
// "Today" quick-capture board + 4 interactive entries + ActionMorph FAB -> Menu -> Composer + Saving works/fails toggle.
fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let skin = skin_new();
    let p = skin.paint;
    let radius = kui::surface_radius();
    let rm = kui::disabled_motion();

    let sid = kui_ui::eid_hash("demo:action-morph");
    let sp_w_eid = kui_ui::eid_child(sid, "sp-w");
    let sp_h_eid = kui_ui::eid_child(sid, "sp-h");
    let sp_r_eid = kui_ui::eid_child(sid, "sp-r");
    let hi_eid = kui_ui::eid_child(sid, "menu-hi");
    let trig_eid = kui_ui::eid_child(sid, "trigger");
    let mclose_eid = kui_ui::eid_child(sid, "menu-close");
    let back_eid = kui_ui::eid_child(sid, "back");
    let cclose_eid = kui_ui::eid_child(sid, "comp-close");
    let submit_eid = kui_ui::eid_child(sid, "submit");
    let field_eid = kui_ui::eid_child(sid, "field");
    let custom_text_eid = kui_ui::eid_child(sid, "added-text");
    let ok_mode_eid = kui_ui::eid_child(sid, "mode-ok");
    let fail_mode_eid = kui_ui::eid_child(sid, "mode-fail");

    let task_choices: ActionMorphChoice[3] = [
        ActionMorphChoice { value: "today", label: kui::tr(ui, "Today", "今天") },
        ActionMorphChoice { value: "tomorrow", label: kui::tr(ui, "Tomorrow", "明天") },
        ActionMorphChoice { value: "next-week", label: kui::tr(ui, "Next week", "下周") },
    ];
    let rem_choices: ActionMorphChoice[3] = [
        ActionMorphChoice { value: "in-one-hour", label: kui::tr(ui, "In 1 hour", "1 小时后") },
        ActionMorphChoice { value: "five", label: "5:00 PM" },
        ActionMorphChoice { value: "tomorrow", label: kui::tr(ui, "Tomorrow", "明天") },
    ];

    let actions: ActionMorphAction[3] = [
        ActionMorphAction {
            id: "task",
            label: kui::tr(ui, "Task", "任务"),
            description: kui::tr(ui, "Add to your list", "添加到待办清单"),
            icon: kui::Glyph.Check,
            shortcut: "T",
            composer: ActionMorphComposer {
                title: kui::tr(ui, "New task", "新任务"),
                placeholder: kui::tr(ui, "What needs doing?", "需要做什么？"),
                submit_label: kui::tr(ui, "Add task", "添加任务"),
                success_label: kui::tr(ui, "Task added", "任务已添加"),
                empty_hint: kui::tr(ui, "Give the task a title", "请填写任务标题"),
                multiline: false,
                choices_label: kui::tr(ui, "Due", "到期时间"),
                choice_count: 3,
                default_choice: 0,
            },
        },
        ActionMorphAction {
            id: "note",
            label: kui::tr(ui, "Note", "便笺"),
            description: kui::tr(ui, "Private to you", "仅自己可见"),
            icon: kui::Glyph.FileText,
            shortcut: "N",
            composer: ActionMorphComposer {
                title: kui::tr(ui, "New note", "新便笺"),
                placeholder: kui::tr(ui, "Write it down", "写下你的想法"),
                submit_label: kui::tr(ui, "Save note", "保存便笺"),
                success_label: kui::tr(ui, "Note saved", "便笺已保存"),
                empty_hint: kui::tr(ui, "Write a note first", "请先写下便笺内容"),
                multiline: true,
                choices_label: "",
                choice_count: 0,
                default_choice: 0,
            },
        },
        ActionMorphAction {
            id: "reminder",
            label: kui::tr(ui, "Reminder", "提醒"),
            description: kui::tr(ui, "Nudge me at a set time", "在指定时间提醒我"),
            icon: kui::Glyph.Bell,
            shortcut: "R",
            composer: ActionMorphComposer {
                title: kui::tr(ui, "New reminder", "新提醒"),
                placeholder: kui::tr(ui, "Remind me to…", "提醒我…"),
                submit_label: kui::tr(ui, "Set reminder", "设置提醒"),
                success_label: kui::tr(ui, "Reminder set", "提醒已设置"),
                empty_hint: kui::tr(ui, "Give the reminder a title", "请填写提醒标题"),
                multiline: false,
                choices_label: kui::tr(ui, "When", "提醒时间"),
                choice_count: 3,
                default_choice: 1,
            },
        },
    ];

    // Load persisted state:
    // bits 0..1: face_code (0=Rest, 1=Menu, 2=Compose)
    // bits 2..3: compose_idx (0..2)
    // bits 4..5: choice_idx (0..2)
    // bit 6: fail_mode
    // bit 7: entry0_done
    // bit 8: entry2_done (starts true)
    // bit 9: added_done
    // bits 10..11: added_kind (0=none, 1=Task, 2=Note, 3=Reminder)
    // bits 12..13: problem_code (0=none, 1=empty, 2=failed)
    // bits 14..15: added_choice
    var face_code: i64 = 0;
    var compose_idx: i64 = 0;
    var choice_idx: i64 = 0;
    var fail_mode = false;
    var entry0_done = false;
    var entry2_done = true;
    var added_done = false;
    var added_kind: i64 = 0;
    var problem_code: i64 = 0;
    var added_choice: i64 = 0;
    var just_saved = false;
    var error_triggered = false;

    {
        let st .= ui.state_of(sid);
        if st.initialized {
            let v = st.int_val;
            face_code = v & 3;
            compose_idx = (v >> 2) & 3;
            choice_idx = (v >> 4) & 3;
            fail_mode = ((v >> 6) & 1) == 1;
            entry0_done = ((v >> 7) & 1) == 1;
            entry2_done = ((v >> 8) & 1) == 1;
            added_done = ((v >> 9) & 1) == 1;
            added_kind = (v >> 10) & 3;
            problem_code = (v >> 12) & 3;
            added_choice = (v >> 14) & 3;
        }
    }

    // Handle board checkbox toggles & save mode toggle
    if ui.was_clicked(kui_ui::eid_child(sid, "chk-0")) { entry0_done = !entry0_done; }
    if ui.was_clicked(kui_ui::eid_child(sid, "chk-2")) { entry2_done = !entry2_done; }
    if ui.was_clicked(kui_ui::eid_child(sid, "chk-added")) { added_done = !added_done; }
    if ui.was_clicked(ok_mode_eid) { fail_mode = false; }
    if ui.was_clicked(fail_mode_eid) { fail_mode = true; }

    // Draft text editor for active composer
    let active_act = actions[max(0, min(2, compose_idx))];
    var draft_editor = kui::Editor {
        id: field_eid,
        mode: if active_act.composer.multiline { kui::InputMode.Multi } else { kui::InputMode.Single },
        placeholder: active_act.composer.placeholder,
        value: ui.read_text_state(field_eid, ""),
        ..
    };

    let prev_face = face_code;
    if face_code == 0 {
        if ui.was_clicked(trig_eid) {
            face_code = 1;
            problem_code = 0;
        }
    } else if face_code == 1 {
        if ui.was_clicked(mclose_eid) || ui.key_pressed_named("Escape") {
            face_code = 0;
        }
        // Single-key shortcuts T / N / R while menu open
        if ui.key_pressed_named("t") || ui.key_pressed_named("T") { compose_idx = 0; choice_idx = 0; face_code = 2; problem_code = 0; ui.set_focus(field_eid, false); }
        if ui.key_pressed_named("n") || ui.key_pressed_named("N") { compose_idx = 1; choice_idx = 0; face_code = 2; problem_code = 0; ui.set_focus(field_eid, false); }
        if ui.key_pressed_named("r") || ui.key_pressed_named("R") { compose_idx = 2; choice_idx = 1; face_code = 2; problem_code = 0; ui.set_focus(field_eid, false); }
        for i in 0..3 {
            if ui.was_clicked(kui_ui::eid_child(sid, str("mitem-", i))) {
                compose_idx = i;
                choice_idx = actions[i].composer.default_choice;
                face_code = 2;
                problem_code = 0;
                ui.set_focus(field_eid, false);
            }
        }
    } else if face_code == 2 {
        let ev = draft_editor.handle_input(ui);
        if ev == kui::EditEvent.Changed {
            ui.write_text_state(field_eid, draft_editor.value);
            problem_code = 0;
        }
        if ui.was_clicked(back_eid) || ev == kui::EditEvent.Cancelled || ui.key_pressed_named("Escape") {
            face_code = 1;
            problem_code = 0;
        } else if ui.was_clicked(cclose_eid) {
            face_code = 0;
            problem_code = 0;
        } else {
            // Segmented choices click
            if active_act.composer.choice_count > 0 {
                for ci in 0..3 {
                    if ui.was_clicked(kui_ui::eid_child(sid, str("ch-", ci))) {
                        choice_idx = ci;
                    }
                }
            }
            if ui.was_clicked(submit_eid) || ev == kui::EditEvent.Submitted {
                if draft_editor.value.len == 0 {
                    problem_code = 1;
                    error_triggered = true;
                } else if fail_mode {
                    problem_code = 2;
                    error_triggered = true;
                } else {
                    ui.write_text_state(custom_text_eid, draft_editor.value);
                    ui.write_text_state(field_eid, "");
                    draft_editor.value.resize(0);
                    added_kind = compose_idx + 1;
                    added_choice = choice_idx;
                    added_done = false;
                    problem_code = 0;
                    face_code = 0;
                    just_saved = true;
                }
            }
        }
    }

    // Track success check clock (1.6s) and error shake clock (0.26s)
    var success_active = false;
    var check_prog: f32 = 1.0;
    var err_shake: f32 = 0.0;
    {
        let st .= ui.state_of(sid);
        if just_saved {
            st.clock.restart(rm);
            st.bool_val = true;
        }
        if face_code != 0 { st.bool_val = false; }
        if st.bool_val {
            let age = st.clock.age(rm);
            if age < 1.6 {
                success_active = true;
                check_prog = kui_ui::ease(min(1.0, age / 0.24));
                if !rm { ui.request_animation_frame(); }
            } else {
                st.bool_val = false;
            }
        }
        if error_triggered {
            st.clock2.restart(rm);
        }
        if problem_code != 0 && !rm {
            let eage, eact = st.clock2.time(0.26, rm);
            if eact {
                err_shake = sin(eage * 62.0) * 4.0 * (1.0 - eage / 0.26);
                ui.request_animation_frame();
            }
        }

        // Persist packed integer state
        st.initialized = true;
        var v: i64 = (face_code & 3) | ((compose_idx & 3) << 2) | ((choice_idx & 3) << 4);
        if fail_mode { v = v | (1 << 6); }
        if entry0_done { v = v | (1 << 7); }
        if entry2_done { v = v | (1 << 8); }
        if added_done { v = v | (1 << 9); }
        v = v | ((added_kind & 3) << 10);
        v = v | ((problem_code & 3) << 12);
        v = v | ((added_choice & 3) << 14);
        st.int_val = v;
    }

    // Compute morphing FAB -> Menu -> Composer target dimensions & step 3 overshoot springs
    let board_w = min(488.0, max(310.0, ui.viewport_w - 32.0));
    let avail_w = max(REST, board_w - 32.0);
    let comp = actions[max(0, min(2, compose_idx))].composer;
    let field_h: f32 = if comp.multiline { 88.0 } else { 42.0 };
    let choice_h: f32 = if comp.choice_count > 0 { 68.0 } else { 0.0 };

    let tgt_w: f32 = if face_code == 0 { REST } else if face_code == 1 { min(256.0, avail_w) } else { min(320.0, avail_w) };
    let tgt_h: f32 = if face_code == 0 { REST } else if face_code == 1 { 38.0 + 3.0 * 57.0 + PAD_PX * 2.0 } else { 98.0 + field_h + choice_h + PAD_PX * 2.0 };
    let tgt_r: f32 = if face_code == 0 { REST * 0.5 } else { radius };
    let growing = face_code >= prev_face;

    let morph_w, aw = step_spring(ui, sp_w_eid, tgt_w, growing, rm);
    let morph_h, ah = step_spring(ui, sp_h_eid, tgt_h, growing, rm);
    let morph_r_raw, ar = step_spring(ui, sp_r_eid, tgt_r, growing, rm);
    if aw || ah || ar { ui.request_animation_frame(); }
    let morph_r = kui_ui::clampf(morph_r_raw, 0.0, min(morph_w, morph_h) * 0.5);

    // Build active morph surface content
    let morph_bg = if face_code == 0 {
        if success_active { skin.surface.blend(p.success.opacity(0.14)) } else { skin.primary }
    } else {
        skin.surface
    };

    var inner_content = kui_ui::div(ui).size_full();
    if face_code == 0 {
        let trig_mark = if success_active {
            render_check_mark(ui, check_prog, p.success)
        } else {
            kui::glyph_icon(ui, kui::Glyph.Plus, 22.0, skin.inverse)
        };
        inner_content = kui_ui::div(ui)
            .id_u64(trig_eid)
            .role(kgpui::Role.Button)
            .aria_label(kui::tr(ui, "Create", "创建"))
            .tab_index(0)
            .size_full()
            .flex_row()
            .items_center()
            .justify_center()
            .rounded_full()
            .cursor_pointer()
            .focus_ring(p.focus)
            .child(trig_mark);
    } else if face_code == 1 {
        // Hover highlight slide in Menu face
        var hov_i: i64 = 0;
        for i in 0..3 {
            if ui.is_hovered(kui_ui::eid_child(sid, str("mitem-", i))) { hov_i = i; }
        }
        var hi_top: f32 = hov_i * 57.0;
        {
            let hst .= ui.state_of(hi_eid);
            if !hst.initialized {
                hst.initialized = true;
                hst.primary_slide.reset(hi_top);
            } else {
                hst.primary_slide.duration(hi_top, 0.18, rm);
            }
            let hv, ha = hst.primary_slide.value(rm);
            hi_top = hv;
            if ha { ui.request_animation_frame(); }
        }

        var items_col = kui_ui::div(ui)
            .role(kgpui::Role.Menu)
            .aria_label(kui::tr(ui, "Create", "创建"))
            .relative()
            .w_full()
            .flex_col()
            .gap(2.0)
            .child(
                kui_ui::div(ui)
                    .absolute()
                    .left(0.0)
                    .right(0.0)
                    .top(hi_top)
                    .h(55.0)
                    .rounded(radius)
                    .bg(skin.hover)
            );
        for i in 0..3 {
            let act = actions[i];
            items_col = items_col.child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(sid, str("mitem-", i)))
                    .role(kgpui::Role.MenuItem)
                    .aria_label(act.label)
                    .tab_index(0)
                    .relative()
                    .w_full()
                    .h(55.0)
                    .px_pad(10.0)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .rounded(radius)
                    .cursor_pointer()
                    .child(kui::glyph_icon(ui, act.icon, 18.0, p.secondary))
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_col()
                            .gap(1.0)
                            .child(kui_ui::text_el(ui, act.label).text_size(14.0).font_medium().text_color(p.ink))
                            .child(kui_ui::text_el(ui, act.description).text_size(12.0).text_color(p.secondary))
                    )
                    .child(
                        kui_ui::div(ui)
                            .size(22.0)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .rounded(radius)
                            .border_1()
                            .border_color(p.line)
                            .child(kui_ui::text_el(ui, act.shortcut).text_size(11.0).text_color(p.faint))
                    )
            );
        }
        inner_content = kui_ui::div(ui)
            .w_full()
            .p(PAD_PX)
            .flex_col()
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(38.0)
                    .pl(10.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Create", "创建")).text_size(14.0).font_medium().text_color(p.ink))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(mclose_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Close actions", "关闭菜单"))
                            .tab_index(0)
                            .size(32.0)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .rounded(radius)
                            .hover_bg(p.hover)
                            .cursor_pointer()
                            .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary))
                    )
            )
            .child(items_col);
    } else {
        // Inline Composer face
        let ed_focused = ui.is_focused(field_eid);
        let has_prob = problem_code != 0;
        let prob_msg = if problem_code == 1 {
            comp.empty_hint
        } else if problem_code == 2 {
            kui::tr(ui, "Couldn’t save. Try again.", "保存失败，请重试。")
        } else {
            ""
        };

        var field_box = kui_ui::div(ui)
            .id_u64(field_eid)
            .role(kgpui::Role.TextInput)
            .aria_label(comp.title)
            .tab_index(0)
            .relative()
            .left(err_shake)
            .w_full()
            .h(field_h)
            .px_pad(11.0)
            .py_pad(8.0)
            .flex_row()
            .items_start()
            .rounded(radius)
            .bg(skin.field)
            .border_1()
            .border_color(if has_prob { p.danger.opacity(0.65) } else if ed_focused { p.focus.opacity(0.48) } else { p.line })
            .cursor_text()
            .child(
                kui_ui::text_el(ui, if draft_editor.value.len == 0 { comp.placeholder } else { draft_editor.value })
                    .text_size(14.5)
                    .text_color(if draft_editor.value.len == 0 { p.faint } else { p.ink })
            );

        var comp_col = kui_ui::div(ui)
            .role(kgpui::Role.Form)
            .aria_label(comp.title)
            .w_full()
            .p(PAD_PX)
            .flex_col()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .h(34.0)
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(back_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Back to actions", "返回动作"))
                            .tab_index(0)
                            .size(32.0)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .rounded(radius)
                            .hover_bg(p.hover)
                            .cursor_pointer()
                            .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, p.secondary))
                    )
                    .child(kui_ui::text_el(ui, comp.title).flex_1().min_w(0.0).text_size(14.0).font_medium().text_color(p.ink))
                    .child(
                        kui_ui::div(ui)
                            .id_u64(cclose_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(kui::tr(ui, "Close composer", "关闭表单"))
                            .tab_index(0)
                            .size(32.0)
                            .flex_none()
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .rounded(radius)
                            .hover_bg(p.hover)
                            .cursor_pointer()
                            .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary))
                    )
            )
            .child(field_box);

        if comp.choice_count > 0 {
            var rail = kui_ui::div(ui)
                .role(kgpui::Role.RadioGroup)
                .aria_label(comp.choices_label)
                .w_full()
                .h(36.0)
                .p(3.0)
                .flex_row()
                .items_center()
                .gap(2.0)
                .rounded_full()
                .bg(skin.hover);
            for ci in 0..3 {
                let ch = if compose_idx == 2 { rem_choices[ci] } else { task_choices[ci] };
                let chosen = choice_idx == ci;
                rail = rail.child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_child(sid, str("ch-", ci)))
                        .role(kgpui::Role.RadioButton)
                        .aria_label(ch.label)
                        .selected(chosen)
                        .tab_index(0)
                        .flex_1()
                        .min_w(0.0)
                        .h(30.0)
                        .px_pad(6.0)
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .rounded_full()
                        .bg(if chosen { p.panel } else { kgpui::transparent_black() })
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, ch.label).text_size(12.0).text_color(if chosen { p.ink } else { p.secondary }).whitespace_nowrap())
                );
            }
            comp_col = comp_col.child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_col()
                    .gap(5.0)
                    .child(kui_ui::text_el(ui, comp.choices_label).px_pad(2.0).text_size(12.0).text_color(p.secondary))
                    .child(rail)
            );
        }

        var prob_row = kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(5.0);
        if has_prob {
            prob_row = prob_row
                .role(kgpui::Role.Alert)
                .child(render_error_mark(ui, p.danger))
                .child(kui_ui::text_el(ui, prob_msg).text_size(11.5).text_color(p.danger));
        }

        let submit_btn = kui_ui::div(ui)
            .id_u64(submit_eid)
            .role(kgpui::Role.Button)
            .aria_label(comp.submit_label)
            .tab_index(0)
            .h(36.0)
            .px_pad(14.0)
            .flex_none()
            .flex_row()
            .items_center()
            .justify_center()
            .gap(6.0)
            .rounded(radius)
            .bg(skin.primary)
            .hover_bg(skin.primary.blend(skin.inverse.opacity(0.10)))
            .cursor_pointer()
            .child(kui_ui::text_el(ui, comp.submit_label).text_size(13.5).font_medium().text_color(skin.inverse).whitespace_nowrap())
            .child(render_return_key(ui, skin.inverse));

        comp_col = comp_col.child(
            kui_ui::div(ui)
                .w_full()
                .h(36.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(prob_row)
                .child(submit_btn)
        );
        inner_content = comp_col;
    }

    let morph_sh = kui_ui::box_shadow(kgpui::black().opacity(0.24), kui_ui::point(0.0, 12.0), 30.0, -5.0);
    let morph_surface = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "action-morph-surface"))
        .absolute()
        .bottom(16.0)
        .right(16.0)
        .w(morph_w)
        .h(morph_h)
        .rounded(morph_r)
        .bg(morph_bg)
        .border_1()
        .border_color(p.ink.opacity(if face_code == 0 { 0.06 } else { 0.10 }))
        .shadow(morph_sh)
        .overflow_hidden()
        .child(inner_content);

    // Build "Today" quick-capture board entries
    let open_tasks = (if !entry0_done { 1 } else { 0 })
        + (if !entry2_done { 1 } else { 0 })
        + (if added_kind == 1 && !added_done { 1 } else { 0 });

    var open_label: u8[>..] = [];
    if ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese {
        open_label.append(str(open_tasks, " 项待办"));
    } else {
        open_label.append(str(open_tasks, " open ", if open_tasks == 1 { "task" } else { "tasks" }));
    }

    var list_col = kui_ui::div(ui).w_full().flex_col();

    // Optional newly submitted entry at top of list
    let added_text = ui.read_text_state(custom_text_eid, "");
    if added_kind > 0 && added_text.len > 0 {
        let added_time: const u8[:] = if added_kind == 1 {
            task_choices[max(0, min(2, added_choice))].label
        } else if added_kind == 3 {
            rem_choices[max(0, min(2, added_choice))].label
        } else {
            ""
        };
        let mark_el = if added_kind == 1 {
            var cb = kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "chk-added"))
                .role(kgpui::Role.CheckBox)
                .checked(added_done)
                .tab_index(0)
                .size(20.0)
                .flex_none()
                .rounded_full()
                .border_1()
                .border_color(if added_done { p.bright } else { p.faint.opacity(0.55) })
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer();
            if added_done { cb = cb.bg(p.bright).child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.inverse)); }
            cb
        } else if added_kind == 2 {
            kui::glyph_icon(ui, kui::Glyph.FileText, 19.0, p.faint)
        } else {
            kui::glyph_icon(ui, kui::Glyph.Bell, 19.0, p.faint)
        };
        list_col = list_col.child(
            kui_ui::div(ui)
                .w_full().h(46.0).px_pad(12.0).flex_row().items_center().gap(12.0)
                .border_b_1().border_color(p.line.opacity(0.62))
                .child(mark_el)
                .child(kui_ui::text_el(ui, added_text).flex_1().min_w(0.0).text_size(14.0).text_color(if added_done { p.faint } else { p.ink }))
                .child(kui_ui::text_el(ui, added_time).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap())
        );
    }

    // 4 upstream default entries
    let e0_text = kui::tr(ui, "Review Emma’s onboarding flow", "审阅 Emma 的引导流程");
    let e1_text = kui::tr(ui, "Call Andre about the Q3 budget", "联系 Andre 讨论第三季度预算");
    let e2_text = kui::tr(ui, "Send launch notes to Diane", "给 Diane 发送发布说明");
    let e3_text = kui::tr(ui, "Pricing page: lead with the free tier", "定价页优先展示免费方案");

    var chk0 = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "chk-0")).role(kgpui::Role.CheckBox).checked(entry0_done).tab_index(0)
        .size(20.0).flex_none().rounded_full().border_1().border_color(if entry0_done { p.bright } else { p.faint.opacity(0.55) })
        .flex_row().items_center().justify_center().cursor_pointer();
    if entry0_done { chk0 = chk0.bg(p.bright).child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.inverse)); }

    var chk2 = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "chk-2")).role(kgpui::Role.CheckBox).checked(entry2_done).tab_index(0)
        .size(20.0).flex_none().rounded_full().border_1().border_color(if entry2_done { p.bright } else { p.faint.opacity(0.55) })
        .flex_row().items_center().justify_center().cursor_pointer();
    if entry2_done { chk2 = chk2.bg(p.bright).child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.inverse)); }

    list_col = list_col
        .child(
            kui_ui::div(ui).w_full().h(46.0).px_pad(12.0).flex_row().items_center().gap(12.0).border_b_1().border_color(p.line.opacity(0.62))
                .child(chk0)
                .child(kui_ui::text_el(ui, e0_text).flex_1().min_w(0.0).text_size(14.0).text_color(if entry0_done { p.faint } else { p.ink }))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).w_full().h(46.0).px_pad(12.0).flex_row().items_center().gap(12.0).border_b_1().border_color(p.line.opacity(0.62))
                .child(kui::glyph_icon(ui, kui::Glyph.Bell, 19.0, p.faint))
                .child(kui_ui::text_el(ui, e1_text).flex_1().min_w(0.0).text_size(14.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, "4:30 PM").flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).w_full().h(46.0).px_pad(12.0).flex_row().items_center().gap(12.0).border_b_1().border_color(p.line.opacity(0.62))
                .child(chk2)
                .child(kui_ui::text_el(ui, e2_text).flex_1().min_w(0.0).text_size(14.0).text_color(if entry2_done { p.faint } else { p.ink }))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Tomorrow", "明天")).flex_none().text_size(12.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).w_full().h(46.0).px_pad(12.0).flex_row().items_center().gap(12.0)
                .child(kui::glyph_icon(ui, kui::Glyph.FileText, 19.0, p.faint))
                .child(kui_ui::text_el(ui, e3_text).flex_1().min_w(0.0).text_size(14.0).text_color(p.ink))
        );

    let board_h = min(410.0, max(340.0, ui.viewport_h - 92.0));
    let board = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "action-morph-board"))
        .relative()
        .w(board_w)
        .h(board_h)
        .rounded(radius)
        .bg(p.panel)
        .border_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .size_full()
                .p(11.0)
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .h(52.0)
                        .px_pad(12.0)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Today", "今天")).text_size(25.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, open_label).text_size(13.5).text_color(p.faint).whitespace_nowrap())
                )
                .child(list_col)
        )
        .child(morph_surface);

    // Simulated save result toggle pill below board
    let controls = kui_ui::div(ui)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Simulated save result", "模拟保存结果"))
        .h(40.0)
        .p(3.0)
        .flex_row()
        .items_center()
        .gap(2.0)
        .rounded_full()
        .border_1()
        .border_color(p.line)
        .bg(p.stage)
        .child(
            kui_ui::div(ui)
                .id_u64(ok_mode_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Saving works", "保存成功"))
                .selected(!fail_mode)
                .tab_index(0)
                .h(32.0)
                .px_pad(12.0)
                .flex_row()
                .items_center()
                .rounded_full()
                .bg(if !fail_mode { p.panel } else { kgpui::transparent_black() })
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Saving works", "保存成功")).text_size(13.0).text_color(if !fail_mode { p.ink } else { p.faint }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(fail_mode_eid)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Saving fails", "保存失败"))
                .selected(fail_mode)
                .tab_index(0)
                .h(32.0)
                .px_pad(12.0)
                .flex_row()
                .items_center()
                .rounded_full()
                .bg(if fail_mode { p.panel } else { kgpui::transparent_black() })
                .cursor_pointer()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Saving fails", "保存失败")).text_size(13.0).text_color(if fail_mode { p.ink } else { p.faint }).whitespace_nowrap())
        );

    kui_ui::div(ui)
        .size_full()
        .flex_col()
        .items_center()
        .justify_center()
        .gap(14.0)
        .p(14.0)
        .child(board)
        .child(controls)
}
