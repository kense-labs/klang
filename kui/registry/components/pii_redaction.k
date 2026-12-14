// PiiRedaction — Review masked messages and restore model replies using local values.
// Direct pure-K port of upstream KUI `registry/src/components/pii_redaction.rs`
// and `apps/story/src/extra_story/inputs.rs` ("pii-redaction").

namespace kui_pii_redaction;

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

enum PiiReplyPhase {
    Idle,
    Sending,
    Streaming,
    Complete,
    Failed,
    Stopped,
}

enum PiiReplyEvent {
    Requested,
    Cancelled,
}

enum PiiKind {
    Name,
    Email,
    Phone,
    Card,
    Other,
}

struct PiiSpan {
    start: i64,
    end: i64,
    kind: PiiKind,
}

enum PiiStatus {
    Idle,
    Scanning,
    Ready,
    Stopped,
    Failed,
}

enum PiiEvent {
    ScanRequested,
    Cancelled,
}

struct Reply {
    phase: PiiReplyPhase,
    started_at: f64,
    restored_at: f64,
}

struct PiiRedaction {
    id_str: const u8[:],
    model: const u8[:],
    status: PiiStatus = PiiStatus.Ready,
    reply_enabled: bool = true,
    reviewed: bool = true,
    show_original: bool = false,
    copied: bool = false,
    fail_next: bool = false,
    scan_error: bool = false,
    mask_flags: i64 = 15, // bit0=Name, bit1=Email, bit2=Phone, bit3=Card
    scan_start: f64 = -1.0,
    reply: Reply,
    original_thumb: kui_ui::Slide,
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

fn new(id_str: const u8[:]) -> PiiRedaction {
    PiiRedaction {
        id_str: id_str,
        model: "Claude Sonnet 5.5",
        status: PiiStatus.Ready,
        reply_enabled: true,
        reviewed: true,
        show_original: false,
        copied: false,
        fail_next: false,
        scan_error: false,
        mask_flags: 15,
        scan_start: -1.0,
        reply: Reply {
            phase: PiiReplyPhase.Complete,
            started_at: -1.0,
            restored_at: -1.0,
        },
        original_thumb: kui_ui::slide_new(0.0),
    }
}

fn status_to_i64(s: PiiStatus) -> i64 {
    match s {
        Idle => 0,
        Scanning => 1,
        Ready => 2,
        Stopped => 3,
        Failed => 4,
    }
}

fn status_from_i64(v: i64) -> PiiStatus {
    match v {
        0 => PiiStatus.Idle,
        1 => PiiStatus.Scanning,
        3 => PiiStatus.Stopped,
        4 => PiiStatus.Failed,
        _ => PiiStatus.Ready,
    }
}

fn reply_phase_to_i64(ph: PiiReplyPhase) -> i64 {
    match ph {
        Idle => 0,
        Sending => 1,
        Streaming => 2,
        Complete => 3,
        Failed => 4,
        Stopped => 5,
    }
}

fn reply_phase_from_i64(v: i64) -> PiiReplyPhase {
    match v {
        1 => PiiReplyPhase.Sending,
        2 => PiiReplyPhase.Streaming,
        3 => PiiReplyPhase.Complete,
        4 => PiiReplyPhase.Failed,
        5 => PiiReplyPhase.Stopped,
        _ => PiiReplyPhase.Idle,
    }
}

fn kind_tint(idx: i64) -> kgpui::Hsla {
    match idx {
        0 => kui_ui::rgb(0x2b77b3), // Name
        1 => kui_ui::rgb(0x8d54b4), // Email
        2 => kui_ui::rgb(0xb58329), // Phone
        3 => kui_ui::rgb(0x16836e), // Card
        _ => kui_ui::rgb(0x6b7280), // Other
    }
}

fn kind_token(idx: i64) -> const u8[:] {
    match idx {
        0 => "[NAME_1]",
        1 => "[EMAIL_1]",
        2 => "[PHONE_1]",
        3 => "[CARD_1]",
        _ => "[OTHER_1]",
    }
}

fn kind_label(ui: kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "Name", "姓名"),
        1 => kui::tr(ui, "Email", "邮箱"),
        2 => kui::tr(ui, "Phone", "电话"),
        3 => kui::tr(ui, "Card", "卡号"),
        _ => kui::tr(ui, "Other", "其他"),
    }
}

fn kind_mark(ui: kui_ui::Ui&, idx: i64) -> kui_ui::El {
    let tint = kind_tint(idx);
    match idx {
        0 => kui::glyph_icon(ui, kui::Glyph.User, 14.0, tint),
        1 => kui_ui::svg_el(
            ui,
            "<circle cx=\"12\" cy=\"12\" r=\"4\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\"/><path d=\"M16 8v5a3 3 0 0 0 6 0v-1a10 10 0 1 0-4 8\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
            14.0,
            24.0,
            tint,
        ),
        2 => kui_ui::svg_el(
            ui,
            "<path d=\"M13.832 16.568a1 1 0 0 0 1.213-.303l.355-.465A2 2 0 0 1 17 15h3a2 2 0 0 1 2 2v3a2 2 0 0 1-2 2A18 18 0 0 1 2 4a2 2 0 0 1 2-2h3a2 2 0 0 1 2 2v3a2 2 0 0 1-.8 1.6l-.468.351a1 1 0 0 0-.292 1.233 14 14 0 0 0 6.392 6.384\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"2\" stroke-linecap=\"round\" stroke-linejoin=\"round\"/>",
            14.0,
            24.0,
            tint,
        ),
        3 => kui::glyph_icon(ui, kui::Glyph.Card, 14.0, tint),
        _ => kui::glyph_icon(ui, kui::Glyph.Lock, 14.0, tint),
    }
}

fn push_str(buf: u8[..384]&, s: const u8[:]) {
    for b in s { buf.push(b); }
}

fn build_masked_message(ui: kui_ui::Ui&, mask_flags: i64, show_orig: bool) -> u8[..384] {
    var out: u8[..384] = [];
    let is_zh = ui.chinese;
    let m_name = (mask_flags & 1) != 0 && !show_orig;
    let m_email = (mask_flags & 2) != 0 && !show_orig;
    let m_phone = (mask_flags & 4) != 0 && !show_orig;
    let m_card = (mask_flags & 8) != 0 && !show_orig;

    if is_zh {
        push_str(out, "你好，我是 ");
        push_str(out, if m_name { "[NAME_1]" } else { "Sofia Ramirez" });
        push_str(out, "。我的银行卡 ");
        push_str(out, if m_card { "[CARD_1]" } else { "4242 4242 4242 4242" });
        push_str(out, " 被重复扣款。请联系 ");
        push_str(out, if m_email { "[EMAIL_1]" } else { "sofia@example.com" });
        push_str(out, " 或 ");
        push_str(out, if m_phone { "[PHONE_1]" } else { "+1 415 555 0100" });
        push_str(out, "。");
    } else {
        push_str(out, "Hi, this is ");
        push_str(out, if m_name { "[NAME_1]" } else { "Sofia Ramirez" });
        push_str(out, ". I was charged twice for my order on card ");
        push_str(out, if m_card { "[CARD_1]" } else { "4242 4242 4242 4242" });
        push_str(out, ". Please contact me at ");
        push_str(out, if m_email { "[EMAIL_1]" } else { "sofia@example.com" });
        push_str(out, " or ");
        push_str(out, if m_phone { "[PHONE_1]" } else { "+1 415 555 0100" });
        push_str(out, ".");
    }
    out
}

fn build_reply_text(ui: kui_ui::Ui&, mask_flags: i64, restored: bool, stage: i64) -> u8[..384] {
    var out: u8[..384] = [];
    let is_zh = ui.chinese;
    let has_name = (mask_flags & 1) != 0;
    let has_email = (mask_flags & 2) != 0;
    let has_phone = (mask_flags & 4) != 0;
    let has_card = (mask_flags & 8) != 0;

    if stage >= 1 {
        if has_name {
            if is_zh {
                push_str(out, "你好，");
                push_str(out, if restored { "Sofia Ramirez" } else { "[NAME_1]" });
                push_str(out, "。");
            } else {
                push_str(out, "Hi ");
                push_str(out, if restored { "Sofia Ramirez" } else { "[NAME_1]" });
                push_str(out, ", ");
            }
        } else {
            push_str(out, kui::tr(ui, "Thanks for writing. ", "谢谢你联系我们。"));
        }
    }
    if stage >= 2 {
        if has_card {
            if is_zh {
                push_str(out, "我可以帮你核对 ");
                push_str(out, if restored { "4242 4242 4242 4242" } else { "[CARD_1]" });
                push_str(out, " 的重复扣款。");
            } else {
                push_str(out, "I can help check the duplicate charge for ");
                push_str(out, if restored { "4242 4242 4242 4242" } else { "[CARD_1]" });
                push_str(out, ". ");
            }
        } else {
            push_str(out, kui::tr(ui, "I can help review the details. ", "我可以帮你核对详细信息。"));
        }
    }
    if stage >= 3 && has_email {
        if is_zh {
            push_str(out, "处理进展可以发送至 ");
            push_str(out, if restored { "sofia@example.com" } else { "[EMAIL_1]" });
            push_str(out, "。");
        } else {
            push_str(out, "I can share the update with ");
            push_str(out, if restored { "sofia@example.com" } else { "[EMAIL_1]" });
            push_str(out, ". ");
        }
    }
    if stage >= 4 && has_phone {
        if is_zh {
            push_str(out, "请求中留下的联系电话是 ");
            push_str(out, if restored { "+1 415 555 0100" } else { "[PHONE_1]" });
            push_str(out, "。");
        } else {
            push_str(out, "The contact number on the request is ");
            push_str(out, if restored { "+1 415 555 0100" } else { "[PHONE_1]" });
            push_str(out, ".");
        }
    }
    out
}

fn render(s: PiiRedaction&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pal = kui::pro_palette();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(s.id_str);
    let now = kui_ui::now_secs();

    // Advance scan clock (0.60s)
    if s.status == PiiStatus.Scanning && s.scan_start >= 0.0 {
        if now - s.scan_start >= 0.60 {
            s.scan_start = -1.0;
            if s.fail_next {
                s.fail_next = false;
                s.status = PiiStatus.Failed;
                s.scan_error = true;
            } else {
                s.status = PiiStatus.Ready;
                s.mask_flags = 15;
                s.reviewed = false;
                s.scan_error = false;
            }
        }
    }

    // Advance reply clock (0.46s Sending -> 0.46s..1.10s Streaming -> Complete)
    var stream_stage: i64 = 4;
    var flow_pos: f32 = 0.0;
    if s.reply.phase == PiiReplyPhase.Sending || s.reply.phase == PiiReplyPhase.Streaming {
        let elapsed = now - s.reply.started_at;
        flow_pos = kui_ui::clamp01(((elapsed * 2.1) - floor(elapsed * 2.1)) as f32);
        if elapsed < 0.46 {
            s.reply.phase = PiiReplyPhase.Sending;
            stream_stage = 0;
        } else if s.fail_next {
            s.fail_next = false;
            s.reply.phase = PiiReplyPhase.Failed;
            s.reply.started_at = -1.0;
            stream_stage = 0;
        } else if elapsed < 1.18 {
            s.reply.phase = PiiReplyPhase.Streaming;
            stream_stage = (((elapsed - 0.46) / 0.18) as i64) + 1;
            if stream_stage > 4 { stream_stage = 4; }
        } else {
            s.reply.phase = PiiReplyPhase.Complete;
            s.reply.started_at = -1.0;
            s.reply.restored_at = now;
            stream_stage = 4;
        }
    }

    // Interaction IDs
    let show_orig_id = kui_ui::eid_child(sid, "pii-show-original");
    let reset_id = kui_ui::eid_child(sid, "pii-reset");
    let action_id = kui_ui::eid_child(sid, "pii-action");
    let review_id = kui_ui::eid_child(sid, "pii-reviewed");
    let copy_id = kui_ui::eid_child(sid, "pii-copy");
    let fail_id = kui_ui::eid_child(sid, "pii-example-fail");

    let has_preview = s.status == PiiStatus.Ready;
    let replying = s.reply.phase == PiiReplyPhase.Sending || s.reply.phase == PiiReplyPhase.Streaming;
    let busy = s.status == PiiStatus.Scanning || replying;
    let can_send = s.reply_enabled && has_preview && s.reviewed;

    if ui.was_clicked(show_orig_id) && has_preview {
        s.show_original = !s.show_original;
    }

    if ui.was_clicked(reset_id) {
        s.status = PiiStatus.Idle;
        s.reviewed = false;
        s.show_original = false;
        s.copied = false;
        s.scan_error = false;
        s.scan_start = -1.0;
        s.reply.phase = PiiReplyPhase.Idle;
        s.reply.started_at = -1.0;
    }

    if ui.was_clicked(action_id) {
        if busy {
            if replying {
                s.reply.phase = PiiReplyPhase.Stopped;
                s.reply.started_at = -1.0;
            } else {
                s.status = PiiStatus.Stopped;
                s.scan_start = -1.0;
            }
        } else if can_send {
            s.reply.phase = PiiReplyPhase.Sending;
            s.reply.started_at = now;
            s.reply.restored_at = -1.0;
        } else {
            s.status = PiiStatus.Scanning;
            s.scan_start = now;
            s.reviewed = false;
            s.copied = false;
            s.scan_error = false;
            s.reply.phase = PiiReplyPhase.Idle;
        }
    }

    if ui.was_clicked(review_id) && has_preview {
        s.reviewed = !s.reviewed;
        s.copied = false;
        if !s.reviewed {
            s.reply.phase = PiiReplyPhase.Idle;
            s.reply.started_at = -1.0;
        }
    }

    if ui.was_clicked(copy_id) && has_preview && s.reviewed {
        s.copied = true;
    }

    if ui.was_clicked(fail_id) {
        s.fail_next = !s.fail_next;
    }

    // Per-kind cell toggle (users can toggle masking of individual entity categories)
    for i in 0..4 {
        let kid = eid_ci(sid, "pii-kind-cell", i);
        if ui.was_clicked(kid) && has_preview {
            let bit = 1 << i;
            s.mask_flags = s.mask_flags ^ bit;
            s.reviewed = false;
            s.copied = false;
            s.reply.phase = PiiReplyPhase.Idle;
            s.reply.started_at = -1.0;
        }
    }

    // Recompute flags after clicks
    let is_ready = s.status == PiiStatus.Ready;
    let is_replying = s.reply.phase == PiiReplyPhase.Sending || s.reply.phase == PiiReplyPhase.Streaming;
    let is_busy = s.status == PiiStatus.Scanning || is_replying;
    let can_send_now = s.reply_enabled && is_ready && s.reviewed;

    s.original_thumb.duration(if s.show_original { 1.0 } else { 0.0 }, 0.16, false);
    let thumb_raw, _, _ = s.original_thumb.sample(now);
    let thumb_pos = kui_ui::clamp01(thumb_raw);

    // Status string
    let status_str: const u8[:] = match s.reply.phase {
        Sending => kui::tr(ui, "Sending masked message", "正在发送脱敏文本"),
        Streaming => kui::tr(ui, "Receiving reply", "正在接收回复"),
        Complete => kui::tr(ui, "Reply restored", "回复已恢复"),
        Failed => kui::tr(ui, "Reply failed", "回复失败"),
        Stopped => kui::tr(ui, "Reply stopped", "已停止回复"),
        Idle => match s.status {
            Idle => kui::tr(ui, "Ready to scan", "等待识别"),
            Scanning => kui::tr(ui, "Scanning", "正在识别"),
            Ready => if can_send_now {
                kui::tr(ui, "Ready to send", "可以发送脱敏文本")
            } else {
                kui::tr(ui, "Review the masked message", "核对脱敏文本")
            },
            Stopped => kui::tr(ui, "Stopped", "已停止"),
            Failed => kui::tr(ui, "Scan failed", "识别失败"),
        },
    };

    let act_lbl: const u8[:] = if is_busy {
        kui::tr(ui, "Stop", "停止")
    } else if can_send_now {
        match s.reply.phase {
            Complete => kui::tr(ui, "Run again", "再试一次"),
            Failed => kui::tr(ui, "Try again", "重试"),
            Stopped => kui::tr(ui, "Try again", "重试"),
            _ => kui::tr(ui, "Send masked message", "发送脱敏文本"),
        }
    } else if s.status == PiiStatus.Failed || s.status == PiiStatus.Stopped {
        kui::tr(ui, "Try again", "重试")
    } else {
        kui::tr(ui, "Scan", "识别")
    };

    // Message header + Show original capsule switch
    let msg_buf = build_masked_message(ui, s.mask_flags, s.show_original || !is_ready);
    let message_section = kui_ui::div(ui)
        .flex_col()
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .text_size(14.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Message", "消息")))
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(show_orig_id)
                        .role(kgpui::Role.Switch)
                        .h(28.0)
                        .px_pad(8.0)
                        .rounded(rad)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .opacity(if is_ready { 1.0 } else { 0.45 })
                        .cursor_pointer()
                        .child(
                            kui_ui::div(ui)
                                .text_size(12.0)
                                .text_color(p.secondary)
                                .whitespace_nowrap()
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Show original", "显示原文")))
                        )
                        .child(
                            kui_ui::div(ui)
                                .w(32.0)
                                .h(18.0)
                                .flex_none()
                                .rounded(9.0)
                                .relative()
                                .bg(if s.show_original { p.bright } else { p.line })
                                .child(
                                    kui_ui::div(ui)
                                        .absolute()
                                        .left(2.0 + 14.0 * thumb_pos)
                                        .top(2.0)
                                        .size(14.0)
                                        .rounded(7.0)
                                        .bg(if s.show_original { p.inverse } else { p.panel })
                                )
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .min_h(88.0)
                .rounded(rad)
                .border(1.0)
                .border_color(p.line)
                .bg(p.stage)
                .px_pad(12.0)
                .py_pad(10.0)
                .text_size(13.0)
                .line_height(21.0)
                .text_color(p.ink)
                .child(kui_ui::text_el(ui, msg_buf))
        );

    // 2x2 Entity category summary grid (Name, Email, Phone, Card)
    var kind_row1 = kui_ui::div(ui).flex_row().gap(10.0).w_full();
    var kind_row2 = kui_ui::div(ui).flex_row().gap(10.0).w_full();
    for i in 0..4 {
        let masked_on = (s.mask_flags & (1 << i)) != 0;
        let val_str: const u8[:] = if s.status == PiiStatus.Scanning {
            kui::tr(ui, "Checking", "正在检查")
        } else if is_ready {
            if masked_on { kind_token(i) } else { kui::tr(ui, "None found", "未发现") }
        } else {
            kui::tr(ui, "Not scanned", "尚未识别")
        };
        let cell_el = kui_ui::div(ui)
            .id_u64(eid_ci(sid, "pii-kind-cell", i))
            .role(kgpui::Role.Button)
            .flex_1()
            .min_w(0.0)
            .p(8.0)
            .rounded(rad)
            .border(1.0)
            .border_color(if is_ready && masked_on { kind_tint(i).opacity(0.35) } else { p.line })
            .bg(if is_ready && masked_on { kind_tint(i).opacity(0.08) } else { p.stage })
            .flex_row()
            .items_start()
            .gap(8.0)
            .cursor_pointer()
            .child(kui_ui::div(ui).flex_none().mt(2.0).child(kind_mark(ui, i)))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(2.0)
                    .child(
                        kui_ui::div(ui)
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                            .child(kui_ui::text_el(ui, kind_label(ui, i)))
                    )
                    .child(
                        kui_ui::div(ui)
                            .text_size(12.0)
                            .text_color(if is_ready && masked_on { kind_tint(i) } else { p.secondary })
                            .child(kui_ui::text_el(ui, val_str))
                    )
            );
        if i < 2 {
            kind_row1 = kind_row1.child(cell_el);
        } else {
            kind_row2 = kind_row2.child(cell_el);
        }
    }
    let kind_grid = kui_ui::div(ui)
        .flex_col()
        .gap(8.0)
        .w_full()
        .child(kind_row1)
        .child(kind_row2);

    // Connector pipeline: You ---- PII guard ---- Claude Sonnet 5.5
    let stream_back = s.reply.phase == PiiReplyPhase.Streaming;
    var conn1 = kui_ui::div(ui)
        .flex_1()
        .min_w(12.0)
        .h(1.0)
        .relative()
        .bg(p.line);
    if stream_back {
        conn1 = conn1.child(
            kui_ui::div(ui)
                .absolute()
                .top(-2.5)
                .left(6.0 + 60.0 * (1.0 - flow_pos))
                .size(6.0)
                .rounded(3.0)
                .bg(p.ink)
        );
    }
    var conn2 = kui_ui::div(ui)
        .flex_1()
        .min_w(12.0)
        .h(1.0)
        .relative()
        .bg(p.line);
    if is_replying {
        let dot_p = if stream_back { 1.0 - flow_pos } else { flow_pos };
        conn2 = conn2.child(
            kui_ui::div(ui)
                .absolute()
                .top(-2.5)
                .left(6.0 + 60.0 * dot_p)
                .size(6.0)
                .rounded(3.0)
                .bg(p.ink)
        );
    }

    let pipeline_bar = kui_ui::div(ui)
        .flex_row()
        .items_center()
        .gap(8.0)
        .w_full()
        .text_size(12.0)
        .text_color(p.secondary)
        .child(kui::glyph_icon(ui, kui::Glyph.User, 14.0, p.secondary))
        .child(kui_ui::div(ui).flex_none().whitespace_nowrap().child(kui_ui::text_el(ui, kui::tr(ui, "You", "你"))))
        .child(conn1)
        .child(kui::glyph_icon(ui, kui::Glyph.Lock, 14.0, pal.green_ink))
        .child(kui_ui::div(ui).flex_none().whitespace_nowrap().child(kui_ui::text_el(ui, kui::tr(ui, "PII guard", "隐私防护"))))
        .child(conn2)
        .child(bmark(ui, s.model, 16.0, p.ink))
        .child(kui_ui::div(ui).flex_none().whitespace_nowrap().child(kui_ui::text_el(ui, s.model)));

    // Model reply panel
    let reply_heading = kui::tr(ui, "Reply from Claude Sonnet 5.5", "Claude Sonnet 5.5 的回复");
    let reply_stream_buf = build_reply_text(ui, s.mask_flags, false, stream_stage);
    let reply_restored_buf = build_reply_text(ui, s.mask_flags, true, 4);

    let reply_body_str: const u8[:] = match s.reply.phase {
        Idle => kui::tr(
            ui,
            "The reply will appear here with your details restored.",
            "回复会显示在这里，并在本地恢复原始信息。",
        ),
        Stopped => kui::tr(
            ui,
            "The reply will appear here with your details restored.",
            "回复会显示在这里，并在本地恢复原始信息。",
        ),
        Sending => kui::tr(ui, "Waiting for the model", "正在等待模型"),
        Failed => kui::tr(ui, "Sample reply failed. Try again.", "样例回复失败，请重试。"),
        Streaming => reply_stream_buf,
        Complete => reply_restored_buf,
    };

    let reply_box = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "pii-reply"))
        .role(kgpui::Role.Group)
        .min_h(106.0)
        .rounded(rad)
        .border(1.0)
        .border_color(p.line)
        .bg(p.stage)
        .px_pad(12.0)
        .py_pad(10.0)
        .flex_col()
        .gap(6.0)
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
                        .child(bmark(ui, s.model, 15.0, p.ink))
                        .child(kui_ui::text_el(ui, reply_heading))
                )
                .child(
                    kui::pro_badge(
                        ui,
                        match s.reply.phase {
                            Complete => kui::tr(ui, "Restored locally", "已本地恢复"),
                            Streaming => kui::tr(ui, "Masked stream", "脱敏流式"),
                            Sending => kui::tr(ui, "Masked payload", "脱敏载荷"),
                            _ => kui::tr(ui, "Local guard", "本地防护"),
                        },
                        match s.reply.phase {
                            Complete => kui::ProTone.Green,
                            Streaming => kui::ProTone.Blue,
                            Sending => kui::ProTone.Blue,
                            _ => kui::ProTone.Neutral,
                        },
                    )
                )
        )
        .child(
            kui_ui::div(ui)
                .text_size(13.0)
                .line_height(21.0)
                .text_color(if s.reply.phase == PiiReplyPhase.Failed { p.danger } else { p.ink })
                .child(kui_ui::text_el(ui, reply_body_str))
        );

    // Footer actions
    var actions = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(8.0);
    if s.status != PiiStatus.Idle {
        actions = actions.child(
            ui_btn(ui, reset_id, kui::tr(ui, "Reset", "重置"), kui::ProBtnStyle.Ghost, 32.0)
        );
    }
    actions = actions.child(
        ui_btn(
            ui,
            action_id,
            act_lbl,
            if is_busy { kui::ProBtnStyle.Secondary } else { kui::ProBtnStyle.Primary },
            32.0,
        )
    );

    let footer = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "pii-status"))
        .role(kgpui::Role.Status)
        .min_h(36.0)
        .pt(12.0)
        .border_t_1()
        .border_color(p.line)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(12.0)
        .child(
            kui_ui::div(ui)
                .text_size(13.0)
                .text_color(if s.status == PiiStatus.Failed || s.reply.phase == PiiReplyPhase.Failed { p.danger } else { p.secondary })
                .child(kui_ui::text_el(ui, status_str))
        )
        .child(actions);

    // Assemble main card
    var card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "pii-redaction"))
        .role(kgpui::Role.Group)
        .w_full()
        .max_w(600.0)
        .rounded(rad)
        .border(1.0)
        .border_color(p.line)
        .bg(p.panel)
        .p(16.0)
        .flex_col()
        .gap(14.0)
        .child(message_section)
        .child(kind_grid);

    if s.scan_error {
        card = card.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "pii-error"))
                .role(kgpui::Role.Alert)
                .text_size(13.0)
                .text_color(p.danger)
                .child(kui_ui::text_el(
                    ui,
                    kui::tr(ui, "Sample scan failed. Try again.", "样例识别失败，请重试。")
                ))
        );
    }

    if is_ready {
        let copy_lbl = if s.copied {
            kui::tr(ui, "Copied", "已复制")
        } else {
            kui::tr(ui, "Copy masked text", "复制脱敏文本")
        };
        card = card.child(
            kui_ui::div(ui)
                .flex_row()
                .flex_wrap()
                .items_center()
                .justify_between()
                .gap(8.0)
                .child(
                    kui_ui::div(ui)
                        .id_u64(review_id)
                        .role(kgpui::Role.CheckBox)
                        .h(34.0)
                        .px_pad(8.0)
                        .rounded(rad)
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .cursor_pointer()
                        .child(
                            kui_ui::div(ui)
                                .size(16.0)
                                .flex_none()
                                .rounded(4.0)
                                .border(1.0)
                                .border_color(if s.reviewed { p.bright } else { p.faint })
                                .bg(if s.reviewed { p.bright } else { p.panel })
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(
                                    kui_ui::div(ui)
                                        .text_size(11.0)
                                        .font_bold()
                                        .text_color(p.inverse)
                                        .child(kui_ui::text_el(ui, if s.reviewed { "✓" } else { "" }))
                                )
                        )
                        .child(
                            kui_ui::div(ui)
                                .text_size(13.0)
                                .text_color(p.ink)
                                .whitespace_nowrap()
                                .child(kui_ui::text_el(
                                    ui,
                                    if s.reviewed {
                                        kui::tr(ui, "Reviewed", "已核对")
                                    } else {
                                        kui::tr(ui, "I reviewed these ranges", "我已核对脱敏范围")
                                    }
                                ))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .opacity(if s.reviewed { 1.0 } else { 0.45 })
                        .child(ui_btn(ui, copy_id, copy_lbl, kui::ProBtnStyle.Secondary, 32.0))
                )
        );
    }

    card = card
        .child(pipeline_bar)
        .child(reply_box)
        .child(footer);

    let fail_lbl = if s.fail_next {
        kui::tr(ui, "Next sample request will fail", "下次样例请求将失败")
    } else {
        kui::tr(ui, "Simulate a failed request", "模拟一次请求失败")
    };

    kui_ui::div(ui)
        .w_full()
        .max_w(600.0)
        .flex_col()
        .gap(10.0)
        .child(card)
        .child(
            kui_ui::div(ui)
                .id_u64(fail_id)
                .role(kgpui::Role.Button)
                .cursor_pointer()
                .text_size(12.0)
                .text_color(if s.fail_next { p.danger } else { p.secondary })
                .child(kui_ui::text_el(ui, fail_lbl))
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("pii-redaction-demo");
    let aux = kui_ui::eid_child(sid, "aux");
    var pii = new("pii-redaction-demo");

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = 2; // Ready
            st.bool_val = true; // reviewed
            st.clock.start_secs = -1.0; // scan_start
            st.clock2.start_secs = -1.0; // reply.started_at
            st.primary_slide = kui_ui::slide_new(0.0);
            st.float_val2 = 3.0; // reply.phase = Complete
        } else {
            pii.status = status_from_i64(st.int_val);
            pii.reviewed = st.bool_val;
            pii.scan_start = st.clock.start_secs;
            pii.reply.started_at = st.clock2.start_secs;
            pii.original_thumb = st.primary_slide;
            pii.reply.phase = reply_phase_from_i64(st.float_val2 as i64);
        }
    }
    {
        let st2 .= ui.state_of(aux);
        if !st2.initialized {
            st2.initialized = true;
            st2.int_val = 15; // mask_flags (all 4 masked)
            st2.bool_val = false; // show_original
            st2.float_val = 0.0; // flags: bit0=copied, bit1=fail_next, bit2=scan_error
        } else {
            pii.mask_flags = st2.int_val;
            pii.show_original = st2.bool_val;
            let f = st2.float_val as i64;
            pii.copied = (f & 1) != 0;
            pii.fail_next = (f & 2) != 0;
            pii.scan_error = (f & 4) != 0;
        }
    }

    let out = render(pii, ui);

    {
        let st .= ui.state_of(sid);
        st.int_val = status_to_i64(pii.status);
        st.bool_val = pii.reviewed;
        st.clock.start_secs = pii.scan_start;
        st.clock2.start_secs = pii.reply.started_at;
        st.primary_slide = pii.original_thumb;
        st.float_val2 = reply_phase_to_i64(pii.reply.phase);
    }
    {
        let st2 .= ui.state_of(aux);
        st2.int_val = pii.mask_flags;
        st2.bool_val = pii.show_original;
        var f: i64 = 0;
        if pii.copied { f = f | 1; }
        if pii.fail_next { f = f | 2; }
        if pii.scan_error { f = f | 4; }
        st2.float_val = f;
    }

    out
}
