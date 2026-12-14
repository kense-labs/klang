// MeetingSummary — AI meeting notes with Google Meet header, overlapping attendee avatars,
// clickable timestamp transcript citations, checkable action items, Linear/Notion delivery,
// copy & regenerate states, and Live/Error/No transcript scenario switcher.
// Exact 1:1 pure-K source-to-source port of KUI registry/src/components/meeting_summary.rs
// and apps/story/src/extra_story/meeting_summary.rs.

namespace kui_meeting_summary;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.clipboard;
import primitives.brand_mark;
import components.pro_chrome;

struct MeetingQuote {
    speaker: u8[..24] = [],
    time: u8[..12] = [],
    text_en: u8[..128] = [],
    text_zh: u8[..128] = [],
}

struct MeetingPoint {
    id: u8[..24] = [],
    text_en: u8[..128] = [],
    text_zh: u8[..128] = [],
    has_quote: bool = false,
    quote: MeetingQuote = MeetingQuote { .. },
}

struct MeetingAction {
    point: MeetingPoint = MeetingPoint { .. },
    owner: u8[..24] = [],
    due_en: u8[..24] = [],
    due_zh: u8[..24] = [],
    done: bool = false,
}

struct MeetingData {
    attendee_count: i64 = 6,
    attendees: u8[..24][6] = [[]; 6],
    summary_count: i64 = 4,
    summary: MeetingPoint[4] = [MeetingPoint { .. }; 4],
    decision_count: i64 = 3,
    decisions: MeetingPoint[3] = [MeetingPoint { .. }; 3],
    action_count: i64 = 4,
    actions: MeetingAction[4] = [MeetingAction { .. }; 4],
}

enum MeetingStatus {
    Summarizing,
    Ready,
    Error,
    NoTranscript,
}

enum MeetingSummaryEvent {
    None,
    ActionChanged,
    Send,
    Cancel,
    Regenerate,
    CopyResult,
}

enum SendState {
    Idle,
    Pending,
    Sent,
    Failed,
}

struct MeetingSummary {
    initialized: bool = false,
    data: MeetingData = MeetingData { .. },
    status: MeetingStatus = MeetingStatus.Ready,
    scenario: i64 = 0, // 0=Live, 1=Error, 2=NoTranscript
    // 4 actions x 2 targets (0=Linear, 1=Notion)
    send_state: SendState[8] = [SendState.Idle; 8],
    send_at: f64[8] = [0.0; 8],
    send_failed_once: bool = false,
    open_quote_idx: i64 = -1, // 0..3 summary, 4..6 decisions, 7..10 actions
    copied: i64 = 0, // 0=none, 1=ok, -1=fail
    regen_started_at: f64 = 0.0,
    reveal_started_at: f64 = -10.0,
    last_event: MeetingSummaryEvent = MeetingSummaryEvent.None,
}

fn set_u8_12(dst: u8[..12]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 12) { dst.push(s[i]); }
}
fn set_u8_24(dst: u8[..24]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 24) { dst.push(s[i]); }
}
fn set_u8_128(dst: u8[..128]&, s: const u8[:]) {
    dst.resize(0);
    for i in 0..min(s.len, 128) { dst.push(s[i]); }
}

fn make_point(id: const u8[:], en: const u8[:], zh: const u8[:], spk: const u8[:], tm: const u8[:], qen: const u8[:], qzh: const u8[:]) -> MeetingPoint {
    var pt = MeetingPoint { has_quote: true, .. };
    set_u8_24(pt.id, id);
    set_u8_128(pt.text_en, en);
    set_u8_128(pt.text_zh, zh);
    set_u8_24(pt.quote.speaker, spk);
    set_u8_12(pt.quote.time, tm);
    set_u8_128(pt.quote.text_en, qen);
    set_u8_128(pt.quote.text_zh, qzh);
    pt
}

fn make_action(pt: MeetingPoint, owner: const u8[:], due_en: const u8[:], due_zh: const u8[:], done: bool) -> MeetingAction {
    var a = MeetingAction { point: pt, done: done, .. };
    set_u8_24(a.owner, owner);
    set_u8_24(a.due_en, due_en);
    set_u8_24(a.due_zh, due_zh);
    a
}

fn seed_meeting_data(d: MeetingData&) {
    let names: const u8[:][6] = ["Maya", "Alex", "Lin", "Noah", "Sam", "Jo"];
    d.attendee_count = 6;
    for i in 0..6 { set_u8_24(d.attendees[i], names[i]); }

    d.summary_count = 4;
    d.summary[0] = make_point(
        "scope",
        "Annual billing is ready for a staged release. Monthly plans stay unchanged.",
        "年度账单已准备好分批发布，月度方案保持原样。",
        "Maya", "04:18",
        "Start with annual billing. We don't need to touch monthly plans.",
        "先发布年度账单，月度方案不用动。",
    );
    d.summary[1] = make_point(
        "pilot",
        "Start with five pilot workspaces and check invoice totals before widening access.",
        "先向五个工作区开放试用，核对账单金额后再扩大范围。",
        "Lin", "09:52",
        "Five pilot workspaces will give us enough invoices to verify.",
        "五个试用工作区就能提供足够的账单来核对。",
    );
    d.summary[2] = make_point(
        "support",
        "Support needs a short note explaining credits and invoice dates.",
        "客服需要一份简短说明，解释抵扣额度和开票日期。",
        "Jo", "15:06",
        "People are going to ask how credits appear on their first invoice.",
        "用户可能会问抵扣额度如何显示在首张账单上。",
    );
    d.summary[3] = make_point(
        "watch",
        "Review the first day of payment failures and decide whether to expand on Thursday.",
        "观察首日的付款失败情况，再决定周四是否扩大开放。",
        "Noah", "28:10",
        "Let's look at a full day of failures before we expand.",
        "扩大范围前，先看一整天的付款失败情况。",
    );

    d.decision_count = 3;
    d.decisions[0] = make_point(
        "rollout",
        "Release to pilot workspaces first.",
        "优先向试用工作区发布。",
        "Maya", "31:05",
        "Pilot first, then open it up when the invoices check out.",
        "先试用，账单核对无误后再开放。",
    );
    d.decisions[1] = make_point(
        "threshold",
        "Pause rollout if the payment failure rate exceeds 2%.",
        "付款失败率超过 2% 时暂停发布。",
        "Lin", "33:14",
        "Two percent is our cutoff.",
        "以百分之二为暂停阈值。",
    );
    d.decisions[2] = make_point(
        "faq",
        "Publish the billing FAQ alongside the release.",
        "随发布一并上线账单常见问题。",
        "Jo", "36:24",
        "The FAQ should go live when the pilot starts.",
        "试用开始时就要上线常见问题。",
    );

    d.action_count = 4;
    d.actions[0] = make_action(
        make_point(
            "checklist",
            "Prepare and share the rollout checklist.",
            "准备并分享发布检查清单。",
            "Alex", "18:32",
            "I'll send a checklist before end of day.",
            "我今天结束前发一份检查清单。",
        ),
        "Alex", "Today", "今天", true,
    );
    d.actions[1] = make_action(
        make_point(
            "invoices",
            "Compare the first five annual invoices against the ledger.",
            "将首批五张年度账单与台账逐一核对。",
            "Lin", "26:18",
            "I'll match those invoices against the ledger.",
            "我会把这些账单与台账核对。",
        ),
        "Lin", "Tomorrow", "明天", false,
    );
    d.actions[2] = make_action(
        make_point(
            "draft",
            "Draft the support FAQ for credit balances and invoice dates.",
            "起草抵扣余额与开票日期的客服说明。",
            "Jo", "36:24",
            "I'll cover credits and billing dates in the FAQ.",
            "我会在常见问题里说明抵扣和开票日期。",
        ),
        "Jo", "Wednesday", "周三", false,
    );
    d.actions[3] = make_action(
        make_point(
            "dashboard",
            "Add a payment-failure alert to the rollout dashboard.",
            "在发布仪表板中添加付款失败告警。",
            "Noah", "39:40",
            "I'll wire the alert into the rollout dashboard.",
            "我会把告警接到发布仪表板上。",
        ),
        "Noah", "Thursday", "周四", false,
    );
}

fn init_meeting(st: MeetingSummary&) {
    if st.initialized { return; }
    st.initialized = true;
    seed_meeting_data(st.data);
    st.status = MeetingStatus.Ready;
    st.scenario = 0;
    st.open_quote_idx = -1;
}

fn meeting_avatar(ui: kui_ui::Ui&, name: const u8[:], sz: f32, p: kui::Paint, overlap_left: bool = false) -> kui_ui::El {
    let palette: u32[4] = [0x8468ab, 0x328b85, 0xbb7856, 0x5b78ab];
    var sum: i64 = 0;
    for i in 0..name.len { sum += name[i]; }
    let col = kui_ui::rgb(palette[sum % 4]);
    var letter: u8[..4] = [];
    if name.len > 0 { letter.push(name[0]); }
    var el = kui_ui::div(ui)
        .size(sz)
        .flex_none()
        .rounded_full()
        .border_1()
        .border_color(p.panel)
        .bg(p.panel.blend(col.opacity(0.24)))
        .flex_row()
        .items_center()
        .justify_center()
        .child(kui_ui::text_el(ui, letter).text_size(sz * 0.42).font_medium().text_color(p.ink));
    if overlap_left { el = el.ml(-6.0); }
    el
}

fn render_quote_box(ui: kui_ui::Ui&, pt: MeetingPoint, p: kui::Paint) -> kui_ui::El {
    let qtxt = kui::tr(ui, pt.quote.text_en, pt.quote.text_zh);
    kui_ui::div(ui)
        .w_full()
        .pl(20.0)
        .mt(4.0)
        .child(
            kui_ui::div(ui)
                .w_full()
                .py_pad(6.0)
                .pl(10.0)
                .border_l_1()
                .border_color(p.line)
                .flex_col()
                .gap(2.0)
                .child(kui_ui::text_el(ui, str(pt.quote.speaker, " · ", pt.quote.time)).text_size(12.0).font_medium().text_color(p.ink))
                .child(kui_ui::text_el(ui, qtxt).text_size(12.0).line_height(17.0).text_color(p.secondary))
        )
}

fn render(st: MeetingSummary&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let base = kui_ui::eid_hash("meeting-summary");

    // Advance simulated regeneration (900ms) & send delivery (380ms)
    if st.status == MeetingStatus.Summarizing {
        if now - st.regen_started_at >= 0.9 || rm {
            seed_meeting_data(st.data);
            for k in 0..8 { st.send_state[k] = SendState.Idle; }
            st.open_quote_idx = -1;
            st.copied = 0;
            st.status = MeetingStatus.Ready;
            st.reveal_started_at = now;
        } else {
            ui.request_animation_frame();
        }
    }
    var any_sending = false;
    for k in 0..8 {
        if st.send_state[k] == SendState.Pending {
            if now - st.send_at[k] >= 0.38 || rm {
                if !st.send_failed_once {
                    st.send_failed_once = true;
                    st.send_state[k] = SendState.Failed;
                } else {
                    st.send_state[k] = SendState.Sent;
                }
            } else {
                any_sending = true;
            }
        }
    }
    if any_sending { ui.request_animation_frame(); }

    // Handle scenario switcher buttons (0=Live, 1=Error, 2=NoTranscript)
    for sc in 0..3 {
        if ui.was_clicked(kui_ui::eid_index(base, 5 + sc)) {
            st.scenario = sc;
            st.open_quote_idx = -1;
            if sc == 1 { st.status = MeetingStatus.Error; }
            else if sc == 2 { st.status = MeetingStatus.NoTranscript; }
            else {
                st.status = MeetingStatus.Summarizing;
                st.regen_started_at = now;
            }
        }
    }

    // Handle copy & regenerate buttons
    let copy_id = kui_ui::eid_hash("meeting-copy");
    let regen_id = kui_ui::eid_hash("meeting-regenerate");
    if ui.was_clicked(copy_id) && st.status == MeetingStatus.Ready {
        let ok = kui::clipboard_write(ui, kui::tr(ui, "Annual billing launch review", "年度账单上线评审"));
        st.copied = if ok { 1 } else { -1 };
        st.last_event = MeetingSummaryEvent.CopyResult;
    }
    if ui.was_clicked(regen_id) && st.status != MeetingStatus.Summarizing {
        st.scenario = 0;
        st.status = MeetingStatus.Summarizing;
        st.regen_started_at = now;
        st.last_event = MeetingSummaryEvent.Regenerate;
    }

    // Handle citation toggles (0..10), action checkboxes, and Linear/Notion send buttons
    for q in 0..11 {
        if ui.was_clicked(kui_ui::eid_index(base, 200 + q)) {
            st.open_quote_idx = if st.open_quote_idx == q { -1 } else { q };
        }
    }
    for ai in 0..st.data.action_count {
        if ui.was_clicked(kui_ui::eid_index(base, 300 + ai)) {
            st.data.actions[ai].done = !st.data.actions[ai].done;
            st.last_event = MeetingSummaryEvent.ActionChanged;
        }
        for ti in 0..2 {
            let slot = ai * 2 + ti;
            if ui.was_clicked(kui_ui::eid_index(base, 400 + slot)) {
                if st.send_state[slot] == SendState.Idle || st.send_state[slot] == SendState.Failed {
                    st.send_state[slot] = SendState.Pending;
                    st.send_at[slot] = now;
                    st.last_event = MeetingSummaryEvent.Send;
                }
            }
        }
    }

    // Scenario switcher row (from extra_story/meeting_summary.rs)
    var scen_row = kui_ui::div(ui).flex_row().flex_wrap().justify_center().gap(6.0);
    for sc in 0..3 {
        let lbl = if sc == 0 { kui::tr(ui, "Live", "正常") }
            else if sc == 1 { kui::tr(ui, "Error", "错误") }
            else { kui::tr(ui, "No transcript", "无转录") };
        let active = st.scenario == sc;
        scen_row = scen_row.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_index(base, 5 + sc))
                .role(kgpui::Role.Button)
                .aria_label(lbl)
                .tab_index(0)
                .selected(active)
                .h(30.0)
                .px_pad(11.0)
                .flex_none()
                .rounded(r)
                .bg(if active { p.bright } else { p.panel })
                .border_1()
                .border_color(if active { p.bright } else { p.line })
                .hover_bg(if active { kui::primary_hover(p, 0.12) } else { p.hover })
                .flex_row()
                .items_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, lbl).text_size(12.5).font_medium().text_color(if active { p.inverse } else { p.ink }).whitespace_nowrap())
        );
    }

    // Header: Google Meet mark + title + meta + overlapping attendee avatars
    var people = kui_ui::div(ui).flex_none().flex_row().items_center();
    for i in 0..4 {
        people = people.child(meeting_avatar(ui, st.data.attendees[i], 25.0, p, i > 0));
    }
    let extra = max(0, st.data.attendee_count - 4);
    if extra > 0 {
        people = people.child(
            kui_ui::div(ui)
                .ml(-4.0)
                .size(25.0)
                .flex_none()
                .rounded_full()
                .border_1()
                .border_color(p.panel)
                .bg(p.tray)
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui_ui::text_el(ui, str("+", extra)).text_size(10.0).text_color(p.secondary))
        );
    }

    let title = kui::tr(ui, "Annual billing launch review", "年度账单上线评审");
    let meta = kui::tr(
        ui,
        "Google Meet · Tue, Oct 27 · 10:00–10:42 · 42 min",
        "Google Meet · 10 月 27 日 · 10:00–10:42 · 42 分钟",
    );

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .pt(16.0)
        .px_pad(18.0)
        .pb(14.0)
        .border_b_1()
        .border_color(p.line)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(160.0)
                .flex_row()
                .items_center()
                .gap(10.0)
                .child(kui::brand_mark_el(ui, kui::BrandMark.Meet, 20.0, p.ink))
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_col()
                        .gap(2.0)
                        .child(kui_ui::text_el(ui, title).text_size(15.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, meta).text_size(12.0).text_color(p.secondary))
                )
        )
        .child(people);

    // Body content based on MeetingStatus
    var body = kui_ui::div(ui).w_full().flex_col();
    match st.status {
        Ready => {
            body = body.p(18.0).gap(14.0);
            // Summary section
            var sum_sec = kui_ui::div(ui).w_full().flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Summary", "摘要")).text_size(13.0).font_medium().text_color(p.ink));
            for i in 0..st.data.summary_count {
                let pt = st.data.summary[i];
                let qid = kui_ui::eid_index(base, 200 + i);
                let open = st.open_quote_idx == i;
                var row_el = kui_ui::div(ui).w_full().flex_col()
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(8.0)
                            .child(
                                kui_ui::div(ui).size(14.0).mt(3.0).flex_none().flex_row().items_center().justify_center()
                                    .child(kui_ui::div(ui).size(4.0).rounded_full().bg(p.faint))
                            )
                            .child(kui_ui::text_el(ui, kui::tr(ui, pt.text_en, pt.text_zh)).flex_1().min_w(0.0).text_size(13.0).line_height(19.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(qid)
                                    .role(kgpui::Role.Button)
                                    .aria_label(pt.quote.time)
                                    .tab_index(0)
                                    .expanded(open)
                                    .h(22.0)
                                    .px_pad(5.0)
                                    .flex_none()
                                    .rounded(5.0)
                                    .bg(if open { p.tray } else { kgpui::transparent_black() })
                                    .hover_bg(p.hover)
                                    .flex_row()
                                    .items_center()
                                    .cursor_pointer()
                                    .child(kui_ui::text_el(ui, pt.quote.time).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                            )
                    );
                if open { row_el = row_el.child(render_quote_box(ui, pt, p)); }
                sum_sec = sum_sec.child(row_el);
            }
            body = body.child(sum_sec);

            // Decisions section
            var dec_sec = kui_ui::div(ui).w_full().flex_col().gap(6.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Decisions", "决定")).text_size(13.0).font_medium().text_color(p.ink));
            for i in 0..st.data.decision_count {
                let pt = st.data.decisions[i];
                let qidx = 4 + i;
                let qid = kui_ui::eid_index(base, 200 + qidx);
                let open = st.open_quote_idx == qidx;
                var row_el = kui_ui::div(ui).w_full().flex_col()
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(8.0)
                            .child(kui_ui::div(ui).mt(3.0).flex_none().child(kui::glyph_icon(ui, kui::Glyph.Check, 13.0, p.success)))
                            .child(kui_ui::text_el(ui, kui::tr(ui, pt.text_en, pt.text_zh)).flex_1().min_w(0.0).text_size(13.0).line_height(19.0).text_color(p.ink))
                            .child(
                                kui_ui::div(ui)
                                    .id_u64(qid)
                                    .role(kgpui::Role.Button)
                                    .aria_label(pt.quote.time)
                                    .tab_index(0)
                                    .expanded(open)
                                    .h(22.0)
                                    .px_pad(5.0)
                                    .flex_none()
                                    .rounded(5.0)
                                    .bg(if open { p.tray } else { kgpui::transparent_black() })
                                    .hover_bg(p.hover)
                                    .flex_row()
                                    .items_center()
                                    .cursor_pointer()
                                    .child(kui_ui::text_el(ui, pt.quote.time).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                            )
                    );
                if open { row_el = row_el.child(render_quote_box(ui, pt, p)); }
                dec_sec = dec_sec.child(row_el);
            }
            body = body.child(dec_sec);

            // Action items section
            var done_cnt: i64 = 0;
            for i in 0..st.data.action_count { if st.data.actions[i].done { done_cnt += 1; } }
            var act_sec = kui_ui::div(ui).w_full().flex_col()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .gap(8.0)
                        .pb(6.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Action items", "行动事项")).text_size(13.0).font_medium().text_color(p.ink))
                        .child(kui_ui::text_el(ui, str(done_cnt, "/", st.data.action_count)).text_size(11.0).text_color(p.faint))
                );
            for i in 0..st.data.action_count {
                let item = st.data.actions[i];
                let qidx = 7 + i;
                let open = st.open_quote_idx == qidx;
                let chk_id = kui_ui::eid_index(base, 300 + i);
                let qid = kui_ui::eid_index(base, 200 + qidx);
                let ink = if item.done { p.secondary } else { p.ink };

                var chk_box = kui_ui::div(ui)
                    .id_u64(chk_id)
                    .role(kgpui::Role.CheckBox)
                    .aria_label(kui::tr(ui, item.point.text_en, item.point.text_zh))
                    .tab_index(0)
                    .checked(item.done)
                    .mt(2.0)
                    .size(16.0)
                    .flex_none()
                    .rounded(4.0)
                    .border_1()
                    .border_color(if item.done { p.bright } else { p.line })
                    .bg(if item.done { p.bright } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .justify_center()
                    .cursor_pointer()
                    .focus_ring(p.focus);
                if item.done { chk_box = chk_box.child(kui::glyph_icon(ui, kui::Glyph.Check, 11.0, p.inverse)); }

                // Linear / Notion delivery buttons
                var deliv = kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0);
                for ti in 0..2 {
                    let slot = i * 2 + ti;
                    let sstate = st.send_state[slot];
                    let tname = if ti == 0 { "Linear" } else { "Notion" };
                    let gl = match sstate {
                        Pending => kui::Glyph.Clock,
                        Sent => kui::Glyph.Check,
                        Failed => kui::Glyph.Alert,
                        Idle => if ti == 0 { kui::Glyph.Slash } else { kui::Glyph.Book },
                    };
                    let gcol = match sstate {
                        Pending => p.faint,
                        Sent => p.success,
                        Failed => p.danger,
                        Idle => p.secondary,
                    };
                    deliv = deliv.child(
                        kui_ui::div(ui)
                            .id_u64(kui_ui::eid_index(base, 400 + slot))
                            .role(kgpui::Role.Button)
                            .aria_label(tname)
                            .tab_index(0)
                            .size(28.0)
                            .flex_none()
                            .rounded(6.0)
                            .hover_bg(p.hover)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::glyph_icon(ui, gl, 14.0, gcol))
                    );
                }

                var act_row = kui_ui::div(ui)
                    .w_full()
                    .py_pad(7.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_col()
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_start()
                            .gap(8.0)
                            .child(chk_box)
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(3.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, item.point.text_en, item.point.text_zh)).text_size(13.0).line_height(19.0).text_color(ink))
                                    .child(
                                        kui_ui::div(ui)
                                            .flex_row()
                                            .flex_wrap()
                                            .items_center()
                                            .gap(6.0)
                                            .child(meeting_avatar(ui, item.owner, 17.0, p, false))
                                            .child(kui_ui::text_el(ui, item.owner).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                                            .child(kui_ui::text_el(ui, "·").text_size(11.0).text_color(p.faint))
                                            .child(kui_ui::text_el(ui, kui::tr(ui, item.due_en, item.due_zh)).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                                            .child(
                                                kui_ui::div(ui)
                                                    .id_u64(qid)
                                                    .role(kgpui::Role.Button)
                                                    .aria_label(item.point.quote.time)
                                                    .tab_index(0)
                                                    .h(20.0)
                                                    .px_pad(4.0)
                                                    .flex_none()
                                                    .rounded(4.0)
                                                    .bg(if open { p.tray } else { kgpui::transparent_black() })
                                                    .hover_bg(p.hover)
                                                    .flex_row()
                                                    .items_center()
                                                    .cursor_pointer()
                                                    .child(kui_ui::text_el(ui, item.point.quote.time).text_size(11.0).text_color(p.faint).whitespace_nowrap())
                                            )
                                    )
                            )
                            .child(deliv)
                    );
                if open { act_row = act_row.child(render_quote_box(ui, item.point, p)); }
                act_sec = act_sec.child(act_row);
            }
            body = body.child(act_sec);
        },
        Summarizing => {
            let phase = ((now - st.regen_started_at) as f32) * 1.4;
            body = body.min_h(102.0).p(20.0).gap(10.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(8.0)
                        .child(kui::glyph_spinner(ui, 14.0, phase, p.secondary))
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Summarizing transcript…", "正在整理会议记录…")).text_size(13.0).text_color(p.secondary))
                )
                .child(kui_ui::div(ui).w_pct(0.80).h(7.0).rounded(4.0).bg(p.line.opacity(0.65)))
                .child(kui_ui::div(ui).w_pct(0.59).h(7.0).rounded(4.0).bg(p.line.opacity(0.50)));
        },
        Error => {
            body = body.min_h(102.0).p(20.0).justify_center().child(
                kui_ui::div(ui).id("meeting-error").role(kgpui::Role.Alert).child(
                    kui_ui::text_el(ui, kui::tr(ui, "Couldn't summarize the transcript. Try again.", "无法整理转录记录，请重试。")).text_size(13.0).text_color(p.danger)
                )
            );
        },
        NoTranscript => {
            body = body.min_h(102.0).p(20.0).justify_center().child(
                kui_ui::text_el(ui, kui::tr(ui, "No transcript is available for this meeting.", "这场会议没有转录记录。")).text_size(13.0).text_color(p.secondary)
            );
        },
    }

    // Footer: transcript credit + Copy + Regenerate
    let copy_lbl = if st.copied == 1 { kui::tr(ui, "Copied", "已复制") }
        else if st.copied < 0 { kui::tr(ui, "Copy failed — retry", "复制失败，重试") }
        else { kui::tr(ui, "Copy notes", "复制纪要") };
    let copy_gl = if st.copied == 1 { kui::Glyph.Check } else if st.copied < 0 { kui::Glyph.Alert } else { kui::Glyph.Copy };

    var foot_btns = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0)
        .child(
            kui_ui::div(ui)
                .id_u64(copy_id)
                .role(kgpui::Role.Button)
                .aria_label(copy_lbl)
                .tab_index(0)
                .size(30.0)
                .flex_none()
                .rounded(6.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, copy_gl, 15.0, if st.copied == 1 { p.success } else { p.secondary }))
        );
    if st.status != MeetingStatus.Summarizing {
        foot_btns = foot_btns.child(
            kui_ui::div(ui)
                .id_u64(regen_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Regenerate", "重新生成"))
                .tab_index(0)
                .size(30.0)
                .flex_none()
                .rounded(6.0)
                .hover_bg(p.hover)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui::glyph_icon(ui, kui::Glyph.Redo, 15.0, p.secondary))
        );
    }

    let footer = kui_ui::div(ui)
        .w_full()
        .min_h(48.0)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(6.0)
        .pl(18.0)
        .pr(12.0)
        .py_pad(6.0)
        .border_t_1()
        .border_color(p.line)
        .child(
            kui_ui::text_el(ui, str("Kense · 4,182 ", kui::tr(ui, "words", "词"))).text_size(11.5).text_color(p.faint).whitespace_nowrap()
        )
        .child(foot_btns);

    let card = kui_ui::div(ui)
        .id_u64(base)
        .role(kgpui::Role.Group)
        .aria_label(title)
        .w_full()
        .max_w(580.0)
        .rounded(r)
        .border_1()
        .border_color(p.line)
        .bg(p.panel)
        .flex_col()
        .child(header)
        .child(body)
        .child(footer);

    kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(scen_row)
        .child(card)
}

var preview_states: MeetingSummary[24] = [MeetingSummary { .. }; 24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let g_demo .= preview_states[ui.preview_slot];
    if kui_ui::begin_demo(ui, "demo:meeting_summary:session", true) {
        g_demo = MeetingSummary { .. };
    }
    init_meeting(g_demo);
    render(g_demo, ui)
}
