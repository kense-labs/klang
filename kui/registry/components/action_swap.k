// ActionSwap — Switch between two labels after the host confirms a change.
// Source-to-source pure-K port of KUI registry/src/components/action_swap.rs & family_story.rs.

namespace kui_action_swap;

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
import components.switch;
import primitives.family;
import primitives.glyph;

struct ActionSwap {
    id_str: const u8[:],
    idle_label: const u8[:],
    pending_label: const u8[:],
    done_label: const u8[:],
    retry_label: const u8[:],
    tone: kui::Tone = kui::Tone.Primary,
    done_tone: kui::Tone = kui::Tone.Success,
    marks: kui::Glyph[4] = [kui::Glyph.Plus, kui::Glyph.Spinner, kui::Glyph.Check, kui::Glyph.Alert],
    momentary: bool = false,
    synchronous: bool = false,
    min_w: f32 = 0.0,
    widths: f32[4] = [0.0;4],
    commit: kui::Commit = kui::Commit {},
}

fn new(
    id: const u8[:],
    idle: const u8[:] = "Follow",
    pending: const u8[:] = "Following…",
    done: const u8[:] = "Following",
    retry: const u8[:] = "Retry",
) -> ActionSwap {
    var cm = kui::commit_new(0.0);
    cm.momentary = false;
    cm.trailing = false;
    ActionSwap {
        id_str: id,
        idle_label: idle,
        pending_label: pending,
        done_label: done,
        retry_label: retry,
        tone: kui::Tone.Primary,
        done_tone: kui::Tone.Success,
        marks: [kui::Glyph.Plus, kui::Glyph.Spinner, kui::Glyph.Check, kui::Glyph.Alert],
        momentary: false,
        synchronous: false,
        min_w: 0.0,
        commit: cm,
    }
}

fn with_tone(a: ActionSwap, tone: kui::Tone) -> ActionSwap { ActionSwap { tone: tone, ..a } }
fn with_done_tone(a: ActionSwap, tone: kui::Tone) -> ActionSwap { ActionSwap { done_tone: tone, ..a } }
fn with_icons(a: ActionSwap, marks: kui::Glyph[4]) -> ActionSwap { ActionSwap { marks: marks, ..a } }
fn with_reset(a: ActionSwap, secs: f32) -> ActionSwap {
    var cm = a.commit;
    cm.reset_after_secs = secs;
    cm.momentary = true;
    ActionSwap { momentary: true, commit: cm, ..a }
}
fn with_width(a: ActionSwap, w: f32) -> ActionSwap { ActionSwap { min_w: w, widths: [0.0;4], ..a } }

fn with_phase_widths(a: ActionSwap, widths: f32[4]) -> ActionSwap {
    ActionSwap { min_w: 0.0, widths: widths, ..a }
}

fn complete(a: ActionSwap&, ticket: i64, ok: bool) -> bool {
    a.commit.complete_ticket(ticket,ok)
}

fn render_swap(a: ActionSwap&, ui: kui_ui::Ui&) -> kui_ui::El, bool, bool, bool {
    let eid = kui_ui::eid_hash(a.id_str);
    let before = a.commit.phase;
    if a.commit.tick(kui::disabled_motion() || ui.reduced_motion) { ui.request_animation_frame(); }
    var settled = before == kui::CommitPhase.Pending && a.commit.phase != kui::CommitPhase.Pending;
    if ui.was_clicked(eid) && a.commit.phase != kui::CommitPhase.Pending {
        a.commit.start(false);
        if a.synchronous { settled = a.commit.complete_ticket(a.commit.ticket,true,true); }
        ui.request_animation_frame();
    }
    let labels: (const u8[:])[4] = [a.idle_label, a.pending_label, a.done_label, a.retry_label];
    let index = match a.commit.phase { Idle => 0, Pending => 1, Succeeded => 2, Failed => 3 };
    let width = if a.min_w > 0.0 { a.min_w } else { a.widths[index] };
    let btn = kui::commit_face(ui,a.id_str,a.commit,labels,a.marks,a.tone,a.done_tone,false,width,36.0);
    return btn,settled,a.commit.selected,settled && a.commit.phase == kui::CommitPhase.Failed;
}

var previews: kui::Commit[72] = [kui::Commit {};72];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let now = kui_ui::now_secs() as f32;
    let base = kui_ui::eid_hash("demo:action-swap");
    let start = ui.preview_slot*3;
    let fresh = kui_ui::begin_demo(ui,"demo:action-swap:commits");
    let s_fail = kui_ui::eid_child(base, "connection");
    let s_note = kui_ui::eid_child(base, "note");

    var connection = kui_switch::new("connection", kui::tr(ui, "Simulate a lost connection", "模拟网络中断"), ui.state_of(s_fail).bool_val);
    let fail_switch, _ = connection.render(ui);
    let fail_on = connection.checked;
    ui.state_of(s_fail).bool_val = fail_on;

    var note_code: i64 = 0;
    var note_until: f32 = 0.0;
    {
        let sn .= ui.state_of(s_note);
        note_code = sn.int_val;
        note_until = sn.float_val;
    }

    // 0: Follow (synchronous toggle)
    var a0 = new(
        "swap-0",
        kui::tr(ui, "Follow", "关注"),
        kui::tr(ui, "Following…", "关注中"),
        kui::tr(ui, "Following", "已关注"),
        kui::tr(ui, "Retry", "重试"),
    ).with_tone(kui::Tone.Primary).with_done_tone(kui::Tone.Surface)
     .with_icons([kui::Glyph.User, kui::Glyph.Spinner, kui::Glyph.Check, kui::Glyph.Alert]);
    a0.synchronous = true;
    if !fresh { a0.commit = previews[start+0]; }
    let el0, set0, done0, _ = a0.render_swap(ui);
    if set0 {
        note_code = if done0 { 1 } else { 2 };
        note_until = now + 1.8;
    }
    previews[start+0] = a0.commit;

    // 1: Add to library (async 380ms)
    var a1 = new(
        "swap-1",
        kui::tr(ui, "Add to library", "加入资料库"),
        "",
        kui::tr(ui, "Added", "已加入"),
        kui::tr(ui, "Retry", "重试"),
    ).with_tone(kui::Tone.Surface).with_done_tone(kui::Tone.Success)
     .with_icons([kui::Glyph.Plus, kui::Glyph.Spinner, kui::Glyph.Check, kui::Glyph.Alert]);
    a1.commit.pending_secs = 0.38;
    if !fresh { a1.commit = previews[start+1]; }
    let was_waiting = a1.commit.result != 0;
    let el1, set1, _, _ = a1.render_swap(ui);
    if !was_waiting && (a1.commit.result != 0 || set1) {
        note_code = if a1.commit.next { 3 } else { 4 };
        note_until = now + 1.8;
    }
    previews[start+1] = a1.commit;

    // 2: Send invite (async 1100ms, momentary reset 1.9s, honors fail_on)
    var a2 = new(
        "swap-2",
        kui::tr(ui, "Send invite", "发送邀请"),
        kui::tr(ui, "Sending", "正在发送"),
        kui::tr(ui, "Sent", "已发送"),
        kui::tr(ui, "Try again", "重试"),
    ).with_tone(kui::Tone.Muted).with_done_tone(kui::Tone.Success)
     .with_icons([kui::Glyph.Send, kui::Glyph.Spinner, kui::Glyph.Check, kui::Glyph.Alert])
     .with_reset(1.9);
    a2.commit.pending_secs = 1.1;
    if !fresh { a2.commit = previews[start+2]; }
    a2.commit.simulate_failure = fail_on;
    let el2, set2, _, fail2 = a2.render_swap(ui);
    if set2 {
        note_code = if fail2 { 6 } else { 5 };
        note_until = now + 1.8;
    }
    previews[start+2] = a2.commit;

    {
        let sn2 .= ui.state_of(s_note);
        sn2.int_val = note_code;
        sn2.float_val = note_until;
    }

    let row0 = kui_ui::div(ui)
        .w_full().min_h(68.0).gap(8.0)
        .border_b_1().border_color(p.line.opacity(0.6))
        .flex_row().items_center()
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Emma Collins", "艾玛·柯林斯")).text_size(14.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Design lead at KUI", "KUI 设计负责人")).text_size(13.0).text_color(p.secondary))
        )
        .child(el0);

    let row1 = kui_ui::div(ui)
        .w_full().min_h(68.0).gap(8.0)
        .border_b_1().border_color(p.line.opacity(0.6))
        .flex_row().items_center()
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Designing calm interfaces", "设计宁静的界面")).text_size(14.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Article · 8 min read", "文章 · 阅读约 8 分钟")).text_size(13.0).text_color(p.secondary))
        )
        .child(el1);

    let row2 = kui_ui::div(ui)
        .w_full().min_h(68.0).gap(8.0)
        .flex_row().items_center()
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
                .child(kui_ui::text_el(ui, "Ava Mitchell").text_size(14.0).text_color(p.ink))
                .child(kui_ui::text_el(ui, "ava@example.com").text_size(13.0).text_color(p.secondary))
        )
        .child(el2);

    let show_note = note_until > now && note_code > 0;
    if show_note { ui.request_animation_frame(); }
    let note_txt: const u8[:] = if !show_note {
        ""
    } else if note_code == 1 {
        kui::tr(ui, "You’re following Emma Collins", "已关注艾玛·柯林斯")
    } else if note_code == 2 {
        kui::tr(ui, "Unfollowed Emma Collins", "已取消关注")
    } else if note_code == 3 {
        kui::tr(ui, "Added to your library", "已加入资料库")
    } else if note_code == 4 {
        kui::tr(ui, "Removed from your library", "已移出资料库")
    } else if note_code == 5 {
        kui::tr(ui, "Invite sent to Ava Mitchell", "已向 Ava Mitchell 发送邀请")
    } else {
        kui::tr(ui, "Couldn’t send the invite. Try again", "邀请发送失败，请重试")
    };

    var root = kui_ui::div(ui)
        .relative().w_full().max_w(440.0).pb(46.0)
        .flex_col()
        .child(row0)
        .child(row1)
        .child(row2)
        .child(kui_ui::div(ui).relative().top(10.0).mt(8.0).child(fail_switch));
    if note_txt.len > 0 {
        root = root.child(
            kui_ui::div(ui).absolute().bottom(-9.0).w_full().flex_row().justify_center()
                .child(kui_ui::text_el(ui, note_txt).text_size(12.0).text_color(p.secondary).whitespace_nowrap())
        );
    }
    root
}

// Same request interface as ActionButton. The demo also reads settlement
// information from render_swap to display its confirmation notices.
fn render(a: ActionSwap&, ui: kui_ui::Ui&) -> kui_ui::El, bool {
    let before = a.commit.ticket;
    let el,_,_,_ = a.render_swap(ui);
    return el,a.commit.ticket != before;
}
