// AgentFindings — Parallel audit and verification swarm card with per-agent progress bars and live sliding findings feed.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_findings.rs.

namespace kui_agent_findings;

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

let SPARK_SVG: const u8[:] = "<path d=\"M7 1.2c.4 2.9 1.9 4.4 4.8 4.8-2.9.4-4.4 1.9-4.8 4.8C6.6 7.9 5.1 6.4 2.2 6 5.1 5.6 6.6 4.1 7 1.2Z\" fill=\"currentColor\"/><circle cx=\"11.6\" cy=\"11.4\" r=\"1.1\" fill=\"currentColor\" opacity=\"0.55\"/>";
let CRIT_GRID_SVG: const u8[:] = "<rect x=\"0\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"/><rect x=\"5.5\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"/><rect x=\"0\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"/><rect x=\"5.5\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"/>";
let WARN_GRID_SVG: const u8[:] = "<rect x=\"0\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"1\"/><rect x=\"5.5\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"/><rect x=\"0\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"/><rect x=\"5.5\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"/>";
let NOTE_GRID_SVG: const u8[:] = "<rect x=\"0\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"/><rect x=\"5.5\" y=\"0\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"/><rect x=\"0\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"/><rect x=\"5.5\" y=\"5.5\" width=\"4.5\" height=\"4.5\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"/>";

enum AgentFindingsEvent {
    OpenFinding,
    FilterAgent,
    FindingDiscovered,
    ResetRun,
}

enum FindingSeverity {
    Critical,
    Warning,
    Note,
}

enum FindingAgentStatus {
    Running,
    Done,
    Failed,
}

struct FindingAgent {
    id: const u8[:] = "",
    name: const u8[:] = "",
    name_zh: const u8[:] = "",
    brand: const u8[:] = "claude",
    step: const u8[:] = "",
    step_zh: const u8[:] = "",
    done: i64 = 0,
    total: i64 = 10,
}

struct Finding {
    id: const u8[:] = "",
    agent_idx: i64 = 0,
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    severity: FindingSeverity = FindingSeverity.Note,
    location: const u8[:] = "",
    age_secs: i64 = 0,
    detail: const u8[:] = "",
    detail_zh: const u8[:] = "",
}

struct SlidingFindingRow {
    finding_idx: i64 = 0,
    offset_y: f32 = 0.0,
    opacity: f32 = 1.0,
}

root struct AgentFindings {
    id_str: const u8[:] = "security-verification",
    title: const u8[:] = "Verification",
    title_zh: const u8[:] = "并行安全核验",
    agents: FindingAgent[>..] = [],
    findings: Finding[>..] = [],
    max_rows: i64 = 4,
    filter_agent_idx: i64 = -1,
    selected_finding_idx: i64 = -1,
    applied_ticks: i64 = 0,
    loading: bool = false,
    empty: bool = false,
}

fn severity_svg(s: FindingSeverity) -> const u8[:] {
    match s {
        Critical => CRIT_GRID_SVG,
        Warning => WARN_GRID_SVG,
        Note => NOTE_GRID_SVG,
    }
}

fn severity_color(s: FindingSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match s {
        Critical => p.red_ink,
        Warning => p.amber_ink,
        Note => p.accent_info,
    }
}

fn severity_label(ui: const kui_ui::Ui&, s: FindingSeverity) -> const u8[:] {
    match s {
        Critical => kui::tr(ui, "Critical", "严重"),
        Warning => kui::tr(ui, "Warning", "警告"),
        Note => kui::tr(ui, "Note", "提示"),
    }
}

fn format_relative_age(secs: i64, zh: bool) -> u8[..24] {
    var out: u8[..24] = [];
    if secs < 4 {
        out.append(if zh { "刚刚" } else { "now" });
    } else if secs < 60 {
        out.append(str(secs, "s"));
    } else if secs < 3600 {
        out.append(str(secs / 60, "m"));
    } else {
        out.append(str(secs / 3600, "h"));
    }
    out
}

fn populate_default_findings(af: AgentFindings&) {
    af.agents.clear();
    af.findings.clear();

    let t = af.applied_ticks;
    // 4 auditing agents (0..3)
    af.agents.push(FindingAgent {
        id: "auditor", name: "Auditor", name_zh: "合约审计器", brand: "claude",
        step: "Tracing calls in Vault.withdraw", step_zh: "追踪 Vault.withdraw 外部调用链",
        done: min(24, 6 + t * 2), total: 24,
    });
    af.agents.push(FindingAgent {
        id: "fuzzer", name: "Fuzzer", name_zh: "模糊测试器", brand: "gpt",
        step: "Fuzzing transfer with 10k inputs", step_zh: "注入 10,000 组边界输入测试 transfer",
        done: min(18, 5 + t * 2), total: 18,
    });
    af.agents.push(FindingAgent {
        id: "prover", name: "Prover", name_zh: "形式化证明器", brand: "gemini",
        step: "Proving totalSupply invariant", step_zh: "形式化验证 totalSupply 守恒不变量",
        done: min(12, 4 + t), total: 12,
    });
    af.agents.push(FindingAgent {
        id: "gas", name: "Gas review", name_zh: "Gas 审查器", brand: "claude",
        step: "Profiling storage reads", step_zh: "分析循环中的存储槽读取开销",
        done: min(10, 3 + t), total: 10,
    });

    // Staged discoveries newest-first
    if t >= 6 {
        af.findings.push(Finding {
            id: "f-sload", agent_idx: 3, severity: FindingSeverity.Note,
            title: "Redundant SLOAD inside reward loop", title_zh: "奖励结算循环内重复读取存储变量",
            location: "Staking.sol:204", age_secs: (t - 6) * 9,
            detail: "Cache rewardRate in a stack local before iterating over pool checkpoints.",
            detail_zh: "在遍历检查点前将 rewardRate 缓存到局部变量即可消除重复 SLOAD。",
        });
    }
    if t >= 4 {
        af.findings.push(Finding {
            id: "f-rounding", agent_idx: 2, severity: FindingSeverity.Warning,
            title: "Share rounding favors first depositor", title_zh: "份额向下取整存在首笔存款通胀边界",
            location: "Vault.sol:97", age_secs: (t - 4) * 9,
            detail: "Counterexample found when totalAssets == 1 and donation inflates share price; mint virtual dead shares.",
            detail_zh: "当 totalAssets 极小时外部捐赠会放大单份净值，建议引入虚拟锚定份额抵御通胀攻击。",
        });
    }
    if t >= 2 {
        af.findings.push(Finding {
            id: "f-unchecked", agent_idx: 1, severity: FindingSeverity.Warning,
            title: "Unchecked return on external transfer", title_zh: "未检查非标代币 transfer 返回值",
            location: "Router.sol:88", age_secs: (t - 2) * 9,
            detail: "Non-standard ERC-20 tokens return false instead of reverting; wrap transfers with SafeERC20.",
            detail_zh: "部分非标准代币在失败时返回 false 而非回滚，建议通过安全封装检查返回值。",
        });
    }

    // Initial 2 findings
    af.findings.push(Finding {
        id: "f-reentrancy", agent_idx: 0, severity: FindingSeverity.Critical,
        title: "Reentrancy in withdraw()", title_zh: "withdraw() 存在外部回调重入风险",
        location: "Vault.sol:142", age_secs: t * 9,
        detail: "External ETH transfer executes before balances[msg.sender] is zeroed; apply checks-effects-interactions or nonReentrant.",
        detail_zh: "外部转账发生在扣减 balances[msg.sender] 之前，请调整状态写入顺序或增加重入锁。",
    });
    af.findings.push(Finding {
        id: "f-immutable", agent_idx: 3, severity: FindingSeverity.Note,
        title: "Constant could be immutable", title_zh: "构造期常量可声明为 immutable",
        location: "Pool.sol:12", age_secs: 43 + t * 9,
        detail: "feeRecipient is assigned once in the constructor and read on every swap, saving ~2,100 gas per call as immutable.",
        detail_zh: "feeRecipient 仅在构造函数中赋值，改为 immutable 后每次交易可节省约 2,100 Gas。",
    });
}

fn agent_found_pill(ui: kui_ui::Ui&, svg_frag: const u8[:], count: i64, active_col: kgpui::Hsla, p: kui::ProPalette) -> kui_ui::El {
    let is_zero = count == 0;
    let icon_c = if is_zero { p.faint } else { active_col };
    let num_c = if is_zero { p.muted } else { active_col };
    kui_ui::div(ui).min_w(22.0).opacity(if is_zero { 0.34 } else { 1.0 })
        .flex_row().items_center().gap(4.0).flex_none()
        .child(kui_ui::svg_el(ui, svg_frag, 10.0, 10.0, icon_c).flex_none())
        .child(kui_ui::text_el(ui, str(count)).text_size(12.0).font_medium().text_color(num_c).whitespace_nowrap())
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

fn render(ui: kui_ui::Ui&, af: AgentFindings&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(af.id_str);
    let zh = kui::tr(ui, "en", "zh") == "zh";
    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let card_w = clamp(ui.viewport_w - 40.0, 520.0, 660.0);

    let replay_id = kui_ui::eid_index(base_eid, 1);
    let next_id = kui_ui::eid_index(base_eid, 2);
    let clear_id = kui_ui::eid_index(base_eid, 3);

    if ui.was_clicked(replay_id) {
        af.applied_ticks = 0;
        af.selected_finding_idx = -1;
        af.filter_agent_idx = -1;
        populate_default_findings(af);
    }
    if ui.was_clicked(next_id) && af.applied_ticks < 10 {
        af.applied_ticks += 1;
        populate_default_findings(af);
    }
    if ui.was_clicked(clear_id) {
        af.filter_agent_idx = -1;
    }

    let an = af.agents.len;
    let fn_n = af.findings.len;
    var done_checks: i64 = 0;
    var total_checks: i64 = 0;
    var any_running = false;
    for i in 0..an {
        done_checks += min(af.agents[i].done, af.agents[i].total);
        total_checks += af.agents[i].total;
        if af.agents[i].done < af.agents[i].total { any_running = true; }
    }
    var crit_total: i64 = 0;
    var warn_total: i64 = 0;
    for i in 0..fn_n {
        if af.findings[i].severity == FindingSeverity.Critical { crit_total += 1; }
        if af.findings[i].severity == FindingSeverity.Warning { warn_total += 1; }
    }

    let progress_txt = if zh {
        str("已完成 ", done_checks, " / ", total_checks, " 项检查")
    } else {
        str(done_checks, " of ", total_checks, " checks")
    };
    let crit_col = if crit_total > 0 { p.red_ink } else { p.faint };
    let warn_col = if warn_total > 0 { p.amber_ink } else { p.faint };

    let header = kui_ui::div(ui).w_full().px_pad(16.0).py_pad(12.0).border_b_1().border_color(p.line)
        .flex_row().items_center().gap(9.0)
        .child(kui_ui::svg_el(ui, SPARK_SVG, 14.0, 14.0, p.accent_info).flex_none())
        .child(kui_ui::text_el(ui, if zh { af.title_zh } else { af.title }).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none())
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0)
                .child(kui_ui::text_el(ui, progress_txt).text_size(12.0).text_color(p.muted))
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0)
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.5)
                        .child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(crit_col).flex_none())
                        .child(kui_ui::text_el(ui, str(crit_total, " ", kui::tr(ui, "critical", "严重"))).text_size(12.0).font_medium().text_color(crit_col).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(4.5)
                        .child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(warn_col).flex_none())
                        .child(kui_ui::text_el(ui, str(warn_total, " ", kui::tr(ui, "warnings", "警告"))).text_size(12.0).font_medium().text_color(warn_col).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).id_u64(replay_id).size(24.0).rounded(6.0).hover_bg(p.hover).cursor_pointer().flex_none()
                        .flex_row().items_center().justify_center()
                        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 13.0, p.muted))
                )
        );

    // Upper agents list
    var agents_list = kui_ui::div(ui).w_full().px_pad(6.0).pt(6.0).pb(2.0).flex_col().gap(2.0);
    for i in 0..an {
        let ag = af.agents[i];
        let row_id = kui_ui::eid_index(base_eid, 20 + i);
        if ui.was_clicked(row_id) {
            if af.filter_agent_idx == i { af.filter_agent_idx = -1; } else { af.filter_agent_idx = i; }
        }
        let is_done = ag.done >= ag.total;
        let selected = af.filter_agent_idx == i;
        let dimmed = af.filter_agent_idx >= 0 && af.filter_agent_idx != i;
        let op = slide_f32(ui, kui_ui::eid_index(base_eid, 40 + i), if dimmed { 0.50 } else { 1.0 }, 0.22);

        var ag_crit: i64 = 0;
        var ag_warn: i64 = 0;
        for fi in 0..fn_n {
            if af.findings[fi].agent_idx == i {
                if af.findings[fi].severity == FindingSeverity.Critical { ag_crit += 1; }
                if af.findings[fi].severity == FindingSeverity.Warning { ag_warn += 1; }
            }
        }
        let df: f32 = ag.done;
        let tf: f32 = max(1, ag.total);
        let ratio = kui_ui::clamp01(df / tf);
        let fill_col = if is_done { p.green } else { p.blue };
        let disp_name = if zh { ag.name_zh } else { ag.name };
        let disp_step: const u8[:] = if is_done {
            kui::tr(ui, "All checks passed", "全部检查已完成")
        } else {
            if zh { ag.step_zh } else { ag.step }
        };

        var name_row = kui_ui::div(ui).flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui, disp_name).text_size(13.0).font_medium().text_color(p.ink));
        if is_done {
            name_row = name_row.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.5, p.green).flex_none());
        }

        let row = kui_ui::div(ui).id_u64(row_id).w_full().h(48.0).px_pad(10.0).rounded(8.0)
            .bg(if selected { p.select } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
            .hover_bg(p.hover)
            .border_1().border_color(if selected { p.line_strong } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
            .opacity(op).cursor_pointer().flex_row().items_center().gap(11.0)
            .child(kui::pro_agent_avatar(ui, ag.brand, 24.0))
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.5)
                    .child(name_row)
                    .child(kui_ui::text_el(ui, disp_step).text_size(11.5).text_color(if is_done { p.green_ink } else { p.muted }))
            )
            .child(kui_ui::div(ui).w(104.0).flex_none().child(kui::pro_spring_bar(ui, ratio, fill_col, 5.5)))
            .child(
                kui_ui::div(ui).w(44.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, str(ag.done, " / ", ag.total)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w(58.0).flex_none().flex_row().items_center().justify_end().gap(8.0)
                    .child(agent_found_pill(ui, CRIT_GRID_SVG, ag_crit, p.red_ink, p))
                    .child(agent_found_pill(ui, WARN_GRID_SVG, ag_warn, p.amber_ink, p))
            );
        agents_list = agents_list.child(row);
    }

    // Feed header bar
    var feed_left = kui_ui::div(ui).flex_row().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "LATEST FINDINGS", "最新发现")).text_size(10.5).font_semibold().text_color(p.muted).whitespace_nowrap());
    if af.filter_agent_idx >= 0 && af.filter_agent_idx < an {
        let f_ag = af.agents[af.filter_agent_idx];
        let f_name = if zh { f_ag.name_zh } else { f_ag.name };
        feed_left = feed_left.child(
            kui_ui::div(ui).id_u64(clear_id).h(20.0).pl(8.0).pr(6.0).rounded(6.0)
                .bg(p.chip).hover_bg(p.chip_hover).cursor_pointer().flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui_ui::text_el(ui, f_name).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.Close, 10.5, p.muted).flex_none())
        );
    }

    var feed_head = kui_ui::div(ui).w_full().h(38.0).mt(4.0).px_pad(16.0).border_t_1().border_color(p.line)
        .flex_row().items_center().justify_between().gap(8.0)
        .child(feed_left);
    if any_running {
        feed_head = feed_head.child(
            kui_ui::div(ui).id_u64(next_id).h(22.0).px_pad(8.0).rounded(5.0)
                .bg(p.chip).hover_bg(p.chip_hover).cursor_pointer().flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Bolt, 11.0, p.accent_info).flex_none())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Next check", "下一步")).text_size(11.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    // Filtered live findings feed
    var feed_list = kui_ui::div(ui).w_full().px_pad(6.0).pb(8.0).flex_col().gap(2.0);
    var shown: i64 = 0;
    for fi in 0..fn_n {
        let f = af.findings[fi];
        if af.filter_agent_idx >= 0 && f.agent_idx != af.filter_agent_idx { continue; }
        if shown >= af.max_rows { break; }
        shown += 1;

        let f_row_id = kui_ui::eid_index(base_eid, 100 + fi);
        if ui.was_clicked(f_row_id) {
            if af.selected_finding_idx == fi { af.selected_finding_idx = -1; } else { af.selected_finding_idx = fi; }
        }
        let is_open = af.selected_finding_idx == fi;
        let sev_col = severity_color(f.severity, p);
        let f_title = if zh { f.title_zh } else { f.title };
        let ag_name = if zh { af.agents[f.agent_idx].name_zh } else { af.agents[f.agent_idx].name };
        let age_s = format_relative_age(f.age_secs, zh);
        let slide_meta = SlidingFindingRow { finding_idx: fi, offset_y: 0.0, opacity: 1.0 };

        let row_btn = kui_ui::div(ui).id_u64(f_row_id).w_full().h(38.0).px_pad(10.0).rounded(8.0)
            .bg(if is_open { p.select } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
            .hover_bg(p.hover)
            .border_1().border_color(if is_open { p.line_strong } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
            .opacity(slide_meta.opacity).cursor_pointer().flex_row().items_center().gap(9.0)
            .child(kui_ui::svg_el(ui, severity_svg(f.severity), 10.0, 10.0, sev_col).flex_none())
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0)
                    .child(kui_ui::text_el(ui, f_title).text_size(12.5).text_color(p.ink))
            )
            .child(
                kui_ui::div(ui).flex_none().flex_row().items_center().gap(5.0)
                    .child(kui_ui::text_el(ui, ag_name).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    .child(kui_ui::text_el(ui, "·").text_size(11.5).text_color(p.faint))
                    .child(kui_ui::text_el(ui, f.location).text_size(11.0).text_color(p.muted).whitespace_nowrap())
            )
            .child(
                kui_ui::div(ui).w(32.0).flex_none().flex_row().justify_end()
                    .child(kui_ui::text_el(ui, age_s).text_size(11.5).text_color(p.faint).whitespace_nowrap())
            );

        feed_list = feed_list.child(row_btn);
        if is_open && f.detail.len > 0 {
            let det = if zh { f.detail_zh } else { f.detail };
            feed_list = feed_list.child(
                kui_ui::div(ui).ml(10.0).mr(10.0).mb(6.0).px_pad(11.0).py_pad(8.0).rounded(7.0)
                    .bg(p.subtle).border_1().border_color(p.line).flex_col().gap(3.0)
                    .child(
                        kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                            .child(kui_ui::text_el(ui, severity_label(ui, f.severity)).text_size(11.0).font_semibold().text_color(sev_col))
                            .child(kui_ui::text_el(ui, f.location).text_size(11.0).text_color(p.muted))
                    )
                    .child(kui_ui::text_el(ui, det).text_size(11.5).line_height(17.0).text_color(p.text))
            );
        }
    }
    if shown == 0 {
        feed_list = feed_list.child(
            kui_ui::div(ui).w_full().h(42.0).flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "No findings reported for this filter yet.", "当前筛选条件下暂未发现问题。")).text_size(12.0).text_color(p.muted))
        );
    }

    let card = kui_ui::div(ui).w(card_w).rounded(10.0).bg(card_bg)
        .border_1().border_color(p.line).overflow_hidden().flex_col()
        .child(header)
        .child(agents_list)
        .child(feed_head)
        .child(feed_list);

    kui_ui::div(ui).w_full().flex_row().justify_center().child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-findings-st");
    let st0 = kui_ui::eid_index(st_base, 0);

    var af = AgentFindings { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            af.applied_ticks = r0.int_val;
            af.filter_agent_idx = (r0.scroll_x as i64) - 1;
            af.selected_finding_idx = (r0.scroll_y as i64) - 1;
        }
    }

    populate_default_findings(af);
    let el = render(ui, af);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = af.applied_ticks;
        r0.scroll_x = af.filter_agent_idx + 1;
        r0.scroll_y = af.selected_finding_idx + 1;
    }
    el
}
