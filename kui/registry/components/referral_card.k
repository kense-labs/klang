// ReferralCard — Referral program with copyable link, vector X/LinkedIn/Email share buttons, email chip composer, rolling funnel metrics, milestone segments, and live funnel list.
// Source-to-source pure-K port of KUI `registry/src/components/referral_card.rs` & `extra_story/referral_card.rs`.

namespace kui_referral_card;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.editor;
import primitives.clipboard;

enum ReferralStage {
    Invited,
    SignedUp,
    Earned,
}

struct Referral {
    id: u8[..24] = [],
    name_en: u8[..32] = [],
    name_zh: u8[..32] = [],
    has_name: bool = false,
    email: u8[..64] = [],
    stage: ReferralStage = ReferralStage.Invited,
    date_en: u8[..16] = [],
    date_zh: u8[..16] = [],
    has_accent: bool = false,
    accent_a: u32 = 0,
    accent_b: u32 = 0,
}

struct ReferralMilestone {
    goal: i64 = 5,
    reward_en: u8[..32] = [],
    reward_zh: u8[..32] = [],
    detail_en: u8[..48] = [],
    detail_zh: u8[..48] = [],
}

struct ReferralCardOptions {
    link: u8[..64] = [],
    reward: i64 = 20,
    currency: u8[..8] = [],
    milestone: ReferralMilestone = ReferralMilestone {},
    max_invites: i64 = 10,
}

enum ReferralShareChannel {
    X,
    LinkedIn,
    Email,
}

enum CopyState {
    Ready,
    Copied,
    Failed,
}

struct EmailChip {
    addr: u8[..64] = [],
}

root struct ReferralCard {
    initialized: bool = false,
    options: ReferralCardOptions = ReferralCardOptions {},
    data: Referral[>..] = [],
    editor: kui::Editor = kui::Editor { id: 0, .. },
    chips: EmailChip[..10] = [],
    draft_error_en: u8[..96] = [],
    draft_error_zh: u8[..96] = [],
    has_draft_error: bool = false,
    hint_en: u8[..96] = [],
    hint_zh: u8[..96] = [],
    has_hint: bool = false,
    hint_until: f64 = 0.0,
    copy: CopyState = CopyState.Ready,
    copy_until: f64 = 0.0,
    pending_send: bool = false,
    send_started_at: f64 = 0.0,
    next_id: i64 = 1,
    progress: kui_ui::Slide = kui_ui::Slide {},
    success: kui_ui::Slide = kui_ui::Slide {},
    scenario_started_at: f64 = 0.0,
    scenario_step: i64 = 0,
}

fn set_u8_8(dst: u8[..8]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 8) { dst.push(s[i]); } }
fn set_u8_16(dst: u8[..16]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 16) { dst.push(s[i]); } }
fn set_u8_24(dst: u8[..24]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 24) { dst.push(s[i]); } }
fn set_u8_32(dst: u8[..32]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 32) { dst.push(s[i]); } }
fn set_u8_48(dst: u8[..48]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 48) { dst.push(s[i]); } }
fn set_u8_64(dst: u8[..64]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 64) { dst.push(s[i]); } }
fn set_u8_96(dst: u8[..96]&, s: const u8[:]) { dst.resize(0); for i in 0..min(s.len, 96) { dst.push(s[i]); } }

fn make_ref(
    id: const u8[:], n_en: const u8[:], n_zh: const u8[:], email: const u8[:],
    d_en: const u8[:], d_zh: const u8[:], stage: ReferralStage,
    has_acc: bool, ca: u32, cb: u32,
) -> Referral {
    var r = Referral { has_name: n_en.len > 0, stage: stage, has_accent: has_acc, accent_a: ca, accent_b: cb };
    set_u8_24(r.id, id);
    set_u8_32(r.name_en, n_en);
    set_u8_32(r.name_zh, n_zh);
    set_u8_64(r.email, email);
    set_u8_16(r.date_en, d_en);
    set_u8_16(r.date_zh, d_zh);
    r
}

fn count_paid(st: const ReferralCard&) -> i64 {
    var c: i64 = 0;
    for i in 0..st.data.len { if st.data[i].stage == ReferralStage.Earned { c += 1; } }
    c
}

fn count_signed_up(st: const ReferralCard&) -> i64 {
    var c: i64 = 0;
    for i in 0..st.data.len {
        if st.data[i].stage == ReferralStage.SignedUp || st.data[i].stage == ReferralStage.Earned { c += 1; }
    }
    c
}

fn reset_sample(st: ReferralCard&, now: f64) {
    st.initialized = true;
    var ms = ReferralMilestone { goal: 5 };
    set_u8_32(ms.reward_en, "3 months free"); set_u8_32(ms.reward_zh, "三个月免费使用");
    set_u8_48(ms.detail_en, "Applied to your next invoice"); set_u8_48(ms.detail_zh, "在下一张账单抵扣");
    var opt = ReferralCardOptions { reward: 20, milestone: ms, max_invites: 10 };
    set_u8_64(opt.link, "https://example.com/r/kense20");
    set_u8_8(opt.currency, "USD");
    st.options = opt;

    st.data.resize(0);
    st.data.push(make_ref("riley", "Riley Morgan", "莱利·摩根", "riley@example.com", "Oct 26", "10月26日", ReferralStage.Invited, true, 0x58e7a4, 0xf666a5));
    st.data.push(make_ref("avery", "Avery Tran", "艾弗里·陈", "avery@example.com", "Oct 23", "10月23日", ReferralStage.SignedUp, true, 0xadf45e, 0x7569d6));
    st.data.push(make_ref("morgan", "Morgan Lee", "摩根·李", "morgan@example.com", "Oct 21", "10月21日", ReferralStage.Invited, false, 0, 0));
    st.data.push(make_ref("noah", "Noah Kim", "诺亚·金", "noah@example.com", "Oct 17", "10月17日", ReferralStage.Earned, true, 0x98dad0, 0x48d8da));
    st.data.push(make_ref("jules", "Jules Chen", "朱尔斯·陈", "jules@example.com", "Oct 12", "10月12日", ReferralStage.Earned, true, 0x98e4ab, 0xe781db));
    st.data.push(make_ref("remy", "Remy Park", "雷米·朴", "remy@example.com", "Oct 6", "10月6日", ReferralStage.Earned, true, 0x83a8e5, 0xf1a374));

    st.editor = kui::editor_new("referral-email-editor", kui::InputMode.Single, "Invite by email");
    st.chips.resize(0);
    st.has_draft_error = false;
    st.has_hint = false;
    st.copy = CopyState.Ready;
    st.pending_send = false;
    let earned = count_paid(st);
    st.progress.reset(earned);
    st.success.reset(if earned >= st.options.milestone.goal { 1.0 } else { 0.0 });
    st.scenario_started_at = now;
    st.scenario_step = 0;
}

fn valid_email(s: const u8[:]) -> bool {
    var at_pos: i64 = -1;
    var dot_after = false;
    for i in 0..s.len {
        let c = s[i];
        if c == '@' {
            if at_pos >= 0 { return false; }
            at_pos = i;
        } else if c == ' ' {
            return false;
        } else if at_pos >= 0 && c == '.' && i > at_pos + 1 && i < s.len - 1 {
            dot_after = true;
        }
    }
    at_pos > 0 && dot_after
}

fn commit_draft(st: ReferralCard&) -> bool {
    let raw = kui::text_value(st.editor);
    var start: i64 = 0;
    var end: i64 = raw.len;
    while start < end && (raw[start] == ' ' || raw[start] == ',' || raw[start] == ';') { start += 1; }
    while end > start && (raw[end - 1] == ' ' || raw[end - 1] == ',' || raw[end - 1] == ';') { end -= 1; }
    if end <= start { return true; }
    let addr = raw[start..end];
    if !valid_email(addr) {
        set_u8_96(st.draft_error_en, str(addr, " is not a full email address"));
        set_u8_96(st.draft_error_zh, str(addr, " 不是完整的邮箱地址"));
        st.has_draft_error = true;
        return false;
    }
    if st.chips.len < st.options.max_invites {
        var dup = false;
        for ci in 0..st.chips.len { if st.chips[ci].addr == addr { dup = true; } }
        if !dup {
            var ch = EmailChip {};
            set_u8_64(ch.addr, addr);
            st.chips.push(ch);
        }
    }
    st.has_draft_error = false;
    kui::set_text(st.editor, "");
    true
}

fn paint_x_icon(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(3.0, 2.0));
    pb.line_to(kui_ui::point(12.0, 14.0));
    pb.line_to(kui_ui::point(15.0, 14.0));
    pb.line_to(kui_ui::point(6.0, 2.0));
    pb.close();
    pb.stroke_into(dl, 1.25, ink, true);
    pb.reset();
    pb.move_to(kui_ui::point(14.0, 2.0));
    pb.line_to(kui_ui::point(9.5, 7.0));
    pb.stroke_into(dl, 1.25, ink, true);
    pb.reset();
    pb.move_to(kui_ui::point(7.1, 9.5));
    pb.line_to(kui_ui::point(2.5, 14.0));
    pb.stroke_into(dl, 1.25, ink, true);
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn paint_envelope(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    pb.move_to(kui_ui::point(1.5, 3.0));
    pb.line_to(kui_ui::point(14.5, 3.0));
    pb.line_to(kui_ui::point(14.5, 13.0));
    pb.line_to(kui_ui::point(1.5, 13.0));
    pb.close();
    pb.stroke_into(dl, 1.2, ink, true);
    pb.reset();
    pb.move_to(kui_ui::point(2.0, 4.0));
    pb.line_to(kui_ui::point(8.0, 8.7));
    pb.line_to(kui_ui::point(14.0, 4.0));
    pb.stroke_into(dl, 1.2, ink, true);
    kui_ui::canvas_el(ui, 16.0, 16.0, dl.vertices)
}

fn render(st: ReferralCard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let now = kui_ui::now_secs();
    if !st.initialized { reset_sample(st, now); }

    let p = kui::paint_get();
    let rad = kui::surface_radius();

    // Auto-advance simulated sample funnel (Avery -> Earned, Riley -> SignedUp -> Earned)
    let elapsed = now - st.scenario_started_at;
    if st.scenario_step == 0 && elapsed >= 1.2 {
        st.scenario_step = 1;
        for i in 0..st.data.len {
            if st.data[i].id == "avery" { st.data[i].stage = ReferralStage.Earned; }
        }
        let paid_n = count_paid(st);
        st.progress.duration(paid_n, 0.24, ui.reduced_motion);
        st.success.duration(if paid_n >= st.options.milestone.goal { 1.0 } else { 0.0 }, 0.24, ui.reduced_motion);
    } else if st.scenario_step == 1 && elapsed >= 2.8 {
        st.scenario_step = 2;
        for i in 0..st.data.len {
            if st.data[i].id == "riley" { st.data[i].stage = ReferralStage.SignedUp; }
        }
    } else if st.scenario_step == 2 && elapsed >= 4.2 {
        st.scenario_step = 3;
        for i in 0..st.data.len {
            if st.data[i].id == "riley" { st.data[i].stage = ReferralStage.Earned; }
        }
        let paid_n = count_paid(st);
        st.progress.duration(paid_n, 0.24, ui.reduced_motion);
        st.success.duration(if paid_n >= st.options.milestone.goal { 1.0 } else { 0.0 }, 0.24, ui.reduced_motion);
    }
    if st.scenario_step < 3 { ui.request_animation_frame(); }

    // Settle pending invite send
    if st.pending_send {
        if now - st.send_started_at >= 0.85 {
            st.pending_send = false;
            let sent_n = st.chips.len;
            var new_list: Referral[>..] = [];
            for ci in 0..st.chips.len {
                st.next_id += 1;
                new_list.push(make_ref(
                    str("invite-", st.next_id), "", "", st.chips[ci].addr,
                    "just now", "刚刚", ReferralStage.Invited, false, 0, 0
                ));
            }
            for oi in 0..st.data.len { new_list.push(st.data[oi]); }
            st.data.resize(0);
            for ni in 0..new_list.len { st.data.push(new_list[ni]); }
            st.chips.resize(0);
            set_u8_96(st.hint_en, str("Sent ", sent_n, if sent_n == 1 { " invite" } else { " invites" }, ". Simulated, nothing was sent."));
            set_u8_96(st.hint_zh, str("已模拟发送 ", sent_n, " 封邀请。"));
            st.has_hint = true;
            st.hint_until = now + 4.6;
        } else {
            ui.request_animation_frame();
        }
    }

    if st.copy != CopyState.Ready && now >= st.copy_until {
        st.copy = CopyState.Ready;
    } else if st.copy != CopyState.Ready {
        ui.request_animation_frame();
    }
    if st.has_hint && now >= st.hint_until {
        st.has_hint = false;
    }

    let prog_val, _, p_act = st.progress.sample(now);
    let succ_val, _, s_act = st.success.sample(now);
    if p_act || s_act { ui.request_animation_frame(); }

    let narrow = ui.viewport_w < 540.0;
    let reward_str = str("$", st.options.reward);
    let title_str = if ui.chinese {
        str("送 ", reward_str, "，得 ", reward_str)
    } else {
        str("Give ", reward_str, ", get ", reward_str)
    };
    let desc_str = if ui.chinese {
        str("好友首月减免 ", reward_str, "。每位好友订阅后，你也会获得 ", reward_str, " 抵扣额度。")
    } else {
        str("Friends save ", reward_str, " on their first month. Get ", reward_str, " in credit for each friend who subscribes.")
    };

    // Copyable link field + share buttons
    let copy_id = kui_ui::eid_hash("referral-copy");
    if ui.was_clicked(copy_id) {
        let ok = kui::clipboard_write(ui, st.options.link);
        st.copy = if ok { CopyState.Copied } else { CopyState.Failed };
        st.copy_until = now + 1.7;
    }
    let copy_lbl = match st.copy {
        .Copied => kui::tr(ui, "Copied", "已复制"),
        .Failed => kui::tr(ui, "Failed", "失败"),
        .Ready => kui::tr(ui, "Copy", "复制"),
    };
    let copy_glyph = match st.copy {
        .Copied => kui::Glyph.Check,
        .Failed => kui::Glyph.Alert,
        .Ready => kui::Glyph.Copy,
    };

    let link_field = kui_ui::div(ui).flex_1().min_w(0.0).h(42.0).pl(14.0).pr(4.0).rounded(rad)
        .border_1().border_color(p.line).bg(p.panel.blend(p.ink.opacity(0.035)))
        .flex().items_center().justify_between().gap(6.0)
        .child(
            kui_ui::div(ui).flex().items_center().flex_1().min_w(0.0).overflow_hidden()
                .child(kui_ui::text_el(ui, "example.com/r/").text_size(13.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, "kense20").text_size(13.5).font_medium().text_color(p.ink).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).id_u64(copy_id).h(34.0).px_pad(10.0).rounded(rad)
                .bg(p.panel).border_1().border_color(p.line)
                .flex().items_center().gap(5.0).cursor_pointer().flex_none()
                .child(kui::glyph_icon(ui, copy_glyph, 14.0, if st.copy == CopyState.Copied { p.success } else { p.secondary }))
                .child(kui_ui::text_el(ui, copy_lbl).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );

    var share_row = kui_ui::div(ui).flex().items_center().gap(8.0).flex_none();
    for si in 0..3 {
        let sid = kui_ui::eid_hash(str("referral-share-", si));
        if ui.was_clicked(sid) {
            set_u8_96(st.hint_en, "Simulated, nothing was posted.");
            set_u8_96(st.hint_zh, "仅模拟分享，未发布内容。");
            st.has_hint = true;
            st.hint_until = now + 2.6;
        }
        let icon_el = if si == 0 {
            paint_x_icon(ui, p.ink)
        } else if si == 1 {
            kui_ui::div(ui).w(15.0).h(15.0).rounded(2.0).bg(p.ink)
                .flex().items_center().justify_center()
                .child(kui_ui::text_el(ui, "in").text_size(9.5).font_bold().text_color(p.panel).whitespace_nowrap())
        } else {
            paint_envelope(ui, p.ink)
        };
        share_row = share_row.child(
            kui_ui::div(ui).id_u64(sid).w(42.0).h(42.0).rounded(rad)
                .bg(p.stage).border_1().border_color(p.line)
                .flex().items_center().justify_center().cursor_pointer().flex_none()
                .child(icon_el)
        );
    }

    var link_bar = kui_ui::div(ui).w_full().flex().gap(8.0);
    if narrow { link_bar = link_bar.flex_col(); } else { link_bar = link_bar.items_center(); }
    link_bar = link_bar.child(link_field).child(share_row);

    // Email invite composer + chips + Send button
    st.editor.placeholder = kui::tr(ui, "Invite by email", "通过邮件邀请");
    let ed_el, ed_ev = kui::render_editor(st.editor, ui);
    if ed_ev == kui::EditEvent.Submitted {
        let _ = commit_draft(st);
    }

    let send_id = kui_ui::eid_hash("referral-send");
    if ui.was_clicked(send_id) && !st.pending_send {
        if commit_draft(st) && st.chips.len > 0 {
            st.pending_send = true;
            st.send_started_at = now;
        }
    }

    var chip_strip = kui_ui::div(ui).w_full().flex().items_center().gap(6.0).flex_wrap();
    for ci in 0..st.chips.len {
        let rmid = kui_ui::eid_hash(str("referral-rm-", ci));
        if ui.was_clicked(rmid) && !st.pending_send {
            for k in ci..(st.chips.len - 1) { st.chips[k] = st.chips[k + 1]; }
            st.chips.resize(st.chips.len - 1);
            break;
        }
        chip_strip = chip_strip.child(
            kui_ui::div(ui).h(26.0).pl(8.0).pr(4.0).rounded(rad).bg(p.hover)
                .flex().items_center().gap(4.0).flex_none()
                .child(kui_ui::text_el(ui, st.chips[ci].addr).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).id_u64(rmid).w(20.0).h(20.0).rounded(4.0)
                        .flex().items_center().justify_center().cursor_pointer()
                        .child(kui::glyph_icon(ui, kui::Glyph.Close, 11.0, p.secondary))
                )
        );
    }

    var send_btn = kui_ui::div(ui).id_u64(send_id).h(40.0).px_pad(16.0).rounded(rad)
        .bg(p.bright).flex().items_center().justify_center().gap(5.0).cursor_pointer().flex_none();
    if st.pending_send {
        send_btn = send_btn.child(kui::glyph_spinner(ui, 13.0, (now * 1.4) as f32, p.inverse));
    }
    send_btn = send_btn.child(kui_ui::text_el(ui, if st.pending_send { kui::tr(ui, "Sending", "发送中") } else { kui::tr(ui, "Send", "发送") }).text_size(13.0).font_medium().text_color(p.inverse).whitespace_nowrap());

    let invite_row = kui_ui::div(ui).w_full().flex().items_center().gap(8.0)
        .child(kui_ui::div(ui).flex_1().min_w(0.0).child(ed_el))
        .child(send_btn);

    let hint_text: const u8[:] = if st.has_hint {
        kui::tr(ui, st.hint_en, st.hint_zh)
    } else {
        kui::tr(ui, "Press Enter after each address", "每个地址输入后按回车")
    };

    // Metrics row (Invited / Signed up / Earned)
    let invited_n = st.data.len;
    let signed_n = count_signed_up(st);
    let paid_n = count_paid(st);
    let earned_dollars = paid_n * st.options.reward;

    let metrics = kui_ui::div(ui).w_full().pt(14.0).border_t_1().border_color(p.line)
        .flex().items_center().gap(16.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Invited", "已邀请")).text_size(12.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, str(invited_n)).text_size(18.0).font_semibold().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Signed up", "已注册")).text_size(12.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, str(signed_n)).text_size(18.0).font_semibold().text_color(p.ink))
        )
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Earned", "已赚取")).text_size(12.0).text_color(p.faint))
                .child(kui_ui::text_el(ui, str("$", earned_dollars)).text_size(18.0).font_semibold().text_color(p.ink))
        );

    // Milestone progress bar (5 segments)
    let goal = max(1, st.options.milestone.goal);
    let shown = min(paid_n, goal);
    let unlocked = paid_n >= goal;
    let rem = max(0, goal - paid_n);
    let rew_txt = kui::tr(ui, st.options.milestone.reward_en, st.options.milestone.reward_zh);
    let ms_text = if unlocked {
        if ui.chinese { str("已解锁", rew_txt) } else { str(rew_txt, " unlocked") }
    } else if ui.chinese {
        str("再有 ", rem, " 位付费推荐即可解锁", rew_txt)
    } else {
        str(rem, " more paid ", if rem == 1 { "referral" } else { "referrals" }, " to unlock ", rew_txt)
    };
    let ms_count = if ui.chinese { str(shown, " / ", goal) } else { str(shown, " of ", goal) };
    let seg_col = p.ink.blend(p.success.opacity(kui_ui::clamp01(succ_val)));

    var track = kui_ui::div(ui).w_full().h(6.0).flex().gap(4.0);
    let seg_w = min(96.0, max(36.0, (min(512.0, ui.viewport_w - 84.0) - 16.0) / goal));
    for si in 0..goal {
        let frac = kui_ui::clamp01(prog_val - si);
        track = track.child(
            kui_ui::div(ui).flex_1().min_w(0.0).h(6.0).rounded(3.0).bg(p.ink.opacity(0.09)).overflow_hidden()
                .child(kui_ui::div(ui).w(seg_w * frac).h(6.0).rounded(3.0).bg(seg_col))
        );
    }

    var ms_row = kui_ui::div(ui).w_full().flex().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex().items_center().gap(8.0).flex_1().min_w(0.0)
                .child(kui::glyph_icon(ui, if unlocked { kui::Glyph.Check } else { kui::Glyph.Bulb }, 15.0, if unlocked { p.success } else { p.secondary }))
                .child(kui_ui::text_el(ui, ms_text).text_size(13.5).text_color(if unlocked { p.ink } else { p.secondary }))
        )
        .child(kui_ui::text_el(ui, ms_count).text_size(13.0).text_color(p.faint).whitespace_nowrap());

    let milestone_sec = kui_ui::div(ui).w_full().flex().flex_col().gap(8.0)
        .child(ms_row)
        .child(track);

    // Referral rows list
    var list = kui_ui::div(ui).w_full().flex().flex_col();
    for ri in 0..min(st.data.len, 6) {
        let item = st.data[ri];
        let name_txt: const u8[:] = if item.has_name { kui::tr(ui, item.name_en, item.name_zh) } else { item.email };
        let sub_left: const u8[:] = if item.has_name { item.email } else { kui::tr(ui, "Invited", "已邀请") };
        let sub_date = kui::tr(ui, item.date_en, item.date_zh);

        var avatar = kui_ui::div(ui).w(28.0).h(28.0).rounded(14.0).flex_none()
            .flex().items_center().justify_center();
        if item.has_accent {
            avatar = avatar.bg_gradient(kui_ui::rgb(item.accent_a), kui_ui::rgb(item.accent_b), 2.35);
        } else {
            let init_ch: const u8[:] = if name_txt.len > 0 { name_txt[0..1] } else { "?" };
            avatar = avatar.bg(p.stage).border_1().border_color(p.line)
                .child(kui_ui::text_el(ui, init_ch).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap());
        }

        let st_txt = match item.stage {
            .Invited => str(kui::tr(ui, "Invited", "已邀请")),
            .SignedUp => str(kui::tr(ui, "Signed up", "已注册")),
            .Earned => if ui.chinese { str("已赚取 $", st.options.reward) } else { str("Earned $", st.options.reward) },
        };
        let st_col = match item.stage {
            .Invited => p.faint,
            .SignedUp => p.secondary,
            .Earned => p.ink,
        };
        let st_icon = match item.stage {
            .Invited => paint_envelope(ui, p.faint),
            .SignedUp => kui::glyph_icon(ui, kui::Glyph.User, 14.0, p.secondary),
            .Earned => kui::glyph_icon(ui, kui::Glyph.Check, 14.0, p.success),
        };

        list = list.child(
            kui_ui::div(ui).w_full().min_h(50.0).py_pad(8.0).border_t_1().border_color(p.line)
                .flex().items_center().gap(12.0)
                .child(avatar)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex().flex_col().gap(2.0)
                        .child(kui_ui::text_el(ui, name_txt).text_size(13.5).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str(sub_left, " · ", sub_date)).text_size(11.5).text_color(p.faint))
                )
                .child(
                    kui_ui::div(ui).flex().items_center().gap(5.0).flex_none()
                        .child(st_icon)
                        .child(kui_ui::text_el(ui, st_txt).text_size(12.5).text_color(st_col).whitespace_nowrap())
                )
        );
    }

    var card = kui_ui::div(ui).id("referral-card")
        .w_full().max_w(560.0).p(if narrow { 18.0 } else { 24.0 }).rounded(rad)
        .bg(p.panel).border_1().border_color(p.line)
        .flex().flex_col().gap(12.0)
        .child(kui_ui::text_el(ui, title_str).text_size(18.0).font_semibold().text_color(p.ink))
        .child(kui_ui::text_el(ui, desc_str).text_size(13.5).text_color(p.secondary))
        .child(kui_ui::div(ui).pt(6.0).child(link_bar))
        .child(invite_row);
    if st.chips.len > 0 { card = card.child(chip_strip); }
    card = card.child(kui_ui::text_el(ui, hint_text).text_size(12.0).text_color(p.faint));
    if st.has_draft_error {
        card = card.child(
            kui_ui::div(ui).flex().items_center().gap(5.0)
                .child(kui::glyph_icon(ui, kui::Glyph.Alert, 12.0, p.danger))
                .child(kui_ui::text_el(ui, kui::tr(ui, st.draft_error_en, st.draft_error_zh)).text_size(12.0).text_color(p.danger))
        );
    }
    card = card
        .child(metrics)
        .child(milestone_sec)
        .child(kui_ui::div(ui).pt(4.0).child(list));

    // Replay button underneath
    let rep_id = kui_ui::eid_hash("referral-replay");
    if ui.was_clicked(rep_id) { reset_sample(st, now); }
    let replay_btn = kui_ui::div(ui).id_u64(rep_id).h(32.0).px_pad(12.0).rounded(rad)
        .bg(p.panel).border_1().border_color(p.line)
        .flex().items_center().gap(6.0).cursor_pointer().flex_none()
        .child(kui::glyph_icon(ui, kui::Glyph.Redo, 14.0, p.secondary))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重播")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());

    kui_ui::div(ui).w_full().flex().flex_col().items_center().gap(12.0).p(16.0).bg(p.stage).rounded(rad)
        .child(card)
        .child(replay_btn)
}

var g_demo: ReferralCard = ReferralCard {};

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render(g_demo, ui)
}
