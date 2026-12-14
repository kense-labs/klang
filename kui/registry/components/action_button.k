// ActionButton — Commit an action and acknowledge its result.
// Source-to-source pure-K port of KUI registry/src/components/action_button.rs & family_story.rs.

namespace kui_action_button;

import std;
import engine.color;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import foundation.init;
import primitives.control;
import primitives.commit;
import primitives.family;
import primitives.glyph;

struct ActionButton {
    id_str: const u8[:],
    idle_label: const u8[:] = "Save changes",
    pending_label: const u8[:] = "Saving",
    done_label: const u8[:] = "Saved",
    retry_label: const u8[:] = "Try again",
    tone: kui::Tone = kui::Tone.Primary,
    done_tone: kui::Tone = kui::Tone.Success,
    marks: kui::Glyph[4] = [kui::Glyph.Arrow, kui::Glyph.Spinner, kui::Glyph.Check, kui::Glyph.Alert],
    trailing: bool = true,
    fixed_width: f32 = 0.0,
    widths: f32[4] = [0.0;4],
    commit: kui::Commit = kui::Commit {},
}

fn new(id: const u8[:], idle: const u8[:] = "Save changes") -> ActionButton {
    let cm = kui::commit_new(2.4);

    ActionButton {
        id_str: id,
        idle_label: idle,
        pending_label: "Saving",
        done_label: "Saved",
        retry_label: "Try again",
        tone: kui::Tone.Primary,
        done_tone: kui::Tone.Success,
        marks: [kui::Glyph.Arrow, kui::Glyph.Spinner, kui::Glyph.Check, kui::Glyph.Alert],
        trailing: true,
        fixed_width: 0.0,
        commit: cm,
    }
}

fn with_labels(ab: ActionButton, idle: const u8[:], pending: const u8[:], done: const u8[:], retry: const u8[:]) -> ActionButton {
    ActionButton { idle_label: idle, pending_label: pending, done_label: done, retry_label: retry, ..ab }
}

fn with_tone(ab: ActionButton, tone: kui::Tone) -> ActionButton {
    ActionButton { tone: tone, ..ab }
}

fn with_width(ab: ActionButton, width: f32) -> ActionButton {
    ActionButton { fixed_width: width, widths: [0.0;4], ..ab }
}

fn with_icons(ab: ActionButton, marks: kui::Glyph[4]) -> ActionButton {
    ActionButton { marks: marks, ..ab }
}

fn with_phase_widths(ab: ActionButton, widths: f32[4]) -> ActionButton {
    ActionButton { fixed_width: 0.0, widths: widths, ..ab }
}

fn complete(ab: ActionButton&, ticket: i64, ok: bool) -> bool {
    ab.commit.complete_ticket(ticket,ok)
}

fn complete(ab: ActionButton&, ok: bool, reduced_motion: bool) {
    let _ = ab.complete(ab.commit.ticket,ok);
}

fn render(ab: ActionButton&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let eid = kui_ui::eid_hash(ab.id_str);
    if ab.commit.tick(kui::disabled_motion() || ui.reduced_motion) { ui.request_animation_frame(); }
    let triggered = ui.was_clicked(eid) && ab.commit.phase != kui::CommitPhase.Pending;
    if triggered { ab.commit.start(false); ui.request_animation_frame(); }
    let labels: (const u8[:])[4] = [ab.idle_label, ab.pending_label, ab.done_label, ab.retry_label];
    let index = match ab.commit.phase { Idle => 0, Pending => 1, Succeeded => 2, Failed => 3 };
    let width = if ab.fixed_width > 0.0 { ab.fixed_width } else { ab.widths[index] };
    let el = kui::commit_face(ui, ab.id_str, ab.commit, labels, ab.marks, ab.tone, ab.done_tone, ab.trailing, width, 44.0);
    return el, triggered;
}

var pending: kui::Commit[24] = [kui::Commit {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {

    var ab = new("save", kui::tr(ui, "Save changes", "保存更改"))
        .with_labels(
            kui::tr(ui, "Save changes", "保存更改"),
            kui::tr(ui, "Saving", "正在保存"),
            kui::tr(ui, "Saved", "已保存"),
            kui::tr(ui, "Try again", "重试"),
        );
    if !kui_ui::begin_demo(ui,"demo:action-button") { ab.commit = pending[ui.preview_slot]; }
    ab.commit.pending_secs = 0.42;
    let el,_ = ab.render(ui);
    pending[ui.preview_slot] = ab.commit;
    kui_ui::div(ui).flex_col().items_center().pb(34.0).child(el)
}
