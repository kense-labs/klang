// ReplyDraft — Reviewable reply drafting with host-owned generation, Tone/Length radios, and candidate review.
// Direct pure-K port of upstream KUI `registry/src/components/reply_draft.rs`
// and `apps/story/src/extra_story/inputs.rs` ("reply-draft").

namespace kui_reply_draft;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

struct ReplyMessage {
    sender: const u8[:],
    subject: const u8[:],
    body: const u8[:],
}

struct ReplyHint {
    id: const u8[:],
    label: const u8[:],
}

enum ReplyTone {
    Neutral,
    Warm,
    Formal,
}

enum ReplyLength {
    Short,
    Medium,
    Long,
}

enum ReplyStatus {
    Idle,
    Generating,
    Ready,
    Review,
    Stopped,
    Failed,
    Inserted,
}

struct ReplyRequest {
    id: i64,
    tone: ReplyTone,
    length: ReplyLength,
    hint_idx: i64,
}

enum ReplyDraftEvent {
    Requested,
    Cancelled,
    Insert,
}

struct ReplyDraft {
    id_str: const u8[:],
    model: const u8[:],
    hint: i64 = 0, // -1 none, 0 yes, 1 later, 2 details
    tone: ReplyTone = ReplyTone.Neutral,
    length: ReplyLength = ReplyLength.Medium,
    status: ReplyStatus = ReplyStatus.Ready,
    manual_edit: bool = false,
    fail_next: bool = false,
    inserted_note: bool = false,
    gen_start: f64 = -1.0,
    gen_hint: i64 = 0,
    gen_tone: i64 = 0,
    gen_length: i64 = 1,
}

fn eid_ci(p: u64, name: const u8[:], i: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(p, name), i)
}

fn bmark(ui: kui_ui::Ui&, name: const u8[:], sz: f32, col: kgpui::Hsla) -> kui_ui::El {
    let m, _ = kui::infer_app_brand(name);
    kui::brand_mark_el(ui, m, sz, col)
}

fn ui_btn(ui: kui_ui::Ui&, id_v: u64, label: const u8[:], style_kind: kui::ProBtnStyle, h_px: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let pad_x = if h_px <= 29.0 { 9.0 } else { 12.0 };
    let fs = if h_px <= 29.0 { 12.0 } else { 13.0 };
    let bg_c = match style_kind {
        Primary => p.primary,
        Secondary => p.card,
        Ghost => kgpui::transparent_black(),
        Danger => p.red_soft,
        Subtle => p.subtle,
    };
    let hov_c = match style_kind {
        Primary => kui::pro_mix_color(p.primary, p.on_primary, 0.12),
        Secondary => p.chip_hover,
        Ghost => p.hover,
        Danger => p.red.opacity(0.22),
        Subtle => p.hover,
    };
    let fg_c = match style_kind {
        Primary => p.on_primary,
        Danger => p.red_ink,
        Ghost => p.text,
        _ => p.ink,
    };
    let bc = match style_kind {
        Primary => kgpui::transparent_black(),
        Ghost => kgpui::transparent_black(),
        Danger => p.red.opacity(0.28),
        _ => p.line_strong,
    };
    var el = kui_ui::div(ui)
        .id_u64(id_v)
        .role(kgpui::Role.Button)
        .aria_label(label)
        .tab_index(0)
        .h(h_px)
        .px_pad(pad_x)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .rounded(7.0)
        .bg(bg_c)
        .hover_bg(hov_c)
        .cursor_pointer()
        .focus_ring(p.focus)
        .child(kui_ui::text_el(ui, label).text_size(fs).font_medium().text_color(fg_c).whitespace_nowrap());
    if bc.a > 0.001 {
        el = el.border_1().border_color(bc);
    }
    el
}

fn new(id_str: const u8[:]) -> ReplyDraft {
    ReplyDraft {
        id_str: id_str,
        model: "Claude Sonnet 5.5",
        hint: 0,
        tone: ReplyTone.Neutral,
        length: ReplyLength.Medium,
        status: ReplyStatus.Ready,
        manual_edit: false,
        fail_next: false,
        inserted_note: false,
        gen_start: -1.0,
        gen_hint: 0,
        gen_tone: 0,
        gen_length: 1,
    }
}

fn tone_to_i64(t: ReplyTone) -> i64 {
    match t {
        Neutral => 0,
        Warm => 1,
        Formal => 2,
    }
}

fn tone_from_i64(v: i64) -> ReplyTone {
    match v {
        1 => ReplyTone.Warm,
        2 => ReplyTone.Formal,
        _ => ReplyTone.Neutral,
    }
}

fn length_to_i64(l: ReplyLength) -> i64 {
    match l {
        Short => 0,
        Medium => 1,
        Long => 2,
    }
}

fn length_from_i64(v: i64) -> ReplyLength {
    match v {
        0 => ReplyLength.Short,
        2 => ReplyLength.Long,
        _ => ReplyLength.Medium,
    }
}

fn status_to_i64(s: ReplyStatus) -> i64 {
    match s {
        Idle => 0,
        Generating => 1,
        Ready => 2,
        Review => 3,
        Stopped => 4,
        Failed => 5,
        Inserted => 6,
    }
}

fn status_from_i64(v: i64) -> ReplyStatus {
    match v {
        0 => ReplyStatus.Idle,
        1 => ReplyStatus.Generating,
        3 => ReplyStatus.Review,
        4 => ReplyStatus.Stopped,
        5 => ReplyStatus.Failed,
        6 => ReplyStatus.Inserted,
        _ => ReplyStatus.Ready,
    }
}

fn hint_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "Thursday works", "周四可以"),
        1 => kui::tr(ui, "Suggest Friday", "建议周五"),
        _ => kui::tr(ui, "Ask about SSO", "询问单点登录"),
    }
}

fn tone_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "Neutral", "自然"),
        1 => kui::tr(ui, "Warm", "亲切"),
        _ => kui::tr(ui, "Formal", "正式"),
    }
}

fn length_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "Short", "简短"),
        1 => kui::tr(ui, "Medium", "适中"),
        _ => kui::tr(ui, "Long", "详细"),
    }
}

fn compose_draft_buf(ui: kui_ui::Ui&, hint_idx: i64, tone_idx: i64, len_idx: i64, chunks: i64) -> u8[..384] {
    var out: u8[..384] = [];
    let greeting: const u8[:] = match tone_idx {
        2 => kui::tr(ui, "Dear Diana,\n\n", "您好，\n\n"),
        1 => kui::tr(ui, "Hi Diana, great to hear from you.\n\n", "你好，很高兴收到你的消息。\n\n"),
        _ => kui::tr(ui, "Hi Diana,\n\n", "你好，\n\n"),
    };
    let sentence: const u8[:] = match hint_idx {
        1 => kui::tr(
            ui,
            "I have a conflict Thursday. Would Friday work for you?",
            "周四我有其他安排，周五方便吗？",
        ),
        2 => kui::tr(
            ui,
            "Could you share which identity provider you use for single sign-on?",
            "能否先告诉我你们的单点登录服务商？",
        ),
        _ => kui::tr(
            ui,
            "Thursday afternoon works. I can review the new seats and single sign-on options before we meet.",
            "周四下午合适。我会提前准备新增席位和单点登录的资料。",
        ),
    };
    let extra: const u8[:] = match len_idx {
        0 => "",
        2 => kui::tr(
            ui,
            " Please let me know if there is anything else we should discuss beforehand.",
            "如果还有需要提前讨论的内容，欢迎随时告诉我。",
        ),
        _ => kui::tr(ui, " Looking forward to it.", "期待后续沟通。"),
    };
    let closing: const u8[:] = kui::tr(ui, "\n\nThank you!", "\n\n谢谢！");

    if chunks >= 1 {
        for b in greeting { out.push(b); }
    }
    if chunks >= 2 {
        for b in sentence { out.push(b); }
    }
    if chunks >= 3 {
        for b in extra { out.push(b); }
    }
    if chunks >= 4 {
        for b in closing { out.push(b); }
    }
    out
}

fn start_generation(s: ReplyDraft&, now: f64) {
    s.status = ReplyStatus.Generating;
    s.gen_start = now;
    s.inserted_note = false;
    s.gen_hint = s.hint;
    s.gen_tone = tone_to_i64(s.tone);
    s.gen_length = length_to_i64(s.length);
}

fn render(s: ReplyDraft&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pal = kui::pro_palette();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(s.id_str);
    let now = kui_ui::now_secs();

    // Action IDs
    let action_id = kui_ui::eid_child(sid, "reply-action");
    let insert_id = kui_ui::eid_child(sid, "reply-insert");
    let accept_id = kui_ui::eid_child(sid, "reply-accept");
    let keep_id = kui_ui::eid_child(sid, "reply-keep");
    let edit_toggle_id = kui_ui::eid_child(sid, "reply-edit-toggle");
    let fail_toggle_id = kui_ui::eid_child(sid, "reply-example-fail");

    // Advance active generation clock (550ms lead + 4 chunks * 180ms = 1.27s)
    var stream_chunks: i64 = 4;
    if s.status == ReplyStatus.Generating && s.gen_start >= 0.0 {
        let elapsed = now - s.gen_start;
        if elapsed < 0.55 {
            stream_chunks = 0;
        } else if s.fail_next {
            s.fail_next = false;
            s.status = ReplyStatus.Failed;
            s.gen_start = -1.0;
            stream_chunks = 0;
        } else {
            let step = (((elapsed - 0.55) / 0.18) as i64) + 1;
            if step >= 5 {
                s.gen_start = -1.0;
                if s.manual_edit {
                    s.status = ReplyStatus.Review;
                } else {
                    s.status = ReplyStatus.Ready;
                }
                stream_chunks = 4;
            } else {
                stream_chunks = step;
                if stream_chunks > 4 { stream_chunks = 4; }
            }
        }
    }

    // Handle hint clicks
    for i in 0..3 {
        let hid = eid_ci(sid, "reply-hint", i);
        if ui.was_clicked(hid) {
            s.hint = i;
            start_generation(s, now);
            stream_chunks = 0;
        }
    }

    // Handle tone clicks
    for i in 0..3 {
        let tid = eid_ci(sid, "reply-tone", i);
        if ui.was_clicked(tid) {
            let next_t = tone_from_i64(i);
            if tone_to_i64(s.tone) != i {
                s.tone = next_t;
                start_generation(s, now);
                stream_chunks = 0;
            }
        }
    }

    // Handle length clicks
    for i in 0..3 {
        let lid = eid_ci(sid, "reply-length", i);
        if ui.was_clicked(lid) {
            let next_l = length_from_i64(i);
            if length_to_i64(s.length) != i {
                s.length = next_l;
                start_generation(s, now);
                stream_chunks = 0;
            }
        }
    }

    // Handle action buttons
    if ui.was_clicked(action_id) {
        if s.status == ReplyStatus.Generating {
            s.status = ReplyStatus.Stopped;
            s.gen_start = -1.0;
        } else {
            start_generation(s, now);
            stream_chunks = 0;
        }
    }

    if ui.was_clicked(insert_id) {
        s.status = ReplyStatus.Inserted;
        s.gen_start = -1.0;
        s.inserted_note = true;
    }

    if ui.was_clicked(accept_id) && s.status == ReplyStatus.Review {
        s.manual_edit = false;
        s.status = ReplyStatus.Ready;
    }

    if ui.was_clicked(keep_id) && s.status == ReplyStatus.Review {
        s.status = ReplyStatus.Ready;
    }

    if ui.was_clicked(edit_toggle_id) {
        s.manual_edit = !s.manual_edit;
        if s.status == ReplyStatus.Inserted {
            s.status = ReplyStatus.Ready;
        }
    }

    if ui.was_clicked(fail_toggle_id) {
        s.fail_next = !s.fail_next;
    }

    let is_generating = s.status == ReplyStatus.Generating;
    let selected_hint_bg = kui_ui::mix_color(p.panel, p.bright, 0.09);
    let selected_edge = kui_ui::mix_color(p.line, p.bright, 0.55);

    // Hints row
    var hints_row = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .gap(8.0);
    for i in 0..3 {
        let selected = s.hint == i;
        hints_row = hints_row.child(
            kui_ui::div(ui)
                .id_u64(eid_ci(sid, "reply-hint", i))
                .role(kgpui::Role.Button)
                .h(32.0)
                .px_pad(12.0)
                .rounded(rad)
                .border(1.0)
                .border_color(if selected { selected_edge } else { p.line })
                .bg(if selected { selected_hint_bg } else { p.panel })
                .flex_row()
                .items_center()
                .text_size(13.0)
                .text_color(if selected { p.ink } else { p.secondary })
                .cursor_pointer()
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, hint_label(ui, i)))
        );
    }

    // Tone RadioGroup
    var tone_group = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "reply-tones"))
        .role(kgpui::Role.RadioGroup)
        .flex_row()
        .flex_wrap()
        .gap(2.0);
    let cur_tone = tone_to_i64(s.tone);
    for i in 0..3 {
        let active = cur_tone == i;
        tone_group = tone_group.child(
            kui_ui::div(ui)
                .id_u64(eid_ci(sid, "reply-tone", i))
                .role(kgpui::Role.RadioButton)
                .h(28.0)
                .px_pad(12.0)
                .rounded(rad)
                .border(1.0)
                .border_color(if active { p.line } else { p.line.opacity(0.0) })
                .bg(if active { p.panel } else { p.panel.opacity(0.0) })
                .flex_row()
                .items_center()
                .text_size(12.0)
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if active { p.ink } else { p.secondary })
                .cursor_pointer()
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, tone_label(ui, i)))
        );
    }

    // Length RadioGroup
    var length_group = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "reply-lengths"))
        .role(kgpui::Role.RadioGroup)
        .flex_row()
        .flex_wrap()
        .gap(2.0);
    let cur_len = length_to_i64(s.length);
    for i in 0..3 {
        let active = cur_len == i;
        length_group = length_group.child(
            kui_ui::div(ui)
                .id_u64(eid_ci(sid, "reply-length", i))
                .role(kgpui::Role.RadioButton)
                .h(28.0)
                .px_pad(12.0)
                .rounded(rad)
                .border(1.0)
                .border_color(if active { p.line } else { p.line.opacity(0.0) })
                .bg(if active { p.panel } else { p.panel.opacity(0.0) })
                .flex_row()
                .items_center()
                .text_size(12.0)
                .font_weight(if active { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
                .text_color(if active { p.ink } else { p.secondary })
                .cursor_pointer()
                .whitespace_nowrap()
                .child(kui_ui::text_el(ui, length_label(ui, i)))
        );
    }

    // Draft body text
    let active_draft_buf = compose_draft_buf(ui, s.gen_hint, s.gen_tone, s.gen_length, 4);
    let manual_draft_str = kui::tr(
        ui,
        "Hi Diana,\n\nThursday at 2pm PT works well on my end. I'll send over the updated seat count and SSO setup checklist before our call.\n\nBest,\nRyan",
        "你好 Diana，\n\n周四下午两点对我来说很合适。我会在会前把更新后的席位方案和单点登录配置清单发给你。\n\nRyan",
    );
    let editor_text: const u8[:] = if s.manual_edit {
        manual_draft_str
    } else {
        active_draft_buf
    };

    // Candidate preview text when generating, reviewing, or stopped mid-stream
    let show_candidate = (s.status == ReplyStatus.Generating && stream_chunks > 0)
        || s.status == ReplyStatus.Review
        || s.status == ReplyStatus.Stopped;
    let cand_buf = compose_draft_buf(
        ui,
        s.gen_hint,
        s.gen_tone,
        s.gen_length,
        if s.status == ReplyStatus.Review { 4 } else if stream_chunks > 0 { stream_chunks } else { 2 },
    );

    // Status text
    let status_text: const u8[:] = match s.status {
        Idle => kui::tr(ui, "Ready to draft", "可以生成草稿"),
        Generating => kui::tr(ui, "Drafting", "正在起草"),
        Ready => kui::tr(ui, "Draft ready", "草稿已就绪"),
        Review => kui::tr(ui, "Review new draft", "请确认新草稿"),
        Stopped => kui::tr(ui, "Stopped", "已停止"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Inserted => kui::tr(ui, "Inserted", "已插入"),
    };

    // Footer actions
    let act_lbl: const u8[:] = if is_generating {
        kui::tr(ui, "Stop", "停止")
    } else if s.status == ReplyStatus.Failed || s.status == ReplyStatus.Stopped {
        kui::tr(ui, "Try again", "重试")
    } else {
        kui::tr(ui, "Generate", "生成草稿")
    };
    let actions = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0)
        .child(ui_btn(ui, action_id, act_lbl, kui::ProBtnStyle.Secondary, 34.0))
        .child(ui_btn(ui, insert_id, kui::tr(ui, "Insert", "插入"), kui::ProBtnStyle.Primary, 34.0));

    // Message header + sender + body
    let subject_str = kui::tr(ui, "Renewal call next week", "下周的续约会议");
    let body_str = kui::tr(
        ui,
        "Hi Ryan,\n\nThanks for the update. Before we sign the renewal, could we talk through the new seats and single sign-on? Does Thursday afternoon work for you?\n\nBest,\nDiana",
        "你好 Ryan，\n\n谢谢你的更新。签订续约之前，我们能否讨论新增席位和单点登录？周四下午方便吗？\n\nDiana",
    );

    var card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "reply-draft"))
        .role(kgpui::Role.Article)
        .w_full()
        .max_w(600.0)
        .rounded(rad)
        .border(1.0)
        .border_color(p.line)
        .bg(p.panel)
        .p(20.0)
        .flex_col()
        .gap(14.0)
        .child(
            kui_ui::div(ui)
                .text_size(16.0)
                .font_medium()
                .text_color(p.ink)
                .child(kui_ui::text_el(ui, subject_str))
        )
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(12.0)
                .child(kui::pro_person_avatar(ui, "Diana Foster", 34.0, false, kui::ProPresence.Hidden))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, "Diana Foster"))
                )
        )
        .child(
            kui_ui::div(ui)
                .pl(46.0)
                .text_size(13.0)
                .line_height(20.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, body_str))
        )
        .child(
            kui_ui::div(ui)
                .mt(4.0)
                .pt(16.0)
                .border_t_1()
                .border_color(p.line)
                .flex_col()
                .gap(12.0)
                .child(hints_row)
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .text_size(12.0)
                                .text_color(p.secondary)
                                .child(bmark(ui, s.model, 14.0, p.ink))
                                .child(kui_ui::text_el(ui, s.model))
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(edit_toggle_id)
                                .role(kgpui::Role.Button)
                                .px_pad(8.0)
                                .py_pad(3.0)
                                .rounded(rad)
                                .border(1.0)
                                .border_color(if s.manual_edit { pal.blue } else { p.line })
                                .bg(if s.manual_edit { pal.blue.opacity(0.12) } else { p.stage })
                                .text_size(11.0)
                                .text_color(if s.manual_edit { pal.blue } else { p.secondary })
                                .cursor_pointer()
                                .whitespace_nowrap()
                                .child(kui_ui::text_el(
                                    ui,
                                    if s.manual_edit {
                                        kui::tr(ui, "Manual edit active", "手动编辑中")
                                    } else {
                                        kui::tr(ui, "Simulate manual edit", "模拟手动编辑")
                                    }
                                ))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(kui_ui::eid_child(sid, "reply-draft-text"))
                        .role(kgpui::Role.TextArea)
                        .w_full()
                        .min_h(96.0)
                        .p(12.0)
                        .rounded(rad)
                        .border(1.0)
                        .border_color(if s.manual_edit { pal.blue } else { p.line })
                        .bg(p.stage)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, editor_text))
                )
                .child(
                    kui_ui::div(ui)
                        .border_t_1()
                        .border_color(p.line)
                        .pt(10.0)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(8.0)
                        .child(tone_group)
                        .child(kui_ui::div(ui).w(1.0).h(16.0).flex_none().bg(p.line))
                        .child(length_group)
                )
        );

    if show_candidate {
        card = card.child(
            kui_ui::div(ui)
                .rounded(rad)
                .bg(p.tray)
                .p(12.0)
                .flex_col()
                .gap(4.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.secondary)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "New draft preview", "新草稿预览")))
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, cand_buf))
                )
        );
    }

    if s.status == ReplyStatus.Review {
        card = card.child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .gap(8.0)
                .child(ui_btn(ui, accept_id, kui::tr(ui, "Use new draft", "使用新草稿"), kui::ProBtnStyle.Secondary, 34.0))
                .child(ui_btn(ui, keep_id, kui::tr(ui, "Keep my draft", "保留我的草稿"), kui::ProBtnStyle.Ghost, 34.0))
        );
    }

    if s.status == ReplyStatus.Failed {
        card = card.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "reply-error"))
                .role(kgpui::Role.Alert)
                .text_size(13.0)
                .text_color(p.danger)
                .child(kui_ui::text_el(
                    ui,
                    kui::tr(ui, "Sample draft failed. Try again.", "样例草稿生成失败，请重试。")
                ))
        );
    }

    card = card.child(
        kui_ui::div(ui)
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(kui_ui::eid_child(sid, "reply-status"))
                    .role(kgpui::Role.Status)
                    .text_size(12.0)
                    .text_color(if s.status == ReplyStatus.Inserted { pal.green_ink } else { p.secondary })
                    .child(kui_ui::text_el(ui, status_text))
            )
            .child(actions)
    );

    let fail_lbl = if s.fail_next {
        kui::tr(ui, "Next request will fail", "下次请求将失败")
    } else {
        kui::tr(ui, "Simulate a failed request", "模拟一次请求失败")
    };

    var root = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(fail_toggle_id)
                .role(kgpui::Role.Button)
                .cursor_pointer()
                .text_size(12.0)
                .text_color(if s.fail_next { p.danger } else { p.secondary })
                .child(kui_ui::text_el(ui, fail_lbl))
        );

    if s.inserted_note {
        root = root.child(
            kui_ui::div(ui)
                .text_size(12.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(
                    ui,
                    kui::tr(ui, "Sample inserted; no message sent.", "已触发样例插入，未发送消息。")
                ))
        );
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("reply-draft-demo");
    let aux = kui_ui::eid_child(sid, "aux");
    var d = new("reply-draft-demo");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 2; // Ready
            st.bool_val = false; // manual_edit
            st.clock.start_secs = -1.0;
            st.float_val = 0.0; // hint
            st.float_val2 = 0.0; // tone
        } else {
            d.status = status_from_i64(st.int_val);
            d.manual_edit = st.bool_val;
            d.gen_start = st.clock.start_secs;
            d.hint = st.float_val as i64;
            d.tone = tone_from_i64(st.float_val2 as i64);
        }
    }
    {
        let st2 .= ui.state_of(aux);
        if !st2.initialized {
            st2.initialized = true;
            st2.int_val = 1; // length = Medium
            st2.bool_val = false; // fail_next
            st2.float_val = 0.0; // inserted_note (bit0), gen_hint (bits 1..3), gen_tone (bits 4..6), gen_length (bits 7..9)
            d.gen_hint = 0;
            d.gen_tone = 0;
            d.gen_length = 1;
        } else {
            d.length = length_from_i64(st2.int_val);
            d.fail_next = st2.bool_val;
            let packed = st2.float_val as i64;
            d.inserted_note = (packed & 1) != 0;
            d.gen_hint = (packed >> 1) & 3;
            d.gen_tone = (packed >> 3) & 3;
            d.gen_length = (packed >> 5) & 3;
        }
    }

    let out = render(d, ui);

    {
        let st .= ui.state_of(sid);
        st.int_val = status_to_i64(d.status);
        st.bool_val = d.manual_edit;
        st.clock.start_secs = d.gen_start;
        st.float_val = d.hint;
        st.float_val2 = tone_to_i64(d.tone);
    }
    {
        let st2 .= ui.state_of(aux);
        st2.int_val = length_to_i64(d.length);
        st2.bool_val = d.fail_next;
        var packed: i64 = 0;
        if d.inserted_note { packed = packed | 1; }
        packed = packed | ((d.gen_hint & 3) << 1);
        packed = packed | ((d.gen_tone & 3) << 3);
        packed = packed | ((d.gen_length & 3) << 5);
        st2.float_val = packed;
    }

    out
}
