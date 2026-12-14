// Asynchronous action commit / acknowledgement / failure / undo state machine.
// Exact 1:1 port of KUI registry/src/primitives/commit.rs.

namespace kui;

import engine.motion;
import engine.color;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import .family;
import .glyph;

enum CommitPhase {
    Idle,
    Pending,
    Succeeded,
    Failed,
}

struct Commit {
    phase: CommitPhase = CommitPhase.Idle,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    reset_after_secs: f32 = 2.4,
    // The reusable control waits for the caller. Demos opt into a timer.
    pending_secs: f32 = -1.0,
    simulate_failure: bool = false,
    ticket: i64 = 0,
    selected: bool = false,
    next: bool = true,
    failed_request: bool = false,
    result: i64 = 0,
    momentary: bool = true,
    trailing: bool = true,
}

fn commit_new(reset_secs: f32 = 2.4) -> Commit {
    Commit { reset_after_secs: reset_secs, .. }
}

fn start(c: Commit&, reduced_motion: bool) {
    if c.phase == CommitPhase.Pending { return; }
    c.phase = CommitPhase.Pending;
    c.ticket += 1;
    c.next = c.momentary || !c.selected;
    c.failed_request = c.simulate_failure;
    c.result = 0;
    c.clock.restart(false);
}

fn settle(c: Commit&, ok: bool) {
    if ok { c.selected = c.next; }
    if !ok && !(c.momentary && c.trailing) { c.phase = CommitPhase.Failed; }
    else if ok && c.selected { c.phase = CommitPhase.Succeeded; }
    else { c.phase = CommitPhase.Idle; }
    c.result = 0;
    c.clock.restart(false);
}

fn complete_ticket(c: Commit&, ticket: i64, ok: bool, inline_result: bool = false) -> bool {
    if ticket != c.ticket || c.phase != CommitPhase.Pending || c.result != 0 { return false; }
    if !inline_result && !c.trailing && c.clock.age(false) < 0.45 {
        c.result = if ok { 1 } else { -1 };
    } else { c.settle(ok); }
    true
}

fn finish_ok(c: Commit&, reduced_motion: bool) { let _ = c.complete_ticket(c.ticket,true); }
fn finish_err(c: Commit&, reduced_motion: bool) { let _ = c.complete_ticket(c.ticket,false); }

fn reset_idle(c: Commit&) {
    c.phase = CommitPhase.Idle;
    c.selected = false;
    c.result = 0;
    c.clock.stop();
}

// Business deadlines do not depend on reduced motion.
fn tick(c: Commit&, reduced_motion: bool) -> bool {
    let elapsed = c.clock.age(false);
    if c.phase == CommitPhase.Pending {
        if c.result != 0 {
            if elapsed >= 0.45 { c.settle(c.result > 0); }
        } else if c.pending_secs >= 0.0 && elapsed >= c.pending_secs {
            let _ = c.complete_ticket(c.ticket,!c.failed_request);
        }
        return c.pending_secs >= 0.0 || c.result != 0 || c.phase != CommitPhase.Pending || !reduced_motion;
    }
    if c.phase == CommitPhase.Idle { return false; }
    let delay = if c.reset_after_secs > 0.0 { c.reset_after_secs }
        else if c.phase == CommitPhase.Failed { 1.8 } else { 0.0 };
    if delay > 0.0 && elapsed >= delay {
        if c.reset_after_secs > 0.0 { c.selected = false; }
        c.phase = if c.selected { CommitPhase.Succeeded } else { CommitPhase.Idle };
        c.clock.stop();
        return false;
    }
    delay > 0.0
}

fn commit_tone(index: i64, trailing: bool, normal: Tone, done: Tone) -> Tone {
    if !trailing && index == 2 { return done; }
    if index == 3 { return Tone.Danger; }
    normal
}

fn mix_commit(a: kgpui::Hsla, b: kgpui::Hsla, t: f32) -> kgpui::Hsla {
    kgpui::hsla(b.h,b.s,a.l+(b.l-a.l)*t,a.a+(b.a-a.a)*t)
}

// Shared ActionCore face from primitives/commit.rs. Both action controls use
// the same slot ordering, duration, stable hit area and phase transitions.
fn commit_face(ui: kui_ui::Ui&, id_str: const u8[:], commit: Commit, labels: (const u8[:])[4],
               marks: Glyph[4], tone: Tone, done_tone: Tone, trailing: bool,
               fixed_width: f32, height: f32) -> kui_ui::El {
    let eid = kui_ui::eid_hash(id_str);
    let rm = disabled_motion() || ui.reduced_motion;
    let p = paint_get();
    let r = surface_radius();
    let phase = commit.phase;

    let index: i64 = match phase { Idle => 0, Pending => 1, Succeeded => 2, Failed => 3 };
    let lbl = labels[index];
    let target = if fixed_width > 0.0 { fixed_width } else if lbl.len == 0 { height }
        else { label_advance(lbl, 14.0) + (if trailing { 66.0 } else { 58.0 }) };
    let wide = control_width(ui, eid, target, if trailing { 0.24 } else { 0.42 }, rm);
    var scale: f32 = 1.0;
    var old: i64 = index;
    var age: f32 = 1.0;
    {
        let st .= ui.state_of(eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = index;
            st.float_val = index;
        }
        if st.int_val != index {
            st.float_val = st.int_val;
            st.int_val = index;
            st.clock.restart(rm);
        }
        old = st.float_val as i64;
        let elapsed, changing = st.clock.time(0.48, rm);
        age = elapsed;
        st.press_slide.set(if ui.control_pressed(eid) { 1.0 } else { 0.0 }, rm);
        let press, moving = st.press_slide.value(rm);
        scale = 1.0 - 0.03 * press;
        if changing || moving { ui.request_animation_frame(); }
    }
    let active_tone = commit_tone(index,trailing,tone,done_tone);
    let bg1,fg1 = tone_colors(p,active_tone);
    let bg0,fg0 = tone_colors(p,commit_tone(old,trailing,tone,done_tone));
    let mix = kui_ui::ease(age/0.24);
    let bg = mix_commit(bg0,bg1,mix);
    let fg = mix_commit(fg0,fg1,mix);
    let glyph_ink = match active_tone { Success => p.success, Danger => p.danger, _ => fg };
    let side = 16.0 * scale;
    let fade = kui_ui::ease(age / 0.16);
    var slot = kui_ui::div(ui).relative().size(side).flex_none().flex_row().items_center().justify_center();
    if age < 0.16 && marks[old] != marks[index] {
        let dx = if marks[old] == Glyph.Arrow { 8.0 * fade } else { 0.0 };
        slot = slot.child(kui_ui::div(ui).absolute().left(dx).top(0.0)
            .child(glyph_icon(ui, marks[old], side, fg.opacity(1.0 - fade))));
    }
    if phase == CommitPhase.Pending {
        if !rm { ui.request_animation_frame(); }
        let turn = if rm { 0.0 } else { commit.clock.age(false) / 0.72 };
        slot = slot.child(glyph_spinner(ui, side, turn, fg.opacity(fade)));
    } else {
        let icon_size = side * (0.8 + 0.2 * kui_ui::ease(age / 0.22));
        slot = slot.child(glyph_reveal(ui, marks[index], icon_size, glyph_ink.opacity(fade),kui_ui::ease((age-0.05)/0.24)));
    }
    let text_w = max(0.0, wide - (if trailing { 66.0 } else { 58.0 })) * scale;
    let text = if trailing { control_lettering(ui,labels[old],lbl,14.0*scale,fg,text_w,age) }
        else { matched_lettering(ui,labels[old],lbl,14.0*scale,fg,text_w,age) };
    var inner = kui_ui::div(ui).w(wide * scale).h(height * scale).flex_none().rounded(r)
        .flex_row().gap(8.0 * scale).items_center().justify_center().overflow_hidden().bg(bg);
    if active_tone == Tone.Surface { inner = inner.border_1().border_color(p.line); }
    if active_tone == Tone.Success { inner = inner.border_1().border_color(p.success.opacity(0.4)); }
    if active_tone == Tone.Danger { inner = inner.border_1().border_color(p.danger.opacity(0.42)); }
    if lbl.len == 0 { inner = inner.child(slot); }
    else if trailing { inner = inner.child(text).child(slot); }
    else { inner = inner.child(slot).child(text); }
    let el = face(ui, id_str, if lbl.len == 0 { labels[0] } else { lbl }, height, r, Tone.Clear)
        .w(wide).busy(phase == CommitPhase.Pending).child(inner);

    el
}
