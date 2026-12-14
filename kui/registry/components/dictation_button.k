// DictationButton — Expandable voice dictation pill with Idle -> Requesting -> Listening (16-bar live
// GPU audio level meter & interim transcript) -> Transcribing -> ConfirmInsert -> Error lifecycle.
// Direct pure-K port of upstream KUI `registry/src/components/dictation_button.rs`
// and `apps/story/src/extra_story/speech.rs` ("dictation-button").

namespace kui_dictation_button;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.path;
import engine.draw;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.pro_icons;
import components.pro_chrome;

enum DictationPhase {
    Idle,
    Requesting,
    Listening,
    Transcribing,
    ConfirmInsert,
    Error,
}

enum InsertionTarget {
    Original,
    Current,
}

enum DictationEvent {
    None,
    Start,
    Cancel,
    Finalize,
    InsertOriginal,
    InsertCurrent,
    Retry,
}

struct DictationButton {
    id_str: const u8[:],
    phase: DictationPhase = DictationPhase.Listening,
    interim_en: const u8[:] = " feels natural.",
    interim_zh: const u8[:] = "，自然顺手。",
    final_en: const u8[:] = "A thoughtful interface",
    final_zh: const u8[:] = "让界面更好用",
    error_en: const u8[:] = "Microphone is blocked in this sample.",
    error_zh: const u8[:] = "此样例中的麦克风权限已禁用。",
    elapsed_secs: i64 = 4,
    level: f32 = 0.68,
    anchor_changed: bool = false,
    session_id: i64 = 1,
    session_active: bool = true,
    last_event: DictationEvent = DictationEvent.None,
}

fn new(id: const u8[:]) -> DictationButton {
    DictationButton {
        id_str: id,
        phase: DictationPhase.Listening,
        elapsed_secs: 4,
        level: 0.68,
        anchor_changed: false,
        session_id: 1,
        session_active: true,
        last_event: DictationEvent.None,
    }
}

fn phase_to_i64(ph: DictationPhase) -> i64 {
    match ph {
        .Idle => 0,
        .Requesting => 1,
        .Listening => 2,
        .Transcribing => 3,
        .ConfirmInsert => 4,
        .Error => 5,
    }
}

fn phase_from_i64(i: i64) -> DictationPhase {
    if i == 1 { return DictationPhase.Requesting; }
    if i == 2 { return DictationPhase.Listening; }
    if i == 3 { return DictationPhase.Transcribing; }
    if i == 4 { return DictationPhase.ConfirmInsert; }
    if i == 5 { return DictationPhase.Error; }
    DictationPhase.Idle
}

fn fmt_mmss(buf: u8[..16]&, secs: i64) {
    let mins = secs / 60;
    let rem = secs - mins * 60;
    if mins >= 10 { buf.push('0' + ((mins / 10) % 10) as u8); }
    buf.push('0' + (mins % 10) as u8);
    buf.push(':');
    buf.push('0' + ((rem / 10) % 10) as u8);
    buf.push('0' + (rem % 10) as u8);
}

fn level_meter_canvas(ui: kui_ui::Ui&, level: f32, now: f64, color: kgpui::Hsla) -> kui_ui::El {
    // 16 live oscillating rounded audio level bars matching upstream dictation_button.rs.
    let w: f32 = 82.0;
    let h: f32 = 20.0;
    var dl = kui_ui::DrawList { .. };
    let t = now as f32;
    let eff_lvl = if level < 0.28 { 0.28 } else { level };
    var i: i64 = 0;
    while i < 16 {
        let wave = abs(sin(i * 1.37 + t * 4.2)) * 0.65 + abs(cos(i * 0.73 + t * 1.9)) * 0.35;
        let raw_h = 4.0 + wave * eff_lvl * 15.0;
        let bar_h = max(4.0, min(19.0, raw_h));
        let bx = 1.0 + i * 5.0;
        let by = (h - bar_h) * 0.5;
        var pb = kui_ui::PathBuilder { .. };
        pb.add_rounded_rect(bx, by, 2.5, bar_h, 1.25, 1.25);
        pb.fill_into(dl, color);
        i = i + 1;
    }
    kui_ui::canvas_el(ui, w, h, dl.vertices)
}

fn render(db: DictationButton&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = 10.0;
    let root_id = kui_ui::eid_hash(db.id_str);
    let now = kui_ui::now_secs();

    let ph_i = phase_to_i64(db.phase);
    let target_w: f32 = if ph_i == 0 { 36.0 } else { 224.0 };
    var pill_w = target_w;
    {
        let st .= ui.state_of(root_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = ph_i;
            st.primary_slide = kui_ui::slide_new(target_w);
        } else if st.int_val != ph_i {
            st.int_val = ph_i;
            st.primary_slide.duration(target_w, 0.24, false);
        }
        let pos, _, _ = st.primary_slide.sample(now);
        pill_w = pos;
    }

    db.last_event = DictationEvent.None;

    var root = kui_ui::div(ui)
        .id_u64(root_id).role(kgpui::Role.Group)
        .flex().flex_col().gap(8.0).items_end();

    // Provisional transcript line (settled in p.ink + interim in p.secondary) when listening or confirming.
    if ph_i == 2 || ph_i == 4 {
        let settled_txt: const u8[:] = kui::tr(ui, db.final_en, db.final_zh);
        let interim_txt: const u8[:] = kui::tr(ui, db.interim_en, db.interim_zh);
        var tr_row = kui_ui::div(ui)
            .flex().flex_wrap().items_center().gap(2.0)
            .text_size(13.0).line_height(19.0)
            .child(kui_ui::div(ui).text_color(p.ink).text(settled_txt));
        if ph_i == 2 && interim_txt.len > 0 {
            tr_row = tr_row.child(kui_ui::div(ui).text_color(p.secondary).text(interim_txt));
        }
        root = root.child(tr_row);
    }

    if ph_i == 4 {
        root = root.child(
            kui_ui::div(ui)
                .text_size(12.0).line_height(17.0).text_color(p.secondary)
                .text(kui::tr(
                    ui,
                    "Insertion position changed. Choose where to insert.",
                    "插入位置已改变，请选择插入位置。"
                ))
        );
    }

    if ph_i == 5 {
        root = root.child(
            kui_ui::div(ui)
                .role(kgpui::Role.Alert)
                .text_size(12.0).line_height(17.0).text_color(p.danger)
                .text(kui::tr(ui, db.error_en, db.error_zh))
        );
    }

    let start_id = kui_ui::eid_child(root_id, "start");
    let cancel_id = kui_ui::eid_child(root_id, "cancel");
    let fin_id = kui_ui::eid_child(root_id, "finalize");
    let orig_id = kui_ui::eid_child(root_id, "orig");
    let curr_id = kui_ui::eid_child(root_id, "curr");
    let retry_id = kui_ui::eid_child(root_id, "retry");

    var pill = kui_ui::div(ui)
        .w(pill_w).h(36.0).flex_none()
        .flex().items_center().justify_between()
        .overflow_hidden();

    if ph_i == 0 {
        if ui.was_clicked(start_id) { db.last_event = DictationEvent.Start; }
        pill = pill.rounded(999.0).child(
            kui_ui::div(ui)
                .id_u64(start_id).role(kgpui::Role.Button).cursor_pointer()
                .w(36.0).h(36.0).flex_none().rounded(999.0)
                .bg(p.tray).border_1().border_color(p.line)
                .flex().items_center().justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Mic, 16.0, p.ink))
        );
    } else if ph_i == 2 {
        if ui.was_clicked(cancel_id) { db.last_event = DictationEvent.Cancel; }
        if ui.was_clicked(fin_id) { db.last_event = DictationEvent.Finalize; }
        var mmss: u8[..16] = [];
        fmt_mmss(mmss, db.elapsed_secs);
        let live_lvl: f32 = 0.42 + 0.36 * abs(sin((now * 2.6) as f32));
        pill = pill
            .rounded(999.0).bg(p.tray).border_1().border_color(p.line)
            .px_pad(4.0).gap(6.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(cancel_id).role(kgpui::Role.Button).cursor_pointer()
                    .w(28.0).h(28.0).flex_none().rounded(999.0)
                    .flex().items_center().justify_center()
                    .child(kui::glyph_icon(ui, kui::Glyph.Close, 14.0, p.secondary))
            )
            .child(level_meter_canvas(ui, live_lvl, now, p.ink.opacity(0.84)))
            .child(
                kui_ui::div(ui)
                    .w(34.0).flex_none().text_center()
                    .text_size(12.0).font_mono().text_color(p.secondary)
                    .text(mmss)
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(fin_id).role(kgpui::Role.Button).cursor_pointer()
                    .w(28.0).h(28.0).flex_none().rounded(999.0)
                    .bg(p.bright)
                    .flex().items_center().justify_center()
                    .child(kui::glyph_icon(ui, kui::Glyph.Check, 15.0, p.inverse))
            );
    } else if ph_i == 4 {
        if ui.was_clicked(orig_id) { db.last_event = DictationEvent.InsertOriginal; }
        if ui.was_clicked(curr_id) { db.last_event = DictationEvent.InsertCurrent; }
        pill = pill
            .rounded(r).bg(p.tray).border_1().border_color(p.line)
            .px_pad(4.0).gap(4.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(orig_id).role(kgpui::Role.Button).cursor_pointer()
                    .flex_1().h(28.0).px_pad(8.0).rounded(7.0)
                    .flex().items_center().justify_center()
                    .text_size(12.5).whitespace_nowrap().text_color(p.ink)
                    .text(kui::tr(ui, "Original", "原位置"))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(curr_id).role(kgpui::Role.Button).cursor_pointer()
                    .flex_1().h(28.0).px_pad(8.0).rounded(7.0)
                    .bg(p.bright)
                    .flex().items_center().justify_center()
                    .text_size(12.5).font_medium().whitespace_nowrap().text_color(p.inverse)
                    .text(kui::tr(ui, "Current", "当前位置"))
            );
    } else if ph_i == 5 {
        if ui.was_clicked(retry_id) { db.last_event = DictationEvent.Retry; }
        pill = pill
            .rounded(r).bg(p.tray).border_1().border_color(p.line)
            .child(
                kui_ui::div(ui)
                    .id_u64(retry_id).role(kgpui::Role.Button).cursor_pointer()
                    .w_full().h(36.0).px_pad(14.0)
                    .flex().items_center().justify_center().gap(6.0)
                    .text_size(13.5).font_medium().text_color(p.ink)
                    .text(kui::tr(ui, "Try again", "重试"))
            );
    } else {
        let wait_lbl: const u8[:] = if ph_i == 1 {
            kui::tr(ui, "Starting…", "正在启动…")
        } else {
            kui::tr(ui, "Inserting…", "正在插入…")
        };
        pill = pill
            .rounded(999.0).bg(p.tray).border_1().border_color(p.line)
            .px_pad(12.0).justify_center()
            .child(kui_ui::div(ui).text_size(12.5).text_color(p.secondary).text(wait_lbl));
    }

    root.child(pill)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = 10.0;
    let demo_id = kui_ui::eid_hash("dictation_demo_host");
    let mode_id = kui_ui::eid_child(demo_id, "draft_mode");
    let now = kui_ui::now_secs();

    // Persistent demo state:
    // demo_id: int_val = phase (default 2=Listening), bool_val = mic_blocked, clock.start_secs = listen start
    // mode_id: int_val = draft state (0=initial, 1=appended, 2=prepended, 3=cleared), bool_val = anchor_changed
    var ph_i: i64 = 2;
    var mic_blocked = false;
    var elapsed_s: i64 = 4;
    var draft_state: i64 = 0;
    var anchor_changed = false;

    {
        let st .= ui.state_of(demo_id);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 2; // Starts in Listening just like upstream extra_story/speech.rs!
            st.bool_val = false;
            st.clock.start_secs = now - 4.0;
        }
        ph_i = st.int_val;
        mic_blocked = st.bool_val;
        if ph_i == 2 {
            let dt = floor(now - st.clock.start_secs) as i64;
            elapsed_s = 4 + (max(0, dt) % 56);
        }
    }
    {
        let ms .= ui.state_of(mode_id);
        if !ms.initialized {
            ms.initialized = true;
            ms.int_val = 0;
            ms.bool_val = false;
        }
        draft_state = ms.int_val;
        anchor_changed = ms.bool_val;
    }

    var db = new("dictation_btn_demo");
    db.phase = phase_from_i64(ph_i);
    db.elapsed_secs = elapsed_s;
    db.anchor_changed = anchor_changed;

    let btn_el = render(db, ui);

    let move_id = kui_ui::eid_child(demo_id, "move_caret");
    let clear_id = kui_ui::eid_child(demo_id, "clear_draft");
    let allow_id = kui_ui::eid_child(demo_id, "mic_allow");
    let block_id = kui_ui::eid_child(demo_id, "mic_block");

    let move_clicked = ui.was_clicked(move_id);
    let clear_clicked = ui.was_clicked(clear_id);
    let allow_clicked = ui.was_clicked(allow_id);
    let block_clicked = ui.was_clicked(block_id);

    // Apply dictation lifecycle events & host demo controls cleanly.
    var next_ph = ph_i;
    var next_blocked = mic_blocked;
    var next_draft = draft_state;
    var next_anchor = anchor_changed;
    var reset_clock = false;

    if allow_clicked { next_blocked = false; }
    if block_clicked { next_blocked = true; }
    if move_clicked && ph_i == 2 { next_anchor = true; }
    if clear_clicked && ph_i == 0 { next_draft = 3; }

    match db.last_event {
        .Start => {
            if next_blocked { next_ph = 5; }
            else { next_ph = 2; next_anchor = false; reset_clock = true; }
        },
        .Retry => {
            if next_blocked { next_ph = 5; }
            else { next_ph = 2; next_anchor = false; reset_clock = true; }
        },
        .Cancel => {
            next_ph = 0;
            next_anchor = false;
        },
        .Finalize => {
            if next_anchor {
                next_ph = 4;
            } else {
                next_ph = 0;
                next_draft = if draft_state == 3 { 4 } else { 1 };
            }
        },
        .InsertOriginal => {
            next_ph = 0;
            next_anchor = false;
            next_draft = if draft_state == 3 { 4 } else { 1 };
        },
        .InsertCurrent => {
            next_ph = 0;
            next_anchor = false;
            next_draft = if draft_state == 3 { 4 } else { 2 };
        },
        .None => {},
    }

    {
        let st .= ui.state_of(demo_id);
        st.int_val = next_ph;
        st.bool_val = next_blocked;
        if reset_clock { st.clock.start_secs = now - 4.0; }
    }
    {
        let ms .= ui.state_of(mode_id);
        ms.int_val = next_draft;
        ms.bool_val = next_anchor;
    }

    let listening = ph_i == 2;
    let shortcut_hint: const u8[:] = if listening {
        kui::tr(ui, "Esc to cancel · ✓ to insert", "Esc 取消 · ✓ 插入")
    } else {
        kui::tr(ui, "Click mic to dictate", "点击麦克风开始听写")
    };

    let draft_txt: const u8[:] = if draft_state == 0 {
        kui::tr(ui, "Hi Priya — thanks for sending the notes.", "你好 Priya，感谢发来纪要。")
    } else if draft_state == 1 {
        kui::tr(
            ui,
            "Hi Priya — thanks for sending the notes. A thoughtful interface feels natural.",
            "你好 Priya，感谢发来纪要。让界面更好用，自然顺手。"
        )
    } else if draft_state == 2 {
        kui::tr(
            ui,
            "A thoughtful interface feels natural. Hi Priya — thanks for sending the notes.",
            "让界面更好用，自然顺手。你好 Priya，感谢发来纪要。"
        )
    } else if draft_state == 4 {
        kui::tr(ui, "A thoughtful interface feels natural.", "让界面更好用，自然顺手。")
    } else {
        kui::tr(ui, "Draft a reply to Priya", "起草给 Priya 的回复")
    };

    let card = kui_ui::div(ui)
        .w(540.0).flex_none().p(16.0)
        .rounded(r).border_1().border_color(p.line).bg(p.panel)
        .flex().flex_col().gap(12.0)
        .child(
            kui_ui::div(ui)
                .w_full().pb(10.0).border_b_1().border_color(p.line)
                .flex().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex().items_center().gap(6.0)
                        .child(kui_ui::div(ui).text_size(13.0).text_color(p.faint).text(kui::tr(ui, "To", "收件人")))
                        .child(
                            kui_ui::div(ui)
                                .px_pad(8.0).py_pad(2.0).rounded(999.0).bg(p.tray)
                                .text_size(12.0).font_medium().text_color(p.ink)
                                .text("Priya Nair")
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none().whitespace_nowrap()
                        .text_size(12.0).text_color(p.faint)
                        .text(shortcut_hint)
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full().min_h(46.0).px_pad(2.0)
                .text_size(14.0).line_height(21.0)
                .text_color(if draft_state == 3 { p.secondary } else { p.ink })
                .text(draft_txt)
        )
        .child(
            kui_ui::div(ui)
                .w_full().pt(10.0).border_t_1().border_color(p.line)
                .flex().items_end().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(move_id).role(kgpui::Role.Button).cursor_pointer()
                        .h(32.0).px_pad(10.0).flex_none()
                        .flex().items_center().justify_center().gap(5.0)
                        .rounded(8.0)
                        .bg(if anchor_changed { kui_ui::mix_color(p.panel, p.bright, 0.12) } else { p.tray })
                        .border_1().border_color(if anchor_changed { p.bright.opacity(0.45) } else { p.line })
                        .text_size(12.0).whitespace_nowrap()
                        .text_color(if anchor_changed { p.ink } else { p.secondary })
                        .text(kui::tr(ui, "Move insertion position", "移动插入位置"))
                )
                .child(
                    kui_ui::div(ui).flex().items_end().gap(6.0)
                        .child(btn_el)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(clear_id).role(kgpui::Role.Button).cursor_pointer()
                                .w(32.0).h(32.0).flex_none().rounded(8.0)
                                .border_1().border_color(p.line).bg(p.tray)
                                .flex().items_center().justify_center()
                                .child(kui::glyph_icon(ui, kui::Glyph.Close, 14.0, p.secondary))
                        )
                )
        );

    let mic_toggle = kui_ui::div(ui)
        .flex().items_center().gap(4.0).p(3.0)
        .rounded(999.0).bg(p.panel).border_1().border_color(p.line)
        .child(
            kui_ui::div(ui)
                .id_u64(allow_id).role(kgpui::Role.RadioButton).cursor_pointer()
                .h(30.0).px_pad(12.0).rounded(999.0).flex_none()
                .flex().items_center().justify_center()
                .bg(if !mic_blocked { p.tray } else { p.panel.opacity(0.0) })
                .text_size(12.5).whitespace_nowrap()
                .text_color(if !mic_blocked { p.ink } else { p.secondary })
                .text(kui::tr(ui, "Mic allowed", "麦克风可用"))
        )
        .child(
            kui_ui::div(ui)
                .id_u64(block_id).role(kgpui::Role.RadioButton).cursor_pointer()
                .h(30.0).px_pad(12.0).rounded(999.0).flex_none()
                .flex().items_center().justify_center()
                .bg(if mic_blocked { p.tray } else { p.panel.opacity(0.0) })
                .text_size(12.5).whitespace_nowrap()
                .text_color(if mic_blocked { p.ink } else { p.secondary })
                .text(kui::tr(ui, "Mic blocked", "麦克风禁用"))
        );

    kui_ui::div(ui)
        .w_full().py_pad(20.0).px_pad(12.0)
        .flex().flex_col().items_center().justify_center().gap(14.0)
        .child(card)
        .child(mic_toggle)
}
