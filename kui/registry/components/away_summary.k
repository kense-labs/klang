namespace kui_away_summary;

import std;
import math;
import engine.color;
import engine.geom;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

// ---------------------------------------------------------------------------
// AwaySummary — Inline "While you were away" thread catch-up card with
// NeedsYou/Failed/Done prioritized rows, direct Approve/Retry/View actions,
// Show N more expansion, "Got it" fold into a one-line thread divider, and
// surrounding thread context + quick reply bar.
// 1:1 port of upstream `registry/src/components/away_summary.rs`.
// ---------------------------------------------------------------------------

let FAILED_MARK_SVG: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"6\" fill=\"currentColor\"></circle><path d=\"M7 4v3.4\" stroke=\"#ffffff\" stroke-width=\"1.5\" stroke-linecap=\"round\"></path><circle cx=\"7\" cy=\"9.8\" r=\"0.85\" fill=\"#ffffff\"></circle>";
let NEEDS_MARK_SVG: const u8[:] = "<circle cx=\"7\" cy=\"7\" r=\"5.25\" fill=\"none\" stroke=\"currentColor\" stroke-width=\"1.5\"></circle><circle cx=\"7\" cy=\"7\" r=\"2.25\" fill=\"currentColor\"></circle>";

enum AwayItemKind {
    NeedsYou,
    Failed,
    Done,
}

enum AwayTimeStyle {
    Duration,
    Clock,
}

struct AwayItem {
    id: const u8[:] = "",
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    kind: AwayItemKind = AwayItemKind.Done,
    detail: const u8[:] = "",
    detail_zh: const u8[:] = "",
}

enum AwaySummaryEvent {
    ActionTriggered,
    Dismissed,
    CollapsedChanged,
    ShowMoreToggled,
    ThreadReplySent,
}

struct AwaySummary {
    id: const u8[:] = "away-summary",
    away_duration: const u8[:] = "2h 14m",
    away_since_clock: const u8[:] = "9:40",
    time_style: AwayTimeStyle = AwayTimeStyle.Duration,
    items: AwayItem[..10] = [],
    limit: i64 = 5,
    show_all: bool = false,
    collapsed: bool = false,
    thread_chrome: bool = true,
    sent_reply: bool = false,
    toast_code: i64 = 0,
}

fn populate_default_away(aw: AwaySummary&) {
    aw.id = "away-summary";
    aw.away_duration = "2h 14m";
    aw.away_since_clock = "9:40";
    aw.time_style = AwayTimeStyle.Duration;
    aw.limit = 5;
    aw.show_all = false;
    aw.collapsed = false;
    aw.thread_chrome = true;
    aw.sent_reply = false;
    aw.toast_code = 0;
    aw.items.clear();

    aw.items.push(AwayItem {
        id: "weekly-report",
        title: "Weekly report",
        title_zh: "每周运营简报",
        kind: AwayItemKind.NeedsYou,
        detail: "Waiting on: Approve send to 14 stakeholders?",
        detail_zh: "等待确认：是否向 14 位干系人发送周报？",
    });
    aw.items.push(AwayItem {
        id: "billing-sync",
        title: "Billing sync",
        title_zh: "Stripe 账单同步",
        kind: AwayItemKind.Failed,
        detail: "Failed: rate limit on Stripe live API (429)",
        detail_zh: "失败：触发 Stripe 接口限流 (429)",
    });
    aw.items.push(AwayItem {
        id: "ingest-pipeline",
        title: "Ingest pipeline",
        title_zh: "数据采集流水线",
        kind: AwayItemKind.Done,
        detail: "Deployed to staging · 14/14 checks green",
        detail_zh: "已部署至预发环境 · 14/14 项检查通过",
    });
    aw.items.push(AwayItem {
        id: "auth-refactor",
        title: "Auth refactor",
        title_zh: "鉴权令牌重构",
        kind: AwayItemKind.Done,
        detail: "Opened PR #482 · session token rotation",
        detail_zh: "已提交 PR #482 · 会话令牌自动轮换",
    });
    aw.items.push(AwayItem {
        id: "usage-page",
        title: "Usage page",
        title_zh: "用量统计页",
        kind: AwayItemKind.Done,
        detail: "Added per-seat CSV export",
        detail_zh: "新增按席位 CSV 导出能力",
    });
    aw.items.push(AwayItem {
        id: "webhook-retries",
        title: "Webhook retries",
        title_zh: "Webhook 自动重试",
        kind: AwayItemKind.Done,
        detail: "Configured exponential backoff & dead-letter queue",
        detail_zh: "已配置指数退避与死信队列",
    });
    aw.items.push(AwayItem {
        id: "schema-docs",
        title: "Schema docs",
        title_zh: "接口 Schema 文档",
        kind: AwayItemKind.Done,
        detail: "Published OpenAPI 3.1 billing spec",
        detail_zh: "已发布 OpenAPI 3.1 计费规范",
    });
    aw.items.push(AwayItem {
        id: "staging-smoke",
        title: "Staging smoke",
        title_zh: "预发环境冒烟测试",
        kind: AwayItemKind.Done,
        detail: "Passed 42 end-to-end verification checks",
        detail_zh: "通过全部 42 项端到端验证测试",
    });
}

fn action_label(ui: kui_ui::Ui&, k: AwayItemKind) -> const u8[:] {
    match k {
        NeedsYou => kui::tr(ui, "Approve", "批准"),
        Failed => kui::tr(ui, "Retry", "重试"),
        Done => kui::tr(ui, "View", "查看"),
    }
}

fn render(ui: kui_ui::Ui&, aw: AwaySummary&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;
    let is_zh = (ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);

    // State bitfield:
    // bit 0: collapsed
    // bit 1: show_all
    // bit 2: weekly_approved (item 0 -> Done)
    // bit 3: billing_retried (item 1 -> Done)
    // bit 4: time_style_clock
    // bit 5: reply_sent
    // bits 6..8: toast_code (0=none, 1=approved, 2=retried, 3=viewed, 4=replied)
    let sid = kui_ui::eid_hash(str(aw.id, "_state"));
    var collapsed: bool = false;
    var show_all: bool = false;
    var weekly_done: bool = false;
    var billing_done: bool = false;
    var clock_style: bool = false;
    var reply_sent: bool = false;
    var toast_code: i64 = 0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
        }
        let v = r.int_val;
        collapsed = (v & 1) != 0;
        show_all = ((v >> 1) & 1) != 0;
        weekly_done = ((v >> 2) & 1) != 0;
        billing_done = ((v >> 3) & 1) != 0;
        clock_style = ((v >> 4) & 1) != 0;
        reply_sent = ((v >> 5) & 1) != 0;
        toast_code = (v >> 6) & 7;
    }

    let eid_got_it = kui_ui::eid_hash(str(aw.id, "_got_it"));
    let eid_expand_div = kui_ui::eid_hash(str(aw.id, "_expand_div"));
    let eid_show_more = kui_ui::eid_hash(str(aw.id, "_show_more"));
    let eid_time_tog = kui_ui::eid_hash(str(aw.id, "_time_tog"));
    let eid_send_reply = kui_ui::eid_hash(str(aw.id, "_send_reply"));

    var dirty = false;
    if ui.was_clicked(eid_got_it) { collapsed = true; dirty = true; }
    if ui.was_clicked(eid_expand_div) { collapsed = false; dirty = true; }
    if ui.was_clicked(eid_show_more) { show_all = !show_all; dirty = true; }
    if ui.was_clicked(eid_time_tog) { clock_style = !clock_style; dirty = true; }
    if ui.was_clicked(eid_send_reply) { reply_sent = true; toast_code = 4; dirty = true; }

    var ai_chk: i64 = 0;
    while ai_chk < aw.items.len {
        let act_eid = kui_ui::eid_hash(str(aw.id, "_act_", ai_chk));
        if ui.was_clicked(act_eid) {
            if ai_chk == 0 && !weekly_done {
                weekly_done = true;
                toast_code = 1;
            } else if ai_chk == 1 && !billing_done {
                billing_done = true;
                toast_code = 2;
            } else {
                toast_code = 3;
            }
            dirty = true;
        }
        ai_chk = ai_chk + 1;
    }

    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (if collapsed { 1 } else { 0 })
            | ((if show_all { 1 } else { 0 }) << 1)
            | ((if weekly_done { 1 } else { 0 }) << 2)
            | ((if billing_done { 1 } else { 0 }) << 3)
            | ((if clock_style { 1 } else { 0 }) << 4)
            | ((if reply_sent { 1 } else { 0 }) << 5)
            | ((toast_code & 7) << 6);
    }

    if weekly_done {
        aw.items[0].kind = AwayItemKind.Done;
        aw.items[0].detail = "Approved · sent to 14 stakeholders";
        aw.items[0].detail_zh = "已批准 · 已发送给 14 位相关方";
    }
    if billing_done {
        aw.items[1].kind = AwayItemKind.Done;
        aw.items[1].detail = "Retried · synced 128 Stripe invoices";
        aw.items[1].detail_zh = "重试成功 · 已同步 128 笔账单";
    }
    aw.collapsed = collapsed;
    aw.show_all = show_all;
    aw.sent_reply = reply_sent;
    aw.toast_code = toast_code;

    // Tally category counts
    var needs_n: i64 = 0;
    var failed_n: i64 = 0;
    var done_n: i64 = 0;
    var ci: i64 = 0;
    while ci < aw.items.len {
        match aw.items[ci].kind {
            NeedsYou => { needs_n = needs_n + 1; },
            Failed => { failed_n = failed_n + 1; },
            Done => { done_n = done_n + 1; },
        }
        ci = ci + 1;
    }

    let pulse = 0.5 + 0.5 * sin(now * 3.4);
    var when_buf: u8[..32] = [];
    if clock_style {
        if is_zh { when_buf.append(str("自 ", aw.away_since_clock, " 起")); } else { when_buf.append(str("since ", aw.away_since_clock)); }
    } else {
        when_buf.append(aw.away_duration);
    }

    let user_bubble_bg = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.07) } else { kui_ui::rgb(0xf1f1f2) };

    var thread_col = kui_ui::div(ui)
        .w_full()
        .max_w(600.0)
        .flex_col()
        .gap(12.0)
        // Preceding user message
        .child(
            kui_ui::div(ui).w_full().flex_row().justify_end().child(
                kui_ui::div(ui)
                    .max_w(500.0)
                    .px_pad(14.0)
                    .py_pad(8.0)
                    .rounded(16.0)
                    .bg(user_bubble_bg)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Get ingest onto staging today – ping me if you need anything.", "今天把数据采集流水线推上预发环境——有需要确认的随时喊我。")).text_size(12.5).text_color(p.ink))
            )
        )
        // Preceding agent reply
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(9.0)
                .child(kui::pro_agent_avatar(ui, "claude", 22.0))
                .child(kui_ui::text_el(ui, kui::tr(ui, "On it. I'll split it into tasks and keep going while you're out.", "收到，我会拆分为子任务并在你离开期间持续推进。")).text_size(12.5).text_color(p.ink))
        );

    if collapsed {
        // Folded one-line thread divider
        let div_dot_c = if needs_n > 0 { p.amber } else if failed_n > 0 { p.red } else { p.blue };
        var div_txt: u8[..96] = [];
        if is_zh {
            if needs_n > 0 {
                div_txt.append(str("离开 ", when_buf, " · ", aw.items.len, " 项动态，", needs_n, " 项待你处理"));
            } else {
                div_txt.append(str("离开 ", when_buf, " · ", aw.items.len, " 项动态"));
            }
        } else {
            if needs_n > 0 {
                div_txt.append(str("You were away ", when_buf, " · ", aw.items.len, " updates, ", needs_n, " needs you"));
            } else {
                div_txt.append(str("You were away ", when_buf, " · ", aw.items.len, " updates"));
            }
        }

        let divider = kui_ui::div(ui)
            .w_full()
            .py_pad(4.0)
            .flex_row()
            .items_center()
            .gap(8.0)
            .child(kui_ui::div(ui).flex_1().h(1.0).bg(p.line_strong))
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_expand_div)
                    .flex_none()
                    .h(28.0)
                    .pl(10.0)
                    .pr(8.0)
                    .rounded(999.0)
                    .bg(if ui.is_hovered(eid_expand_div) { p.chip } else { p.card })
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(6.0)
                    .cursor_pointer()
                    .child(kui_ui::div(ui).size(6.0).rounded(999.0).bg(div_dot_c))
                    .child(kui_ui::text_el(ui, div_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(kui::pro_icon(ui, kui::ProIcon.ChevronDown, 11.0, p.faint))
            )
            .child(kui_ui::div(ui).flex_1().h(1.0).bg(p.line_strong));
        thread_col = thread_col.child(divider);
    } else {
        // Expanded catch-up card
        var counts_row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0);
        if needs_n > 0 {
            var nb: u8[..24] = [];
            nb.append(str(needs_n, " ", kui::tr(ui, "needs you", "待确认")));
            counts_row = counts_row.child(
                kui_ui::div(ui).flex_row().items_center().gap(4.5)
                    .child(kui_ui::div(ui).size(6.0).rounded(999.0).bg(p.amber))
                    .child(kui_ui::text_el(ui, nb).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }
        if failed_n > 0 {
            var fb: u8[..24] = [];
            fb.append(str(failed_n, " ", kui::tr(ui, "failed", "失败")));
            counts_row = counts_row.child(
                kui_ui::div(ui).flex_row().items_center().gap(4.5)
                    .child(kui_ui::div(ui).size(6.0).rounded(999.0).bg(p.red))
                    .child(kui_ui::text_el(ui, fb).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }
        if done_n > 0 {
            var db: u8[..24] = [];
            db.append(str(done_n, " ", kui::tr(ui, "done", "已完成")));
            counts_row = counts_row.child(
                kui_ui::div(ui).flex_row().items_center().gap(4.5)
                    .child(kui_ui::div(ui).size(6.0).rounded(999.0).bg(p.blue))
                    .child(kui_ui::text_el(ui, db).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        }

        let card_hdr = kui_ui::div(ui)
            .w_full()
            .px_pad(14.0)
            .py_pad(10.0)
            .border_b_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "While you were away", "你离开期间的进展")).text_size(13.0).font_semibold().text_color(p.strong).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_time_tog)
                            .px_pad(6.0)
                            .py_pad(1.5)
                            .rounded(5.0)
                            .bg(if ui.is_hovered(eid_time_tog) { p.hover } else { kgpui::transparent_black() })
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, when_buf).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                    )
            )
            .child(counts_row);

        let visible_n = if show_all { aw.items.len } else { aw.limit };
        var rows_col = kui_ui::div(ui).w_full().p(5.0).flex_col().gap(1.0);
        var ri: i64 = 0;
        while ri < visible_n && ri < aw.items.len {
            let it .= aw.items[ri];
            let act_eid = kui_ui::eid_hash(str(aw.id, "_act_", ri));
            let is_needs = it.kind == AwayItemKind.NeedsYou;
            let is_fail = it.kind == AwayItemKind.Failed;

            var mark = kui_ui::div(ui).flex_none().size(18.0).flex_row().items_center().justify_center();
            if is_needs {
                mark = mark.rounded(999.0).bg(p.amber.with_alpha(0.14 + 0.14 * pulse))
                    .child(kui_ui::svg_el(ui, NEEDS_MARK_SVG, 14.0, 14.0, p.amber));
            } else if is_fail {
                mark = mark.child(kui_ui::svg_el(ui, FAILED_MARK_SVG, 14.0, 14.0, p.red));
            } else {
                mark = mark.rounded(999.0).bg(p.blue.with_alpha(0.13))
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 10.5, p.blue));
            }

            let row = kui_ui::div(ui)
                .w_full()
                .px_pad(9.0)
                .py_pad(7.0)
                .rounded(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(10.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .flex_row()
                        .items_center()
                        .gap(10.0)
                        .child(mark)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(1.0)
                                .child(kui_ui::text_el(ui, kui::tr(ui, it.title, it.title_zh)).text_size(12.5).font_medium().text_color(p.ink))
                                .child(kui_ui::text_el(ui, kui::tr(ui, it.detail, it.detail_zh)).text_size(11.5).text_color(p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .id_u64(act_eid)
                        .flex_none()
                        .h(26.0)
                        .px_pad(10.0)
                        .rounded(6.0)
                        .bg(if is_needs { p.card } else if ui.is_hovered(act_eid) { p.chip } else { kgpui::transparent_black() })
                        .border_1()
                        .border_color(if is_needs { p.line_strong } else if is_fail { p.red.with_alpha(0.32) } else { p.line })
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .cursor_pointer()
                        .child(kui_ui::text_el(ui, action_label(ui, it.kind)).text_size(11.5).font_medium().text_color(if is_needs { p.strong } else if is_fail { p.red } else { p.text }).whitespace_nowrap())
                );
            rows_col = rows_col.child(row);
            ri = ri + 1;
        }

        let extra_n = aw.items.len - aw.limit;
        var more_buf: u8[..48] = [];
        if show_all {
            more_buf.append(kui::tr(ui, "Show less", "收起"));
        } else if is_zh {
            more_buf.append(str("展开其余 ", extra_n, " 项"));
        } else {
            more_buf.append(str("Show ", extra_n, " more"));
        }

        let card_ftr = kui_ui::div(ui)
            .w_full()
            .px_pad(10.0)
            .py_pad(7.0)
            .border_t_1()
            .border_color(p.line)
            .flex_row()
            .items_center()
            .justify_between()
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_show_more)
                    .px_pad(8.0)
                    .py_pad(4.0)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(eid_show_more) { p.chip } else { kgpui::transparent_black() })
                    .flex_row()
                    .items_center()
                    .gap(4.0)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, more_buf).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                    .child(kui::pro_icon(ui, if show_all { kui::ProIcon.ChevronUp } else { kui::ProIcon.ChevronDown }, 11.0, p.faint))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_got_it)
                    .px_pad(10.0)
                    .py_pad(4.5)
                    .rounded(6.0)
                    .bg(if ui.is_hovered(eid_got_it) { p.chip } else { kgpui::transparent_black() })
                    .border_1()
                    .border_color(p.line)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Got it", "知道了")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );

        let card = kui_ui::div(ui)
            .w_full()
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.line)
            .flex_col()
            .overflow_hidden()
            .child(card_hdr)
            .child(rows_col)
            .child(card_ftr);
        thread_col = thread_col.child(card);
    }

    if reply_sent {
        thread_col = thread_col.child(
            kui_ui::div(ui).w_full().flex_row().justify_end().child(
                kui_ui::div(ui)
                    .px_pad(14.0)
                    .py_pad(8.0)
                    .rounded(16.0)
                    .bg(user_bubble_bg)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Looks great — kick off the production canary once Stripe sync clears.", "进展很棒——等 Stripe 同步恢复后直接启动生产灰度。")).text_size(12.5).text_color(p.ink))
            )
        );
    }

    // Bottom thread composer bar
    let composer = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .pl(14.0)
        .pr(8.0)
        .rounded(14.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line_strong)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(10.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Reply to the agent…", "回复智能体…")).text_size(12.5).text_color(p.faint))
        .child(
            kui_ui::div(ui)
                .id_u64(eid_send_reply)
                .flex_none()
                .size(28.0)
                .rounded(999.0)
                .bg(p.primary)
                .flex_row()
                .items_center()
                .justify_center()
                .cursor_pointer()
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowUp, 13.0, p.on_primary))
        );
    thread_col = thread_col.child(composer);

    if toast_code != 0 {
        let tmsg: const u8[:] = match toast_code {
            1 => kui::tr(ui, "Approved weekly report", "已批准发送周报"),
            2 => kui::tr(ui, "Retried billing sync · succeeded", "账单同步已重试成功"),
            4 => kui::tr(ui, "Sent reply to thread", "已发送回复至会话"),
            _ => kui::tr(ui, "Opened completed task summary", "已打开已完成任务详情"),
        };
        let tc = if toast_code == 1 || toast_code == 2 { p.green } else { p.blue };
        thread_col = thread_col.child(kui::pro_toast_banner(ui, tmsg, tc));
    }

    thread_col
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var aw = AwaySummary { .. };
    populate_default_away(aw);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, aw))
}
