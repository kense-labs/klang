// AgentMonitor — Supervisory card for a working agent with tool time strip, approval gate, and fold bar.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_monitor.rs.

namespace kui_agent_monitor;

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

let FOLD_IN_SVG: const u8[:] = "<path d=\"m5 3 3 3 3-3M5 13l3-3 3 3\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let FOLD_OUT_SVG: const u8[:] = "<path d=\"m5 6 3-3 3 3M5 10l3 3 3-3\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let EXT_LOG_SVG: const u8[:] = "<path d=\"M5.5 10.5 10.75 5.25M6 5h4.75v4.75\" stroke=\"currentColor\" stroke-width=\"1.5\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";

enum AgentMonitorEvent {
    Approved,
    Denied,
    Paused,
    Resumed,
    Cancelled,
    Retried,
    OpenLog,
    FoldChanged,
    StepInspected,
}

enum MonitorState {
    Idle,
    Running,
    Waiting,
    Paused,
    Finished,
    Failed,
    Cancelled,
}

enum MonitorStepKind {
    Read,
    Search,
    Edit,
    Run,
    Think,
    Web,
}

enum MonitorStepState {
    Queued,
    Running,
    Done,
    Failed,
}

struct MonitoredAgent {
    name: const u8[:] = "",
    role: const u8[:] = "",
    role_zh: const u8[:] = "",
    provider: const u8[:] = "",
}

struct MonitorStep {
    id: const u8[:] = "",
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
    app: const u8[:] = "",
    tool_name: const u8[:] = "",
    kind: MonitorStepKind = MonitorStepKind.Run,
    state: MonitorStepState = MonitorStepState.Done,
    took_ms: i64 = 1500,
    detail: const u8[:] = "",
    detail_zh: const u8[:] = "",
    output: const u8[:] = "",
}

struct MonitorAsk {
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    command: const u8[:] = "",
    app: const u8[:] = "",
}

struct MonitorOutcome {
    added: i64 = 142,
    removed: i64 = 28,
    files: i64 = 6,
    has_diff: bool = true,
    note: const u8[:] = "",
    note_zh: const u8[:] = "",
}

root struct AgentMonitor {
    id_str: const u8[:] = "release-monitor",
    state: MonitorState = MonitorState.Waiting,
    agent: MonitoredAgent = MonitoredAgent { .. },
    steps: MonitorStep[>..] = [],
    ask: MonitorAsk = MonitorAsk { .. },
    has_ask: bool = true,
    outcome: MonitorOutcome = MonitorOutcome { .. },
    has_outcome: bool = true,
    error_msg: const u8[:] = "",
    base_cost: f32 = 0.042,
    base_elapsed_secs: i64 = 8,
    folded: bool = false,
    log_open: bool = false,
    open_step_idx: i64 = -1,
    hovered_step_idx: i64 = -1,
    loading: bool = false,
    empty: bool = false,
    started_at: f32 = 0.0,
    approved_at: f32 = -1.0,
}

fn state_to_i64(st: MonitorState) -> i64 {
    match st {
        Idle => 0,
        Running => 1,
        Waiting => 2,
        Paused => 3,
        Finished => 4,
        Failed => 5,
        Cancelled => 6,
    }
}

fn state_from_i64(v: i64) -> MonitorState {
    if v == 0 { return MonitorState.Idle; }
    if v == 1 { return MonitorState.Running; }
    if v == 3 { return MonitorState.Paused; }
    if v == 4 { return MonitorState.Finished; }
    if v == 5 { return MonitorState.Failed; }
    if v == 6 { return MonitorState.Cancelled; }
    MonitorState.Waiting
}

fn state_pill_label(ui: const kui_ui::Ui&, st: MonitorState) -> const u8[:] {
    match st {
        Idle => kui::tr(ui, "Idle", "空闲"),
        Running => kui::tr(ui, "Running", "运行中"),
        Waiting => kui::tr(ui, "Needs you", "待审批"),
        Paused => kui::tr(ui, "Paused", "已暂停"),
        Finished => kui::tr(ui, "Finished", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
        Cancelled => kui::tr(ui, "Cancelled", "已取消"),
    }
}

fn state_pill_bg(st: MonitorState, p: kui::ProPalette) -> kgpui::Hsla {
    match st {
        Running => p.accent_soft,
        Waiting => p.amber_soft,
        Finished => p.green_soft,
        Failed => p.red_soft,
        _ => p.chip,
    }
}

fn state_pill_fg(st: MonitorState, p: kui::ProPalette) -> kgpui::Hsla {
    match st {
        Running => p.accent_info,
        Waiting => p.amber_ink,
        Finished => p.green_ink,
        Failed => p.red_ink,
        _ => p.muted,
    }
}

fn step_kind_icon(k: MonitorStepKind) -> kui::ProIcon {
    match k {
        Read => kui::ProIcon.PageDoc,
        Search => kui::ProIcon.Search,
        Edit => kui::ProIcon.Code,
        Run => kui::ProIcon.Terminal,
        Think => kui::ProIcon.Sparkles,
        Web => kui::ProIcon.Globe,
    }
}

fn format_step_duration(ms: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if ms < 10000 {
        let whole = ms / 1000;
        let tenth = (ms % 1000) / 100;
        out.append(str(whole, ".", tenth, "s"));
    } else if ms < 60000 {
        out.append(str(ms / 1000, "s"));
    } else {
        let secs = ms / 1000;
        let m = secs / 60;
        let s = secs % 60;
        if s < 10 { out.append(str(m, ":0", s)); } else { out.append(str(m, ":", s)); }
    }
    out
}

fn format_live_clock(secs: i64) -> u8[..24] {
    var out: u8[..24] = [];
    let clamped = if secs < 0 { 0 } else { secs };
    let m = clamped / 60;
    let s = clamped % 60;
    if s < 10 { out.append(str(m, ":0", s)); } else { out.append(str(m, ":", s)); }
    out
}

fn format_cost_usd(cost: f32, decimals: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if decimals == 2 {
        let cents = (cost * 100.0 + 0.5) as i64;
        let d = cents / 100;
        let c = cents % 100;
        if c < 10 { out.append(str("$", d, ".0", c)); } else { out.append(str("$", d, ".", c)); }
    } else {
        let mills = (cost * 1000.0 + 0.5) as i64;
        let d = mills / 1000;
        let r = mills % 1000;
        if r < 10 { out.append(str("$", d, ".00", r)); }
        else if r < 100 { out.append(str("$", d, ".0", r)); }
        else { out.append(str("$", d, ".", r)); }
    }
    out
}

fn populate_default_monitor(am: AgentMonitor&) {
    am.agent = MonitoredAgent {
        name: "Claude Opus 5.5",
        role: "Release agent · web-app v3.2",
        role_zh: "发布智能体 · web-app v3.2",
        provider: "claude",
    };
    am.ask = MonitorAsk {
        title: "Ready to ship release",
        title_zh: "准备发布正式版本",
        command: "gh release create v3.2.0 --latest --notes-file RELEASE.md",
        app: "github",
    };
    am.has_ask = true;
    am.outcome = MonitorOutcome {
        added: 142, removed: 28, files: 6, has_diff: true,
        note: "v3.2.0 is live · 14 changes shipped",
        note_zh: "v3.2.0 已上线 · 共交付 14 项变更",
    };
    am.has_outcome = true;
    am.steps.clear();
    am.steps.push(MonitorStep {
        id: "issues", label: "Collected 14 issues", label_zh: "收集 14 个里程碑问题",
        app: "linear", tool_name: "Linear", kind: MonitorStepKind.Read, state: MonitorStepState.Done, took_ms: 1800,
        detail: "Queried closed milestone issues tagged for web-app v3.2.",
        detail_zh: "查询 web-app v3.2 里程碑下已关闭的全部问题单。",
        output: "linear issues list --milestone v3.2 -> 14 closed",
    });
    am.steps.push(MonitorStep {
        id: "diff", label: "Compared v3.1…main", label_zh: "比对 v3.1…main 提交差异",
        app: "github", tool_name: "GitHub", kind: MonitorStepKind.Search, state: MonitorStepState.Done, took_ms: 2400,
        detail: "Inspected 28 merged commits and verified CI checks on main.",
        detail_zh: "检查 28 次合入提交并核验主干 CI 状态。",
        output: "gh api repos/kense/web-app/compare/v3.1.0...main -> +142 -28",
    });
    am.steps.push(MonitorStep {
        id: "notes", label: "Drafted release notes", label_zh: "撰写版本发布说明",
        app: "notion", tool_name: "Notion", kind: MonitorStepKind.Edit, state: MonitorStepState.Done, took_ms: 3100,
        detail: "Grouped highlights, breaking changes, and contributor credits into RELEASE.md.",
        detail_zh: "将核心特性、变更项与贡献者整理生成 RELEASE.md。",
        output: "notion page export release-v3-2 -> RELEASE.md (64 lines)",
    });
    am.steps.push(MonitorStep {
        id: "ship", label: "Publishing release v3.2.0", label_zh: "发布正式版 v3.2.0",
        app: "github", tool_name: "GitHub", kind: MonitorStepKind.Run, state: MonitorStepState.Queued, took_ms: 2100,
        detail: "Created annotated tag v3.2.0 and uploaded signed release artifacts.",
        detail_zh: "创建签名标签 v3.2.0 并上传构建产物。",
        output: "gh release create v3.2.0 --latest -> https://github.com/kense/web-app/releases/v3.2.0",
    });
    am.steps.push(MonitorStep {
        id: "announce", label: "Posted ship note to #releases", label_zh: "向 #releases 频道同步上线通知",
        app: "slack", tool_name: "Slack", kind: MonitorStepKind.Web, state: MonitorStepState.Queued, took_ms: 1200,
        detail: "Notified engineering and support channels with the v3.2 changelog link.",
        detail_zh: "向研发与支持频道发送 v3.2 更新日志摘要。",
        output: "slack chat.postMessage #releases -> ts 1732409812.0042",
    });
}

fn sync_step_states_for_run(am: AgentMonitor&) {
    let n = am.steps.len;
    if am.state == MonitorState.Finished {
        for i in 0..n { am.steps[i].state = MonitorStepState.Done; }
    } else if am.state == MonitorState.Running || am.state == MonitorState.Paused {
        for i in 0..n {
            if i < 3 { am.steps[i].state = MonitorStepState.Done; }
            else if i == 3 { am.steps[i].state = MonitorStepState.Running; }
            else { am.steps[i].state = MonitorStepState.Queued; }
        }
    } else {
        for i in 0..n {
            if i < 3 { am.steps[i].state = MonitorStepState.Done; }
            else { am.steps[i].state = MonitorStepState.Queued; }
        }
    }
}

fn render_step_mark(ui: kui_ui::Ui&, st: MonitorStep, side: f32, p: kui::ProPalette) -> kui_ui::El {
    if st.app.len > 0 {
        return kui::pro_app_tile(ui, st.app, side);
    }
    let rad = clamp(side * 0.28, 4.0, 6.0);
    let ico_sz = max(side * 0.62, 10.0);
    kui_ui::div(ui)
        .size(side).flex_none()
        .rounded(rad).bg(p.card).border_1().border_color(p.line)
        .flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, step_kind_icon(st.kind), ico_sz, p.muted))
}

fn render_fact_cell(ui: kui_ui::Ui&, lbl: const u8[:], val: const u8[:], val_col: kgpui::Hsla, lbl_col: kgpui::Hsla, left_bdr: bool, line_col: kgpui::Hsla) -> kui_ui::El {
    var cell = kui_ui::div(ui)
        .flex_1().min_w(0.0)
        .px_pad(7.5).py_pad(5.0)
        .flex_col().gap(1.0);
    if left_bdr {
        cell = cell.border_l_1().border_color(line_col);
    }
    cell
        .child(kui_ui::text_el(ui, lbl).text_size(10.0).text_color(lbl_col).whitespace_nowrap())
        .child(kui_ui::text_el(ui, val).text_size(11.5).font_medium().text_color(val_col).whitespace_nowrap())
}

fn u64_action_btn(ui: kui_ui::Ui&, eid: u64, label: const u8[:], ico: kui::ProIcon, has_icon: bool, style: kui::ProBtnStyle, p: kui::ProPalette) -> kui_ui::El, bool {
    let clicked = ui.was_clicked(eid);
    let hovered = ui.is_hovered(eid);
    var bg = p.card;
    var fg = p.ink;
    var bdr = p.line_strong;
    if style == kui::ProBtnStyle.Primary {
        bg = if hovered { kui::pro_mix_color(p.ink, p.card, 0.12) } else { p.ink };
        fg = if p.dark { kui_ui::rgb(0x09090b) } else { kui_ui::rgb(0xffffff) };
        bdr = bg;
    } else if style == kui::ProBtnStyle.Ghost {
        bg = if hovered { p.hover } else { kgpui::transparent_black() };
        fg = p.muted;
        bdr = kgpui::transparent_black();
    } else {
        bg = if hovered { p.hover } else { p.card };
        fg = p.ink;
        bdr = p.line_strong;
    }
    var btn = kui_ui::div(ui)
        .id_u64(eid)
        .h(26.0).px_pad(9.0).rounded(7.0)
        .bg(bg).border_1().border_color(bdr)
        .flex_row().items_center().gap(5.0).flex_none()
        .cursor_pointer();
    if has_icon {
        btn = btn.child(kui::pro_icon(ui, ico, 12.0, fg).flex_none());
    }
    btn = btn.child(kui_ui::text_el(ui, label).text_size(12.0).font_medium().text_color(fg).whitespace_nowrap());
    return btn, clicked;
}

fn slide_f32(ui: kui_ui::Ui&, id: u64, target: f32, dur: f32) -> f32 {
    let r .= ui.state_of(id);
    if !r.initialized {
        r.initialized = true;
        r.primary_slide = kui_ui::slide_new(target);
        return target;
    }
    r.primary_slide.duration(target, dur, false);
    let v, _, _ = r.primary_slide.sample(kui_ui::now_secs());
    v
}

fn render(ui: kui_ui::Ui&, am: AgentMonitor&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(am.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let zh = kui::tr(ui, "en", "zh") == "zh";

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let lane_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf4f4f5) };

    let run_delta = if am.approved_at >= 0.0 { max(0.0, now_s - am.approved_at) } else { 0.0 };
    if am.state == MonitorState.Running && am.approved_at >= 0.0 && run_delta > 6.5 {
        am.state = MonitorState.Finished;
        sync_step_states_for_run(am);
    }

    let live_ticking = am.state == MonitorState.Running || am.state == MonitorState.Waiting;
    let raw_elapsed = max(0.0, now_s - am.started_at);
    let elapsed_s: f32 = if am.state == MonitorState.Finished {
        19.0
    } else if am.state == MonitorState.Running || am.state == MonitorState.Waiting {
        am.base_elapsed_secs + raw_elapsed
    } else {
        am.base_elapsed_secs * 1.0
    };
    let live_cost: f32 = if am.state == MonitorState.Running {
        am.base_cost + run_delta * 0.002
    } else if am.state == MonitorState.Finished {
        am.base_cost + 0.013
    } else {
        am.base_cost
    };

    let pill_bg = state_pill_bg(am.state, p);
    let pill_fg = state_pill_fg(am.state, p);
    let pill_lbl = state_pill_label(ui, am.state);
    let clock_buf = format_live_clock(elapsed_s as i64);
    let cost_buf = format_cost_usd(live_cost, if am.folded { 2 } else { 3 });

    // Folded slim supervisory bar
    if am.folded {
        let unfold_eid = kui_ui::eid_child(base_eid, "folded-bar");
        if ui.was_clicked(unfold_eid) { am.folded = false; }
        let bar_hov = ui.is_hovered(unfold_eid);
        let lead_mark = if am.agent.provider.len > 0 {
            kui::pro_app_tile(ui, am.agent.provider, 24.0)
        } else {
            kui::pro_agent_avatar(ui, am.agent.name, 24.0)
        };

        var tools_stack = kui_ui::div(ui).flex_row().items_center().flex_none();
        var used_cnt: i64 = 0;
        let sn = am.steps.len;
        for i in 0..sn {
            let st = am.steps[i];
            if st.state == MonitorStepState.Done || st.state == MonitorStepState.Running {
                var dup = false;
                for j in 0..i {
                    let prev = am.steps[j];
                    if (prev.state == MonitorStepState.Done || prev.state == MonitorStepState.Running) && prev.app == st.app && st.app.len > 0 {
                        dup = true;
                    }
                }
                if !dup {
                    let t_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "ftool"), used_cnt);
                    let t_hov = ui.is_hovered(t_eid);
                    let lift = slide_f32(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "flift"), used_cnt), if t_hov { -3.0 } else { 0.0 }, 0.16);
                    var wrap = kui_ui::div(ui).id_u64(t_eid).flex_none().mt(lift);
                    if used_cnt > 0 { wrap = wrap.ml(-5.0); }
                    wrap = wrap.child(render_step_mark(ui, st, 22.0, p));
                    tools_stack = tools_stack.child(wrap);
                    used_cnt += 1;
                }
            }
        }

        let bar = kui_ui::div(ui)
            .id_u64(unfold_eid)
            .h(44.0).pl(10.0).pr(12.0).rounded(13.0)
            .bg(if bar_hov { p.subtle } else { card_bg })
            .border_1().border_color(if bar_hov { p.line_strong } else { p.line })
            .flex_row().items_center().gap(10.0).cursor_pointer()
            .child(lead_mark)
            .child(kui_ui::text_el(ui, am.agent.name).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
            .child(tools_stack)
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none()
                    .child(kui_ui::text_el(ui, str(clock_buf, " ·")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, cost_buf).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui)
                    .h(22.0).px_pad(7.0).rounded(6.0).bg(pill_bg)
                    .flex_row().items_center().flex_none()
                    .child(kui_ui::text_el(ui, pill_lbl).text_size(11.5).font_medium().text_color(pill_fg).whitespace_nowrap())
            )
            .child(kui_ui::svg_el(ui, FOLD_OUT_SVG, 12.0, 16.0, p.muted));

        return kui_ui::div(ui).id_u64(base_eid).w_full().py_pad(24.0).flex_col().items_center().child(bar);
    }

    // Expanded Supervisory Card
    let fold_eid = kui_ui::eid_child(base_eid, "fold-away-btn");
    if ui.was_clicked(fold_eid) { am.folded = true; }
    let fold_hov = ui.is_hovered(fold_eid);
    let breathe = if live_ticking { 0.55 + 0.45 * abs(sin(now_s * 3.8)) } else { 1.0 };

    let agent_mark = if am.agent.provider.len > 0 {
        kui::pro_app_tile(ui, am.agent.provider, 26.0)
    } else {
        kui::pro_agent_avatar(ui, am.agent.name, 26.0)
    };
    let role_str: const u8[:] = if zh && am.agent.role_zh.len > 0 { am.agent.role_zh } else { am.agent.role };

    let pill_indicator = if am.state == MonitorState.Finished {
        kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.green)
    } else {
        kui_ui::div(ui).size(6.0).rounded(2.0).bg(pill_fg.with_alpha(breathe)).flex_none()
    };

    let top_row = kui_ui::div(ui)
        .w_full().flex_row().items_center().gap(8.0)
        .child(agent_mark)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                .child(kui_ui::text_el(ui, am.agent.name).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, role_str).text_size(11.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(kui_ui::text_el(ui, cost_buf).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap().flex_none())
        .child(
            kui_ui::div(ui)
                .h(20.0).px_pad(6.5).rounded(5.0).bg(pill_bg)
                .flex_row().items_center().gap(5.0).flex_none()
                .child(pill_indicator)
                .child(kui_ui::text_el(ui, pill_lbl).text_size(11.0).font_medium().text_color(pill_fg).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(fold_eid)
                .size(24.0).rounded(6.0).flex_none()
                .bg(if fold_hov { p.hover } else { kgpui::transparent_black() })
                .flex_row().items_center().justify_center().cursor_pointer()
                .child(kui_ui::svg_el(ui, FOLD_IN_SVG, 12.0, 16.0, p.muted))
        );

    // Current Step Well / Approval Gate / Outcome Banner
    var well = kui_ui::div(ui).w_full();
    if am.state == MonitorState.Waiting {
        let ask_title: const u8[:] = if zh && am.ask.title_zh.len > 0 { am.ask.title_zh } else { am.ask.title };
        let ask_mark = if am.ask.app.len > 0 {
            kui::pro_app_tile(ui, am.ask.app, 22.0)
        } else {
            kui_ui::div(ui).size(22.0).rounded(6.0).bg(p.chip).flex_none().flex_row().items_center().justify_center()
                .child(kui::pro_icon(ui, kui::ProIcon.Terminal, 12.0, p.amber_ink))
        };
        well = kui_ui::div(ui)
            .w_full().p(9.5).rounded(9.0)
            .bg(p.amber_soft).border_1().border_color(p.amber.with_alpha(0.32))
            .flex_col().gap(7.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(7.0)
                    .child(ask_mark)
                    .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, ask_title).text_size(12.0).font_semibold().text_color(p.ink)))
                    .child(kui_ui::text_el(ui, clock_buf).text_size(11.5).text_color(p.amber_ink).whitespace_nowrap().flex_none())
            )
            .child(
                kui_ui::div(ui)
                    .w_full().px_pad(8.5).py_pad(6.0).rounded(6.0)
                    .bg(p.card).border_1().border_color(p.line)
                    .child(kui_ui::text_el(ui, am.ask.command).text_size(11.0).text_color(p.ink))
            );
    } else if am.state == MonitorState.Finished {
        let note_str: const u8[:] = if zh && am.outcome.note_zh.len > 0 { am.outcome.note_zh } else { am.outcome.note };
        well = kui_ui::div(ui)
            .w_full().h(36.0).px_pad(10.0).rounded(8.0)
            .bg(p.green_soft).flex_row().items_center().gap(7.0)
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.0, p.green).flex_none())
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, note_str).text_size(12.0).font_medium().text_color(p.ink)))
            .child(
                kui_ui::div(ui).flex_row().items_center().gap(4.0).flex_none()
                    .child(kui_ui::text_el(ui, str("+", am.outcome.added)).text_size(11.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, str("-", am.outcome.removed)).text_size(11.5).font_medium().text_color(p.red_ink).whitespace_nowrap())
            )
            .child(kui_ui::text_el(ui, "19s").text_size(11.5).text_color(p.muted).whitespace_nowrap().flex_none());
    } else if am.state == MonitorState.Failed || am.state == MonitorState.Cancelled {
        let is_fail = am.state == MonitorState.Failed;
        let msg: const u8[:] = if is_fail {
            if am.error_msg.len > 0 { am.error_msg } else { kui::tr(ui, "Command exited with status 1", "命令执行异常退出") }
        } else {
            kui::tr(ui, "Run stopped before shipping", "任务已在发布前终止")
        };
        well = kui_ui::div(ui)
            .w_full().h(36.0).px_pad(10.0).rounded(8.0)
            .bg(if is_fail { p.red_soft } else { lane_bg })
            .flex_row().items_center().gap(7.0)
            .child(kui_ui::div(ui).size(6.0).rounded(2.0).bg(if is_fail { p.red } else { p.muted }).flex_none())
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, msg).text_size(12.0).text_color(if is_fail { p.red_ink } else { p.muted })))
            .child(kui_ui::text_el(ui, clock_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap().flex_none());
    } else {
        var active_idx: i64 = am.steps.len - 1;
        for i in 0..am.steps.len {
            if am.steps[i].state == MonitorStepState.Running { active_idx = i; break; }
        }
        let act = am.steps[active_idx];
        let act_lbl: const u8[:] = if zh && act.label_zh.len > 0 { act.label_zh } else { act.label };
        let shimmer_mix = if am.state == MonitorState.Running { 0.5 + 0.5 * sin(now_s * 4.2) } else { 0.0 };
        let txt_col = kui::pro_mix_color(p.ink, p.accent_info, shimmer_mix * 0.45);
        well = kui_ui::div(ui)
            .w_full().h(36.0).pl(7.0).pr(10.0).rounded(8.0)
            .bg(lane_bg).flex_row().items_center().gap(8.0)
            .child(render_step_mark(ui, act, 22.0, p))
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, act_lbl).text_size(12.0).font_medium().text_color(txt_col)))
            .child(kui_ui::text_el(ui, clock_buf).text_size(12.0).text_color(p.muted).whitespace_nowrap().flex_none());
    }

    // Proportional 6px Segmented Time Strip + Overall Progress Bar
    var total_ms: f32 = 1.0;
    var done_n: i64 = 0;
    var hov_idx: i64 = -1;
    let sn = am.steps.len;
    for i in 0..sn {
        let st = am.steps[i];
        if st.state == MonitorStepState.Done { done_n += 1; }
        if st.state != MonitorStepState.Queued {
            let ms = if st.took_ms < 400 { 400 } else { st.took_ms };
            total_ms += ms * 1.0;
        }
        let seg_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "seg"), i);
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "srow"), i);
        if ui.is_hovered(seg_eid) || ui.is_hovered(row_eid) { hov_idx = i; }
        if ui.was_clicked(seg_eid) || ui.was_clicked(row_eid) {
            if am.open_step_idx == i { am.open_step_idx = -1; } else { am.open_step_idx = i; }
        }
    }
    am.hovered_step_idx = hov_idx;
    let any_hover = hov_idx >= 0 || am.open_step_idx >= 0;

    let card_w = clamp(ui.viewport_w - 40.0, 340.0, 406.0);
    let strip_w = card_w - 32.0;
    var strip = kui_ui::div(ui).w_full().h(6.0).flex_row().items_center().gap(2.5);
    for i in 0..sn {
        let st = am.steps[i];
        if st.state == MonitorStepState.Queued { continue; }
        let seg_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "seg"), i);
        let hot = hov_idx == i || am.open_step_idx == i;
        let ms = if st.took_ms < 400 { 400 } else { st.took_ms };
        let frac = clamp(ms / total_ms, 0.08, 1.0);
        var seg_col = p.ink.with_alpha(if hot { 0.42 } else { 0.14 });
        if am.state == MonitorState.Finished && st.state != MonitorStepState.Failed {
            seg_col = p.green.with_alpha(if hot { 0.72 } else { 0.36 });
        } else if st.state == MonitorStepState.Running {
            seg_col = p.blue.with_alpha(0.55);
        } else if st.state == MonitorStepState.Failed {
            seg_col = p.red.with_alpha(0.55);
        }
        if any_hover && !hot { seg_col = seg_col.with_alpha(0.18); }
        let seg_w = max(8.0, frac * (strip_w - 28.0));
        strip = strip.child(kui_ui::div(ui).id_u64(seg_eid).h(6.0).w(seg_w).rounded(3.0).bg(seg_col).cursor_pointer());
    }
    if am.state == MonitorState.Waiting {
        strip = strip.child(kui_ui::div(ui).h(6.0).w(14.0).flex_none().rounded(3.0).bg(p.amber.with_alpha(0.78)));
    }

    let done_f: f32 = done_n;
    let sn_f: f32 = max(1, sn);
    let done_ratio: f32 = clamp(done_f / sn_f, 0.0, 1.0);
    let smooth_prog = slide_f32(ui, kui_ui::eid_child(base_eid, "prog"), done_ratio, 0.28);
    let prog_col = if am.state == MonitorState.Finished { p.green } else if am.state == MonitorState.Waiting { p.amber } else { p.blue };

    // Completed Step Rows + Expandable 4-Cell Fact Grid Drawers
    var steps_list = kui_ui::div(ui).w_full().flex_col().gap(2.0);
    var ord: i64 = 0;
    for i in 0..sn {
        let st = am.steps[i];
        if st.state != MonitorStepState.Done && st.state != MonitorStepState.Failed { continue; }
        ord += 1;
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "srow"), i);
        let is_open = am.open_step_idx == i;
        let is_hot = is_open || hov_idx == i;
        let lbl: const u8[:] = if zh && st.label_zh.len > 0 { st.label_zh } else { st.label };
        let dur = format_step_duration(st.took_ms);
        let failed = st.state == MonitorStepState.Failed;

        let row_bg = if is_open || hov_idx == i { lane_bg } else { kgpui::transparent_black() };
        let row_bdr = if is_open { p.line } else { kgpui::transparent_black() };
        let txt_c = if any_hover && !is_hot { p.muted } else { p.text };

        var row = kui_ui::div(ui)
            .id_u64(row_eid)
            .w_full().h(28.0).px_pad(8.0).rounded(7.0)
            .bg(row_bg).border_1().border_color(row_bdr)
            .flex_row().items_center().gap(8.0).cursor_pointer()
            .child(render_step_mark(ui, st, 18.0, p))
            .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, lbl).text_size(12.0).text_color(txt_c)));
        if !failed {
            row = row.child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, p.green).flex_none());
        }
        row = row.child(kui_ui::text_el(ui, dur).text_size(12.0).text_color(if failed { p.red_ink } else { p.faint }).whitespace_nowrap().flex_none());

        var entry = kui_ui::div(ui).w_full().flex_col().child(row);
        if is_open {
            let tool_s: const u8[:] = if st.tool_name.len > 0 { st.tool_name } else { kui::tr(ui, "Agent tool", "内置工具") };
            let st_s: const u8[:] = if failed { kui::tr(ui, "Failed", "失败") } else { kui::tr(ui, "Done", "完成") };
            let det_s: const u8[:] = if zh && st.detail_zh.len > 0 { st.detail_zh } else { st.detail };
            var drawer = kui_ui::div(ui)
                .w_full().mt(4.0).mb(4.0).p(10.0).rounded(9.0)
                .bg(p.card).border_1().border_color(p.line)
                .flex_col().gap(7.0)
                .child(
                    kui_ui::div(ui)
                        .w_full().rounded(6.0).border_1().border_color(p.line).flex_row()
                        .child(render_fact_cell(ui, kui::tr(ui, "Tool", "工具"), tool_s, p.ink, p.muted, false, p.line))
                        .child(render_fact_cell(ui, kui::tr(ui, "State", "状态"), st_s, if failed { p.red_ink } else { p.ink }, p.muted, true, p.line))
                        .child(render_fact_cell(ui, kui::tr(ui, "Took", "耗时"), dur, p.ink, p.muted, true, p.line))
                        .child(render_fact_cell(ui, kui::tr(ui, "Step", "序号"), str("#", ord), p.ink, p.muted, true, p.line))
                )
                .child(kui_ui::text_el(ui, det_s).text_size(12.0).text_color(p.text));
            if st.output.len > 0 {
                drawer = drawer.child(
                    kui_ui::div(ui)
                        .w_full().px_pad(8.0).py_pad(5.0).rounded(6.0)
                        .bg(lane_bg)
                        .child(kui_ui::text_el(ui, st.output).text_size(11.0).text_color(p.ink))
                );
            }
            entry = entry.child(drawer);
        }
        steps_list = steps_list.child(entry);
    }

    // Footer Controls + Done Count + Log Drawer Toggle
    var controls = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_none();
    if am.state == MonitorState.Waiting {
        let app_btn, app_clk = u64_action_btn(ui, kui_ui::eid_child(base_eid, "approve-btn"), kui::tr(ui, "Approve", "批准执行"), kui::ProIcon.Check, true, kui::ProBtnStyle.Primary, p);
        let den_btn, den_clk = u64_action_btn(ui, kui_ui::eid_child(base_eid, "deny-btn"), kui::tr(ui, "Deny", "拒绝"), kui::ProIcon.Close, true, kui::ProBtnStyle.Secondary, p);
        if app_clk {
            am.state = MonitorState.Running;
            am.base_cost += 0.014;
            am.approved_at = now_s;
            sync_step_states_for_run(am);
        }
        if den_clk {
            am.state = MonitorState.Cancelled;
            sync_step_states_for_run(am);
        }
        controls = controls.child(app_btn).child(den_btn);
    } else if am.state == MonitorState.Running {
        let p_btn, p_clk = u64_action_btn(ui, kui_ui::eid_child(base_eid, "pause-btn"), kui::tr(ui, "Pause", "暂停"), kui::ProIcon.Pause, true, kui::ProBtnStyle.Secondary, p);
        let c_btn, c_clk = u64_action_btn(ui, kui_ui::eid_child(base_eid, "cancel-btn"), kui::tr(ui, "Cancel", "取消"), kui::ProIcon.Close, true, kui::ProBtnStyle.Ghost, p);
        if p_clk { am.state = MonitorState.Paused; }
        if c_clk { am.state = MonitorState.Cancelled; }
        controls = controls.child(p_btn).child(c_btn);
    } else if am.state == MonitorState.Paused {
        let r_btn, r_clk = u64_action_btn(ui, kui_ui::eid_child(base_eid, "resume-btn"), kui::tr(ui, "Resume", "继续"), kui::ProIcon.Play, true, kui::ProBtnStyle.Primary, p);
        let c_btn, c_clk = u64_action_btn(ui, kui_ui::eid_child(base_eid, "cancel-p-btn"), kui::tr(ui, "Cancel", "取消"), kui::ProIcon.Close, false, kui::ProBtnStyle.Secondary, p);
        if r_clk { am.state = MonitorState.Running; }
        if c_clk { am.state = MonitorState.Cancelled; }
        controls = controls.child(r_btn).child(c_btn);
    } else {
        let rep_btn, rep_clk = u64_action_btn(ui, kui_ui::eid_child(base_eid, "replay-btn"), kui::tr(ui, "Replay run", "重新运行"), kui::ProIcon.Refresh, true, kui::ProBtnStyle.Secondary, p);
        if rep_clk {
            am.state = MonitorState.Waiting;
            am.base_cost = 0.042;
            am.open_step_idx = -1;
            am.started_at = now_s;
            am.approved_at = -1.0;
            sync_step_states_for_run(am);
        }
        controls = controls.child(rep_btn);
    }

    let log_eid = kui_ui::eid_child(base_eid, "open-log-btn");
    if ui.was_clicked(log_eid) { am.log_open = !am.log_open; }
    let log_hov = ui.is_hovered(log_eid);
    let log_btn = kui_ui::div(ui)
        .id_u64(log_eid)
        .h(26.0).px_pad(8.0).rounded(7.0).flex_none()
        .bg(if am.log_open { p.chip } else if log_hov { p.hover } else { kgpui::transparent_black() })
        .border_1().border_color(if am.log_open { p.line } else { kgpui::transparent_black() })
        .flex_row().items_center().gap(3.5).cursor_pointer()
        .child(kui_ui::text_el(ui, kui::tr(ui, "Log", "日志")).text_size(12.0).font_medium().text_color(if am.log_open { p.ink } else { p.muted }).whitespace_nowrap())
        .child(kui_ui::svg_el(ui, EXT_LOG_SVG, 11.0, 16.0, p.muted));

    let footer = kui_ui::div(ui)
        .w_full().pt(2.0).flex_row().items_center().gap(6.0)
        .child(controls)
        .child(
            kui_ui::div(ui).flex_1().flex_row().justify_end()
                .child(kui_ui::text_el(ui, str(done_n, "/", sn)).text_size(11.0).text_color(p.faint).whitespace_nowrap())
        )
        .child(log_btn);

    var card = kui_ui::div(ui)
        .w(card_w).p(15.0).rounded(14.0)
        .bg(card_bg).border_1().border_color(p.line)
        .flex_col().gap(10.0)
        .child(top_row)
        .child(well)
        .child(
            kui_ui::div(ui).w_full().flex_col().gap(5.0)
                .child(strip)
                .child(kui::pro_spring_bar(ui, smooth_prog, prog_col, 3.0))
        )
        .child(steps_list)
        .child(footer);

    if am.log_open {
        var log_box = kui_ui::div(ui)
            .w_full().p(9.0).rounded(8.0)
            .bg(lane_bg).border_1().border_color(p.line)
            .flex_col().gap(4.5);
        for i in 0..sn {
            let st = am.steps[i];
            if st.state == MonitorStepState.Queued { continue; }
            let dur = format_step_duration(st.took_ms);
            let line_txt: const u8[:] = if st.output.len > 0 { st.output } else { st.label };
            let failed = st.state == MonitorStepState.Failed;
            log_box = log_box.child(
                kui_ui::div(ui).w_full().flex_row().items_center().gap(7.0)
                    .child(kui_ui::div(ui).w(34.0).flex_none().child(kui_ui::text_el(ui, dur).text_size(11.0).text_color(if failed { p.red_ink } else { p.muted }).whitespace_nowrap()))
                    .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, line_txt).text_size(11.0).text_color(p.ink)))
            );
        }
        card = card.child(log_box);
    }

    kui_ui::div(ui).id_u64(base_eid).w_full().py_pad(20.0).flex_col().items_center().child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo_agent_monitor_state");
    let sid2 = kui_ui::eid_hash("demo_agent_monitor_state2");
    var st_i: i64 = 2;
    var flags: i64 = 0;
    var open_step: i64 = -1;
    var base_cost: f32 = 0.042;
    var started_at: f32 = 0.0;
    var approved_at: f32 = -1.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 2;
            r.scroll_y = -1.0;
            r.float_val = 0.042;
            r.scroll_x = -1.0;
        }
        st_i = r.int_val & 15;
        flags = (r.int_val >> 4) & 3;
        open_step = r.scroll_y as i64;
        base_cost = r.float_val;
        approved_at = r.scroll_x;
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.float_val = kui_ui::now_secs() as f32;
        }
        started_at = r2.float_val;
    }

    var am = AgentMonitor {
        id_str: "release-monitor",
        state: state_from_i64(st_i),
        base_cost: base_cost,
        base_elapsed_secs: 8,
        folded: (flags & 1) != 0,
        log_open: (flags & 2) != 0,
        open_step_idx: open_step,
        started_at: started_at,
        approved_at: approved_at,
        ..
    };
    populate_default_monitor(am);
    sync_step_states_for_run(am);

    let el = render(ui, am);

    {
        let r .= ui.state_of(sid);
        let next_flags = (if am.folded { 1 } else { 0 }) | (if am.log_open { 2 } else { 0 });
        r.int_val = (state_to_i64(am.state) & 15) | (next_flags << 4);
        r.scroll_y = am.open_step_idx * 1.0;
        r.float_val = am.base_cost;
        r.scroll_x = am.approved_at;
    }
    {
        let r2 .= ui.state_of(sid2);
        r2.float_val = am.started_at;
    }

    el
}
