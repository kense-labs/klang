// ApprovalCard — Agent tool-call approval card with risk badge, pausing countdown ring, and resolved morph.
// Exact source-to-source pure-K port of KUI registry/src/components/approval_card.rs.

namespace kui_approval_card;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import components.pro_chrome;

let SPARK_BOT_SVG: const u8[:] = "<path d=\"M12 3.5 13.9 9l5.6 1.9-5.6 1.9L12 18.5l-1.9-5.7-5.6-1.9L10.1 9 12 3.5Z\" fill=\"currentColor\"/>";
let MAIL_STROKE_SVG: const u8[:] = "<path d=\"M4 6.5h16v11H4z\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/><path d=\"m4.5 7 7.5 6 7.5-6\" stroke=\"currentColor\" stroke-width=\"1.7\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let RESOLVED_CROSS_SVG: const u8[:] = "<path d=\"M4.8 4.8 11.2 11.2M11.2 4.8 4.8 11.2\" stroke=\"currentColor\" stroke-width=\"1.8\" stroke-linecap=\"round\"/>";

enum ApprovalRisk {
    Low,
    Medium,
    High,
}

enum ApprovalStatus {
    Pending,
    Approved,
    Denied,
}

enum ApprovalDenyReason {
    None,
    User,
    Timeout,
}

enum ApprovalActionsPlacement {
    Tray,
    Card,
}

enum ApprovalCardEvent {
    Approved,
    Denied,
    Expired,
    AlwaysAllowChanged,
    EditToggled,
    Reset,
}

struct ApprovalDetail {
    label: const u8[:] = "",
    value: const u8[:] = "",
}

struct CountdownRing {
    remaining_ratio: f32 = 0.84,
    side: f32 = 13.5,
    stroke: f32 = 1.75,
    fg: kgpui::Hsla = kgpui::Hsla { .. },
    track: kgpui::Hsla = kgpui::Hsla { .. },
}

struct ApcTactileBtn {
    eid: u64 = 0,
    aria: const u8[:] = "",
    height: f32 = 32.0,
    pad_l: f32 = 11.0,
    pad_r: f32 = 11.0,
    radius: f32 = 9.0,
    rest_bg: kgpui::Hsla = kgpui::Hsla { .. },
    hover_bg: kgpui::Hsla = kgpui::Hsla { .. },
    rest_fg: kgpui::Hsla = kgpui::Hsla { .. },
    border: kgpui::Hsla = kgpui::Hsla { .. },
}

root struct ApprovalCard {
    id_str: const u8[:] = "approval-card",
    prompt: const u8[:] = "I drafted the October newsletter. Ready to send?",
    tray_label: const u8[:] = "",
    title: const u8[:] = "Send campaign email",
    description: const u8[:] = "October product update · Newsletter",
    risk: ApprovalRisk = ApprovalRisk.Medium,
    recipients: const u8[:][>..] = [],
    extra_recipients: i64 = 38,
    details: ApprovalDetail[>..] = [],
    allow_always: bool = true,
    always_checked: bool = false,
    shortcuts: bool = true,
    placement: ApprovalActionsPlacement = ApprovalActionsPlacement.Tray,
    status: ApprovalStatus = ApprovalStatus.Pending,
    deny_reason: ApprovalDenyReason = ApprovalDenyReason.None,
    expires_in: i64 = 45,
    accumulated_secs: f32 = 7.0,
    loading: bool = false,
    empty: bool = false,
    toast_kind: i64 = 0, // 0=none, 1=approved, 2=approved_always
    toast_started: f32 = -10.0,
}

fn risk_full_label(ui: const kui_ui::Ui&, r: ApprovalRisk) -> const u8[:] {
    match r {
        Low => kui::tr(ui, "Low risk", "低风险"),
        Medium => kui::tr(ui, "Medium risk", "中风险"),
        High => kui::tr(ui, "High risk", "高风险"),
    }
}

fn risk_short_label(ui: const kui_ui::Ui&, r: ApprovalRisk) -> const u8[:] {
    match r {
        Low => kui::tr(ui, "Low", "低风险"),
        Medium => kui::tr(ui, "Medium", "中风险"),
        High => kui::tr(ui, "High", "高风险"),
    }
}

fn format_mm_ss(total_secs: i64) -> u8[..16] {
    let mins = total_secs / 60;
    let secs = total_secs % 60;
    var out: u8[..16] = [];
    out.append(str(mins, ":", if secs < 10 { "0" } else { "" }, secs));
    out
}

fn render_countdown_ring(ui: kui_ui::Ui&, ring: CountdownRing) -> kui_ui::El {
    let ratio = kui_ui::clamp01(ring.remaining_ratio);
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let cx = ring.side * 0.5;
    let cy = ring.side * 0.5;
    let r = max(2.0, (ring.side - ring.stroke) * 0.5);
    pb.add_circle(cx, cy, r, 28);
    pb.stroke_into(dl, ring.stroke, ring.track, true);
    if ratio > 0.005 {
        pb.reset();
        let a0 = -(PI as f32) * 0.5;
        pb.add_arc(cx, cy, r, a0, a0 + ratio * TAU, 28);
        pb.stroke_into(dl, ring.stroke, ring.fg, true);
    }
    kui_ui::canvas_el(ui, ring.side, ring.side, dl.vertices)
}

fn render_tactile_btn(ui: kui_ui::Ui&, cfg: ApcTactileBtn, inner: kui_ui::El) -> kui_ui::El {
    let p = kui::pro_palette();
    var btn = kui_ui::div(ui)
        .id_u64(cfg.eid)
        .role(kgpui::Role.Button)
        .aria_label(cfg.aria)
        .tab_index(0)
        .h(cfg.height)
        .pl(cfg.pad_l)
        .pr(cfg.pad_r)
        .rounded(cfg.radius)
        .bg(cfg.rest_bg)
        .hover_bg(cfg.hover_bg)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(inner);
    if cfg.border.a > 0.001 {
        btn = btn.border_1().border_color(cfg.border);
    }
    btn
}

fn populate_default_card(c: ApprovalCard&, id: const u8[:], ui: const kui_ui::Ui&) {
    c.id_str = id;
    c.prompt = kui::tr(ui, "I drafted the October newsletter. Ready to send?", "我已经起草好十月产品通讯，现在可以发送吗？");
    c.title = kui::tr(ui, "Send campaign email", "发送营销活动邮件");
    c.description = kui::tr(ui, "October product update · Newsletter", "十月产品更新 · 订阅通讯");
    c.risk = ApprovalRisk.Medium;
    c.extra_recipients = 38;
    c.recipients.push("Mia");
    c.recipients.push("Jonas");
    c.recipients.push("Sara");
    c.recipients.push("Alex");
    c.details.push(ApprovalDetail {
        label: kui::tr(ui, "Subject", "主题"),
        value: kui::tr(ui, "What's new in October", "十月功能更新速览"),
    });
    c.details.push(ApprovalDetail {
        label: kui::tr(ui, "Send", "发送时间"),
        value: kui::tr(ui, "Today, 9:00 AM", "今天 09:00"),
    });
}

fn render(card: ApprovalCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(card.id_str);
    let eid_tray = kui_ui::eid_index(base, 9);
    let eid_chk = kui_ui::eid_index(base, 10);
    let eid_deny = kui_ui::eid_index(base, 11);
    let eid_ok = kui_ui::eid_index(base, 12);
    let eid_reset = kui_ui::eid_index(base, 13);
    let eid_fold_slide = kui_ui::eid_index(base, 14);

    let now_s = (kui_ui::now_secs() - floor(kui_ui::now_secs() / 3600.0) * 3600.0) as f32;

    if card.status == ApprovalStatus.Pending {
        if ui.was_clicked(eid_chk) {
            card.always_checked = !card.always_checked;
        }
        if ui.was_clicked(eid_deny) || ui.key_pressed_named("Escape") {
            card.status = ApprovalStatus.Denied;
            card.deny_reason = ApprovalDenyReason.User;
        }
        if ui.was_clicked(eid_ok) || ui.key_pressed_named("Enter") {
            card.status = ApprovalStatus.Approved;
            card.deny_reason = ApprovalDenyReason.None;
            card.toast_kind = if card.always_checked { 2 } else { 1 };
            card.toast_started = now_s;
        }
    } else if ui.was_clicked(eid_reset) {
        card.status = ApprovalStatus.Pending;
        card.deny_reason = ApprovalDenyReason.None;
        card.accumulated_secs = 7.0;
        card.toast_kind = 0;
    }

    // Smooth morph slide between pending (0.0) and resolved (1.0)
    let is_pending = card.status == ApprovalStatus.Pending;
    let morph_target: f32 = if is_pending { 0.0 } else { 1.0 };
    var morph_t: f32 = morph_target;
    var morph_anim = false;
    {
        let ms .= ui.state_of(eid_fold_slide);
        if !ms.initialized {
            ms.initialized = true;
            ms.primary_slide.reset(morph_target);
        } else {
            ms.primary_slide.duration(morph_target, 0.26, rm);
        }
        let mv, ma = ms.primary_slide.value(rm);
        morph_t = kui_ui::clamp01(mv);
        morph_anim = ma;
    }
    if morph_anim { ui.request_animation_frame(); }

    let paused = ui.is_hovered(eid_tray) || ui.is_hovered(eid_ok) || ui.is_hovered(eid_deny);
    var rem_ratio: f32 = 0.84;
    var rem_secs: i64 = 38;
    if is_pending && card.expires_in > 0 {
        let exp_f: f32 = card.expires_in;
        if !rm && !paused {
            let phase = (now_s - floor(now_s / exp_f) * exp_f) / exp_f;
            rem_ratio = max(0.08, 0.92 - phase * 0.82);
            rem_secs = max(1, (exp_f * rem_ratio) as i64);
            ui.request_animation_frame();
        } else {
            rem_ratio = clamp(1.0 - card.accumulated_secs / exp_f, 0.08, 1.0);
            rem_secs = max(1, (exp_f * rem_ratio) as i64);
        }
    }

    let tray_bg = if p.dark { kui_ui::rgb(0x121215) } else { kui_ui::rgb(0xf0f0f2) };
    let card_bg = if p.dark { kui_ui::rgb(0x19191c) } else { kui_ui::rgb(0xffffff) };
    let icon_tile_bg = if p.dark { kui_ui::rgb(0x202024) } else { kui_ui::rgb(0xfafafa) };
    let quiet_hover = if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xe4e4e7) };
    let bot_bg = if p.dark { kui_ui::rgb(0xededef) } else { kui_ui::rgb(0x171717) };
    let bot_fg = if p.dark { kui_ui::rgb(0x18181b) } else { kui_ui::rgb(0xffffff) };
    let bubble_bg = if p.dark { kui_ui::rgb(0x232327) } else { kui_ui::rgb(0xf1f1f3) };
    let kbd_quiet_bg = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.08) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.055) };

    let card_w: f32 = clamp(ui.viewport_w - 48.0, 340.0, 432.0);
    let ultra_narrow = card_w < 360.0;

    // Leading chat prompt bubble
    let prompt_el = kui_ui::div(ui).w(card_w).flex_row().items_center().gap(9.0)
        .child(
            kui_ui::div(ui).size(24.0).rounded_full().bg(bot_bg).flex_none()
                .flex_row().items_center().justify_center()
                .child(kui_ui::svg_el(ui, SPARK_BOT_SVG, 12.5, 24.0, bot_fg))
        )
        .child(
            kui_ui::div(ui).px_pad(13.0).py_pad(6.5).rounded(16.0).bg(bubble_bg).border_1().border_color(p.line_soft)
                .child(kui_ui::text_el(ui, card.prompt).text_size(12.5).text_color(p.ink))
        );

    // Risk badge
    let r_bg = match card.risk {
        Low => if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.07) } else { kui_ui::rgb(0xf2f2f3) },
        Medium => if p.dark { kgpui::hsla(46.0 / 360.0, 0.75, 0.60, 0.14) } else { kui_ui::rgb(0xfbf5e2) },
        High => if p.dark { kgpui::hsla(4.0 / 360.0, 1.0, 0.69, 0.14) } else { kui_ui::rgb(0xfdedeb) },
    };
    let r_fg = match card.risk {
        Low => if p.dark { kui_ui::rgb(0xa1a1a6) } else { kui_ui::rgb(0x6b6b70) },
        Medium => if p.dark { kui_ui::rgb(0xe6c24d) } else { kui_ui::rgb(0x8f6c00) },
        High => if p.dark { kui_ui::rgb(0xff8a7a) } else { kui_ui::rgb(0xc4320a) },
    };
    let r_lbl = if ultra_narrow { risk_short_label(ui, card.risk) } else { risk_full_label(ui, card.risk) };
    let risk_pill = kui_ui::div(ui).h(22.0).px_pad(7.5).mt(1.0).flex_none().rounded(6.0).bg(r_bg)
        .flex_row().items_center().justify_center()
        .child(kui_ui::text_el(ui, r_lbl).text_size(11.5).font_medium().text_color(r_fg).whitespace_nowrap());

    // Overlapping recipients avatar strip
    var avatars = kui_ui::div(ui).flex_row().items_center().flex_none();
    for ri in 0..card.recipients.len {
        var wrap = kui_ui::div(ui).rounded_full().p(1.5).bg(card_bg)
            .child(kui::pro_person_avatar(ui, card.recipients[ri], 22.0));
        if ri > 0 { wrap = wrap.ml(-6.0); }
        avatars = avatars.child(wrap);
    }
    let more_txt = if ui.chinese {
        str("+", card.extra_recipients, " 人")
    } else {
        str("+", card.extra_recipients, " more")
    };
    let recipients_row = kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0).min_w(0.0)
        .child(avatars)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(6.0).overflow_hidden()
                .child(kui_ui::text_el(ui, "Mia, Jonas, Sara, Alex").text_size(12.5).text_color(p.ink).truncate())
                .child(kui_ui::text_el(ui, more_txt).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap())
        );

    var details_col = kui_ui::div(ui).w_full().flex_col().gap(5.5);
    for d in card.details {
        details_col = details_col.child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(14.0)
                .child(kui_ui::div(ui).w(60.0).flex_none().child(kui_ui::text_el(ui, d.label).text_size(12.0).text_color(p.muted).truncate()))
                .child(kui_ui::text_el(ui, d.value).flex_1().min_w(0.0).text_size(12.5).font_medium().text_color(p.ink).truncate())
        );
    }

    let inner_card = kui_ui::div(ui).w_full().p(15.0).rounded(14.0).bg(card_bg).border_1().border_color(p.line).shadow_sm()
        .flex_col()
        .child(
            kui_ui::div(ui).w_full().flex_row().items_start().gap(11.0)
                .child(
                    kui_ui::div(ui).size(32.0).flex_none().rounded(8.0).bg(icon_tile_bg).border_1().border_color(p.line)
                        .flex_row().items_center().justify_center()
                        .child(kui_ui::svg_el(ui, MAIL_STROKE_SVG, 15.5, 24.0, p.ink))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.5)
                        .child(kui_ui::text_el(ui, card.title).text_size(13.5).font_semibold().text_color(p.strong).truncate())
                        .child(kui_ui::text_el(ui, card.description).text_size(12.0).text_color(p.muted).truncate())
                )
                .child(risk_pill)
        )
        .child(
            kui_ui::div(ui).w_full().mt(13.0).pt(13.0).border_t_1().border_color(p.line).flex_col().gap(10.0)
                .child(recipients_row)
                .child(details_col)
        );

    var outer_shell = kui_ui::div(ui).id_u64(eid_tray).w(card_w).p(4.0).rounded(18.0).bg(tray_bg).border_1().border_color(p.line_soft)
        .flex_col();

    if is_pending {
        var chk_box = kui_ui::div(ui).size(15.0).rounded(4.0).flex_none()
            .bg(if card.always_checked { p.primary } else { card_bg })
            .border_1().border_color(if card.always_checked { p.primary } else { p.line_strong })
            .flex_row().items_center().justify_center();
        if card.always_checked {
            chk_box = chk_box.child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.on_primary));
        }
        let always_lbl = kui::tr(ui, "Always allow this action", "始终允许执行此操作");
        let chk_el = kui_ui::div(ui).id_u64(eid_chk).role(kgpui::Role.CheckBox).aria_label(always_lbl).tab_index(0)
            .checked(card.always_checked).flex_row().items_center().gap(7.0).cursor_pointer().focus_ring(p.focus)
            .child(chk_box)
            .child(kui_ui::text_el(ui, always_lbl).text_size(12.0).text_color(p.muted).whitespace_nowrap());

        let deny_lbl = kui::tr(ui, "Deny", "拒绝");
        let deny_inner = kui_ui::div(ui).flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui, deny_lbl).text_size(12.5).font_medium().text_color(p.text).whitespace_nowrap())
            .child(
                kui_ui::div(ui).h(19.0).px_pad(5.0).rounded(5.0).bg(kbd_quiet_bg)
                    .flex_row().items_center().justify_center()
                    .child(kui_ui::text_el(ui, "Esc").text_size(10.0).font_mono().text_color(p.muted).whitespace_nowrap())
            );
        let deny_btn = render_tactile_btn(ui, ApcTactileBtn {
            eid: eid_deny, aria: deny_lbl, height: 32.0, pad_l: 11.0, pad_r: 7.5, radius: 9.0,
            rest_bg: kgpui::transparent_black(), hover_bg: quiet_hover, rest_fg: p.text,
            border: kgpui::transparent_black(),
        }, deny_inner);

        let approve_lbl = kui::tr(ui, "Approve", "批准");
        let ring_fg = if rem_secs <= 10 { p.amber } else { p.on_primary.opacity(0.90) };
        let approve_inner = kui_ui::div(ui).flex_row().items_center().gap(7.0)
            .child(kui_ui::text_el(ui, approve_lbl).text_size(12.5).font_semibold().text_color(p.on_primary).whitespace_nowrap())
            .child(render_countdown_ring(ui, CountdownRing {
                remaining_ratio: rem_ratio, side: 13.5, stroke: 1.75,
                fg: ring_fg, track: p.on_primary.opacity(0.24),
            }));
        let approve_btn = render_tactile_btn(ui, ApcTactileBtn {
            eid: eid_ok, aria: approve_lbl, height: 32.0, pad_l: 13.0, pad_r: 10.5, radius: 9.0,
            rest_bg: p.primary, hover_bg: kui::pro_mix_color(p.primary, p.on_primary, 0.12),
            rest_fg: p.on_primary, border: kgpui::transparent_black(),
        }, approve_inner);

        let tray_footer = kui_ui::div(ui).w_full().min_h(42.0).pl(10.0).pr(2.0).pt(6.0).pb(2.0)
            .flex_row().items_center().justify_between().gap(8.0)
            .child(chk_el)
            .child(kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none().child(deny_btn).child(approve_btn));

        outer_shell = outer_shell.child(inner_card).child(tray_footer);
    } else {
        // Resolved compact row morph matching upstream approval_card.rs lines 1555-1660
        let is_approved = card.status == ApprovalStatus.Approved;
        let is_timeout = card.deny_reason == ApprovalDenyReason.Timeout;
        let mark_bg = if is_approved { p.green_soft } else if is_timeout { p.amber_soft } else { p.chip };
        let mark_fg = if is_approved { p.green_ink } else if is_timeout { p.amber_ink } else { p.muted };
        let status_word = if is_approved {
            if card.always_checked {
                kui::tr(ui, "Approved · Always", "已批准 · 始终允许")
            } else {
                kui::tr(ui, "Approved", "已批准")
            }
        } else if is_timeout {
            kui::tr(ui, "Expired", "已超时")
        } else {
            kui::tr(ui, "Denied", "已拒绝")
        };
        let mark_el = kui_ui::div(ui).size(22.0).flex_none().rounded_full().bg(mark_bg).opacity(0.45 + 0.55 * morph_t)
            .flex_row().items_center().justify_center()
            .child(if is_approved {
                kui::pro_icon(ui, kui::ProIcon.Check, 12.5, mark_fg)
            } else if is_timeout {
                kui::pro_icon(ui, kui::ProIcon.Clock, 12.5, mark_fg)
            } else {
                kui_ui::svg_el(ui, RESOLVED_CROSS_SVG, 12.0, 16.0, mark_fg)
            });

        let undo_lbl = kui::tr(ui, "Undo", "撤销");
        let undo_inner = kui_ui::div(ui).flex_row().items_center().gap(4.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.0, p.muted))
            .child(kui_ui::text_el(ui, undo_lbl).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap());
        let undo_btn = render_tactile_btn(ui, ApcTactileBtn {
            eid: eid_reset, aria: undo_lbl, height: 26.0, pad_l: 8.0, pad_r: 8.0, radius: 6.0,
            rest_bg: kgpui::transparent_black(), hover_bg: quiet_hover, rest_fg: p.text,
            border: kgpui::transparent_black(),
        }, undo_inner);

        let resolved_row = kui_ui::div(ui).w_full().min_h(48.0).px_pad(14.0).py_pad(10.0)
            .flex_row().items_center().gap(10.0)
            .child(mark_el)
            .child(kui_ui::text_el(ui, card.title).flex_1().min_w(0.0).text_size(13.0).font_medium().text_color(p.ink).truncate())
            .child(kui_ui::text_el(ui, status_word).flex_none().text_size(12.0).text_color(p.muted).whitespace_nowrap())
            .child(undo_btn);
        outer_shell = outer_shell.child(resolved_row);
    }

    var root_el = kui_ui::div(ui).w_full().h_full().bg(p.page).relative().p(20.0)
        .flex_col().items_center().justify_center().gap(11.0)
        .child(prompt_el)
        .child(outer_shell);

    if card.toast_kind != 0 && (now_s - card.toast_started) >= 0.0 && (now_s - card.toast_started) < 3.5 {
        let t_msg = if card.toast_kind == 2 {
            kui::tr(ui, "Approved & always allowed", "已批准并设为始终允许")
        } else {
            kui::tr(ui, "Approved campaign email", "已批准发送邮件")
        };
        root_el = root_el.child(
            kui_ui::div(ui).absolute().bottom(14.0).right(18.0).z_index(20)
                .child(kui::pro_toast_banner(ui, t_msg, p.green))
        );
    }

    root_el
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("approval-card-demo-store");
    let s0_id = kui_ui::eid_index(st_base, 0);
    let s1_id = kui_ui::eid_index(st_base, 1);

    var aa = false;
    var dec: i64 = 0;
    var tk: i64 = 0;
    var ts: f32 = -10.0;
    {
        let s0 .= ui.state_of(s0_id);
        aa = s0.bool_val;
        dec = s0.int_val;
    }
    {
        let s1 .= ui.state_of(s1_id);
        tk = s1.int_val;
        ts = s1.float_val;
    }

    var card = ApprovalCard { .. };
    populate_default_card(card, "approval-card-demo", ui);
    card.always_checked = aa;
    card.status = if dec == 1 { ApprovalStatus.Approved } else if dec == 2 { ApprovalStatus.Denied } else { ApprovalStatus.Pending };
    card.deny_reason = if dec == 2 { ApprovalDenyReason.User } else { ApprovalDenyReason.None };
    card.toast_kind = tk;
    card.toast_started = ts;

    let el = render(card, ui);

    {
        let s0 .= ui.state_of(s0_id);
        s0.bool_val = card.always_checked;
        s0.int_val = match card.status { Pending => 0, Approved => 1, Denied => 2 };
    }
    {
        let s1 .= ui.state_of(s1_id);
        s1.int_val = card.toast_kind;
        s1.float_val = card.toast_started;
    }
    el
}
