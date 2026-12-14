// ConfirmMorph — Confirm and undo a host operation inside one morphing surface.
// Source-to-source pure-K port of KUI registry/src/components/confirm_morph.rs & family_story.rs.

namespace kui_confirm_morph;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.family;
import primitives.glyph;

enum ConfirmMode {
    Click,
    Hold,
    Countdown,
}

enum Intent {
    Delete,
    Undo,
}

enum ConfirmState {
    Idle,
    Armed,
    Holding,
    Counting,
    WorkingDelete,
    WorkingUndo,
    Done,
    FailedDelete,
    FailedUndo,
}

struct ConfirmRequest {
    ticket: u64,
    intent: Intent,
}

let RESULT_ICON: f32 = 18.0;

fn done_mark(ui: kui_ui::Ui&, age: f32, p: kui::Paint) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let t = age * (5.236 / 0.26);
    let scale: f32 = if age >= 0.44 { 1.0 } else { 1.0 - 0.5 * (1.0 + t) * exp(-t) };
    let alpha = kui_ui::ease(kui_ui::clamp01(age / 0.12));
    let reveal = kui_ui::ease(kui_ui::clamp01((age - 0.14) / 0.30));

    let cx = RESULT_ICON * 0.5;
    let cy = RESULT_ICON * 0.5;
    let rad = 8.0 * scale;
    pb.add_circle(cx, cy, rad, 24);
    pb.fill_into(dl, p.success.opacity(alpha));

    if reveal > 0.005 {
        let ax = cx - 3.4;
        let ay = cy + 0.3;
        let bx = cx - 1.2;
        let by = cy + 2.4;
        let ccx = cx + 3.4;
        let ccy = cy - 2.3;
        let first = sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay));
        let second = sqrt((ccx - bx) * (ccx - bx) + (ccy - by) * (ccy - by));
        let length = (first + second) * reveal;

        pb.reset();
        pb.move_to(kgpui::Point { x: ax, y: ay });
        let f1 = min(1.0, length / max(0.001, first));
        pb.line_to(kgpui::Point { x: ax + (bx - ax) * f1, y: ay + (by - ay) * f1 });
        if length > first {
            let f2 = min(1.0, (length - first) / max(0.001, second));
            pb.line_to(kgpui::Point { x: bx + (ccx - bx) * f2, y: by + (ccy - by) * f2 });
        }
        pb.stroke_into(dl, 1.9, p.neutral_inverse, true);
    }

    kui_ui::canvas_el(ui, RESULT_ICON, RESULT_ICON, dl.vertices)
}

fn mode_to_i64(m: ConfirmMode) -> i64 {
    match m { Click => 0, Hold => 1, Countdown => 2 }
}

fn i64_to_mode(v: i64) -> ConfirmMode {
    if v == 1 { return ConfirmMode.Hold; }
    if v == 2 { return ConfirmMode.Countdown; }
    ConfirmMode.Click
}

struct ConfirmMorph {
    id_str: const u8[:],
    label: const u8[:],
    prompt: const u8[:],
    mode: ConfirmMode = ConfirmMode.Click,
    available: bool = true,
    phase: ConfirmState = ConfirmState.Idle,
    previous: ConfirmState = ConfirmState.Idle,
    epoch: u64 = 0,
    request: ConfirmRequest = ConfirmRequest { ticket: 0, intent: Intent.Delete },
    timer: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    parts: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    drain: kui_ui::Slide = kui_ui::Slide {},
    natural: f32 = 0.0,
    focus_return: bool = false,
    completed: bool = false,
}

fn new(id: const u8[:] = "remove", label: const u8[:] = "Delete project", prompt: const u8[:] = "Delete project?") -> ConfirmMorph {
    ConfirmMorph { id_str: id, label: label, prompt: prompt, drain: kui_ui::slide_snappy(0.0) }
}

fn set_available(cm: ConfirmMorph&, value: bool) { cm.available = value; }

fn working(cm: const ConfirmMorph&) -> bool {
    cm.phase == ConfirmState.WorkingDelete || cm.phase == ConfirmState.WorkingUndo
}

fn change(cm: ConfirmMorph&, phase: ConfirmState) {
    let same = cm.phase == phase || (cm.phase == ConfirmState.Armed && phase == ConfirmState.Holding)
        || (cm.phase == ConfirmState.Holding && phase == ConfirmState.Armed);
    if !same {
        cm.previous = cm.phase;
        cm.parts.restart(false);
        cm.drain.reset(0.0);
    }
    cm.phase = phase;
    cm.epoch += 1;
    cm.timer.restart(false);
}

fn restore(cm: ConfirmMorph&) {
    cm.available = true;
    cm.change(ConfirmState.Idle);
}

fn set_mode(cm: ConfirmMorph&, mode: ConfirmMode) {
    if cm.working() { return; }
    cm.mode = mode;
    cm.change(ConfirmState.Idle);
}

fn dispatch(cm: ConfirmMorph&, intent: Intent) {
    if cm.working() { return; }
    cm.change(if intent == Intent.Undo { ConfirmState.WorkingUndo } else { ConfirmState.WorkingDelete });
    cm.request = ConfirmRequest { ticket: cm.epoch, intent: intent };
}

fn complete(cm: ConfirmMorph&, ticket: u64, ok: bool) -> bool {
    if ticket != cm.epoch || !cm.working() { return false; }
    let undo = cm.phase == ConfirmState.WorkingUndo;
    cm.completed = ok;
    if ok { cm.change(if undo { ConfirmState.Idle } else { ConfirmState.Done }); }
    else { cm.change(if undo { ConfirmState.FailedUndo } else { ConfirmState.FailedDelete }); }
    true
}

fn update(cm: ConfirmMorph&, ui: kui_ui::Ui&, base: u64, rm: bool) -> bool {
    let trigger = kui_ui::eid_child(base,"trigger");
    let cancel = kui_ui::eid_child(base,"cancel");
    let answer = kui_ui::eid_child(base,"answer");
    let undo = kui_ui::eid_child(base,"undo");
    let retry = kui_ui::eid_child(base,"retry");
    let age = cm.timer.age(false);
    let before = cm.epoch;
    let armed = cm.phase == ConfirmState.Armed || cm.phase == ConfirmState.Counting || cm.phase == ConfirmState.Holding;
    var outside = false;
    for e in ui.events {
        if e.kind == kui_ui::UiEventKind.MouseDown && !ui.bounds_of(base).contains(ui.mouse_pos) { outside = true; }
    }
    if armed && (ui.was_clicked(cancel) || ui.key_pressed_named("Escape") || outside) {
        cm.change(ConfirmState.Idle);
        ui.set_focus(trigger,!outside && (ui.focus_visible || ui.key_pressed_named("Escape")));
    } else if cm.phase == ConfirmState.Idle {
        if cm.available && ui.was_clicked(trigger) {
            cm.change(ConfirmState.Armed);
            ui.set_focus(answer,ui.focus_visible);
        } else if cm.focus_return && cm.available {
            ui.set_focus(trigger,true);
            cm.focus_return = false;
        }
    } else if cm.phase == ConfirmState.Armed {
        if age >= 6.0 { cm.change(ConfirmState.Idle); }
        else if cm.mode == ConfirmMode.Hold {
            var began = false;
            for e in ui.events {
                if (e.kind == kui_ui::UiEventKind.MouseDown && e.button == 1) || e.kind == kui_ui::UiEventKind.KeyDown { began = true; }
            }
            if began && ui.control_pressed(answer) { cm.change(ConfirmState.Holding); }
        } else if ui.was_clicked(answer) {
            if cm.mode == ConfirmMode.Countdown {
                cm.change(ConfirmState.Counting);
                ui.set_focus(cancel,ui.focus_visible);
            } else { cm.dispatch(Intent.Delete); }
        }
    } else if cm.phase == ConfirmState.Holding {
        if !ui.control_pressed(answer) || !ui.is_focused(answer) {
            cm.drain.reset(min(1.0,age));
            cm.drain.set(0.0,rm);
            cm.change(ConfirmState.Armed);
        } else if age >= 1.0 { cm.dispatch(Intent.Delete); }
    } else if cm.phase == ConfirmState.Counting {
        if age >= 3.0 { cm.dispatch(Intent.Delete); }
    } else if cm.phase == ConfirmState.Done {
        if cm.focus_return { ui.set_focus(undo,true); cm.focus_return = false; }
        if age >= 5.0 { cm.change(ConfirmState.Idle); }
        else if ui.was_clicked(undo) { cm.dispatch(Intent.Undo); }
    } else if cm.phase == ConfirmState.FailedDelete || cm.phase == ConfirmState.FailedUndo {
        if cm.focus_return { ui.set_focus(retry,true); cm.focus_return = false; }
        if ui.was_clicked(retry) { cm.dispatch(if cm.phase == ConfirmState.FailedUndo { Intent.Undo } else { Intent.Delete }); }
    }
    let started = cm.epoch != before && cm.working();
    if started { cm.focus_return = ui.focus_visible; }
    if cm.phase == ConfirmState.Armed || cm.phase == ConfirmState.Holding || cm.phase == ConfirmState.Counting
        || cm.phase == ConfirmState.Done || (cm.working() && !rm) { ui.request_animation_frame(); }
    started
}

fn old_text(cm: const ConfirmMorph&, ui: const kui_ui::Ui&) -> const u8[:] {
    match cm.previous {
        Idle => cm.label,
        Armed, Holding => cm.prompt,
        WorkingDelete => kui::tr(ui,"Deleting","正在删除"),
        WorkingUndo => kui::tr(ui,"Restoring","正在还原"),
        Counting => kui::tr(ui,"Deleting in","即将删除"),
        Done => kui::tr(ui,"Deleted","已删除"),
        _ => kui::tr(ui,"Couldn’t finish","操作失败"),
    }
}

fn render(cm: ConfirmMorph&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(cm.id_str);
    let trig_id = kui_ui::eid_child(base,"trigger");
    let cancel_id = kui_ui::eid_child(base,"cancel");
    let answer_id = kui_ui::eid_child(base,"answer");
    let undo_id = kui_ui::eid_child(base,"undo");
    let retry_id = kui_ui::eid_child(base,"retry");
    let started = cm.update(ui,base,rm);
    let st_phase = cm.phase;
    let cancel_txt = kui::tr(ui,"Cancel","取消");
    let answer_txt = if cm.mode == ConfirmMode.Hold { kui::tr(ui,"Hold to delete","按住删除") } else { kui::tr(ui,"Delete","删除") };
    let target: f32 = match st_phase {
        Idle => kui::label_advance(cm.label,14.0)+54.0,
        Armed, Holding => kui::label_advance(cm.prompt,14.0)+kui::label_advance(cancel_txt,14.0)+kui::label_advance(answer_txt,14.0)+80.0,
        Counting => kui::label_advance(kui::tr(ui,"Deleting in 3","即将删除 3"),14.0)+kui::label_advance(cancel_txt,14.0)+78.0,
        WorkingDelete => kui::label_advance(kui::tr(ui,"Deleting","正在删除"),14.0)+52.0,
        WorkingUndo => kui::label_advance(kui::tr(ui,"Restoring","正在还原"),14.0)+52.0,
        Done => kui_ui::measure_text_width(kui::tr(ui,"Deleted","已删除"),14.0,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium)
            +kui_ui::measure_text_width(kui::tr(ui,"Undo","撤销"),14.0,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium)+RESULT_ICON+64.0,
        _ => kui::label_advance(kui::tr(ui,"Couldn’t finish","操作失败"),14.0)+kui::label_advance(kui::tr(ui,"Retry","重试"),14.0)+51.0,
    };
    let target_w = min(target,ui.viewport_w-16.0);
    let cur_w = kui::control_width(ui,base,target_w,if cm.natural > target_w { 0.40 } else { 0.42 },rm);
    cm.natural = target_w;
    let parts_age,moving = cm.parts.time(if st_phase == ConfirmState.Done { 0.44 } else { 0.40 },rm);
    let drain_val,draining = cm.drain.value(rm);
    if moving || draining { ui.request_animation_frame(); }
    let seconds = cm.timer.age(false);
    let shell_bg = p.panel.blend(p.stage.opacity(0.55));
    var inner = kui_ui::div(ui).relative().flex_none().h(36.0).w(target_w)
        .flex_row().items_center().justify_start().gap(2.0);
    if st_phase != ConfirmState.Idle { inner = inner.px_pad(4.0); }
    let cancel_t = kui_ui::ease(kui_ui::clamp01((parts_age - 0.085) / 0.26));
    let answer_t = kui_ui::ease(kui_ui::clamp01((parts_age - 0.12) / 0.26));

    if st_phase == ConfirmState.Idle {
        var trig = kui_ui::div(ui)
            .id_u64(trig_id)
            .role(kgpui::Role.Button)
            .aria_label(cm.label)
            .tab_index(if cm.available { 0 } else { -1 })
            .disabled(!cm.available)
            .w_full().h(36.0).px_pad(14.0)
            .rounded(r).bg(p.panel)
            .flex_row().items_center().justify_center().gap(8.0)
            .focus_ring(p.focus)
            .child(kui::glyph_icon(ui, kui::Glyph.Trash, 16.0, p.secondary))
            .child(kui_ui::text_el(ui, cm.label).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());
        if cm.available {
            trig = trig.hover_bg(p.hover).cursor_pointer();
        } else {
            trig = trig.opacity(0.45).cursor_not_allowed();
        }
        inner = inner.w_full().child(trig);
    } else if st_phase == ConfirmState.Armed || st_phase == ConfirmState.Holding {
        let hold = cm.mode == ConfirmMode.Hold;
        let ans_lbl = if hold { kui::tr(ui, "Hold to delete", "按住删除") } else { kui::tr(ui, "Delete", "删除") };
        let prog = if st_phase == ConfirmState.Holding { min(1.0, seconds) } else { drain_val };
        let btn_w = kui::label_advance(ans_lbl, 14.0) + 24.0;

        let cancel_btn = kui_ui::div(ui)
            .id_u64(cancel_id).opacity(cancel_t).role(kgpui::Role.Button).aria_label(kui::tr(ui, "Cancel", "取消")).tab_index(0)
            .flex_none().h(28.0).px_pad(12.0).rounded(r)
            .hover_bg(p.hover)
            .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());

        var ans_btn = kui_ui::div(ui)
            .id_u64(answer_id).role(kgpui::Role.Button).aria_label(ans_lbl).tab_index(0)
            .relative().flex_none().w(btn_w).h(28.0).rounded(r)
            .bg(p.danger.opacity(0.14)).hover_bg(p.danger.opacity(0.20)).overflow_hidden().opacity(answer_t)
            .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
            .child(kui_ui::text_el(ui, ans_lbl).text_size(14.0).font_medium().text_color(p.danger).whitespace_nowrap());
        if prog > 0.005 {
            ans_btn = ans_btn.child(
                kui_ui::div(ui).absolute().left(0.0).top(0.0).bottom(0.0).w(btn_w * prog).overflow_hidden()
                    .child(
                        kui_ui::div(ui).w(btn_w).h(28.0).rounded(r).bg(p.danger)
                            .flex_none().flex_row().items_center().justify_center()
                            .child(kui_ui::text_el(ui, ans_lbl).text_size(14.0).font_medium().text_color(p.neutral_inverse).whitespace_nowrap())
                    )
            );
        }

        inner = inner
            .child(
                kui_ui::div(ui).pl(12.0).pr(8.0).flex_1().min_w(0.0).overflow_hidden()
                    .child(kui::control_lettering(ui,"",cm.prompt,14.0,p.ink,kui::label_advance(cm.prompt,14.0),max(0.0,parts_age-0.05)))
            )
            .child(cancel_btn)
            .child(ans_btn);
    } else if st_phase == ConfirmState.Counting {
        let secs_left = max(1, ceil(3.0 - seconds) as i64);
        let count_lbl = str(kui::tr(ui, "Deleting in ", "即将删除 "), secs_left);
        inner = inner.pl(12.0).gap(6.0)
            .child(kui::glyph_countdown_ring(ui, 16.0, kui_ui::clamp01(1.0 - seconds / 3.0), p.ink.opacity(0.22), p.ink))
            .child(kui_ui::text_el(ui, count_lbl).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(
                kui_ui::div(ui).id_u64(cancel_id).opacity(cancel_t).role(kgpui::Role.Button).tab_index(0)
                    .flex_none().h(28.0).px_pad(12.0).rounded(r)
                    .hover_bg(p.hover).cursor_pointer().focus_ring(p.focus)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
    } else if st_phase == ConfirmState.WorkingDelete || st_phase == ConfirmState.WorkingUndo {
        let spin = if rm { 0.0 } else { seconds / 0.72 };
        let wlbl = if st_phase == ConfirmState.WorkingUndo {
            kui::tr(ui, "Restoring", "正在还原")
        } else {
            kui::tr(ui, "Deleting", "正在删除")
        };
        inner = inner.pl(12.0).gap(8.0)
            .child(kui::glyph_spinner(ui, 15.0, spin, p.secondary))
            .child(kui_ui::text_el(ui, wlbl).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap());
    } else if st_phase == ConfirmState.Done {
        inner = inner
            .child(
                kui_ui::div(ui).flex_none().pl(12.0).pr(10.0).flex_row().items_center().gap(8.0)
                    .child(done_mark(ui, parts_age, p))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Deleted", "已删除")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).id_u64(undo_id).opacity(cancel_t).role(kgpui::Role.Button).tab_index(0)
                    .flex_none().h(28.0).px_pad(12.0).rounded(r)
                    .hover_bg(p.hover).cursor_pointer().focus_ring(p.focus)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
    } else {
        inner = inner.pl(12.0).gap(8.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "Couldn’t finish", "操作失败")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            .child(
                kui_ui::div(ui).id_u64(retry_id).opacity(cancel_t).role(kgpui::Role.Button).tab_index(0)
                    .flex_none().h(28.0).px_pad(12.0).rounded(r)
                    .hover_bg(p.hover).cursor_pointer().focus_ring(p.focus)
                    .flex_row().items_center()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Retry", "重试")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
    }


    var shell = kui_ui::div(ui).id_u64(base).relative().flex_none().w(cur_w).h(36.0)
        .rounded(r).bg(shell_bg).overflow_hidden().child(inner);
    if parts_age < 0.10 {
        let x: f32 = if cm.previous == ConfirmState.Idle { 38.0 } else { 16.0 };
        shell = shell.child(kui_ui::div(ui).absolute().left(x).top(0.0).h(36.0).flex_row().items_center()
            .opacity(1.0-kui_ui::ease(parts_age/0.10))
            .child(kui_ui::text_el(ui,cm.old_text(ui)).text_size(14.0).font_medium().text_color(p.secondary).whitespace_nowrap()));
    }
    return shell,started;
}

fn render_confirm(cm: ConfirmMorph&, ui: kui_ui::Ui&) -> kui_ui::El, bool, bool {
    let changed = cm.completed;
    cm.completed = false;
    let next = if changed { cm.request.intent == Intent.Undo } else { cm.available };
    let el,_ = cm.render(ui);
    return el,changed,next;
}

struct Preview {
    cm: ConfirmMorph = ConfirmMorph { id_str: "remove", label: "Delete project", prompt: "Delete project?" },
    failure: bool = false,
    pending_ok: bool = false,
    pending: u64 = 0,
    delay: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}
var demos: Preview[24] = [Preview {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:confirm-morph");
    let restore_id = kui_ui::eid_child(sid,"restore");
    let narrow = ui.viewport_w < 532.0;
    let demo .= demos[ui.preview_slot];
    if ui.begin_demo("confirm-morph-session",true) {
        demo = Preview {};
        demo.cm = if ui.chinese { new("remove","删除项目","确定删除项目？") } else { new() };
    }
    if demo.pending != 0 {
        if demo.delay.age(false) >= 0.80 {
            let restored = demo.cm.request.intent == Intent.Undo;
            if demo.cm.complete(demo.pending,demo.pending_ok) && demo.pending_ok { demo.cm.set_available(restored); }
            demo.pending = 0;
        } else { ui.request_animation_frame(); }
    }
    for j in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(sid,"mode"),j)) { demo.cm.set_mode(i64_to_mode(j)); }
    }
    for j in 0..2 {
        if ui.was_clicked(kui_ui::eid_index(kui_ui::eid_child(sid,"result"),j)) { demo.failure = j == 1; }
    }
    if ui.was_clicked(restore_id) { demo.cm.restore(); demo.pending = 0; }
    let project_exists = demo.cm.available;
    let mode_idx = mode_to_i64(demo.cm.mode);
    let fail_on = demo.failure;
    let morph_el,started = demo.cm.render(ui);
    if started {
        demo.pending = demo.cm.request.ticket;
        demo.pending_ok = !demo.failure;
        demo.delay.restart(false);
        ui.request_animation_frame();
    }

    let mode_labels: (const u8[:])[3] = [
        kui::tr(ui, "Click", "点击"),
        kui::tr(ui, "Hold", "长按"),
        kui::tr(ui, "Countdown", "倒计时"),
    ];
    var mode_bar = kui_ui::div(ui).p(3.0).rounded(r).bg(p.panel.opacity(0.32)).flex_row().items_center().gap(2.0);
    for i in 0..3 {
        let mid = kui_ui::eid_index(kui_ui::eid_child(sid, "mode"), i);
        let sel = mode_idx == i;
        mode_bar = mode_bar.child(
            kui_ui::div(ui).id_u64(mid).role(kgpui::Role.Button).selected(sel).tab_index(0)
                .flex_none().h(36.0).px_pad(if narrow { 8.0 } else { 12.0 }).rounded(r)
                .bg(if sel { p.panel } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, mode_labels[i]).text_size(14.0).font_medium().text_color(if sel { p.ink } else { p.faint }).whitespace_nowrap())
        );
    }

    // Result selector: Succeeds / Fails
    let res_labels: (const u8[:])[2] = [
        kui::tr(ui, "Succeeds", "成功"),
        kui::tr(ui, "Fails", "失败"),
    ];
    var res_bar = kui_ui::div(ui).p(3.0).rounded(r).bg(p.panel.opacity(0.32)).flex_row().items_center().gap(2.0);
    for i in 0..2 {
        let rid = kui_ui::eid_index(kui_ui::eid_child(sid, "result"), i);
        let sel = fail_on == (i == 1);
        res_bar = res_bar.child(
            kui_ui::div(ui).id_u64(rid).role(kgpui::Role.Button).selected(sel).tab_index(0)
                .flex_none().h(36.0).px_pad(if narrow { 8.0 } else { 12.0 }).rounded(r)
                .bg(if sel { p.panel } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center().cursor_pointer().focus_ring(p.focus)
                .child(kui_ui::text_el(ui, res_labels[i]).text_size(14.0).font_medium().text_color(if sel { p.ink } else { p.faint }).whitespace_nowrap())
        );
    }

    var proj_row = kui_ui::div(ui).flex_none().flex_row().items_center().justify_end().gap(7.0);
    if !narrow { proj_row = proj_row.w(158.0); }
    if project_exists {
        proj_row = proj_row.child(kui::glyph_icon(ui, kui::Glyph.Folder, 16.0, p.secondary));
    }
    proj_row = proj_row.child(
        kui_ui::text_el(ui, if project_exists {
            kui::tr(ui, "Northwind redesign", "Northwind 改版")
        } else {
            kui::tr(ui, "No projects", "暂无项目")
        }).text_size(14.0).text_color(p.ink).whitespace_nowrap()
    );

    var controls_row = kui_ui::div(ui)
        .w_full().flex_row().flex_wrap().items_center().justify_center().gap(8.0)
        .child(mode_bar)
        .child(res_bar);
    if !project_exists {
        controls_row = controls_row.child(
            kui_ui::div(ui).id_u64(restore_id).role(kgpui::Role.Button).tab_index(0)
                .flex_none().h(36.0).px_pad(if narrow { 8.0 } else { 12.0 }).rounded(r).bg(p.panel).hover_bg(p.hover)
                .border_1().border_color(p.line).cursor_pointer().focus_ring(p.focus)
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Restore", "还原示例")).text_size(14.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    var row = kui_ui::div(ui).w_full().h(260.0).flex_none().flex_row().items_center().gap(12.0);
    if narrow { row = row.flex_col().justify_center(); }
    kui_ui::div(ui).relative().w(min(420.0,ui.viewport_w-16.0)).h(320.0).flex_col()
        .child(row.child(proj_row).child(morph_el))
        .child(controls_row.mt(16.0).flex_none())
}
