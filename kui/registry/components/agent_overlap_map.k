// AgentOverlapMap — Multi-user AI agent collision radar with Bezier tangle curves, hover focus, and conflict resolution.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_overlap_map.rs.

namespace kui_agent_overlap_map;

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

enum OverlapSeverity {
    High,
    Medium,
    Low,
}

struct OverlapPerson {
    id: const u8[:] = "",
    name: const u8[:] = "",
    first_name: const u8[:] = "",
    note: const u8[:] = "",
    note_zh: const u8[:] = "",
}

struct OverlapSide {
    person_idx: i64 = 0,
    slot_idx: i64 = 0,
    agent_name: const u8[:] = "",
    harness: const u8[:] = "",
}

struct OverlapConflict {
    id: const u8[:] = "",
    label: const u8[:] = "",
    label_zh: const u8[:] = "",
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    severity: OverlapSeverity = OverlapSeverity.Medium,
    s0: i64 = -1,
    s1: i64 = -1,
    s2: i64 = -1,
}

enum AgentOverlapMapEvent {
    ConflictSelected,
    AgentSelected,
    ConflictResolved,
}

enum OverlapHover {
    None,
    Conflict,
    Agent,
}

enum OverlapModal {
    None,
    Conflict,
    Agent,
}

struct AgentSlot {
    key: const u8[:] = "",
    person_idx: i64 = 0,
    first_name: const u8[:] = "",
    full_name: const u8[:] = "",
    note: const u8[:] = "",
    note_zh: const u8[:] = "",
    agent_name: const u8[:] = "",
    harness: const u8[:] = "",
    color_idx: i64 = 0,
    left_col: bool = true,
}

root struct AgentOverlapMap {
    id_str: const u8[:] = "agent-overlap-map",
    title: const u8[:] = "",
    people: OverlapPerson[>..] = [],
    slots: AgentSlot[>..] = [],
    conflicts: OverlapConflict[>..] = [],
    resolved_mask: i64 = 0,
    sev_filter: i64 = 0,
    modal_kind: OverlapModal = OverlapModal.None,
    modal_idx: i64 = -1,
    toast_idx: i64 = -1,
    toast_at: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn bit_set(mask: i64, idx: i64) -> bool {
    if idx < 0 || idx >= 60 { return false; }
    ((mask >> idx) & 1) != 0
}

fn severity_label(ui: const kui_ui::Ui&, sev: OverlapSeverity) -> const u8[:] {
    match sev {
        High => kui::tr(ui, "Needs a decision", "需立即决策"),
        Medium => kui::tr(ui, "Heads-up", "留意协调"),
        Low => kui::tr(ui, "Minor", "轻微重叠"),
    }
}

fn severity_bg(sev: OverlapSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match sev {
        High => p.red_soft,
        Medium => p.amber_soft,
        Low => p.chip,
    }
}

fn severity_fg(sev: OverlapSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match sev {
        High => p.red_ink,
        Medium => p.amber_ink,
        Low => p.text,
    }
}

fn severity_stroke(sev: OverlapSeverity, p: kui::ProPalette) -> kgpui::Hsla {
    match sev {
        High => p.red,
        Medium => p.amber,
        Low => p.muted,
    }
}

fn slot_color(idx: i64, p: kui::ProPalette) -> kgpui::Hsla {
    let m = idx % 9;
    if m == 0 || m == 3 { return p.purple; }
    if m == 1 || m == 7 { return p.blue; }
    if m == 2 { return p.pink; }
    if m == 4 { return p.green; }
    if m == 5 { return p.orange; }
    if m == 6 { return p.cyan; }
    if p.dark { kui_ui::rgb(0x6e9eff) } else { kui_ui::rgb(0x3b6cf6) }
}

fn conflict_has_slot(c: OverlapConflict, slot_idx: i64) -> bool {
    c.s0 == slot_idx || c.s1 == slot_idx || c.s2 == slot_idx
}

fn populate_default_overlap(om: AgentOverlapMap&) {
    om.people.clear();
    om.people.push(OverlapPerson { id: "lena", name: "Lena Vogel", first_name: "Lena", note: "Billing emails & dunning templates", note_zh: "账单邮件与催缴模板" });
    om.people.push(OverlapPerson { id: "priya", name: "Priya Nair", first_name: "Priya", note: "Pricing page and plan seat limits", note_zh: "定价页与套餐席位上限" });
    om.people.push(OverlapPerson { id: "ava", name: "Ava Chen", first_name: "Ava", note: "Design tokens and Tailwind theme", note_zh: "设计令牌与 Tailwind 主题" });
    om.people.push(OverlapPerson { id: "elif", name: "Elif Demir", first_name: "Elif", note: "Invoice tax & rounding calculations", note_zh: "发票税率与舍入计算" });
    om.people.push(OverlapPerson { id: "sam", name: "Sam Ortiz", first_name: "Sam", note: "Marketing tier comparison & tokens", note_zh: "营销版本对比表与令牌" });
    om.people.push(OverlapPerson { id: "marco", name: "Marco Rossi", first_name: "Marco", note: "Stripe checkout & invoice totals", note_zh: "Stripe 结算与发票总额" });
    om.people.push(OverlapPerson { id: "tom", name: "Tom Lindqvist", first_name: "Tom", note: "Responsive layout configuration", note_zh: "响应式布局配置" });
    om.people.push(OverlapPerson { id: "noah", name: "Noah Brooks", first_name: "Noah", note: "Developer billing documentation", note_zh: "开发者计费文档" });
    om.people.push(OverlapPerson { id: "jonas", name: "Jonas Weber", first_name: "Jonas", note: "Workspace onboarding flow", note_zh: "工作区引导流程" });

    om.slots.clear();
    om.slots.push(AgentSlot { key: "lena::Codex", person_idx: 0, first_name: "Lena", full_name: "Lena Vogel", note: "Billing emails & dunning templates", note_zh: "账单邮件与催缴模板", agent_name: "Codex", harness: "openai", color_idx: 0, left_col: true });
    om.slots.push(AgentSlot { key: "priya::Claude Code", person_idx: 1, first_name: "Priya", full_name: "Priya Nair", note: "Pricing page and plan seat limits", note_zh: "定价页与套餐席位上限", agent_name: "Claude Code", harness: "claude", color_idx: 1, left_col: true });
    om.slots.push(AgentSlot { key: "ava::Claude Code", person_idx: 2, first_name: "Ava", full_name: "Ava Chen", note: "Design tokens and Tailwind theme", note_zh: "设计令牌与 Tailwind 主题", agent_name: "Claude Code", harness: "claude", color_idx: 2, left_col: true });
    om.slots.push(AgentSlot { key: "elif::Gemini CLI", person_idx: 3, first_name: "Elif", full_name: "Elif Demir", note: "Invoice tax & rounding calculations", note_zh: "发票税率与舍入计算", agent_name: "Gemini CLI", harness: "gemini", color_idx: 3, left_col: true });
    om.slots.push(AgentSlot { key: "sam::Claude Code", person_idx: 4, first_name: "Sam", full_name: "Sam Ortiz", note: "Marketing tier comparison & tokens", note_zh: "营销版本对比表与令牌", agent_name: "Claude Code", harness: "claude", color_idx: 4, left_col: true });
    om.slots.push(AgentSlot { key: "marco::Gemini CLI", person_idx: 5, first_name: "Marco", full_name: "Marco Rossi", note: "Stripe checkout & invoice totals", note_zh: "Stripe 结算与发票总额", agent_name: "Gemini CLI", harness: "gemini", color_idx: 5, left_col: false });
    om.slots.push(AgentSlot { key: "sam::Codex", person_idx: 4, first_name: "Sam", full_name: "Sam Ortiz", note: "Marketing tier comparison & tokens", note_zh: "营销版本对比表与令牌", agent_name: "Codex", harness: "openai", color_idx: 6, left_col: false });
    om.slots.push(AgentSlot { key: "tom::Claude Code", person_idx: 6, first_name: "Tom", full_name: "Tom Lindqvist", note: "Responsive layout configuration", note_zh: "响应式布局配置", agent_name: "Claude Code", harness: "claude", color_idx: 7, left_col: false });
    om.slots.push(AgentSlot { key: "noah::Codex", person_idx: 7, first_name: "Noah", full_name: "Noah Brooks", note: "Developer billing documentation", note_zh: "开发者计费文档", agent_name: "Codex", harness: "openai", color_idx: 8, left_col: false });

    om.conflicts.clear();
    om.conflicts.push(OverlapConflict {
        id: "c1", label: "Same files", label_zh: "同一文件",
        title: "Three agents are editing billing/invoice.ts at the same time.",
        title_zh: "三个智能体正在同时修改 billing/invoice.ts。",
        severity: OverlapSeverity.High, s0: 0, s1: 5, s2: 6,
    });
    om.conflicts.push(OverlapConflict {
        id: "c2", label: "Out of sync", label_zh: "版本失步",
        title: "Marco's agent still uses the old price IDs Priya's agent replaced this morning.",
        title_zh: "Marco 的智能体仍在使用 Priya 的智能体今早已替换的旧价格 ID。",
        severity: OverlapSeverity.Medium, s0: 1, s1: 5, s2: -1,
    });
    om.conflicts.push(OverlapConflict {
        id: "c3", label: "Contradicts", label_zh: "逻辑冲突",
        title: "Priya's agent raises the Pro limit to 50 seats while Lena's keeps 25 in the emails.",
        title_zh: "Priya 的智能体将 Pro 上限提高到 50 席位，但 Lena 的邮件模板仍写着 25。",
        severity: OverlapSeverity.High, s0: 0, s1: 1, s2: -1,
    });
    om.conflicts.push(OverlapConflict {
        id: "c4", label: "Contradicts", label_zh: "逻辑冲突",
        title: "Elif's agent rounds invoice totals per line while Marco's rounds once per invoice.",
        title_zh: "Elif 的智能体逐行舍入发票金额，而 Marco 的智能体按整张发票舍入。",
        severity: OverlapSeverity.High, s0: 3, s1: 5, s2: -1,
    });
    om.conflicts.push(OverlapConflict {
        id: "c5", label: "Same files", label_zh: "同一文件",
        title: "Sam's and Ava's agents both touched tokens/colors.css.",
        title_zh: "Sam 与 Ava 的智能体都修改了 tokens/colors.css。",
        severity: OverlapSeverity.Low, s0: 2, s1: 6, s2: -1,
    });
    om.conflicts.push(OverlapConflict {
        id: "c6", label: "Same files", label_zh: "同一文件",
        title: "Tom's and Ava's agents both changed tailwind.config.ts.",
        title_zh: "Tom 与 Ava 的智能体都修改了 tailwind.config.ts。",
        severity: OverlapSeverity.Low, s0: 2, s1: 7, s2: -1,
    });
    om.conflicts.push(OverlapConflict {
        id: "c7", label: "Same work", label_zh: "重复开发",
        title: "Sam's and Priya's agents are both building the plan comparison table.",
        title_zh: "Sam 与 Priya 的智能体都在重复构建套餐对比表格。",
        severity: OverlapSeverity.Medium, s0: 1, s1: 4, s2: -1,
    });
    om.conflicts.push(OverlapConflict {
        id: "c8", label: "Same work", label_zh: "重复开发",
        title: "Noah's and Elif's agents are both writing the usage-based billing guide.",
        title_zh: "Noah 与 Elif 的智能体都在编写按量计费指南。",
        severity: OverlapSeverity.Medium, s0: 3, s1: 8, s2: -1,
    });
}

fn draw_cubic_bezier(dl: kui_ui::DrawList&, x0: f32, y0: f32, x1: f32, y1: f32, dashed: bool, col: kgpui::Hsla, width: f32) {
    let mid_x = (x0 + x1) * 0.5;
    if dashed {
        let dashes: i64 = 16;
        for d in 0..dashes {
            let t0 = d / (dashes * 1.0);
            let t1 = (d + 0.52) / (dashes * 1.0);
            let i0 = 1.0 - t0;
            let ax = i0 * i0 * i0 * x0 + 3.0 * i0 * i0 * t0 * mid_x + 3.0 * i0 * t0 * t0 * mid_x + t0 * t0 * t0 * x1;
            let ay = i0 * i0 * i0 * y0 + 3.0 * i0 * i0 * t0 * y0 + 3.0 * i0 * t0 * t0 * y1 + t0 * t0 * t0 * y1;
            let i1 = 1.0 - t1;
            let bx = i1 * i1 * i1 * x0 + 3.0 * i1 * i1 * t1 * mid_x + 3.0 * i1 * t1 * t1 * mid_x + t1 * t1 * t1 * x1;
            let by = i1 * i1 * i1 * y0 + 3.0 * i1 * i1 * t1 * y0 + 3.0 * i1 * t1 * t1 * y1 + t1 * t1 * t1 * y1;
            var seg = kui_ui::PathBuilder { .. };
            seg.move_to(kui_ui::point(ax, ay));
            seg.line_to(kui_ui::point(bx, by));
            seg.stroke_into(dl, width, col, true);
        }
    } else {
        var pb = kui_ui::PathBuilder { .. };
        pb.move_to(kui_ui::point(x0, y0));
        pb.cubic_to(kui_ui::point(mid_x, y0), kui_ui::point(mid_x, y1), kui_ui::point(x1, y1));
        pb.stroke_into(dl, width, col, true);
    }
}

fn render(ui: kui_ui::Ui&, om: AgentOverlapMap&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(om.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let zh = kui::tr(ui, "en", "zh") == "zh";

    let wrap_w = clamp(ui.viewport_w - 40.0, 560.0, 840.0);
    let inner_w = wrap_w - 44.0;
    let chip_bg = if p.dark { kui_ui::rgb(0x1f1f23) } else { kui_ui::rgb(0xffffff) };
    let pill_bg = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.10) } else { p.card };
    let title_str: const u8[:] = if om.title.len > 0 { om.title } else { kui::tr(ui, "Agent overlaps", "智能体工作重叠") };

    // Severity filter tabs
    var filter_tabs = kui_ui::div(ui)
        .p(2.0).rounded(8.0).bg(p.subtle).border_1().border_color(p.line)
        .flex_row().items_center().gap(2.0).flex_none();
    for fi in 0..4 {
        let feid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "ftab"), fi);
        if ui.was_clicked(feid) { om.sev_filter = fi; }
        let active = om.sev_filter == fi;
        let lbl: const u8[:] = if fi == 0 {
            kui::tr(ui, "All", "全部")
        } else if fi == 1 {
            severity_label(ui, OverlapSeverity.High)
        } else if fi == 2 {
            severity_label(ui, OverlapSeverity.Medium)
        } else {
            severity_label(ui, OverlapSeverity.Low)
        };
        var tab = kui_ui::div(ui)
            .id_u64(feid)
            .h(24.0).px_pad(8.0).rounded(6.0)
            .bg(if active { pill_bg } else { kgpui::transparent_black() })
            .border_1().border_color(if active { p.line } else { kgpui::transparent_black() })
            .flex_row().items_center().gap(5.0).cursor_pointer();
        if fi > 0 {
            let dc = if fi == 1 { p.red } else if fi == 2 { p.amber } else { p.faint };
            tab = tab.child(kui_ui::div(ui).size(6.0).rounded(3.0).bg(dc).flex_none());
        }
        var t_el = kui_ui::text_el(ui, lbl).text_size(11.5).text_color(if active { p.strong } else { p.muted }).whitespace_nowrap();
        if active { t_el = t_el.font_medium(); }
        tab = tab.child(t_el);
        filter_tabs = filter_tabs.child(tab);
    }

    let cn = om.conflicts.len;
    let sn = om.slots.len;
    var vis_c_mask: i64 = 0;
    var vis_c_cnt: i64 = 0;
    var vis_slot_mask: i64 = 0;

    for ci in 0..cn {
        if bit_set(om.resolved_mask, ci) { continue; }
        let cf = om.conflicts[ci];
        let match_f = om.sev_filter == 0
            || (om.sev_filter == 1 && cf.severity == OverlapSeverity.High)
            || (om.sev_filter == 2 && cf.severity == OverlapSeverity.Medium)
            || (om.sev_filter == 3 && cf.severity == OverlapSeverity.Low);
        if match_f {
            vis_c_mask = vis_c_mask | (1 << ci);
            vis_c_cnt += 1;
            if cf.s0 >= 0 { vis_slot_mask = vis_slot_mask | (1 << cf.s0); }
            if cf.s1 >= 0 { vis_slot_mask = vis_slot_mask | (1 << cf.s1); }
            if cf.s2 >= 0 { vis_slot_mask = vis_slot_mask | (1 << cf.s2); }
        }
    }

    let header = kui_ui::div(ui)
        .w_full().flex_row().items_center().justify_between().gap(10.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::text_el(ui, title_str).text_size(14.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(20.0).px_pad(7.0).rounded(6.0).bg(p.chip).flex_row().items_center().flex_none()
                        .child(kui_ui::text_el(ui, str(vis_c_cnt)).text_size(12.0).font_medium().text_color(p.muted).whitespace_nowrap())
                )
        )
        .child(filter_tabs);

    if vis_c_cnt == 0 {
        let rst_eid = kui_ui::eid_child(base_eid, "reset-all");
        if ui.was_clicked(rst_eid) {
            om.resolved_mask = 0;
            om.sev_filter = 0;
            om.modal_kind = OverlapModal.None;
            om.modal_idx = -1;
        }
        let body = kui_ui::div(ui)
            .w_full().py_pad(28.0).flex_col().items_center().gap(10.0)
            .child(kui_ui::text_el(ui, kui::tr(ui, "No overlaps right now — everyone's agents are in sync.", "当前没有任何冲突——所有成员的智能体均保持同步。")).text_size(13.0).text_color(p.muted))
            .child(
                kui_ui::div(ui).id_u64(rst_eid).h(28.0).px_pad(11.0).rounded(7.0)
                    .bg(if ui.is_hovered(rst_eid) { p.hover } else { p.card }).border_1().border_color(p.line_strong)
                    .flex_row().items_center().gap(5.0).cursor_pointer()
                    .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.0, p.ink))
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Reset sample overlaps", "恢复示例冲突")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
            );
        return kui_ui::div(ui).id_u64(base_eid).w_full().flex_col().items_center()
            .child(kui_ui::div(ui).w(wrap_w).p(22.0).rounded(14.0).bg(p.card).border_1().border_color(p.line).flex_col().gap(18.0).child(header).child(body));
    }

    var hov_kind = OverlapHover.None;
    var hov_idx: i64 = -1;
    for si in 0..sn {
        if !bit_set(vis_slot_mask, si) { continue; }
        let seid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "ochip"), si);
        if ui.is_hovered(seid) { hov_kind = OverlapHover.Agent; hov_idx = si; }
        if ui.was_clicked(seid) { om.modal_kind = OverlapModal.Agent; om.modal_idx = si; }
    }
    for ci in 0..cn {
        if !bit_set(vis_c_mask, ci) { continue; }
        let ceid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "obadge"), ci);
        if ui.is_hovered(ceid) { hov_kind = OverlapHover.Conflict; hov_idx = ci; }
        if ui.was_clicked(ceid) { om.modal_kind = OverlapModal.Conflict; om.modal_idx = ci; }
    }

    let foc_kind = if hov_kind != OverlapHover.None {
        hov_kind
    } else if om.modal_kind == OverlapModal.Conflict {
        OverlapHover.Conflict
    } else if om.modal_kind == OverlapModal.Agent {
        OverlapHover.Agent
    } else {
        OverlapHover.None
    };
    let foc_idx = if hov_kind != OverlapHover.None { hov_idx } else { om.modal_idx };

    let chip_w: f32 = if inner_w >= 680.0 { 206.0 } else { 174.0 };
    let chip_h: f32 = 36.0;
    let chip_gap: f32 = 12.0;
    let badge_w: f32 = 104.0;
    let badge_h: f32 = 24.0;
    let badge_gap: f32 = 14.0;

    var left_cnt: i64 = 0;
    var right_cnt: i64 = 0;
    for si in 0..sn {
        if !bit_set(vis_slot_mask, si) { continue; }
        if om.slots[si].left_col { left_cnt += 1; } else { right_cnt += 1; }
    }
    let left_total_h = if left_cnt > 0 { left_cnt * chip_h + (left_cnt - 1) * chip_gap } else { 0.0 };
    let right_total_h = if right_cnt > 0 { right_cnt * chip_h + (right_cnt - 1) * chip_gap } else { 0.0 };
    let mid_total_h = vis_c_cnt * badge_h + (vis_c_cnt - 1) * badge_gap;
    let diag_h = max(240.0, max(mid_total_h, max(left_total_h, right_total_h)) + 16.0);

    let left_y0 = (diag_h - left_total_h) * 0.5;
    let right_y0 = (diag_h - right_total_h) * 0.5;
    let mid_y0 = (diag_h - mid_total_h) * 0.5;
    let mid_x_left = (inner_w - badge_w) * 0.5;
    let mid_x_right = mid_x_left + badge_w;
    let right_x_left = inner_w - chip_w;

    var slot_cy: f32[12] = [0.0; 12];
    var li_ord: i64 = 0;
    var ri_ord: i64 = 0;
    for si in 0..sn {
        if !bit_set(vis_slot_mask, si) { continue; }
        if om.slots[si].left_col {
            slot_cy[si] = left_y0 + li_ord * (chip_h + chip_gap) + chip_h * 0.5;
            li_ord += 1;
        } else {
            slot_cy[si] = right_y0 + ri_ord * (chip_h + chip_gap) + chip_h * 0.5;
            ri_ord += 1;
        }
    }
    var badge_cy: f32[12] = [0.0; 12];
    var bi_ord: i64 = 0;
    for ci in 0..cn {
        if !bit_set(vis_c_mask, ci) { continue; }
        badge_cy[ci] = mid_y0 + bi_ord * (badge_h + badge_gap) + badge_h * 0.5;
        bi_ord += 1;
    }

    var dl = kui_ui::DrawList { .. };
    for ci in 0..cn {
        if !bit_set(vis_c_mask, ci) { continue; }
        let cf = om.conflicts[ci];
        let by = badge_cy[ci];
        let base_col = severity_stroke(cf.severity, p);
        let is_low = cf.severity == OverlapSeverity.Low;
        let rest_a: f32 = if is_low { 0.30 } else { 0.46 };

        for k in 0..3 {
            let s_idx = if k == 0 { cf.s0 } else if k == 1 { cf.s1 } else { cf.s2 };
            if s_idx < 0 || !bit_set(vis_slot_mask, s_idx) { continue; }
            let sl = om.slots[s_idx];
            let sy = slot_cy[s_idx];
            let x0 = if sl.left_col { chip_w } else { right_x_left };
            let x1 = if sl.left_col { mid_x_left } else { mid_x_right };
            let is_lit = (foc_kind == OverlapHover.Conflict && foc_idx == ci)
                || (foc_kind == OverlapHover.Agent && foc_idx == s_idx);
            let is_dim = foc_kind != OverlapHover.None && !is_lit;
            let alpha = if is_lit { 0.92 } else if is_dim { 0.11 } else { rest_a };
            let sw = if is_lit { 1.85 } else { 1.25 };
            draw_cubic_bezier(dl, x0, sy, x1, by, is_low, base_col.with_alpha(alpha), sw);
        }
    }

    var diagram = kui_ui::div(ui)
        .w(inner_w).h(diag_h).relative()
        .child(kui_ui::canvas_el(ui, inner_w, diag_h, dl.vertices).absolute().top(0.0).left(0.0));

    for si in 0..sn {
        if !bit_set(vis_slot_mask, si) { continue; }
        let sl = om.slots[si];
        let seid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "ochip"), si);
        let col = slot_color(sl.color_idx, p);
        let is_sel = om.modal_kind == OverlapModal.Agent && om.modal_idx == si;
        var dimmed = false;
        if foc_kind == OverlapHover.Agent { dimmed = foc_idx != si; }
        else if foc_kind == OverlapHover.Conflict && foc_idx >= 0 && foc_idx < cn { dimmed = !conflict_has_slot(om.conflicts[foc_idx], si); }
        let chip_x = if sl.left_col { 0.0 } else { right_x_left };
        let chip_y = slot_cy[si] - chip_h * 0.5;
        let hov = ui.is_hovered(seid);
        let bg_c = if hov { kui::pro_mix_color(chip_bg, col, if p.dark { 0.08 } else { 0.04 }) } else { chip_bg };
        let bdr_c = if is_sel { col.with_alpha(0.65) } else { p.line_strong.with_alpha(0.75) };

        diagram = diagram.child(
            kui_ui::div(ui)
                .id_u64(seid)
                .absolute().left(chip_x).top(chip_y)
                .w(chip_w).h(chip_h).px_pad(10.0).rounded(8.0)
                .bg(bg_c).border_1().border_color(bdr_c)
                .flex_row().items_center().gap(7.0).cursor_pointer()
                .child(kui::pro_person_avatar(ui, sl.full_name, 18.0, false, kui::ProPresence.Hidden))
                .child(kui_ui::text_el(ui, sl.first_name).text_size(12.5).font_medium().text_color(if dimmed { p.faint } else { p.strong }).whitespace_nowrap())
                .child(kui::pro_app_tile(ui, sl.harness, 14.0))
                .child(kui_ui::div(ui).flex_1().min_w(0.0).child(kui_ui::text_el(ui, sl.agent_name).text_size(12.0).text_color(if dimmed { p.faint } else { p.muted }).whitespace_nowrap()))
        );
    }

    for ci in 0..cn {
        if !bit_set(vis_c_mask, ci) { continue; }
        let cf = om.conflicts[ci];
        let ceid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "obadge"), ci);
        let is_sel = om.modal_kind == OverlapModal.Conflict && om.modal_idx == ci;
        var dimmed = false;
        if foc_kind == OverlapHover.Conflict { dimmed = foc_idx != ci; }
        else if foc_kind == OverlapHover.Agent { dimmed = !conflict_has_slot(cf, foc_idx); }
        let sbg = severity_bg(cf.severity, p);
        let sfg = severity_fg(cf.severity, p);
        let hov = ui.is_hovered(ceid);
        let bg_c = if hov { kui::pro_mix_color(sbg, sfg, 0.08) } else { sbg };
        let bdr_c = if is_sel { sfg.with_alpha(0.60) } else if cf.severity == OverlapSeverity.High { p.red.with_alpha(0.28) } else if cf.severity == OverlapSeverity.Medium { p.amber.with_alpha(0.30) } else { p.line };
        let lbl: const u8[:] = if zh && cf.label_zh.len > 0 { cf.label_zh } else { cf.label };

        diagram = diagram.child(
            kui_ui::div(ui)
                .id_u64(ceid)
                .absolute().left(mid_x_left).top(badge_cy[ci] - badge_h * 0.5)
                .w(badge_w).h(badge_h).px_pad(10.0).rounded(6.0)
                .bg(if dimmed { p.subtle } else { bg_c }).border_1().border_color(bdr_c)
                .flex_row().items_center().justify_center().cursor_pointer()
                .child(kui_ui::text_el(ui, lbl).text_size(12.0).font_medium().text_color(if dimmed { p.faint } else { sfg }).whitespace_nowrap())
        );
    }

    // In-sync footer
    var sync_names: u8[..128] = [];
    var sync_cnt: i64 = 0;
    var first_sync_idx: i64 = -1;
    let pn = om.people.len;
    for pi in 0..pn {
        var has_cf = false;
        for ci in 0..cn {
            if bit_set(om.resolved_mask, ci) { continue; }
            let cf = om.conflicts[ci];
            if (cf.s0 >= 0 && om.slots[cf.s0].person_idx == pi)
                || (cf.s1 >= 0 && om.slots[cf.s1].person_idx == pi)
                || (cf.s2 >= 0 && om.slots[cf.s2].person_idx == pi) {
                has_cf = true;
                break;
            }
        }
        if !has_cf {
            if sync_cnt == 0 { first_sync_idx = pi; } else { sync_names.append(", "); }
            sync_names.append(om.people[pi].first_name);
            sync_cnt += 1;
        }
    }

    var card = kui_ui::div(ui)
        .w(wrap_w).p(22.0).rounded(14.0)
        .bg(p.card).border_1().border_color(p.line).relative()
        .flex_col().gap(18.0)
        .child(header)
        .child(diagram);

    if sync_cnt > 0 && first_sync_idx >= 0 && first_sync_idx < pn {
        let phrase: const u8[:] = if sync_cnt == 1 {
            kui::tr(ui, "is in sync", "处于同步状态")
        } else {
            kui::tr(ui, "are in sync", "处于同步状态")
        };
        card = card.child(
            kui_ui::div(ui)
                .w_full().pt(12.0).border_t_1().border_color(p.line)
                .flex_row().items_center().gap(8.0)
                .child(kui::pro_person_avatar(ui, om.people[first_sync_idx].name, 18.0, false, kui::ProPresence.Hidden))
                .child(kui_ui::text_el(ui, str(sync_names, " ", phrase)).text_size(12.0).text_color(p.muted))
        );
    }

    let close_m_eid = kui_ui::eid_child(base_eid, "close-modal");
    if ui.was_clicked(close_m_eid) { om.modal_kind = OverlapModal.None; om.modal_idx = -1; }

    if om.modal_kind == OverlapModal.Conflict && om.modal_idx >= 0 && om.modal_idx < cn && !bit_set(om.resolved_mask, om.modal_idx) {
        let cf = om.conflicts[om.modal_idx];
        let keep_eid = kui_ui::eid_child(base_eid, "keep-btn");
        let res_eid = kui_ui::eid_child(base_eid, "resolve-btn");
        if ui.was_clicked(keep_eid) { om.modal_kind = OverlapModal.None; om.modal_idx = -1; }
        if ui.was_clicked(res_eid) {
            om.resolved_mask = om.resolved_mask | (1 << om.modal_idx);
            om.toast_idx = om.modal_idx;
            om.toast_at = now_s;
            om.modal_kind = OverlapModal.None;
            om.modal_idx = -1;
        }
        let sbg = severity_bg(cf.severity, p);
        let sfg = severity_fg(cf.severity, p);
        let clbl: const u8[:] = if zh && cf.label_zh.len > 0 { cf.label_zh } else { cf.label };
        let ctitle: const u8[:] = if zh && cf.title_zh.len > 0 { cf.title_zh } else { cf.title };

        var involved = kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).flex_col().gap(6.0);
        for k in 0..3 {
            let si = if k == 0 { cf.s0 } else if k == 1 { cf.s1 } else { cf.s2 };
            if si < 0 { continue; }
            let sl = om.slots[si];
            let sl_note: const u8[:] = if zh && sl.note_zh.len > 0 { sl.note_zh } else { sl.note };
            involved = involved.child(
                kui_ui::div(ui).w_full().p(6.0).rounded(7.0).bg(p.subtle).flex_row().items_center().gap(8.0)
                    .child(kui::pro_agent_avatar(ui, sl.harness, 22.0))
                    .child(
                        kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(1.0)
                            .child(
                                kui_ui::div(ui).flex_row().items_center().gap(5.0)
                                    .child(kui_ui::text_el(ui, sl.full_name).text_size(12.5).font_medium().text_color(p.strong).whitespace_nowrap())
                                    .child(kui_ui::text_el(ui, sl.agent_name).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                            )
                            .child(kui_ui::text_el(ui, sl_note).text_size(11.5).text_color(p.muted))
                    )
            );
        }

        let fg_pri = if p.dark { kui_ui::rgb(0x09090b) } else { kui_ui::rgb(0xffffff) };
        let dlg = kui_ui::div(ui)
            .w(348.0).p(12.0).rounded(10.0)
            .bg(p.card).border_1().border_color(p.line_strong)
            .flex_col().gap(9.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(7.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(7.0)
                            .child(kui_ui::div(ui).h(21.0).px_pad(8.0).rounded(5.0).bg(sbg).flex_row().items_center().child(kui_ui::text_el(ui, clbl).text_size(11.5).font_medium().text_color(sfg).whitespace_nowrap()))
                            .child(kui_ui::text_el(ui, severity_label(ui, cf.severity)).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                    )
                    .child(kui_ui::div(ui).id_u64(close_m_eid).size(24.0).rounded(5.0).flex_row().items_center().justify_center().cursor_pointer().child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted)))
            )
            .child(kui_ui::text_el(ui, ctitle).text_size(12.5).text_color(p.ink))
            .child(involved)
            .child(
                kui_ui::div(ui).w_full().pt(6.0).border_t_1().border_color(p.line).flex_row().justify_end().gap(6.0)
                    .child(
                        kui_ui::div(ui).id_u64(keep_eid).h(26.0).px_pad(9.0).rounded(6.0)
                            .bg(if ui.is_hovered(keep_eid) { p.hover } else { p.card }).border_1().border_color(p.line_strong)
                            .flex_row().items_center().cursor_pointer()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Keep watching", "继续观察")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).id_u64(res_eid).h(26.0).px_pad(9.0).rounded(6.0)
                            .bg(p.ink).flex_row().items_center().gap(4.0).cursor_pointer()
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.5, fg_pri))
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Resolve conflict", "标记已解决")).text_size(12.0).font_medium().text_color(fg_pri).whitespace_nowrap())
                    )
            );

        card = card.child(
            kui_ui::div(ui)
                .absolute().left(0.0).top(0.0).w(wrap_w).h(diag_h + 116.0)
                .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.48 } else { 0.20 }))
                .flex_row().items_center().justify_center()
                .child(dlg)
        );
    } else if om.modal_kind == OverlapModal.Agent && om.modal_idx >= 0 && om.modal_idx < sn {
        let sl = om.slots[om.modal_idx];
        let sl_note: const u8[:] = if zh && sl.note_zh.len > 0 { sl.note_zh } else { sl.note };
        var rel_list = kui_ui::div(ui).w_full().pt(8.0).border_t_1().border_color(p.line).flex_col().gap(6.0);
        for ci in 0..cn {
            if bit_set(om.resolved_mask, ci) { continue; }
            let cf = om.conflicts[ci];
            if !conflict_has_slot(cf, om.modal_idx) { continue; }
            let reid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "arel"), ci);
            if ui.was_clicked(reid) { om.modal_kind = OverlapModal.Conflict; om.modal_idx = ci; }
            let sbg = severity_bg(cf.severity, p);
            let sfg = severity_fg(cf.severity, p);
            let rlbl: const u8[:] = if zh && cf.label_zh.len > 0 { cf.label_zh } else { cf.label };
            let rtitle: const u8[:] = if zh && cf.title_zh.len > 0 { cf.title_zh } else { cf.title };
            rel_list = rel_list.child(
                kui_ui::div(ui).id_u64(reid).w_full().p(7.0).rounded(7.0)
                    .bg(if ui.is_hovered(reid) { p.hover } else { p.subtle })
                    .flex_col().gap(4.0).cursor_pointer()
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui_ui::div(ui).h(19.0).px_pad(6.0).rounded(4.0).bg(sbg).flex_row().items_center().child(kui_ui::text_el(ui, rlbl).text_size(11.0).font_medium().text_color(sfg).whitespace_nowrap()))
                            .child(kui_ui::text_el(ui, severity_label(ui, cf.severity)).text_size(11.0).text_color(p.muted).whitespace_nowrap())
                    )
                    .child(kui_ui::text_el(ui, rtitle).text_size(12.0).text_color(p.text))
            );
        }

        let dlg = kui_ui::div(ui)
            .w(340.0).p(12.0).rounded(10.0)
            .bg(p.card).border_1().border_color(p.line_strong)
            .flex_col().gap(8.0)
            .child(
                kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(8.0)
                            .child(kui::pro_agent_avatar(ui, sl.harness, 26.0))
                            .child(
                                kui_ui::div(ui).flex_col().gap(1.0)
                                    .child(kui_ui::text_el(ui, sl.full_name).text_size(13.5).font_medium().text_color(p.strong))
                                    .child(kui_ui::text_el(ui, sl.agent_name).text_size(11.5).text_color(p.muted))
                            )
                    )
                    .child(kui_ui::div(ui).id_u64(close_m_eid).size(24.0).rounded(5.0).flex_row().items_center().justify_center().cursor_pointer().child(kui::pro_icon(ui, kui::ProIcon.Close, 12.0, p.muted)))
            )
            .child(kui_ui::text_el(ui, sl_note).text_size(12.0).text_color(p.text))
            .child(rel_list);

        card = card.child(
            kui_ui::div(ui)
                .absolute().left(0.0).top(0.0).w(wrap_w).h(diag_h + 116.0)
                .bg(kui_ui::hsla(0.0, 0.0, 0.0, if p.dark { 0.48 } else { 0.20 }))
                .flex_row().items_center().justify_center()
                .child(dlg)
        );
    }

    if om.toast_idx >= 0 && om.toast_idx < cn && (now_s - om.toast_at) < 3.0 {
        let cf = om.conflicts[om.toast_idx];
        let clbl: const u8[:] = if zh && cf.label_zh.len > 0 { cf.label_zh } else { cf.label };
        card = card.child(kui::pro_toast_banner(ui, str(kui::tr(ui, "Resolved overlap", "已解决冲突"), " (", clbl, ")"), p.green));
    }

    kui_ui::div(ui).id_u64(base_eid).w_full().flex_col().items_center().child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo_agent_overlap_map_state");
    var res_mask: i64 = 0;
    var packed_ui: i64 = 0;
    var t_idx: i64 = -1;
    var t_at: f32 = -10.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0; // bits0..15=resolved_mask, bits16..31=packed_ui
            r.scroll_y = -1.0;
            r.float_val = -10.0;
        }
        res_mask = r.int_val & 65535;
        packed_ui = (r.int_val >> 16) & 65535;
        t_idx = r.scroll_y as i64;
        t_at = r.float_val;
    }

    let mk_i = (packed_ui >> 2) & 3;
    let mk = if mk_i == 1 { OverlapModal.Conflict } else if mk_i == 2 { OverlapModal.Agent } else { OverlapModal.None };
    let m_idx = ((packed_ui >> 4) & 63) - 1;

    var om = AgentOverlapMap {
        id_str: "agent-overlap-map",
        resolved_mask: res_mask,
        sev_filter: packed_ui & 3,
        modal_kind: mk,
        modal_idx: m_idx,
        toast_idx: t_idx,
        toast_at: t_at,
        ..
    };
    populate_default_overlap(om);

    let el = render(ui, om);

    {
        let r .= ui.state_of(sid);
        let next_mk: i64 = if om.modal_kind == OverlapModal.Conflict { 1 } else if om.modal_kind == OverlapModal.Agent { 2 } else { 0 };
        let next_pui = (om.sev_filter & 3) | (next_mk << 2) | (((om.modal_idx + 1) & 63) << 4);
        r.int_val = (om.resolved_mask & 65535) | ((next_pui & 65535) << 16);
        r.scroll_y = om.toast_idx * 1.0;
        r.float_val = om.toast_at;
    }

    el
}
