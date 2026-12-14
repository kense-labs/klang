// TicketRouter — Host-driven support classification and assignment, with GPU fan-out connector, review & retry.
// Direct pure-K port of upstream KUI `registry/src/components/ticket_router.rs`
// and `apps/story/src/extra_story/inputs.rs` ("ticket-router").

namespace kui_ticket_router;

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
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

struct Ticket {
    id: const u8[:],
    subject: const u8[:],
    body: const u8[:],
    sender: const u8[:],
    channel: const u8[:],
}

struct TicketLane {
    id: const u8[:],
    label: const u8[:],
}

struct TicketDecision {
    intent: const u8[:],
    sentiment: const u8[:],
    confidence: f32,
    lane: i64,
    assignee: const u8[:],
}

enum TicketStatus {
    Idle,
    Queued,
    Classifying,
    Review,
    RouteQueued,
    Routing,
    Routed,
    Failed,
}

enum TicketRouterEvent {
    ClassifyRequested,
    RouteRequested,
    Cancelled,
}

struct Entry {
    idx: i64,
    status: TicketStatus,
    lane: i64,
    confidence: f32,
    route_failed: bool,
    started_at: f64,
}

// Total entries = 11:
// 0..4: historical routed (billing-1, billing-2, engineering-1, engineering-2, success-1)
// 5: historical review (account)
// 6..9: incoming queue (invoice, login, feature, shipment)
// 10: dynamic sample ticket (shown when added)
struct TicketRouter {
    id_str: const u8[:],
    model: const u8[:],
    threshold: f32 = 0.70,
    paused: bool = false,
    fail_classify: bool = false,
    fail_route: bool = false,
    sample_added: bool = false,
    sample_num: i64 = 1,
    review_expanded: i64 = -1,
    status: i64[11] = [6, 6, 6, 6, 6, 3, 2, 1, 1, 1, 0],
    lane: i64[11] = [0, 0, 1, 1, 2, 2, 0, 1, 2, 2, 0],
    route_failed: bool[11] = [false, false, false, false, false, false, false, false, false, false, false],
    clock: f64[11] = [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0],
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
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

fn new(id_str: const u8[:]) -> TicketRouter {
    TicketRouter {
        id_str: id_str,
        model: "Claude Haiku 5.5",
        threshold: 0.70,
        paused: false,
        fail_classify: false,
        fail_route: false,
        sample_added: false,
        sample_num: 1,
        review_expanded: -1,
        status: [6, 6, 6, 6, 6, 3, 2, 1, 1, 1, 0],
        lane: [0, 0, 1, 1, 2, 2, 0, 1, 2, 2, 0],
        route_failed: [false, false, false, false, false, false, false, false, false, false, false],
        clock: [-1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0, -1.0],
    }
}

fn status_from_i64(v: i64) -> TicketStatus {
    match v {
        1 => TicketStatus.Queued,
        2 => TicketStatus.Classifying,
        3 => TicketStatus.Review,
        4 => TicketStatus.RouteQueued,
        5 => TicketStatus.Routing,
        6 => TicketStatus.Routed,
        7 => TicketStatus.Failed,
        _ => TicketStatus.Idle,
    }
}

fn lane_label(ui: kui_ui::Ui&, lane_idx: i64) -> const u8[:] {
    match lane_idx {
        0 => kui::tr(ui, "Billing", "账务"),
        1 => kui::tr(ui, "Engineering", "工程"),
        _ => kui::tr(ui, "Success", "客户成功"),
    }
}

fn entry_subject(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        0 => kui::tr(ui, "Update the card on file", "更新付款卡"),
        1 => kui::tr(ui, "Company address missing on receipt", "回执缺少公司地址"),
        2 => kui::tr(ui, "SAML sign-in keeps looping", "SAML 登录反复跳转"),
        3 => kui::tr(ui, "API returns 429 on export", "导出 API 返回 429"),
        4 => kui::tr(ui, "Dark mode for the mobile app", "移动应用的深色模式"),
        5 => kui::tr(ui, "A question about our account", "关于账户的咨询"),
        6 => kui::tr(ui, "Charged twice for the October invoice", "十月账单被重复扣款"),
        7 => kui::tr(ui, "Cannot sign in", "无法登录"),
        8 => kui::tr(ui, "Feature request", "功能建议"),
        9 => kui::tr(ui, "Where can I find the delivery receipt?", "在哪里查看送达回执？"),
        _ => kui::tr(ui, "Sample billing question", "样例账务咨询"),
    }
}

fn entry_body(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        6 => kui::tr(
            ui,
            "Hi team, our ending 4417 was billed twice for the growth plan. Could you check the duplicate charge?",
            "你好，我们尾号 4417 的卡被重复扣费，能帮忙检查这笔账单吗？",
        ),
        7 => kui::tr(
            ui,
            "Our SAML login loops back to the sign-in screen after authentication.",
            "验证后会跳回登录界面。",
        ),
        8 => kui::tr(
            ui,
            "Can we export all changes as a CSV for the team report?",
            "可以导出 CSV 供团队报告使用吗？",
        ),
        9 => kui::tr(
            ui,
            "The order arrived this morning, but the receipt is missing in my account.",
            "订单今早已送达，但账户里找不到回执。",
        ),
        10 => kui::tr(
            ui,
            "Could you confirm the amount on our next invoice?",
            "可以确认下一张账单的金额吗？",
        ),
        _ => "",
    }
}

fn entry_sender(i: i64) -> const u8[:] {
    match i {
        6 => "Priya Raman",
        7 => "Daniel Kim",
        8 => "Avery Chen",
        9 => "Maya Patel",
        10 => "Morgan Reed",
        _ => "",
    }
}

fn entry_channel(i: i64) -> const u8[:] {
    match i {
        0 => "Intercom",
        1 => "Gmail",
        2 => "Slack",
        3 => "Zendesk",
        4 => "Intercom",
        5 => "Gmail",
        6 => "Gmail",
        7 => "Slack",
        8 => "Intercom",
        9 => "Zendesk",
        _ => "Gmail",
    }
}

fn entry_assignee(i: i64) -> const u8[:] {
    match i {
        0 => "Sofia",
        1 => "Andre",
        2 => "Olivia",
        3 => "Daniel",
        4 => "Jordan",
        5 => "Jordan",
        6 => "Andre",
        7 => "Daniel",
        8 => "Jordan",
        9 => "Sofia",
        _ => "Andre",
    }
}

fn entry_initials(name: const u8[:]) -> const u8[:] {
    if name.len == 0 { return "?"; }
    if name[0] == 'S' { return "SO"; }
    if name[0] == 'A' { return "AN"; }
    if name[0] == 'O' { return "OL"; }
    if name[0] == 'D' { return "DA"; }
    "JO"
}

fn entry_avatar_color(pal: kui::ProPalette&, name: const u8[:]) -> kgpui::Hsla {
    if name.len == 0 { return pal.blue; }
    if name[0] == 'S' { return pal.purple; }
    if name[0] == 'A' { return pal.blue; }
    if name[0] == 'O' { return pal.teal; }
    if name[0] == 'D' { return pal.amber; }
    pal.green
}

fn entry_confidence(i: i64) -> f32 {
    match i {
        0 => 0.96,
        1 => 0.92,
        2 => 0.95,
        3 => 0.93,
        4 => 0.90,
        5 => 0.48,
        6 => 0.97,
        7 => 0.93,
        8 => 0.64,
        9 => 0.86,
        _ => 0.97,
    }
}

fn entry_default_lane(i: i64) -> i64 {
    match i {
        0 => 0,
        1 => 0,
        2 => 1,
        3 => 1,
        4 => 2,
        5 => 2,
        6 => 0,
        7 => 1,
        8 => 2,
        9 => 2,
        _ => 0,
    }
}

fn entry_intent(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        5 => kui::tr(ui, "Account", "账户"),
        6 => kui::tr(ui, "Billing", "账务"),
        7 => kui::tr(ui, "Bug", "故障"),
        8 => kui::tr(ui, "Feature", "功能"),
        9 => kui::tr(ui, "Delivery", "配送"),
        10 => kui::tr(ui, "Billing", "账务"),
        _ => "",
    }
}

fn entry_sentiment(ui: kui_ui::Ui&, i: i64) -> const u8[:] {
    match i {
        6 => kui::tr(ui, "Frustrated", "不满"),
        10 => kui::tr(ui, "Frustrated", "不满"),
        7 => kui::tr(ui, "Neutral", "中性"),
        8 => kui::tr(ui, "Neutral", "中性"),
        9 => kui::tr(ui, "Neutral", "中性"),
        _ => "",
    }
}

fn status_text(ui: kui_ui::Ui&, s: TicketStatus) -> const u8[:] {
    match s {
        Idle => kui::tr(ui, "Waiting", "等待中"),
        Queued => kui::tr(ui, "Queued", "排队中"),
        Classifying => kui::tr(ui, "Classifying", "分类中"),
        RouteQueued => kui::tr(ui, "Awaiting assignment", "等待分配"),
        Routing => kui::tr(ui, "Assigning", "分配中"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Review => kui::tr(ui, "Needs review", "待审核"),
        Routed => kui::tr(ui, "Assigned", "已分配"),
    }
}

fn pump_router(r: TicketRouter&, now: f64) {
    if r.paused { return; }
    let limit: i64 = if r.sample_added { 11 } else { 10 };

    // 1. Advance active Classifying (0.96s) or Routing (0.49s)
    for i in 0..limit {
        let st = r.status[i];
        if st == 2 && r.clock[i] >= 0.0 {
            if now - r.clock[i] >= 0.96 {
                r.clock[i] = now;
                if r.fail_classify {
                    r.fail_classify = false;
                    r.status[i] = 7; // Failed
                    r.route_failed[i] = false;
                } else {
                    r.lane[i] = entry_default_lane(i);
                    let conf = entry_confidence(i);
                    if conf < r.threshold {
                        r.status[i] = 3; // Review
                    } else {
                        r.status[i] = 4; // RouteQueued
                    }
                }
            }
        } else if st == 5 && r.clock[i] >= 0.0 {
            if now - r.clock[i] >= 0.49 {
                r.clock[i] = now;
                if r.fail_route {
                    r.fail_route = false;
                    r.status[i] = 7; // Failed
                    r.route_failed[i] = true;
                } else {
                    r.status[i] = 6; // Routed
                    r.route_failed[i] = false;
                }
            }
        }
    }

    // 2. Check if any entry is currently active (concurrency = 1)
    var has_active = false;
    for i in 0..limit {
        if r.status[i] == 2 || r.status[i] == 5 {
            has_active = true;
        }
    }
    if has_active { return; }

    // 3. Start next Queued or RouteQueued entry
    for i in 0..limit {
        if r.status[i] == 4 {
            r.status[i] = 5; // Routing
            r.clock[i] = now;
            return;
        }
        if r.status[i] == 1 {
            r.status[i] = 2; // Classifying
            r.clock[i] = now;
            return;
        }
    }
}

fn connector_canvas(ui: kui_ui::Ui&, width: f32, active_lane: i64, pulse_t: f32, line_c: kgpui::Hsla, bright_c: kgpui::Hsla) -> kui_ui::El {
    let h: f32 = 28.0;
    let cols: i64 = 4;
    let gap: f32 = 8.0;
    let col_w = (width - gap * 3.0) / 4.0;
    let start_x = width * 0.5;
    var dl = kui_ui::DrawList { .. };

    for c in 0..cols {
        let end_x = col_w * (c + 0.5) + gap * c;
        var pb = kui_ui::PathBuilder { .. };
        for step in 0..17 {
            let t = (step as f32) / 16.0;
            let sx = t * t * (3.0 - 2.0 * t);
            let px = start_x + (end_x - start_x) * sx;
            let py = 2.0 + (h - 4.0) * t;
            if step == 0 {
                pb.move_to(kgpui::Point { x: px, y: py });
            } else {
                pb.line_to(kgpui::Point { x: px, y: py });
            }
        }
        pb.stroke_into(dl, 1.25, line_c, true);

        // Bright traveling pulse on active routing lane
        if active_lane == c && pulse_t > 0.0 && pulse_t < 1.0 {
            let from_t = if pulse_t - 0.18 > 0.0 { pulse_t - 0.18 } else { 0.0 };
            var ppb = kui_ui::PathBuilder { .. };
            for step in 0..13 {
                let t = from_t + (pulse_t - from_t) * step / 12.0;
                let sx = t * t * (3.0 - 2.0 * t);
                let px = start_x + (end_x - start_x) * sx;
                let py = 2.0 + (h - 4.0) * t;
                if step == 0 {
                    ppb.move_to(kgpui::Point { x: px, y: py });
                } else {
                    ppb.line_to(kgpui::Point { x: px, y: py });
                }
            }
            ppb.stroke_into(dl, 2.2, bright_c, true);
            let tip_s = pulse_t * pulse_t * (3.0 - 2.0 * pulse_t);
            let tip_x = start_x + (end_x - start_x) * tip_s;
            let tip_y = 2.0 + (h - 4.0) * pulse_t;
            var dot = kui_ui::PathBuilder { .. };
            dot.add_circle(tip_x, tip_y, 3.0, 14);
            dot.fill_into(dl, bright_c);
        }
    }

    kui_ui::canvas_el(ui, width, h, dl.vertices)
}

fn render(r: TicketRouter&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let pal = kui::pro_palette();
    let rad = kui::theme_global().tokens.radius.md;
    let sid = kui_ui::eid_hash(r.id_str);
    let now = kui_ui::now_secs();

    // Advance state machine
    pump_router(r, now);

    let limit: i64 = if r.sample_added { 11 } else { 10 };

    // Handle header Run/Pause/Resume click
    let run_id = kui_ui::eid_child(sid, "ticket-run");
    if ui.was_clicked(run_id) {
        if r.paused {
            r.paused = false;
            pump_router(r, now);
        } else {
            var working = false;
            for i in 0..limit {
                if r.status[i] == 1 || r.status[i] == 2 || r.status[i] == 4 || r.status[i] == 5 {
                    working = true;
                }
            }
            if working {
                r.paused = true;
                for i in 0..limit {
                    if r.status[i] == 2 { r.status[i] = 1; r.clock[i] = -1.0; }
                    if r.status[i] == 5 { r.status[i] = 4; r.clock[i] = -1.0; }
                }
            } else {
                r.paused = false;
                var any_idle = false;
                for i in 0..limit {
                    if r.status[i] == 0 {
                        r.status[i] = 1;
                        any_idle = true;
                    }
                }
                if !any_idle {
                    for i in 6..10 {
                        r.status[i] = 1;
                        r.route_failed[i] = false;
                        r.clock[i] = -1.0;
                    }
                }
                pump_router(r, now);
            }
        }
    }

    // Handle scenario buttons below card
    let add_sample_id = kui_ui::eid_child(sid, "ticket-add-example");
    let fail_cls_id = kui_ui::eid_child(sid, "ticket-example-classify-fail");
    let fail_rt_id = kui_ui::eid_child(sid, "ticket-example-route-fail");

    if ui.was_clicked(add_sample_id) {
        r.sample_added = true;
        r.sample_num = r.sample_num + 1;
        r.status[10] = 1; // Queued
        r.lane[10] = 0;
        r.route_failed[10] = false;
        r.clock[10] = -1.0;
        r.paused = false;
        pump_router(r, now);
    }
    if ui.was_clicked(fail_cls_id) {
        r.fail_classify = true;
        r.sample_added = true;
        r.status[10] = 1;
        r.route_failed[10] = false;
        r.clock[10] = -1.0;
        r.paused = false;
        pump_router(r, now);
    }
    if ui.was_clicked(fail_rt_id) {
        r.fail_route = true;
        r.sample_added = true;
        r.status[10] = 1;
        r.route_failed[10] = false;
        r.clock[10] = -1.0;
        r.paused = false;
        pump_router(r, now);
    }

    // Handle failed ticket Retry / Send to review + review confirm / alternatives
    let cur_limit: i64 = if r.sample_added { 11 } else { 10 };
    for i in 0..cur_limit {
        let retry_id = eid_ci(sid, "ticket-retry", i);
        let to_rev_id = eid_ci(sid, "ticket-manual-review", i);
        let confirm_id = eid_ci(sid, "ticket-confirm", i);
        let opt_id = eid_ci(sid, "ticket-review-options", i);

        if ui.was_clicked(retry_id) && r.status[i] == 7 {
            r.status[i] = if r.route_failed[i] { 4 } else { 1 };
            r.clock[i] = -1.0;
            r.paused = false;
            pump_router(r, now);
        }
        if ui.was_clicked(to_rev_id) && r.status[i] == 7 {
            r.status[i] = 3; // Review
            r.route_failed[i] = false;
            r.clock[i] = now;
        }
        if ui.was_clicked(confirm_id) && r.status[i] == 3 {
            r.review_expanded = -1;
            r.status[i] = 4; // RouteQueued
            r.clock[i] = -1.0;
            r.paused = false;
            pump_router(r, now);
        }
        if ui.was_clicked(opt_id) && r.status[i] == 3 {
            r.review_expanded = if r.review_expanded == i { -1 } else { i };
        }
        for alt in 0..3 {
            let alt_id = eid_ci(sid, "ticket-alt", i * 4 + alt);
            if ui.was_clicked(alt_id) && r.status[i] == 3 {
                r.lane[i] = alt;
                r.review_expanded = -1;
                r.status[i] = 4;
                r.clock[i] = -1.0;
                r.paused = false;
                pump_router(r, now);
            }
        }
    }

    // Recompute summary counts
    var completed: i64 = 0;
    var working_cnt: i64 = 0;
    var active_idx: i64 = -1;
    var featured_idx: i64 = -1;
    for i in 0..cur_limit {
        let st = r.status[i];
        if st == 6 { completed = completed + 1; }
        if st == 1 || st == 2 || st == 4 || st == 5 { working_cnt = working_cnt + 1; }
        if active_idx < 0 && (st == 2 || st == 5) { active_idx = i; }
    }
    if active_idx >= 0 {
        featured_idx = active_idx;
    } else {
        for i in 0..cur_limit {
            let st = r.status[i];
            if st == 0 || st == 1 || st == 4 {
                featured_idx = i;
                break;
            }
        }
    }

    let routed_cnt_buf = int_to_str(completed);
    var routed_lbl_buf: u8[..48] = [];
    for b in routed_cnt_buf { routed_lbl_buf.push(b); }
    routed_lbl_buf.push(' ');
    let routed_word = kui::tr(ui, "routed", "已分配");
    for b in routed_word { routed_lbl_buf.push(b); }

    let btn_lbl: const u8[:] = if r.paused {
        kui::tr(ui, "Resume", "继续")
    } else if working_cnt > 0 {
        kui::tr(ui, "Pause", "暂停")
    } else {
        kui::tr(ui, "Start", "开始")
    };
    let btn_glyph: const u8[:] = if !r.paused && working_cnt > 0 { "Ⅱ" } else { "▷" };

    // Header
    let header = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .min_h(44.0)
        .gap(8.0)
        .child(
            kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_row()
                .flex_wrap()
                .items_center()
                .gap(8.0)
                .child(bmark(ui, r.model, 14.0, p.ink))
                .child(
                    kui_ui::div(ui)
                        .text_size(15.0)
                        .font_medium()
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Ticket routing", "工单分流")))
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.secondary)
                        .child(kui_ui::text_el(ui, r.model))
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.faint)
                        .child(kui_ui::text_el(ui, routed_lbl_buf))
                )
        )
        .child(
            kui_ui::div(ui)
                .id_u64(run_id)
                .role(kgpui::Role.Button)
                .h(32.0)
                .px_pad(10.0)
                .flex_none()
                .rounded(rad)
                .border(1.0)
                .border_color(p.line)
                .bg(p.panel)
                .flex_row()
                .items_center()
                .gap(6.0)
                .cursor_pointer()
                .whitespace_nowrap()
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.secondary)
                        .child(kui_ui::text_el(ui, btn_glyph))
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(13.0)
                        .text_color(p.ink)
                        .child(kui_ui::text_el(ui, btn_lbl))
                )
        );

    // Active / failed queue card section
    var queue_el = kui_ui::div(ui).flex_col().gap(8.0).w_full();
    var any_failed = false;
    for i in 0..cur_limit {
        if r.status[i] == 7 { any_failed = true; }
    }

    if featured_idx < 0 && !any_failed {
        queue_el = queue_el.child(
            kui_ui::div(ui)
                .id_u64(kui_ui::eid_child(sid, "ticket-caught-up"))
                .role(kgpui::Role.Status)
                .w_full()
                .min_h(108.0)
                .rounded(rad)
                .border(1.0)
                .border_color(p.line)
                .bg(p.stage)
                .flex_row()
                .items_center()
                .justify_center()
                .text_size(13.0)
                .text_color(p.secondary)
                .child(kui_ui::text_el(ui, kui::tr(ui, "All caught up", "已处理完毕")))
        );
    }

    for i in 0..cur_limit {
        if i != featured_idx && r.status[i] != 7 { continue; }
        let st = status_from_i64(r.status[i]);
        let st_str = status_text(ui, st);
        let is_busy = r.status[i] == 2 || r.status[i] == 5;
        let is_failed = r.status[i] == 7;
        let has_decision = r.status[i] == 4 || r.status[i] == 5 || (is_failed && r.route_failed[i]);
        let sender = entry_sender(i);
        let chan = entry_channel(i);

        let shimmer: f32 = if is_busy {
            0.72 + 0.28 * (sin(now * 5.0) as f32)
        } else {
            1.0
        };

        let top_row = kui_ui::div(ui)
            .flex_row()
            .items_start()
            .justify_between()
            .gap(10.0)
            .w_full()
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(4.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .text_size(12.0)
                            .text_color(p.secondary)
                            .child(bmark(ui, chan, 13.0, p.ink))
                            .child(kui_ui::text_el(ui, if sender.len > 0 { sender } else { chan }))
                    )
                    .child(
                        kui_ui::div(ui)
                            .text_size(14.0)
                            .font_medium()
                            .text_color(p.ink)
                            .child(kui_ui::text_el(ui, entry_subject(ui, i)))
                    )
                    .child(
                        kui_ui::div(ui)
                            .text_size(12.0)
                            .line_height(18.0)
                            .text_color(p.secondary)
                            .child(kui_ui::text_el(ui, entry_body(ui, i)))
                    )
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_ci(sid, "ticket-active-status", i))
                    .role(kgpui::Role.Status)
                    .flex_none()
                    .opacity(shimmer)
                    .text_size(12.0)
                    .text_color(if is_failed { p.danger } else { p.secondary })
                    .whitespace_nowrap()
                    .child(kui_ui::text_el(ui, st_str))
            );

        var entry_card = kui_ui::div(ui)
            .id_u64(eid_ci(sid, "ticket-entry", i))
            .w_full()
            .min_h(116.0)
            .p(12.0)
            .rounded(rad)
            .border(1.0)
            .border_color(if is_busy { p.ink.opacity(0.22) } else if is_failed { p.danger.opacity(0.35) } else { p.line })
            .bg(p.panel)
            .flex_col()
            .gap(8.0)
            .child(top_row);

        if has_decision {
            let pct_num = (entry_confidence(i) * 100.0) as i64;
            let pct_b = int_to_str(pct_num);
            var pct_s: u8[..16] = [];
            for b in pct_b { pct_s.push(b); }
            pct_s.push('%');

            var dest_buf: u8[..64] = [];
            dest_buf.push(0xE2); dest_buf.push(0x86); dest_buf.push(0x92); dest_buf.push(' ');
            let dlbl = lane_label(ui, r.lane[i]);
            for b in dlbl { dest_buf.push(b); }
            dest_buf.push(' '); dest_buf.push(0xC2); dest_buf.push(0xB7); dest_buf.push(' ');
            let asgn = entry_assignee(i);
            for b in asgn { dest_buf.push(b); }

            entry_card = entry_card
                .child(
                    kui_ui::div(ui)
                        .pt(8.0)
                        .border_t_1()
                        .border_color(p.line)
                        .flex_row()
                        .flex_wrap()
                        .items_center()
                        .gap(6.0)
                        .child(kui::pro_badge(ui, entry_intent(ui, i), kui::ProTone.Neutral))
                        .child(kui::pro_badge(ui, entry_sentiment(ui, i), kui::ProTone.Neutral))
                        .child(kui::pro_badge(ui, pct_s, kui::ProTone.Blue))
                )
                .child(
                    kui_ui::div(ui)
                        .text_size(12.0)
                        .text_color(p.secondary)
                        .child(kui_ui::text_el(ui, dest_buf))
                );
        }

        if is_failed {
            let err_msg: const u8[:] = if r.route_failed[i] {
                kui::tr(ui, "Example assignment failed", "样例分配失败")
            } else {
                kui::tr(ui, "Example classification failed", "样例分类失败")
            };
            entry_card = entry_card.child(
                kui_ui::div(ui)
                    .pt(6.0)
                    .border_t_1()
                    .border_color(p.line)
                    .flex_row()
                    .flex_wrap()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .text_size(12.0)
                            .text_color(p.danger)
                            .child(kui_ui::text_el(ui, err_msg))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(ui_btn(ui, eid_ci(sid, "ticket-retry", i), kui::tr(ui, "Retry", "重试"), kui::ProBtnStyle.Secondary, 28.0))
                            .child(ui_btn(ui, eid_ci(sid, "ticket-manual-review", i), kui::tr(ui, "Send to review", "送交审核"), kui::ProBtnStyle.Ghost, 28.0))
                    )
            );
        }

        queue_el = queue_el.child(entry_card);
    }

    // Pulse animation for fan-out connector
    var pulse_lane: i64 = -1;
    var pulse_t: f32 = 0.0;
    if active_idx >= 0 && r.status[active_idx] == 5 && r.clock[active_idx] >= 0.0 {
        let elapsed = now - r.clock[active_idx];
        let phase = ((elapsed - 0.12) / 0.30) as f32;
        if phase > 0.0 && phase < 1.0 {
            pulse_lane = r.lane[active_idx];
            pulse_t = kui::pro_ease(phase);
        }
    }

    // 4-column lanes row (3 destination lanes + Needs review)
    var lanes_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_start()
        .gap(8.0);

    for l_idx in 0..3 {
        var total_in_lane: i64 = 0;
        for i in 0..cur_limit {
            if r.status[i] == 6 && r.lane[i] == l_idx {
                total_in_lane = total_in_lane + 1;
            }
        }
        let cnt_b = int_to_str(total_in_lane);

        var panel = kui_ui::div(ui)
            .id_u64(eid_ci(sid, "ticket-lane", l_idx))
            .role(kgpui::Role.List)
            .flex_1()
            .min_w(0.0)
            .min_h(168.0)
            .rounded(rad)
            .bg(p.stage)
            .p(4.0)
            .flex_col()
            .gap(4.0)
            .child(
                kui_ui::div(ui)
                    .h(30.0)
                    .px_pad(8.0)
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(6.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.ink)
                            .truncate()
                            .child(kui_ui::text_el(ui, lane_label(ui, l_idx)))
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .text_size(12.0)
                            .text_color(p.secondary)
                            .child(kui_ui::text_el(ui, cnt_b))
                    )
            );

        // Show newest 3 routed tickets in this lane
        var shown: i64 = 0;
        var idx = cur_limit - 1;
        while idx >= 0 {
            if shown >= 3 { break; }
            if r.status[idx] == 6 && r.lane[idx] == l_idx {
                let pct = (entry_confidence(idx) * 100.0) as i64;
                let pb = int_to_str(pct);
                var ps: u8[..16] = [];
                for b in pb { ps.push(b); }
                ps.push('%');
                let asgn = entry_assignee(idx);

                panel = panel.child(
                    kui_ui::div(ui)
                        .id_u64(eid_ci(sid, "ticket-lane-item", l_idx * 32 + idx))
                        .role(kgpui::Role.ListItem)
                        .w_full()
                        .min_h(48.0)
                        .px_pad(8.0)
                        .py_pad(6.0)
                        .rounded(rad)
                        .bg(p.panel)
                        .border(1.0)
                        .border_color(p.line.opacity(0.6))
                        .flex_col()
                        .gap(3.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(bmark(ui, entry_channel(idx), 12.0, p.ink))
                                .child(
                                    kui_ui::div(ui)
                                        .flex_1()
                                        .min_w(0.0)
                                        .text_size(12.0)
                                        .text_color(p.ink)
                                        .truncate()
                                        .child(kui_ui::text_el(ui, entry_subject(ui, idx)))
                                )
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_row()
                                .items_center()
                                .justify_between()
                                .gap(4.0)
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(5.0)
                                        .flex_1()
                                        .min_w(0.0)
                                        .child(kui::pro_person_avatar(ui, asgn, 14.0, false, kui::ProPresence.Hidden))
                                        .child(
                                            kui_ui::div(ui)
                                                .flex_1()
                                                .min_w(0.0)
                                                .text_size(11.0)
                                                .text_color(p.secondary)
                                                .truncate()
                                                .child(kui_ui::text_el(ui, asgn))
                                        )
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_none()
                                        .text_size(11.0)
                                        .text_color(p.faint)
                                        .child(kui_ui::text_el(ui, ps))
                                )
                        )
                );
                shown = shown + 1;
            }
            idx = idx - 1;
        }

        lanes_row = lanes_row.child(panel);
    }

    // 4th column: Needs review
    var rev_total: i64 = 0;
    for i in 0..cur_limit {
        if r.status[i] == 3 { rev_total = rev_total + 1; }
    }
    let rev_cnt_b = int_to_str(rev_total);
    var review_panel = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "ticket-review"))
        .role(kgpui::Role.List)
        .flex_1()
        .min_w(0.0)
        .min_h(168.0)
        .rounded(rad)
        .bg(p.stage)
        .p(4.0)
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui)
                .h(30.0)
                .px_pad(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .gap(6.0)
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .text_size(13.0)
                        .font_medium()
                        .text_color(p.ink)
                        .truncate()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Needs review", "待审核")))
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .text_size(12.0)
                        .text_color(if rev_total > 0 { pal.amber_ink } else { p.secondary })
                        .child(kui_ui::text_el(ui, rev_cnt_b))
                )
        );

    var rev_idx = cur_limit - 1;
    while rev_idx >= 0 {
        if r.status[rev_idx] == 3 {
            let pct = (entry_confidence(rev_idx) * 100.0) as i64;
            let pb = int_to_str(pct);
            var ps: u8[..16] = [];
            for b in pb { ps.push(b); }
            ps.push('%');

            var sug_buf: u8[..48] = [];
            let slbl = lane_label(ui, r.lane[rev_idx]);
            for b in slbl { sug_buf.push(b); }
            sug_buf.push('?');

            let expanded = r.review_expanded == rev_idx;

            var rcard = kui_ui::div(ui)
                .id_u64(eid_ci(sid, "ticket-review-item", rev_idx))
                .role(kgpui::Role.ListItem)
                .w_full()
                .rounded(rad)
                .bg(p.panel)
                .border(1.0)
                .border_color(pal.amber.opacity(0.35))
                .flex_col()
                .child(
                    kui_ui::div(ui)
                        .flex_row()
                        .items_center()
                        .gap(2.0)
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_ci(sid, "ticket-confirm", rev_idx))
                                .role(kgpui::Role.Button)
                                .flex_1()
                                .min_w(0.0)
                                .px_pad(8.0)
                                .py_pad(6.0)
                                .flex_col()
                                .gap(2.0)
                                .cursor_pointer()
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .gap(5.0)
                                        .child(bmark(ui, entry_channel(rev_idx), 12.0, p.ink))
                                        .child(
                                            kui_ui::div(ui)
                                                .flex_1()
                                                .min_w(0.0)
                                                .text_size(12.0)
                                                .text_color(p.ink)
                                                .truncate()
                                                .child(kui_ui::text_el(ui, entry_subject(ui, rev_idx)))
                                        )
                                )
                                .child(
                                    kui_ui::div(ui)
                                        .flex_row()
                                        .items_center()
                                        .justify_between()
                                        .gap(4.0)
                                        .text_size(11.0)
                                        .text_color(p.secondary)
                                        .child(kui_ui::text_el(ui, sug_buf))
                                        .child(kui_ui::text_el(ui, ps))
                                )
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_ci(sid, "ticket-review-options", rev_idx))
                                .role(kgpui::Role.Button)
                                .w(24.0)
                                .h(28.0)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .text_size(12.0)
                                .text_color(p.secondary)
                                .cursor_pointer()
                                .child(kui_ui::text_el(ui, "…"))
                        )
                );

            if expanded {
                var alts = kui_ui::div(ui)
                    .flex_row()
                    .flex_wrap()
                    .gap(4.0)
                    .px_pad(6.0)
                    .pb(6.0);
                for alt in 0..3 {
                    if alt == r.lane[rev_idx] { continue; }
                    alts = alts.child(
                        ui_btn(
                            ui,
                            eid_ci(sid, "ticket-alt", rev_idx * 4 + alt),
                            lane_label(ui, alt),
                            kui::ProBtnStyle.Secondary,
                            24.0,
                        )
                    );
                }
                rcard = rcard.child(alts);
            }

            review_panel = review_panel.child(rcard);
        }
        rev_idx = rev_idx - 1;
    }

    lanes_row = lanes_row.child(review_panel);

    let conn_w: f32 = if ui.viewport_w > 780.0 { 720.0 } else { 620.0 };
    let conn_el = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(connector_canvas(ui, conn_w, pulse_lane, pulse_t, p.line, p.bright));

    let card = kui_ui::div(ui)
        .id_u64(kui_ui::eid_child(sid, "ticket-router"))
        .role(kgpui::Role.Group)
        .w_full()
        .max_w(840.0)
        .rounded(rad)
        .border(1.0)
        .border_color(p.line)
        .bg(p.panel)
        .p(16.0)
        .flex_col()
        .gap(10.0)
        .child(header)
        .child(queue_el)
        .child(conn_el)
        .child(lanes_row);

    let scenario_bar = kui_ui::div(ui)
        .flex_row()
        .flex_wrap()
        .gap(6.0)
        .child(ui_btn(ui, add_sample_id, kui::tr(ui, "Add sample ticket", "添加样例工单"), kui::ProBtnStyle.Ghost, 28.0))
        .child(ui_btn(ui, fail_cls_id, kui::tr(ui, "Simulate classification failure", "模拟分类失败"), kui::ProBtnStyle.Ghost, 28.0))
        .child(ui_btn(ui, fail_rt_id, kui::tr(ui, "Simulate assignment failure", "模拟分配失败"), kui::ProBtnStyle.Ghost, 28.0));

    kui_ui::div(ui)
        .w_full()
        .max_w(840.0)
        .flex_col()
        .gap(10.0)
        .child(card)
        .child(scenario_bar)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("ticket-router-demo");
    var tr = new("ticket-router-demo");
    let now = kui_ui::now_secs();

    {
        let st .= ui.state_of(sid);
        if !st.initialized {
            st.initialized = true;
            st.bool_val = false; // paused
            st.int_val = 0;      // flags: bit0=fail_classify, bit1=fail_route, bit2=sample_added
            st.float_val = -1.0; // review_expanded
            st.float_val2 = 1.0; // sample_num
            tr.clock[6] = now;   // start classifying ticket 6 immediately
        } else {
            tr.paused = st.bool_val;
            tr.fail_classify = (st.int_val & 1) != 0;
            tr.fail_route = (st.int_val & 2) != 0;
            tr.sample_added = (st.int_val & 4) != 0;
            tr.review_expanded = st.float_val as i64;
            tr.sample_num = st.float_val2 as i64;
        }
    }
    for i in 0..11 {
        let esid = eid_ci(sid, "entry", i);
        let es .= ui.state_of(esid);
        if !es.initialized {
            es.initialized = true;
            es.int_val = tr.status[i];
            es.float_val = tr.lane[i];
            es.bool_val = tr.route_failed[i];
            es.clock.start_secs = tr.clock[i];
        } else {
            tr.status[i] = es.int_val;
            tr.lane[i] = es.float_val as i64;
            tr.route_failed[i] = es.bool_val;
            tr.clock[i] = es.clock.start_secs;
        }
    }

    let out = render(tr, ui);

    {
        let st .= ui.state_of(sid);
        st.bool_val = tr.paused;
        var flags: i64 = 0;
        if tr.fail_classify { flags = flags | 1; }
        if tr.fail_route { flags = flags | 2; }
        if tr.sample_added { flags = flags | 4; }
        st.int_val = flags;
        st.float_val = tr.review_expanded;
        st.float_val2 = tr.sample_num;
    }
    for i in 0..11 {
        let esid = eid_ci(sid, "entry", i);
        let es .= ui.state_of(esid);
        es.int_val = tr.status[i];
        es.float_val = tr.lane[i];
        es.bool_val = tr.route_failed[i];
        es.clock.start_secs = tr.clock[i];
    }

    out
}
