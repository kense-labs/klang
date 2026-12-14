// AgentLedger — System-mutation audit ledger with before -> after diffs and dependency-aware Undo / Redo.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_ledger.rs.

namespace kui_agent_ledger;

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

let LEDGER_DOC_SVG: const u8[:] = "<rect x=\"2\" y=\"1.8\" width=\"12\" height=\"12.4\" rx=\"2.6\" stroke=\"currentColor\" stroke-width=\"1.3\" fill=\"none\"/><path d=\"M5 5.4h6M5 8h6M5 10.6h3.6\" stroke=\"currentColor\" stroke-width=\"1.3\" stroke-linecap=\"round\" fill=\"none\"/>";
let REDO_SVG: const u8[:] = "<path d=\"M20 7H9C5.68629 7 3 9.68629 3 13C3 16.3137 5.68629 19 9 19H16\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/><path d=\"M16 3L20 7L16 11\" stroke=\"currentColor\" stroke-linecap=\"round\" stroke-linejoin=\"round\" stroke-width=\"1.8\" fill=\"none\"/>";

enum AgentLedgerEvent {
    Undo,
    Redo,
    PreviewChanged,
}

struct LedgerEntry {
    id: const u8[:] = "",
    action: const u8[:] = "",
    action_zh: const u8[:] = "",
    target: const u8[:] = "",
    target_zh: const u8[:] = "",
    system: const u8[:] = "",
    age_secs: i64 = 0,
    before_val: const u8[:] = "",
    after_val: const u8[:] = "",
    after_zh: const u8[:] = "",
    detail: const u8[:] = "",
    detail_zh: const u8[:] = "",
    reversible: bool = true,
    dep0: i64 = -1,
    dep1: i64 = -1,
}

struct UndoBlastRadius {
    also_mask: i64 = 0,
    kept_mask: i64 = 0,
    also_count: i64 = 0,
}

root struct AgentLedger {
    id_str: const u8[:] = "launch-ledger",
    title: const u8[:] = "",
    agent: const u8[:] = "",
    entries: LedgerEntry[>..] = [],
    undone_mask: i64 = 0,
    toast_kind: i64 = 0, // 0=none, 1=undo1, 2=undoChain, 3=redo
    toast_count: i64 = 0,
    toast_started: f32 = -10.0,
    loading: bool = false,
    empty: bool = false,
}

fn bit_set(mask: i64, idx: i64) -> bool {
    ((mask >> idx) & 1) != 0
}

fn populate_default_ledger(al: AgentLedger&) {
    al.entries.clear();

    // 0: email (irreversible; depends on price(2) & deploy(3))
    al.entries.push(LedgerEntry {
        id: "email", action: "Sent launch email", action_zh: "已发送上线邮件",
        target: "3,812 customers", target_zh: "3,812 位客户",
        system: "Gmail", age_secs: 0,
        detail: "New Pro pricing & launch code KENSE20", detail_zh: "新版 Pro 定价说明与优惠码 KENSE20",
        reversible: false, dep0: 2, dep1: 3,
    });
    // 1: deals (reversible; depends on price(2))
    al.entries.push(LedgerEntry {
        id: "deals", action: "Updated 212 deals", action_zh: "更新 212 笔商机",
        target: "Renewals in Q4", target_zh: "Q4 续约合同",
        system: "HubSpot", age_secs: 25,
        before_val: "$29 / seat", after_val: "$34 / seat", after_zh: "$34 / seat",
        reversible: true, dep0: 2, dep1: -1,
    });
    // 2: price (reversible)
    al.entries.push(LedgerEntry {
        id: "price", action: "Changed price", action_zh: "调整套餐单价",
        target: "Pro plan", target_zh: "Pro 专业版",
        system: "Stripe", age_secs: 60,
        before_val: "$29 / month", after_val: "$34 / month", after_zh: "$34 / month",
        reversible: true, dep0: -1, dep1: -1,
    });
    // 3: deploy (reversible; depends on pr(4))
    al.entries.push(LedgerEntry {
        id: "deploy", action: "Deployed", action_zh: "部署生产站点",
        target: "kense.dev", target_zh: "kense.dev",
        system: "Vercel", age_secs: 120,
        before_val: "#481", after_val: "#483 in production", after_zh: "#483 生产生效",
        reversible: true, dep0: 4, dep1: -1,
    });
    // 4: pr (reversible)
    al.entries.push(LedgerEntry {
        id: "pr", action: "Merged PR #482", action_zh: "合并 PR #482",
        target: "Pricing page v2", target_zh: "新版定价页 v2",
        system: "GitHub", age_secs: 180,
        before_val: "pricing-v2", after_val: "main", after_zh: "main",
        reversible: true, dep0: -1, dep1: -1,
    });
}

fn compute_undo_blast(entries: const LedgerEntry[:], undone_mask: i64, root_idx: i64) -> UndoBlastRadius {
    var out = UndoBlastRadius { .. };
    let n = entries.len;
    var reachable = 1 << root_idx;
    for _ in 0..n {
        for i in 0..n {
            if bit_set(reachable, i) { continue; }
            let e = entries[i];
            let depends = (e.dep0 >= 0 && bit_set(reachable, e.dep0)) || (e.dep1 >= 0 && bit_set(reachable, e.dep1));
            if depends {
                reachable = reachable | (1 << i);
                if !bit_set(undone_mask, i) {
                    if e.reversible {
                        out.also_mask = out.also_mask | (1 << i);
                        out.also_count += 1;
                    } else {
                        out.kept_mask = out.kept_mask | (1 << i);
                    }
                }
            }
        }
    }
    out
}

fn compute_redo_mask(entries: const LedgerEntry[:], undone_mask: i64, target_idx: i64) -> i64 {
    let n = entries.len;
    var to_redo = 1 << target_idx;
    for _ in 0..n {
        for i in 0..n {
            if !bit_set(to_redo, i) { continue; }
            let e = entries[i];
            if e.dep0 >= 0 && bit_set(undone_mask, e.dep0) && entries[e.dep0].reversible {
                to_redo = to_redo | (1 << e.dep0);
            }
            if e.dep1 >= 0 && bit_set(undone_mask, e.dep1) && entries[e.dep1].reversible {
                to_redo = to_redo | (1 << e.dep1);
            }
        }
    }
    to_redo & undone_mask
}

fn format_ledger_age(ui: const kui_ui::Ui&, secs: i64) -> u8[..32] {
    var out: u8[..32] = [];
    if secs < 5 {
        out.append(kui::tr(ui, "just now", "刚刚"));
    } else if secs < 60 {
        out.append(str(secs, "s ", kui::tr(ui, "ago", "前")));
    } else if secs < 3600 {
        out.append(str(secs / 60, "m ", kui::tr(ui, "ago", "前")));
    } else {
        out.append(str(secs / 3600, "h ", kui::tr(ui, "ago", "前")));
    }
    out
}

fn render(ui: kui_ui::Ui&, al: AgentLedger&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(al.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let zh = kui::tr(ui, "en", "zh") == "zh";
    let panel_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let wrap_w = clamp(ui.viewport_w - 40.0, 500.0, 680.0);
    let compact = wrap_w < 520.0;

    let n = al.entries.len;
    var undone_cnt: i64 = 0;
    for i in 0..n {
        if bit_set(al.undone_mask, i) { undone_cnt += 1; }
    }

    let title_str: const u8[:] = if al.title.len > 0 { al.title } else { kui::tr(ui, "Ledger", "系统变更账本") };
    let agent_str: const u8[:] = if al.agent.len > 0 { al.agent } else { kui::tr(ui, "Launch agent", "发布智能体") };

    var stats_right = kui_ui::div(ui).flex_row().items_center().gap(10.0)
        .child(kui_ui::text_el(ui, str(n, " ", kui::tr(ui, "changes", "项变更"))).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());
    if undone_cnt > 0 {
        stats_right = stats_right.child(
            kui_ui::text_el(ui, str(undone_cnt, " ", kui::tr(ui, "undone", "已撤销"))).text_size(12.0).font_medium().text_color(p.muted).whitespace_nowrap()
        );
    }

    let top_bar = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().justify_between().gap(8.0)
        .child(
            kui_ui::div(ui).flex_row().items_center().gap(8.0)
                .child(kui_ui::svg_el(ui, LEDGER_DOC_SVG, 16.0, 16.0, p.blue).flex_none())
                .child(kui_ui::text_el(ui, title_str).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, agent_str).text_size(13.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(stats_right);

    if al.empty || n == 0 {
        return kui_ui::div(ui).w(wrap_w).flex_col().gap(12.0)
            .child(top_bar)
            .child(
                kui_ui::div(ui).w_full().rounded(10.0).bg(panel_bg).border_1().border_color(p.line)
                    .child(kui::pro_empty_state(
                        ui, kui::ProIcon.ClipboardDoc,
                        kui::tr(ui, "No system changes yet", "尚无外部系统变更"),
                        kui::tr(ui, "Every record an agent creates, edits, or deploys appears here with before/after values and dependency-safe Undo.", "智能体在外部系统中执行的创建、修改或部署操作都将在此记录并支持依赖感知回滚。"),
                    ))
            );
    }

    // Detect hover over any Undo button to compute live dependency blast radius!
    var preview_idx: i64 = -1;
    for i in 0..n {
        if al.entries[i].reversible && !bit_set(al.undone_mask, i) {
            if ui.is_hovered(kui_ui::eid_index(base_eid, 40 + i)) {
                preview_idx = i;
            }
        }
    }
    let blast = if preview_idx >= 0 {
        compute_undo_blast(al.entries, al.undone_mask, preview_idx)
    } else {
        UndoBlastRadius { .. }
    };

    var list_panel = kui_ui::div(ui).w_full().p(4.0).rounded(10.0).bg(panel_bg)
        .border_1().border_color(p.line).flex_col();

    for i in 0..n {
        let e = al.entries[i];
        let is_undone = bit_set(al.undone_mask, i);
        let is_root = preview_idx == i;
        let is_also = bit_set(blast.also_mask, i);
        let is_kept = bit_set(blast.kept_mask, i);

        let undo_id = kui_ui::eid_index(base_eid, 40 + i);
        let redo_id = kui_ui::eid_index(base_eid, 80 + i);
        if e.reversible && !is_undone && ui.was_clicked(undo_id) {
            let b = compute_undo_blast(al.entries, al.undone_mask, i);
            al.undone_mask = al.undone_mask | (1 << i) | b.also_mask;
            al.toast_kind = if b.also_count > 0 { 2 } else { 1 };
            al.toast_count = 1 + b.also_count;
            al.toast_started = now_s;
        }
        if e.reversible && is_undone && ui.was_clicked(redo_id) {
            let rm = compute_redo_mask(al.entries, al.undone_mask, i);
            al.undone_mask = al.undone_mask & (~rm);
            al.toast_kind = 3;
            al.toast_started = now_s;
        }

        let row_bg = if is_root {
            p.blue.with_alpha(if p.dark { 0.12 } else { 0.07 })
        } else if is_also {
            p.blue.with_alpha(if p.dark { 0.08 } else { 0.045 })
        } else if is_kept {
            p.amber.with_alpha(if p.dark { 0.11 } else { 0.08 })
        } else {
            kui_ui::hsla(0.0, 0.0, 0.0, 0.0)
        };

        let disp_action = if zh { e.action_zh } else { e.action };
        let disp_target = if zh { e.target_zh } else { e.target };
        let disp_after = if zh { e.after_zh } else { e.after_val };
        let disp_detail = if zh { e.detail_zh } else { e.detail };

        let age_s = format_ledger_age(ui, e.age_secs);
        let time_txt = if compact { str(age_s) } else { str(age_s, " · ", e.system) };

        let second_line = if e.before_val.len > 0 {
            kui_ui::div(ui).w_full().flex_row().items_center().gap(5.0)
                .child(kui_ui::text_el(ui, e.before_val).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(kui::pro_icon(ui, kui::ProIcon.ArrowRight, 11.0, p.faint).flex_none())
                .child(kui_ui::text_el(ui, disp_after).text_size(11.5).text_color(if is_undone { p.muted } else { p.text }))
        } else {
            kui_ui::text_el(ui, disp_detail).text_size(11.5).text_color(p.muted)
        };

        let right_slot = if is_also {
            kui_ui::div(ui).h(22.0).px_pad(7.0).rounded(5.0).bg(p.accent_soft).flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 11.0, p.blue).flex_none())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Also undone", "一并撤销")).text_size(11.0).font_medium().text_color(p.blue).whitespace_nowrap())
        } else if is_kept {
            kui_ui::div(ui).h(22.0).px_pad(7.0).rounded(5.0).bg(p.amber_soft).flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Lock, 11.0, p.amber_ink).flex_none())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Can't undo", "无法撤回")).text_size(11.0).font_medium().text_color(p.amber_ink).whitespace_nowrap())
        } else if !e.reversible {
            kui_ui::div(ui).flex_row().items_center().gap(8.0).flex_none()
                .child(kui_ui::text_el(ui, time_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).h(24.0).px_pad(7.0).rounded(6.0).bg(p.chip).flex_none()
                        .flex_row().items_center().gap(4.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Lock, 11.5, p.muted).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Irreversible", "不可逆")).text_size(11.0).font_medium().text_color(p.muted).whitespace_nowrap())
                )
        } else if is_undone {
            kui_ui::div(ui).flex_row().items_center().gap(8.0).flex_none()
                .child(kui_ui::text_el(ui, time_txt).text_size(11.5).text_color(p.faint).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).id_u64(redo_id).h(24.0).px_pad(8.0).rounded(6.0)
                        .bg(p.chip).hover_bg(p.chip_hover).cursor_pointer().flex_none()
                        .flex_row().items_center().gap(4.5)
                        .child(kui_ui::svg_el(ui, REDO_SVG, 12.0, 24.0, p.ink).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Redo", "重做")).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                )
        } else {
            let btn_fg = if is_root { p.blue } else { p.ink };
            kui_ui::div(ui).flex_row().items_center().gap(8.0).flex_none()
                .child(kui_ui::text_el(ui, time_txt).text_size(11.5).text_color(p.muted).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).id_u64(undo_id).h(24.0).px_pad(8.0).rounded(6.0)
                        .bg(if is_root { p.accent_soft } else { p.chip }).hover_bg(p.accent_soft)
                        .border_1().border_color(if is_root { p.blue.with_alpha(0.45) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.0) })
                        .cursor_pointer().flex_none()
                        .flex_row().items_center().gap(4.5)
                        .child(kui::pro_icon(ui, kui::ProIcon.Undo, 12.0, btn_fg).flex_none())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(11.5).font_medium().text_color(btn_fg).whitespace_nowrap())
                )
        };

        var row = kui_ui::div(ui).w_full().min_h(54.0).px_pad(10.0).py_pad(8.0).rounded(7.0)
            .bg(row_bg).hover_bg(if is_root || is_also || is_kept { row_bg } else { p.hover.with_alpha(0.55) })
            .flex_row().items_center().gap(11.0);
        if i > 0 && !is_root && !is_also && !is_kept {
            row = row.border_t_1().border_color(p.line_soft);
        }
        row = row
            .child(kui_ui::div(ui).flex_none().opacity(if is_undone { 0.45 } else { 1.0 }).child(kui::pro_app_tile(ui, e.system, 28.0)))
            .child(
                kui_ui::div(ui).flex_1().min_w(0.0).flex_col().gap(2.0).opacity(if is_undone { 0.62 } else { 1.0 })
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui_ui::text_el(ui, disp_action).text_size(13.0).font_medium().text_color(if is_undone { p.muted } else { p.ink }).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, disp_target).text_size(12.5).text_color(if is_undone { p.muted } else { p.text }))
                    )
                    .child(second_line)
            )
            .child(right_slot);
        list_panel = list_panel.child(row);
    }

    var root_el = kui_ui::div(ui).w(wrap_w).relative().flex_col().gap(12.0)
        .child(top_bar)
        .child(list_panel);

    let toast_age = now_s - al.toast_started;
    if al.toast_kind > 0 && toast_age >= 0.0 && toast_age < 2.6 {
        let tmsg = if al.toast_kind == 2 {
            str(kui::tr(ui, "Rolled back mutation chain", "已回滚关联变更链"), " (", al.toast_count, ")")
        } else if al.toast_kind == 1 {
            str(kui::tr(ui, "Undid mutation", "已撤销该项变更"))
        } else {
            str(kui::tr(ui, "Reapplied mutation", "已重做变更"))
        };
        root_el = root_el.child(kui::pro_toast_banner(ui, tmsg, p.blue));
    }

    kui_ui::div(ui).w_full().flex_row().justify_center().child(root_el)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let st_base = kui_ui::eid_hash("agent-ledger-st");
    let st0 = kui_ui::eid_index(st_base, 0);

    var al = AgentLedger { .. };
    {
        let r0 .= ui.state_of(st0);
        if r0.initialized {
            al.undone_mask = r0.int_val;
            al.toast_kind = r0.scroll_x as i64;
            al.toast_count = r0.scroll_y as i64;
            al.toast_started = r0.float_val;
        }
    }

    populate_default_ledger(al);
    let el = render(ui, al);

    {
        let r0 .= ui.state_of(st0);
        r0.initialized = true;
        r0.int_val = al.undone_mask;
        r0.scroll_x = al.toast_kind;
        r0.scroll_y = al.toast_count;
        r0.float_val = al.toast_started;
    }
    el
}
