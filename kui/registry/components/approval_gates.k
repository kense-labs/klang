namespace kui_approval_gates;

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
// ApprovalGates — Stacked deck of pending agent approval gates with summary
// header, peeking stack rims, inline diff/payload preview & edit mode,
// expandable context, held-steps footer, prev/next pager & decided history.
// 1:1 port of upstream `registry/src/components/approval_gates.rs`.
// ---------------------------------------------------------------------------

let STACK_MARK_SVG: const u8[:] = "<rect x=\"3.4\" y=\"1.6\" width=\"9.2\" height=\"3\" rx=\"1.2\" fill=\"currentColor\" opacity=\"0.3\"></rect><rect x=\"2.2\" y=\"3.6\" width=\"11.6\" height=\"3.4\" rx=\"1.3\" fill=\"currentColor\" opacity=\"0.55\"></rect><rect x=\"1\" y=\"6.2\" width=\"14\" height=\"8.2\" rx=\"2\" fill=\"currentColor\"></rect>";
let MINI_CROSS_SVG: const u8[:] = "<path d=\"M4.8 4.8 11.2 11.2M11.2 4.8 4.8 11.2\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\"></path>";

enum GateKind {
    Tool,
    File,
    Agent,
    Message,
}

enum GateStatus {
    Open,
    Approved,
    Edited,
    Rejected,
}

enum GateDecision {
    Approved,
    Edited,
    Rejected,
}

enum GateDiffLineKind {
    Context,
    Add,
    Del,
}

struct GateDiffLine {
    kind: GateDiffLineKind = GateDiffLineKind.Context,
    text: const u8[:] = "",
}

struct GateFileDiff {
    path: const u8[:] = "",
    lines: GateDiffLine[..8] = [],
}

struct ApprovalGate {
    id: const u8[:] = "",
    agent: const u8[:] = "",
    kind: GateKind = GateKind.Tool,
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    reason: const u8[:] = "",
    reason_zh: const u8[:] = "",
    status: GateStatus = GateStatus.Open,
    at: const u8[:] = "",
    input: const u8[:] = "",
    has_diff: bool = false,
    diff: GateFileDiff = GateFileDiff { .. },
    context: const u8[:][..4] = [],
    holds: const u8[:][..4] = [],
}

enum ApprovalGatesEvent {
    Decided,
    ActiveGateChanged,
    DecidedRowToggled,
    Reset,
}

struct ApprovalGates {
    id: const u8[:] = "approval-gates",
    title: const u8[:] = "Approvals",
    title_zh: const u8[:] = "运行审批关卡",
    task: const u8[:] = "Launch the new pricing page",
    task_zh: const u8[:] = "上线新版定价页面",
    live: bool = true,
    gates: ApprovalGate[..6] = [],
    active_open_idx: i64 = 0,
    editing: bool = false,
    context_open: bool = false,
    expanded_decided_mask: i64 = 0,
    toast_code: i64 = 0,
}

fn populate_default_gates(ag: ApprovalGates&) {
    ag.id = "approval-gates";
    ag.title = "Approvals";
    ag.title_zh = "运行审批关卡";
    ag.task = "Launch the new pricing page";
    ag.task_zh = "上线新版定价页面";
    ag.live = true;
    ag.active_open_idx = 0;
    ag.editing = false;
    ag.context_open = false;
    ag.expanded_decided_mask = 0;
    ag.toast_code = 0;
    ag.gates.clear();

    // Gate 0: Approved DB migration
    ag.gates.push(ApprovalGate {
        id: "migrate",
        agent: "Coder",
        kind: GateKind.Tool,
        title: "Run the database migration",
        title_zh: "执行数据库结构迁移",
        reason: "Adds billing_interval column to production subscriptions schema",
        reason_zh: "向生产环境订阅表新增 billing_interval 字段",
        status: GateStatus.Approved,
        at: "6m ago",
        input: "pnpm prisma migrate deploy --schema prisma/billing.prisma",
    });

    // Gate 1: Open pricing.ts file diff
    var g1 = ApprovalGate {
        id: "prices",
        agent: "Coder",
        kind: GateKind.File,
        title: "Change prices in pricing.ts",
        title_zh: "修改 pricing.ts 中的套餐单价",
        reason: "Changes what customers pay from Monday",
        reason_zh: "将直接变更周一零点生效的客户订阅结算价格",
        status: GateStatus.Open,
        at: "1m ago",
        has_diff: true,
    };
    g1.diff.path = "src/billing/pricing.ts";
    g1.diff.lines.push(GateDiffLine { kind: GateDiffLineKind.Context, text: "export const PLANS = {" });
    g1.diff.lines.push(GateDiffLine { kind: GateDiffLineKind.Del, text: "  pro: { seat: 8, annualSeat: 7 }," });
    g1.diff.lines.push(GateDiffLine { kind: GateDiffLineKind.Add, text: "  pro: { seat: 12, annualSeat: 10 }," });
    g1.diff.lines.push(GateDiffLine { kind: GateDiffLineKind.Del, text: "  team: { seat: 16, sso: false }," });
    g1.diff.lines.push(GateDiffLine { kind: GateDiffLineKind.Add, text: "  team: { seat: 20, sso: true }," });
    g1.diff.lines.push(GateDiffLine { kind: GateDiffLineKind.Context, text: "} as const;" });
    g1.context.push("Compared seat pricing across Linear ($10), Notion ($12), and Figma ($15)");
    g1.context.push("Verified Stripe live-mode price IDs in staging checkout");
    g1.holds.push("Deploy to production");
    g1.holds.push("Post to #launch");
    ag.gates.push(g1);

    // Gate 2: Open outbound email to 1,284 trial users
    var g2 = ApprovalGate {
        id: "email-trials",
        agent: "Outreach",
        kind: GateKind.Message,
        title: "Email 1,284 trial users",
        title_zh: "向 1,284 个试用工作区发送通知邮件",
        reason: "Sends external plan announcement to active trial workspaces",
        reason_zh: "向外部活跃试用客户批量发送套餐调整公告",
        status: GateStatus.Open,
        at: "just now",
        input: "To: active-trials@segment.kense.dev (1,284 workspaces)\nSubject: New Pro & Team plans — existing trials keep $8/seat for 90 days",
    };
    g2.context.push("Queried active trial cohorts created within the last 30 days");
    g2.context.push("Excluded 19 enterprise annual contracts");
    g2.holds.push("Enable self-serve upgrade banner");
    ag.gates.push(g2);
}

fn gate_kind_label(ui: kui_ui::Ui&, k: GateKind) -> const u8[:] {
    match k {
        Tool => kui::tr(ui, "Tool call", "工具调用"),
        File => kui::tr(ui, "File change", "文件变更"),
        Agent => kui::tr(ui, "Sub-agent", "子智能体"),
        Message => kui::tr(ui, "Outbound message", "外发消息"),
    }
}

fn status_from_code(c: i64) -> GateStatus {
    match c {
        1 => GateStatus.Approved,
        2 => GateStatus.Edited,
        3 => GateStatus.Rejected,
        _ => GateStatus.Open,
    }
}

fn render(ui: kui_ui::Ui&, ag: ApprovalGates&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs() as f32;
    let is_zh = (ui.chinese || kui::ui_language() == kui::UiLanguage.Chinese);

    // State bitfield:
    // bits 0..1: gate[0] status (default 1=Approved)
    // bits 2..3: gate[1] status (default 0=Open)
    // bits 4..5: gate[2] status (default 0=Open)
    // bit 6: active_open_idx (0 or 1)
    // bit 7: editing
    // bit 8: context_open
    // bits 9..11: expanded_decided_mask (3 bits for 3 gates)
    // bits 12..14: toast_code (0=none, 1=approved, 2=edited, 3=rejected)
    let sid = kui_ui::eid_hash(str(ag.id, "_state"));
    var g0_st: i64 = 1;
    var g1_st: i64 = 0;
    var g2_st: i64 = 0;
    var active_pos: i64 = 0;
    var editing: bool = false;
    var ctx_open: bool = false;
    var exp_mask: i64 = 0;
    var toast_code: i64 = 0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 1; // g0=Approved, g1=Open, g2=Open
        }
        let v = r.int_val;
        g0_st = v & 3;
        g1_st = (v >> 2) & 3;
        g2_st = (v >> 4) & 3;
        active_pos = (v >> 6) & 1;
        editing = ((v >> 7) & 1) != 0;
        ctx_open = ((v >> 8) & 1) != 0;
        exp_mask = (v >> 9) & 7;
        toast_code = (v >> 12) & 7;
    }

    // Collect open gate indices
    var open_idxs: i64[..4] = [];
    if g0_st == 0 { open_idxs.push(0); }
    if g1_st == 0 { open_idxs.push(1); }
    if g2_st == 0 { open_idxs.push(2); }
    if active_pos >= open_idxs.len { active_pos = 0; }

    let eid_replay = kui_ui::eid_hash(str(ag.id, "_replay"));
    let eid_replay2 = kui_ui::eid_hash(str(ag.id, "_replay2"));
    let eid_prev = kui_ui::eid_hash(str(ag.id, "_prev"));
    let eid_next = kui_ui::eid_hash(str(ag.id, "_next"));
    let eid_peek = kui_ui::eid_hash(str(ag.id, "_peek"));
    let eid_ctx = kui_ui::eid_hash(str(ag.id, "_ctx"));
    let eid_edit = kui_ui::eid_hash(str(ag.id, "_edit"));
    let eid_reject = kui_ui::eid_hash(str(ag.id, "_reject"));
    let eid_approve = kui_ui::eid_hash(str(ag.id, "_approve"));

    var dirty = false;

    if ui.was_clicked(eid_replay) || ui.was_clicked(eid_replay2) {
        g0_st = 1; g1_st = 0; g2_st = 0;
        active_pos = 0; editing = false; ctx_open = false; exp_mask = 0; toast_code = 0;
        dirty = true;
    }
    if ui.was_clicked(eid_prev) && open_idxs.len > 1 {
        active_pos = if active_pos == 0 { open_idxs.len - 1 } else { active_pos - 1 };
        editing = false; ctx_open = false;
        dirty = true;
    }
    if (ui.was_clicked(eid_next) || ui.was_clicked(eid_peek)) && open_idxs.len > 1 {
        active_pos = (active_pos + 1) % open_idxs.len;
        editing = false; ctx_open = false;
        dirty = true;
    }
    if ui.was_clicked(eid_ctx) {
        ctx_open = !ctx_open;
        dirty = true;
    }
    if ui.was_clicked(eid_edit) {
        editing = !editing;
        dirty = true;
    }
    if open_idxs.len > 0 {
        let cur_g = open_idxs[active_pos];
        if ui.was_clicked(eid_approve) {
            let new_st = if editing { 2 } else { 1 };
            if cur_g == 0 { g0_st = new_st; } else if cur_g == 1 { g1_st = new_st; } else { g2_st = new_st; }
            toast_code = new_st;
            editing = false; ctx_open = false; active_pos = 0;
            dirty = true;
        }
        if ui.was_clicked(eid_reject) {
            if cur_g == 0 { g0_st = 3; } else if cur_g == 1 { g1_st = 3; } else { g2_st = 3; }
            toast_code = 3;
            editing = false; ctx_open = false; active_pos = 0;
            dirty = true;
        }
    }

    var di_clk: i64 = 0;
    while di_clk < 3 {
        let deid = kui_ui::eid_hash(str(ag.id, "_dec_", di_clk));
        if ui.was_clicked(deid) {
            exp_mask = exp_mask ^ (1 << di_clk);
            dirty = true;
        }
        di_clk = di_clk + 1;
    }

    if dirty {
        let r .= ui.state_of(sid);
        r.int_val = (g0_st & 3)
            | ((g1_st & 3) << 2)
            | ((g2_st & 3) << 4)
            | ((active_pos & 1) << 6)
            | ((if editing { 1 } else { 0 }) << 7)
            | ((if ctx_open { 1 } else { 0 }) << 8)
            | ((exp_mask & 7) << 9)
            | ((toast_code & 7) << 12);
    }

    ag.gates[0].status = status_from_code(g0_st);
    ag.gates[1].status = status_from_code(g1_st);
    ag.gates[2].status = status_from_code(g2_st);
    ag.editing = editing;
    ag.context_open = ctx_open;
    ag.expanded_decided_mask = exp_mask;
    ag.toast_code = toast_code;

    // Recompute open/decided/rejected stats
    open_idxs.clear();
    var any_rejected = false;
    var held_steps: i64 = 0;
    var gi: i64 = 0;
    while gi < ag.gates.len {
        if ag.gates[gi].status == GateStatus.Open {
            open_idxs.push(gi);
            held_steps = held_steps + ag.gates[gi].holds.len;
        } else if ag.gates[gi].status == GateStatus.Rejected {
            any_rejected = true;
        }
        gi = gi + 1;
    }
    if active_pos >= open_idxs.len { active_pos = 0; }
    let decided_n = ag.gates.len - open_idxs.len;
    let decided_f: f32 = decided_n;
    let total_f: f32 = ag.gates.len;
    let prog_frac = if total_f > 0.0 { decided_f / total_f } else { 1.0 };
    let pulse = 0.5 + 0.5 * sin(now * 3.4);

    // Top Summary Card
    let run_pill_c = if any_rejected {
        p.red
    } else if open_idxs.len > 0 {
        p.amber
    } else {
        p.green
    };
    let run_pill_lbl: const u8[:] = if any_rejected {
        kui::tr(ui, "Stopped", "已中止")
    } else if open_idxs.len > 0 {
        kui::tr(ui, "Waiting on you", "等待你审批")
    } else {
        kui::tr(ui, "All clear", "全部通过")
    };

    var run_sub: u8[..96] = [];
    if any_rejected {
        run_sub.append(kui::tr(ui, "Stopped at rejected gate", "已在被拒绝的关卡处停止"));
    } else if open_idxs.len > 0 {
        if is_zh {
            run_sub.append(str("已暂停 — ", held_steps, " 个下游步骤等待 ", open_idxs.len, " 道关卡"));
        } else {
            run_sub.append(str("Paused — ", held_steps, " steps waiting on ", open_idxs.len, " gates"));
        }
    } else {
        run_sub.append(kui::tr(ui, "Complete — all gates cleared", "已完成 — 全部关卡均已处理"));
    }

    var wait_cnt_buf: u8[..16] = [];
    wait_cnt_buf.append(str(open_idxs.len));
    var dec_cnt_buf: u8[..24] = [];
    dec_cnt_buf.append(str(decided_n, "/", ag.gates.len));

    let summary_card = kui_ui::div(ui)
        .w_full()
        .p(14.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(11.0)
        .child(
            kui_ui::div(ui)
                .w_full()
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
                        .gap(9.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .size(28.0)
                                .rounded(8.0)
                                .bg(run_pill_c.with_alpha(0.13))
                                .flex_row()
                                .items_center()
                                .justify_center()
                                .child(kui_ui::svg_el(ui, STACK_MARK_SVG, 15.0, 16.0, run_pill_c))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_col()
                                .gap(1.0)
                                .child(
                                    kui_ui::div(ui).flex_row().items_center().gap(7.0)
                                        .child(kui_ui::text_el(ui, kui::tr(ui, ag.title, ag.title_zh)).text_size(14.0).font_semibold().text_color(p.strong))
                                        .child(kui_ui::text_el(ui, str("· ", kui::tr(ui, ag.task, ag.task_zh))).text_size(12.0).text_color(p.muted))
                                )
                                .child(kui_ui::text_el(ui, run_sub).text_size(11.5).text_color(p.muted))
                        )
                )
                .child(
                    kui_ui::div(ui)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .gap(7.0)
                        .child(
                            kui_ui::div(ui)
                                .px_pad(8.0)
                                .py_pad(3.0)
                                .rounded(999.0)
                                .bg(run_pill_c.with_alpha(0.14))
                                .flex_row()
                                .items_center()
                                .gap(5.0)
                                .child(kui_ui::div(ui).size(6.0).rounded(999.0).bg(run_pill_c.with_alpha(if open_idxs.len > 0 && !any_rejected { 0.55 + 0.45 * pulse } else { 0.95 })))
                                .child(kui_ui::text_el(ui, run_pill_lbl).text_size(11.0).font_medium().text_color(run_pill_c).whitespace_nowrap())
                        )
                        .child(
                            kui_ui::div(ui)
                                .id_u64(eid_replay)
                                .px_pad(8.0)
                                .py_pad(4.0)
                                .rounded(7.0)
                                .bg(if ui.is_hovered(eid_replay) { p.hover } else { p.chip })
                                .border_1()
                                .border_color(p.line)
                                .flex_row()
                                .items_center()
                                .gap(4.5)
                                .cursor_pointer()
                                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 11.0, p.ink))
                                .child(kui_ui::text_el(ui, kui::tr(ui, "Replay", "重置")).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        )
                )
        )
        .child(
            kui_ui::div(ui)
                .w_full()
                .flex_row()
                .items_center()
                .gap(16.0)
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "WAITING ON YOU", "待你处理")).text_size(9.5).font_semibold().text_color(p.faint))
                        .child(kui_ui::text_el(ui, wait_cnt_buf).text_size(14.0).font_bold().text_color(if open_idxs.len > 0 { p.amber } else { p.green }))
                )
                .child(
                    kui_ui::div(ui).flex_col().gap(1.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "DECIDED", "已决定")).text_size(9.5).font_semibold().text_color(p.faint))
                        .child(kui_ui::text_el(ui, dec_cnt_buf).text_size(14.0).font_bold().text_color(p.strong))
                )
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, "RUN", "运行状态")).text_size(9.5).font_semibold().text_color(p.faint))
                        .child(kui::pro_spring_bar(ui, prog_frac, run_pill_c, 5.0))
                )
        );

    var root = kui_ui::div(ui)
        .w_full()
        .max_w(580.0)
        .flex_col()
        .gap(12.0)
        .child(summary_card);

    // Physical Stacked Open Gate Deck OR Cleared/Stopped card
    if open_idxs.len > 0 && !any_rejected {
        let front_idx = open_idxs[active_pos];
        let fg .= ag.gates[front_idx];
        let agent_seed: const u8[:] = if front_idx == 2 { "gpt outreach" } else { "claude coder" };

        var deck_wrap = kui_ui::div(ui).w_full().flex_col().items_center().gap(0.0);

        // Peeking card rim behind active front card when >1 open gates remain
        if open_idxs.len > 1 {
            let next_g_idx = open_idxs[(active_pos + 1) % open_idxs.len];
            let ng .= ag.gates[next_g_idx];
            let peek_rim = kui_ui::div(ui)
                .id_u64(eid_peek)
                .w_full()
                .px_pad(16.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(12.0)
                        .py_pad(6.0)
                        .rounded(9.0)
                        .bg(p.subtle)
                        .border_1()
                        .border_color(p.line)
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .child(kui_ui::text_el(ui, str(ng.agent, " · ", kui::tr(ui, ng.title, ng.title_zh))).text_size(11.0).text_color(p.muted))
                        .child(kui_ui::text_el(ui, gate_kind_label(ui, ng.kind)).text_size(10.0).text_color(p.faint).whitespace_nowrap())
                );
            deck_wrap = deck_wrap.child(peek_rim);
        }

        // Front approval card
        var front = kui_ui::div(ui)
            .w_full()
            .p(15.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(p.amber.with_alpha(0.45))
            .flex_col()
            .gap(11.0)
            .child(
                kui_ui::div(ui)
                    .w_full()
                    .flex_row()
                    .items_center()
                    .justify_between()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .flex_1()
                            .min_w(0.0)
                            .flex_row()
                            .items_center()
                            .gap(9.0)
                            .child(kui::pro_agent_avatar(ui, agent_seed, 28.0))
                            .child(
                                kui_ui::div(ui)
                                    .flex_1()
                                    .min_w(0.0)
                                    .flex_col()
                                    .gap(1.0)
                                    .child(kui_ui::text_el(ui, kui::tr(ui, fg.title, fg.title_zh)).text_size(13.5).font_semibold().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, str(fg.agent, " · ", gate_kind_label(ui, fg.kind), " · ", fg.at)).text_size(11.0).text_color(p.muted))
                            )
                    )
                    .child(
                        kui_ui::div(ui)
                            .flex_none()
                            .px_pad(7.5)
                            .py_pad(2.5)
                            .rounded(999.0)
                            .bg(p.amber.with_alpha(0.14))
                            .flex_row()
                            .items_center()
                            .gap(4.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Lock, 10.0, p.amber))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Blocking", "阻塞中")).text_size(10.5).font_medium().text_color(p.amber).whitespace_nowrap())
                    )
            )
            .child(kui_ui::text_el(ui, kui::tr(ui, fg.reason, fg.reason_zh)).text_size(12.0).text_color(p.ink));

        // Diff viewer OR Payload box
        if fg.has_diff {
            var diff_box = kui_ui::div(ui)
                .w_full()
                .rounded(8.0)
                .bg(p.subtle)
                .border_1()
                .border_color(p.line)
                .flex_col()
                .overflow_hidden()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(10.0)
                        .py_pad(5.5)
                        .border_b_1()
                        .border_color(p.line)
                        .child(kui_ui::text_el(ui, fg.diff.path).text_size(11.0).font_medium().text_color(p.muted))
                );
            var li: i64 = 0;
            while li < fg.diff.lines.len {
                let dl_item .= fg.diff.lines[li];
                let row_bg = match dl_item.kind {
                    Add => p.green.with_alpha(0.12),
                    Del => p.red.with_alpha(0.11),
                    Context => kgpui::transparent_black(),
                };
                let txt_c = match dl_item.kind {
                    Add => p.green,
                    Del => p.red,
                    Context => p.muted,
                };
                let prefix: const u8[:] = match dl_item.kind {
                    Add => "+ ",
                    Del => "− ",
                    Context => "  ",
                };
                diff_box = diff_box.child(
                    kui_ui::div(ui)
                        .w_full()
                        .px_pad(10.0)
                        .py_pad(2.5)
                        .bg(row_bg)
                        .child(kui_ui::text_el(ui, str(prefix, dl_item.text)).text_size(11.0).text_color(txt_c))
                );
                li = li + 1;
            }
            front = front.child(diff_box);
        } else if fg.input.len > 0 {
            front = front.child(
                kui_ui::div(ui)
                    .w_full()
                    .p(10.0)
                    .rounded(8.0)
                    .bg(p.subtle)
                    .border_1()
                    .border_color(p.line)
                    .child(kui_ui::text_el(ui, fg.input).text_size(11.5).text_color(p.ink))
            );
        }

        // Inline Edit mode callout
        if editing {
            front = front.child(
                kui_ui::div(ui)
                    .w_full()
                    .p(10.0)
                    .rounded(8.0)
                    .bg(p.blue.with_alpha(0.08))
                    .border_1()
                    .border_color(p.blue.with_alpha(0.32))
                    .flex_col()
                    .gap(4.0)
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Edit parameters before approving · ⌘↵ to confirm", "批准前修改参数或指令  ·  按 ⌘↵ 确认")).text_size(10.5).font_medium().text_color(p.blue))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Override: Keep existing trial cohorts grandfathered at $8/seat until Q3.", "覆盖指令：保留现有试用工作区按 $8/席位延展至第三季度。")).text_size(11.5).text_color(p.strong))
            );
        }

        // Expandable Full Context toggle
        if fg.context.len > 0 {
            var ctx_wrap = kui_ui::div(ui).w_full().flex_col().gap(5.0).child(
                kui_ui::div(ui)
                    .id_u64(eid_ctx)
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .cursor_pointer()
                    .child(kui::pro_icon(ui, if ctx_open { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 11.0, p.muted))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Full context", "完整上下文")).text_size(11.5).font_medium().text_color(p.muted))
            );
            if ctx_open {
                var ci: i64 = 0;
                while ci < fg.context.len {
                    ctx_wrap = ctx_wrap.child(
                        kui_ui::div(ui).pl(16.0).child(kui_ui::text_el(ui, str("• ", fg.context[ci])).text_size(11.0).text_color(p.muted))
                    );
                    ci = ci + 1;
                }
            }
            front = front.child(ctx_wrap);
        }

        // Action buttons: Edit / Reject / Approve
        let actions = kui_ui::div(ui)
            .w_full()
            .pt(4.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_edit)
                    .flex_none()
                    .px_pad(10.0)
                    .py_pad(5.5)
                    .rounded(7.0)
                    .bg(if ui.is_hovered(eid_edit) { p.hover } else { p.chip })
                    .border_1()
                    .border_color(p.line)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, if editing { kui::tr(ui, "Cancel", "取消编辑") } else { kui::tr(ui, "Edit", "修改后批准") }).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(7.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_reject)
                            .flex_none()
                            .px_pad(11.0)
                            .py_pad(5.5)
                            .rounded(7.0)
                            .bg(if ui.is_hovered(eid_reject) { p.red.with_alpha(0.18) } else { p.red.with_alpha(0.10) })
                            .border_1()
                            .border_color(p.red.with_alpha(0.28))
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Reject", "拒绝")).text_size(11.5).font_medium().text_color(p.red).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_approve)
                            .flex_none()
                            .px_pad(13.0)
                            .py_pad(5.5)
                            .rounded(7.0)
                            .bg(p.blue)
                            .cursor_pointer()
                            .child(kui_ui::text_el(ui, if editing { kui::tr(ui, "Approve changes", "按修改批准") } else { kui::tr(ui, "Approve", "批准") }).text_size(11.5).font_medium().text_color(kgpui::white()).whitespace_nowrap())
                    )
            );
        front = front.child(actions);

        // Held steps & pager footer
        var holds_buf: u8[..96] = [];
        if is_zh {
            holds_buf.append(str("阻塞 ", fg.holds.len, " 个下游步骤："));
        } else {
            holds_buf.append(str("Holds ", fg.holds.len, " steps: "));
        }
        var hi: i64 = 0;
        while hi < fg.holds.len {
            if hi > 0 { holds_buf.append(", "); }
            holds_buf.append(fg.holds[hi]);
            hi = hi + 1;
        }
        var pager_buf: u8[..24] = [];
        pager_buf.append(str(active_pos + 1, " / ", open_idxs.len));

        let footer = kui_ui::div(ui)
            .w_full()
            .pt(8.0)
            .px_pad(4.0)
            .flex_row()
            .items_center()
            .justify_between()
            .gap(8.0)
            .child(kui_ui::text_el(ui, holds_buf).text_size(11.0).text_color(p.muted))
            .child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(5.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_prev)
                            .size(22.0)
                            .rounded(6.0)
                            .bg(p.chip)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 11.0, p.ink))
                    )
                    .child(kui_ui::text_el(ui, pager_buf).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                    .child(
                        kui_ui::div(ui)
                            .id_u64(eid_next)
                            .size(22.0)
                            .rounded(6.0)
                            .bg(p.chip)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .justify_center()
                            .cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 11.0, p.ink))
                    )
            );

        deck_wrap = deck_wrap.child(front).child(footer);
        root = root.child(deck_wrap);
    } else {
        // All clear or Stopped state card
        let clr_c = if any_rejected { p.red } else { p.green };
        let end_title: const u8[:] = if any_rejected {
            kui::tr(ui, "Run stopped at rejected gate", "运行已在拒绝关卡处停止")
        } else {
            kui::tr(ui, "All approval gates cleared", "所有审批关卡均已放行")
        };
        let end_sub: const u8[:] = if any_rejected {
            kui::tr(ui, "Downstream steps guarded by the rejected gate did not execute.", "受拒绝关卡保护的下游步骤均未执行。")
        } else {
            kui::tr(ui, "Downstream deploy and launch steps are unblocked and resuming.", "下游部署与发布步骤已解除阻塞并继续执行。")
        };
        let done_card = kui_ui::div(ui)
            .w_full()
            .p(16.0)
            .rounded(12.0)
            .bg(p.card)
            .border_1()
            .border_color(clr_c.with_alpha(0.35))
            .flex_row()
            .items_center()
            .justify_between()
            .gap(10.0)
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .gap(3.0)
                    .child(kui_ui::text_el(ui, end_title).text_size(13.5).font_semibold().text_color(clr_c))
                    .child(kui_ui::text_el(ui, end_sub).text_size(11.5).text_color(p.muted))
            )
            .child(
                kui_ui::div(ui)
                    .id_u64(eid_replay2)
                    .flex_none()
                    .px_pad(11.0)
                    .py_pad(6.0)
                    .rounded(7.0)
                    .bg(p.chip)
                    .border_1()
                    .border_color(p.line)
                    .cursor_pointer()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Replay stack", "重新演示审批栈")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        root = root.child(done_card);
    }

    // Decided History Section
    var decided_card = kui_ui::div(ui)
        .w_full()
        .p(12.0)
        .rounded(12.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .flex_col()
        .gap(7.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "DECIDED", "已决定记录")).text_size(10.5).font_semibold().text_color(p.faint));

    var di: i64 = 0;
    while di < ag.gates.len {
        let g .= ag.gates[di];
        if g.status != GateStatus.Open {
            let deid = kui_ui::eid_hash(str(ag.id, "_dec_", di));
            let is_exp = ((exp_mask >> di) & 1) != 0;
            let st_c = match g.status {
                Approved => p.green,
                Edited => p.blue,
                Rejected => p.red,
                Open => p.muted,
            };
            let st_lbl: const u8[:] = match g.status {
                Approved => kui::tr(ui, "Approved", "已批准"),
                Edited => kui::tr(ui, "Edited", "已修改批准"),
                Rejected => kui::tr(ui, "Stopped the run", "已中止运行"),
                Open => "",
            };

            var drow = kui_ui::div(ui)
                .id_u64(deid)
                .w_full()
                .px_pad(10.0)
                .py_pad(7.5)
                .rounded(8.0)
                .bg(if ui.is_hovered(deid) { p.hover } else { p.subtle })
                .border_1()
                .border_color(p.line)
                .flex_col()
                .gap(6.0)
                .cursor_pointer()
                .child(
                    kui_ui::div(ui)
                        .w_full()
                        .flex_row()
                        .items_center()
                        .justify_between()
                        .gap(8.0)
                        .child(
                            kui_ui::div(ui)
                                .flex_1()
                                .min_w(0.0)
                                .flex_row()
                                .items_center()
                                .gap(7.0)
                                .child(
                                    kui_ui::div(ui)
                                        .flex_none()
                                        .size(16.0)
                                        .rounded(999.0)
                                        .bg(st_c.with_alpha(0.16))
                                        .flex_row()
                                        .items_center()
                                        .justify_center()
                                        .child(if g.status == GateStatus.Rejected {
                                            kui_ui::svg_el(ui, MINI_CROSS_SVG, 11.0, 16.0, st_c)
                                        } else {
                                            kui::pro_icon(ui, kui::ProIcon.Check, 10.0, st_c)
                                        })
                                )
                                .child(kui_ui::text_el(ui, kui::tr(ui, g.title, g.title_zh)).text_size(12.0).font_medium().text_color(p.ink))
                        )
                        .child(
                            kui_ui::div(ui)
                                .flex_none()
                                .flex_row()
                                .items_center()
                                .gap(6.0)
                                .child(kui_ui::text_el(ui, st_lbl).text_size(11.0).font_medium().text_color(st_c).whitespace_nowrap())
                                .child(kui_ui::text_el(ui, g.at).text_size(10.5).text_color(p.faint).whitespace_nowrap())
                        )
                );

            if is_exp {
                let payload_txt: const u8[:] = if g.input.len > 0 { g.input } else { kui::tr(ui, g.reason, g.reason_zh) };
                drow = drow.child(
                    kui_ui::div(ui)
                        .w_full()
                        .p(8.0)
                        .rounded(6.0)
                        .bg(p.card)
                        .border_1()
                        .border_color(p.line)
                        .child(kui_ui::text_el(ui, payload_txt).text_size(10.5).text_color(p.muted))
                );
            }
            decided_card = decided_card.child(drow);
        }
        di = di + 1;
    }
    root = root.child(decided_card);

    if toast_code != 0 {
        let tmsg: const u8[:] = match toast_code {
            1 => kui::tr(ui, "Approved · next gate ready", "已批准 · 下一张待审卡就绪"),
            2 => kui::tr(ui, "Approved with your changes", "已按修改内容批准"),
            _ => kui::tr(ui, "Rejected · downstream steps halted", "已拒绝 · 下游步骤已中止"),
        };
        let tc = if toast_code == 3 { p.red } else if toast_code == 2 { p.blue } else { p.green };
        root = root.child(kui::pro_toast_banner(ui, tmsg, tc));
    }

    root
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    var ag = ApprovalGates { .. };
    populate_default_gates(ag);
    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .child(render(ui, ag))
}
