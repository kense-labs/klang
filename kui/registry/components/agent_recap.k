// AgentRecap — Overnight "While you were away" recap widget with PathBuilder Gaussian peak curve and 3-lane action board.
// Exact source-to-source pure-K port of KUI registry/src/components/agent_recap.rs.

namespace kui_agent_recap;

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

let ICON_DONE_SVG: const u8[:] = "<circle cx=\"8\" cy=\"8\" r=\"5.75\" stroke=\"currentColor\" stroke-width=\"1.35\" fill=\"none\"/><path d=\"m5.6 8.2 1.6 1.6 3.2-3.4\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" stroke-linejoin=\"round\" fill=\"none\"/>";
let ICON_NEEDS_SVG: const u8[:] = "<circle cx=\"8\" cy=\"5.25\" r=\"2.5\" stroke=\"currentColor\" stroke-width=\"1.35\" fill=\"none\"/><path d=\"M3.25 13.25c.6-2.35 2.45-3.75 4.75-3.75s4.15 1.4 4.75 3.75\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" fill=\"none\"/>";
let ICON_FAILED_SVG: const u8[:] = "<path d=\"M7.13 2.75a1 1 0 0 1 1.74 0l5.2 9.25a1 1 0 0 1-.87 1.5H2.8a1 1 0 0 1-.87-1.5z\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linejoin=\"round\" fill=\"none\"/><path d=\"M8 6.5v2.75M8 11.25v.01\" stroke=\"currentColor\" stroke-width=\"1.35\" stroke-linecap=\"round\" fill=\"none\"/>";

let CARD_H: f32 = 90.0;
let CHART_H: f32 = 96.0;

enum RecapKind {
    Needs,
    Failed,
    Done,
}

enum RecapCardState {
    Open,
    Resolved,
    Undone,
}

struct RecapEvent {
    id: const u8[:] = "",
    kind: RecapKind = RecapKind.Done,
    position: f32 = 0.5,
    at: const u8[:] = "",
    title: const u8[:] = "",
    title_zh: const u8[:] = "",
    detail: const u8[:] = "",
    detail_zh: const u8[:] = "",
    logo: const u8[:] = "",
    count: i64 = 0,
    action: const u8[:] = "",
    action_zh: const u8[:] = "",
    done_label: const u8[:] = "",
    done_label_zh: const u8[:] = "",
}

enum AgentRecapEvent {
    PrimaryAction,
    Review,
    Undo,
    Redo,
    SpotlightChanged,
}

root struct AgentRecap {
    id_str: const u8[:] = "morning-recap",
    title: const u8[:] = "",
    since_label: const u8[:] = "6:40 PM",
    until_label: const u8[:] = "8:10 AM",
    duration_pill: const u8[:] = "13h 30m",
    events: RecapEvent[>..] = [],
    states_packed: i64 = 0,
    limit: i64 = 3,
    spotlight_idx: i64 = -1,
    toast_idx: i64 = -1,
    toast_kind: i64 = 0,
    toast_at: f32 = -10.0,
    started_at: f32 = 0.0,
    loading: bool = false,
    empty: bool = false,
}

fn card_state_get(packed: i64, idx: i64) -> RecapCardState {
    let bits = (packed >> (idx * 2)) & 3;
    if bits == 1 { return RecapCardState.Resolved; }
    if bits == 2 { return RecapCardState.Undone; }
    RecapCardState.Open
}

fn card_state_set(packed: i64, idx: i64, st: RecapCardState) -> i64 {
    let shift = idx * 2;
    let cleared = packed & (~(3 << shift));
    let v: i64 = match st {
        Open => 0,
        Resolved => 1,
        Undone => 2,
    };
    cleared | (v << shift)
}

fn peak_weight(ev: RecapEvent) -> f32 {
    if ev.count >= 30 { return 0.88; }
    if ev.count >= 12 { return 0.78; }
    if ev.count >= 4 { return 0.66; }
    0.62
}

fn eval_recap_curve(u: f32, events: const RecapEvent[:]) -> f32 {
    let sigma: f32 = 0.036;
    var sum: f32 = 0.0;
    let n = events.len;
    for i in 0..n {
        let ev = events[i];
        let z = (u - ev.position) / sigma;
        let amp = peak_weight(ev);
        sum += amp * exp(-0.5 * z * z);
    }
    clamp(sum, 0.0, 0.94)
}

fn populate_default_recap(ar: AgentRecap&) {
    ar.events.clear();
    ar.events.push(RecapEvent {
        id: "refund", kind: RecapKind.Needs, position: 0.56, at: "2:14 AM",
        title: "Refund $240 to Acme Corp", title_zh: "向 Acme Corp 退款 $240",
        detail: "Support agent · over the $200 auto-approve limit",
        detail_zh: "客服智能体 · 超出 $200 自动放行额度",
        logo: "slack", count: 0,
        action: "Approve", action_zh: "批准",
        done_label: "Approved", done_label_zh: "已批准",
    });
    ar.events.push(RecapEvent {
        id: "merge", kind: RecapKind.Needs, position: 0.735, at: "4:37 AM",
        title: "Merge the checkout fix", title_zh: "合并结账修复补丁",
        detail: "All 212 tests green · needs maintainer merge",
        detail_zh: "全部 212 项测试通过 · 待维护者合并",
        logo: "github", count: 0,
        action: "Merge", action_zh: "合并",
        done_label: "Merged", done_label_zh: "已合并",
    });
    ar.events.push(RecapEvent {
        id: "sync", kind: RecapKind.Failed, position: 0.62, at: "3:02 AM",
        title: "Contact sync to the CRM", title_zh: "同步联系人至 CRM",
        detail: "Token expired after 1,284 of 3,900 contacts",
        detail_zh: "同步至 1,284 / 3,900 位联系人时令牌过期",
        logo: "drive", count: 0,
        action: "Retry", action_zh: "重试",
        done_label: "Fixed", done_label_zh: "已修复",
    });
    ar.events.push(RecapEvent {
        id: "tickets", kind: RecapKind.Done, position: 0.035, at: "7:05 PM",
        title: "Answered support tickets", title_zh: "自动回复客服工单",
        detail: "first reply in 2 min", detail_zh: "平均首响 2 分钟",
        logo: "slack", count: 38,
        action: "", action_zh: "", done_label: "Done", done_label_zh: "已完成",
    });
    ar.events.push(RecapEvent {
        id: "prs", kind: RecapKind.Done, position: 0.115, at: "8:10 PM",
        title: "Closed stale pull requests", title_zh: "关闭陈旧拉取请求",
        detail: "", detail_zh: "",
        logo: "github", count: 6,
        action: "", action_zh: "", done_label: "Done", done_label_zh: "已完成",
    });
    ar.events.push(RecapEvent {
        id: "issues", kind: RecapKind.Done, position: 0.285, at: "10:30 PM",
        title: "Triaged new issues", title_zh: "完成新问题分级分派",
        detail: "4 marked urgent", detail_zh: "4 项标记为紧急",
        logo: "linear", count: 17,
        action: "", action_zh: "", done_label: "Done", done_label_zh: "已完成",
    });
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

fn small_pill_btn(ui: kui_ui::Ui&, eid: u64, lbl: const u8[:], primary: bool, card_bg: kgpui::Hsla, p: kui::ProPalette) -> kui_ui::El, bool {
    let clk = ui.was_clicked(eid);
    let hov = ui.is_hovered(eid);
    let bg = if primary {
        if hov { kui::pro_mix_color(card_bg, p.ink, 0.05) } else { card_bg }
    } else {
        if hov { p.hover } else { kgpui::transparent_black() }
    };
    let bdr = if primary { p.line_strong } else { kgpui::transparent_black() };
    let fg = if primary { p.ink } else { p.muted };
    let btn = kui_ui::div(ui)
        .id_u64(eid)
        .h(24.0).px_pad(if primary { 9.0 } else { 8.0 }).rounded(6.0)
        .bg(bg).border_1().border_color(bdr)
        .flex_row().items_center().flex_none().cursor_pointer()
        .child(kui_ui::text_el(ui, lbl).text_size(12.0).font_medium().text_color(fg).whitespace_nowrap());
    return btn, clk;
}

fn render_card(ui: kui_ui::Ui&, ar: AgentRecap&, idx: i64, base_eid: u64, card_bg: kgpui::Hsla, now_s: f32, zh: bool, p: kui::ProPalette) -> kui_ui::El {
    let ev = ar.events[idx];
    let st = card_state_get(ar.states_packed, idx);
    let is_hot = ar.spotlight_idx == idx;
    let is_quiet = st == RecapCardState.Resolved || st == RecapCardState.Undone;

    let card_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rcard"), idx);
    if ui.was_clicked(card_eid) {
        if ar.spotlight_idx == idx { ar.spotlight_idx = -1; } else { ar.spotlight_idx = idx; }
    }

    let mark_el = if st == RecapCardState.Resolved {
        kui_ui::div(ui).size(18.0).rounded(9.0).bg(p.green_soft).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.green_ink))
    } else if ev.logo.len > 0 {
        kui::pro_app_tile(ui, ev.logo, 18.0)
    } else {
        kui_ui::div(ui).size(18.0).rounded(5.0).bg(p.chip).flex_none()
            .flex_row().items_center().justify_center()
            .child(kui::pro_icon(ui, kui::ProIcon.Sparkles, 11.0, p.muted))
    };

    let ev_title: const u8[:] = if zh && ev.title_zh.len > 0 { ev.title_zh } else { ev.title };
    let ev_detail: const u8[:] = if zh && ev.detail_zh.len > 0 { ev.detail_zh } else { ev.detail };
    let detail_col = if ev.kind == RecapKind.Failed && st == RecapCardState.Open { p.red } else { p.muted };

    let top_row = kui_ui::div(ui)
        .w_full().h(20.0).flex_row().items_center().gap(8.0)
        .child(mark_el)
        .child(kui_ui::text_el(ui, ev_title).flex_1().min_w(0.0).text_size(13.0).font_medium().text_color(if is_quiet { p.muted } else { p.ink }).truncate());

    var meta_row = kui_ui::div(ui)
        .w_full().h(18.0).pl(26.0).flex_row().items_center().gap(8.0)
        .child(kui_ui::text_el(ui, ev_detail).flex_1().min_w(0.0).text_size(12.0).text_color(detail_col).truncate());
    if ev.count > 0 {
        meta_row = meta_row.child(
            kui_ui::div(ui)
                .h(16.0).px_pad(5.0).rounded(4.0).bg(p.chip).flex_none()
                .flex_row().items_center()
                .child(kui_ui::text_el(ui, str(ev.count)).text_size(10.5).font_medium().text_color(p.text).whitespace_nowrap())
        );
    }
    meta_row = meta_row.child(kui_ui::text_el(ui, ev.at).text_size(11.0).text_color(p.faint).whitespace_nowrap().flex_none());

    var foot_row = kui_ui::div(ui).w_full().h(24.0).mt(6.0).flex_row().items_center();
    if ev.kind == RecapKind.Needs && st == RecapCardState.Open {
        let act_lbl: const u8[:] = if zh && ev.action_zh.len > 0 { ev.action_zh } else if ev.action.len > 0 { ev.action } else { kui::tr(ui, "Approve", "批准") };
        let rev_btn, rev_clk = small_pill_btn(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "rev"), idx), kui::tr(ui, "Review", "查看"), false, card_bg, p);
        let act_btn, act_clk = small_pill_btn(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "act"), idx), act_lbl, true, card_bg, p);
        if rev_clk { ar.spotlight_idx = idx; ar.toast_idx = idx; ar.toast_kind = 2; ar.toast_at = now_s; }
        if act_clk { ar.states_packed = card_state_set(ar.states_packed, idx, RecapCardState.Resolved); ar.toast_idx = idx; ar.toast_kind = 1; ar.toast_at = now_s; }
        foot_row = foot_row.justify_end().gap(4.0).child(rev_btn).child(act_btn);
    } else if ev.kind == RecapKind.Failed && st == RecapCardState.Open {
        let act_lbl: const u8[:] = if zh && ev.action_zh.len > 0 { ev.action_zh } else if ev.action.len > 0 { ev.action } else { kui::tr(ui, "Retry", "重试") };
        let ret_btn, ret_clk = small_pill_btn(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "retry"), idx), act_lbl, true, card_bg, p);
        if ret_clk { ar.states_packed = card_state_set(ar.states_packed, idx, RecapCardState.Resolved); ar.toast_idx = idx; ar.toast_kind = 1; ar.toast_at = now_s; }
        foot_row = foot_row.justify_end().child(ret_btn);
    } else if st == RecapCardState.Undone {
        let redo_btn, redo_clk = small_pill_btn(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "redo"), idx), kui::tr(ui, "Redo", "重做"), false, card_bg, p);
        if redo_clk { ar.states_packed = card_state_set(ar.states_packed, idx, RecapCardState.Open); ar.toast_idx = idx; ar.toast_kind = 4; ar.toast_at = now_s; }
        foot_row = foot_row.justify_between()
            .child(
                kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_row().items_center().flex_none()
                    .child(kui_ui::text_el(ui, kui::tr(ui, "Undone", "已撤销")).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
            )
            .child(redo_btn);
    } else {
        let badge_lbl: const u8[:] = if st == RecapCardState.Resolved {
            if zh && ev.done_label_zh.len > 0 { ev.done_label_zh } else if ev.done_label.len > 0 { ev.done_label } else { kui::tr(ui, "Approved", "已批准") }
        } else {
            kui::tr(ui, "Done", "已完成")
        };
        let undo_btn, undo_clk = small_pill_btn(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "undo"), idx), kui::tr(ui, "Undo", "撤销"), false, card_bg, p);
        if undo_clk {
            let next_st = if ev.kind == RecapKind.Done { RecapCardState.Undone } else { RecapCardState.Open };
            ar.states_packed = card_state_set(ar.states_packed, idx, next_st);
            ar.toast_idx = idx; ar.toast_kind = 3; ar.toast_at = now_s;
        }
        foot_row = foot_row.justify_between()
            .child(
                kui_ui::div(ui).h(20.0).px_pad(6.0).rounded(5.0).bg(p.green_soft).flex_row().items_center().gap(4.0).flex_none()
                    .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.green_ink))
                    .child(kui_ui::text_el(ui, badge_lbl).text_size(11.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
            )
            .child(undo_btn);
    }

    let c_hov = ui.is_hovered(card_eid);
    let bdr_c = if is_hot { p.blue.with_alpha(0.65) } else if c_hov { p.blue.with_alpha(0.42) } else { p.line };
    let bg_c = if c_hov { kui::pro_mix_color(card_bg, p.ink, 0.02) } else { card_bg };

    kui_ui::div(ui)
        .id_u64(card_eid)
        .w_full().h(CARD_H).px_pad(10.0).py_pad(9.0).rounded(10.0)
        .bg(bg_c).border_1().border_color(bdr_c)
        .flex_col().justify_between().cursor_pointer()
        .child(kui_ui::div(ui).w_full().flex_col().gap(2.0).child(top_row).child(meta_row))
        .child(foot_row)
}

fn render(ui: kui_ui::Ui&, ar: AgentRecap&) -> kui_ui::El {
    let p = kui::pro_palette();
    let base_eid = kui_ui::eid_hash(ar.id_str);
    let now_s = kui_ui::now_secs() as f32;
    let zh = kui::tr(ui, "en", "zh") == "zh";

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { kui_ui::rgb(0xffffff) };
    let lane_bg = if p.dark { kui_ui::rgb(0x161618) } else { kui_ui::rgb(0xf4f4f5) };
    let title_str: const u8[:] = if ar.title.len > 0 { ar.title } else { kui::tr(ui, "While you were away", "在你离开期间") };

    let wrap_w = clamp(ui.viewport_w - 40.0, 520.0, 860.0);
    let chart_w = max(240.0, wrap_w - 34.0);
    let stack_lanes = wrap_w < 680.0;

    var done_cnt: i64 = 0;
    var needs_cnt: i64 = 0;
    var failed_cnt: i64 = 0;
    var hov_ev: i64 = -1;
    let n = ar.events.len;
    for i in 0..n {
        let ev = ar.events[i];
        let st = card_state_get(ar.states_packed, i);
        if ev.kind == RecapKind.Needs && st == RecapCardState.Open { needs_cnt += 1; }
        else if ev.kind == RecapKind.Needs && st == RecapCardState.Resolved { done_cnt += 1; }
        else if ev.kind == RecapKind.Failed && st == RecapCardState.Open { failed_cnt += 1; }
        else if ev.kind == RecapKind.Failed && st == RecapCardState.Resolved { done_cnt += 1; }
        else if ev.kind == RecapKind.Done && st != RecapCardState.Undone { done_cnt += 1; }

        let dot_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "pdot"), i);
        let card_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rcard"), i);
        if ui.was_clicked(dot_eid) {
            if ar.spotlight_idx == i { ar.spotlight_idx = -1; } else { ar.spotlight_idx = i; }
        }
        if ui.is_hovered(dot_eid) || ui.is_hovered(card_eid) { hov_ev = i; }
    }
    let active_spot = if hov_ev >= 0 { hov_ev } else { ar.spotlight_idx };

    let head_row = kui_ui::div(ui)
        .w_full().flex_row().items_start().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, title_str).text_size(15.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(6.0)
                        .child(kui_ui::text_el(ui, str(kui::tr(ui, "Since", "始于"), " ", ar.since_label)).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                        .child(
                            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_row().items_center().flex_none()
                                .child(kui_ui::text_el(ui, ar.duration_pill).text_size(11.5).font_medium().text_color(p.text).whitespace_nowrap())
                        )
                )
        )
        .child(
            kui_ui::div(ui).pt(3.0).flex_row().items_center().gap(12.0).flex_none()
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0).flex_none()
                        .child(kui_ui::svg_el(ui, ICON_DONE_SVG, 14.0, 16.0, p.green_ink))
                        .child(kui_ui::text_el(ui, str(done_cnt)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "done", "已完成")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0).flex_none()
                        .child(kui_ui::svg_el(ui, ICON_NEEDS_SVG, 14.0, 16.0, p.muted))
                        .child(kui_ui::text_el(ui, str(needs_cnt)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "need you", "待确认")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_row().items_center().gap(5.0).flex_none()
                        .child(kui_ui::svg_el(ui, ICON_FAILED_SVG, 14.0, 16.0, p.muted))
                        .child(kui_ui::text_el(ui, str(failed_cnt)).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, kui::tr(ui, "failed", "失败")).text_size(12.0).text_color(p.muted).whitespace_nowrap())
                )
        );

    // Gaussian Peak Curve built into DrawList
    let target_u: f32 = if active_spot >= 0 && active_spot < n { ar.events[active_spot].position } else { 0.5 };
    let smooth_u = slide_f32(ui, kui_ui::eid_child(base_eid, "spot-u"), target_u, 0.20);
    let spot_alpha = slide_f32(ui, kui_ui::eid_child(base_eid, "spot-a"), if active_spot >= 0 { 1.0 } else { 0.0 }, 0.16);
    let reveal = clamp(kui::pro_ease(clamp((now_s - ar.started_at) / 1.1, 0.0, 1.0)), 0.18, 1.0);

    let grid_c = p.line_soft;
    let stroke_c = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.50) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.42) };
    let area_c = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.085) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.07) };
    let cursor_c = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.28 * spot_alpha) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.22 * spot_alpha) };
    let pad_top: f32 = 10.0;
    let pad_bot: f32 = 6.0;
    let usable_h = CHART_H - pad_top - pad_bot;

    var dl = kui_ui::DrawList { .. };
    for gr in 0..5 {
        let gy = (gr / 4.0) * (CHART_H - 1.0);
        var gl = kui_ui::PathBuilder { .. };
        gl.move_to(kui_ui::point(0.0, gy));
        gl.line_to(kui_ui::point(chart_w, gy));
        gl.stroke_into(dl, 1.0, grid_c, true);
    }
    for gc in 1..16 {
        let gx = (gc / 16.0) * chart_w;
        var gl = kui_ui::PathBuilder { .. };
        gl.move_to(kui_ui::point(gx, 0.0));
        gl.line_to(kui_ui::point(gx, CHART_H));
        gl.stroke_into(dl, 1.0, grid_c, true);
    }
    if spot_alpha > 0.02 {
        let cx_l = smooth_u * chart_w;
        var cl = kui_ui::PathBuilder { .. };
        cl.move_to(kui_ui::point(cx_l, 0.0));
        cl.line_to(kui_ui::point(cx_l, CHART_H));
        cl.stroke_into(dl, 1.0, cursor_c, true);
    }

    let samples: i64 = 120;
    let vis = clamp(((samples * reveal) + 1.0) as i64, 2, samples);
    let base_y = CHART_H - pad_bot;

    var area_pb = kui_ui::PathBuilder { .. };
    var line_pb = kui_ui::PathBuilder { .. };
    for s in 0..(vis + 1) {
        let u = s / (samples * 1.0);
        let val = eval_recap_curve(u, ar.events);
        let px_x = u * chart_w;
        let px_y = base_y - val * usable_h;
        if s == 0 {
            area_pb.move_to(kui_ui::point(px_x, base_y));
            area_pb.line_to(kui_ui::point(px_x, px_y));
            line_pb.move_to(kui_ui::point(px_x, px_y));
        } else {
            area_pb.line_to(kui_ui::point(px_x, px_y));
            line_pb.line_to(kui_ui::point(px_x, px_y));
        }
        if s == vis {
            area_pb.line_to(kui_ui::point(px_x, base_y));
            area_pb.line_to(kui_ui::point(0.0, base_y));
        }
    }
    area_pb.fill_into(dl, area_c);
    line_pb.stroke_into(dl, 1.5, stroke_c, true);

    let dot_neutral = if p.dark { kui_ui::hsla(0.0, 0.0, 1.0, 0.68) } else { kui_ui::hsla(0.0, 0.0, 0.0, 0.58) };
    var chart_box = kui_ui::div(ui)
        .w(chart_w).h(CHART_H).relative()
        .child(kui_ui::canvas_el(ui, chart_w, CHART_H, dl.vertices).absolute().top(0.0).left(0.0));

    for i in 0..n {
        let ev = ar.events[i];
        let st = card_state_get(ar.states_packed, i);
        let dot_c = if ev.kind == RecapKind.Needs && st == RecapCardState.Open {
            p.orange
        } else if ev.kind == RecapKind.Failed && st == RecapCardState.Open {
            p.red
        } else {
            dot_neutral
        };
        let is_hot = active_spot == i;
        let dot_sz = slide_f32(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "dsz"), i), if is_hot { 9.0 } else { 6.0 }, 0.18);
        let val = eval_recap_curve(ev.position, ar.events);
        let py = base_y - val * usable_h;
        let hit_sz: f32 = 18.0;
        let left_px = ev.position * chart_w - hit_sz * 0.5;
        let top_px = py - hit_sz * 0.5;
        let dot_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "pdot"), i);

        chart_box = chart_box.child(
            kui_ui::div(ui)
                .id_u64(dot_eid)
                .absolute().left(left_px).top(top_px)
                .size(hit_sz).rounded(9.0)
                .flex_row().items_center().justify_center().cursor_pointer()
                .child(kui_ui::div(ui).size(dot_sz).rounded(dot_sz * 0.5).bg(dot_c).border_1().border_color(card_bg))
        );
    }

    if active_spot >= 0 && active_spot < n {
        let ev = ar.events[active_spot];
        let ev_t: const u8[:] = if zh && ev.title_zh.len > 0 { ev.title_zh } else { ev.title };
        let tip_bg = if p.dark { kui_ui::rgb(0xfafafa) } else { kui_ui::rgb(0x18181b) };
        let tip_fg = if p.dark { kui_ui::rgb(0x111113) } else { kui_ui::rgb(0xfafafa) };
        let tip_left = clamp(smooth_u * chart_w - 96.0, 4.0, max(4.0, chart_w - 196.0));
        chart_box = chart_box.child(
            kui_ui::div(ui)
                .absolute().top(4.0).left(tip_left).w(192.0)
                .flex_row().justify_center()
                .child(
                    kui_ui::div(ui).max_w(192.0).px_pad(8.0).py_pad(3.0).rounded(6.0).bg(tip_bg).overflow_hidden()
                        .child(kui_ui::text_el(ui, str(ev.at, " · ", ev_t)).text_size(11.5).text_color(tip_fg).truncate())
                )
        );
    }

    let chart_section = kui_ui::div(ui)
        .w_full().flex_col().gap(4.0)
        .child(chart_box)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
                .child(kui_ui::text_el(ui, ar.since_label).text_size(10.5).text_color(p.faint).whitespace_nowrap())
                .child(kui_ui::text_el(ui, ar.until_label).text_size(10.5).text_color(p.faint).whitespace_nowrap())
        );

    var board = kui_ui::div(ui).w_full().mt(4.0).gap(10.0);
    if stack_lanes { board = board.flex_col(); } else { board = board.flex_row().items_start(); }

    let lane_min_h: f32 = if stack_lanes { CARD_H } else { ar.limit * CARD_H + (ar.limit - 1) * 4.0 };
    for li in 0..3 {
        let lane_kind = if li == 0 { RecapKind.Needs } else if li == 1 { RecapKind.Failed } else { RecapKind.Done };
        let lane_svg: const u8[:] = if li == 0 { ICON_NEEDS_SVG } else if li == 1 { ICON_FAILED_SVG } else { ICON_DONE_SVG };
        let lane_title: const u8[:] = if li == 0 {
            kui::tr(ui, "Needs you", "待你确认")
        } else if li == 1 {
            kui::tr(ui, "Failed", "失败")
        } else {
            kui::tr(ui, "Done", "已完成")
        };

        var total_in_lane: i64 = 0;
        var cards_col = kui_ui::div(ui).w_full().min_h(lane_min_h).flex_col().gap(4.0);
        for i in 0..n {
            if ar.events[i].kind == lane_kind {
                if total_in_lane < ar.limit {
                    cards_col = cards_col.child(render_card(ui, ar, i, base_eid, card_bg, now_s, zh, p));
                }
                total_in_lane += 1;
            }
        }
        if total_in_lane == 0 {
            cards_col = kui_ui::div(ui)
                .w_full().min_h(lane_min_h).flex_row().items_center().justify_center()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Nothing in this lane", "暂无事项")).text_size(12.0).text_color(p.faint));
        }

        var lane = kui_ui::div(ui)
            .p(4.0).rounded(14.0).bg(lane_bg).flex_col()
            .child(
                kui_ui::div(ui).w_full().h(32.0).px_pad(10.0).flex_row().items_center().justify_between()
                    .child(
                        kui_ui::div(ui).flex_row().items_center().gap(6.0)
                            .child(kui_ui::svg_el(ui, lane_svg, 14.0, 16.0, p.muted))
                            .child(kui_ui::text_el(ui, lane_title).text_size(11.5).font_medium().text_color(p.muted).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui).h(18.0).min_w(20.0).px_pad(5.0).rounded(6.0).bg(p.chip)
                            .flex_row().items_center().justify_center().flex_none()
                            .child(kui_ui::text_el(ui, str(total_in_lane)).text_size(11.0).font_medium().text_color(p.text).whitespace_nowrap())
                    )
            )
            .child(cards_col);
        if stack_lanes { lane = lane.w_full(); } else { lane = lane.flex_1().min_w(0.0); }
        board = board.child(lane);
    }

    var root_card = kui_ui::div(ui)
        .id_u64(base_eid)
        .w(wrap_w).pt(16.0).px_pad(16.0).pb(12.0).rounded(14.0)
        .bg(card_bg).border_1().border_color(p.line)
        .flex_col().gap(10.0)
        .child(head_row)
        .child(chart_section)
        .child(board);

    if ar.toast_kind > 0 && (now_s - ar.toast_at) < 3.2 && ar.toast_idx >= 0 && ar.toast_idx < n {
        let tev = ar.events[ar.toast_idx];
        let tev_t: const u8[:] = if zh && tev.title_zh.len > 0 { tev.title_zh } else { tev.title };
        let prefix: const u8[:] = if ar.toast_kind == 1 {
            if zh && tev.done_label_zh.len > 0 { tev.done_label_zh } else { tev.done_label }
        } else if ar.toast_kind == 2 {
            kui::tr(ui, "Opened review", "已打开复核")
        } else if ar.toast_kind == 3 {
            kui::tr(ui, "Undid", "已撤销")
        } else {
            kui::tr(ui, "Reapplied", "已重做")
        };
        let tone = if ar.toast_kind == 1 { p.green } else if ar.toast_kind == 2 { p.blue } else { p.amber };
        root_card = root_card.child(kui::pro_toast_banner(ui, str(prefix, ": ", tev_t), tone));
    }

    kui_ui::div(ui).w_full().flex_col().items_center().child(root_card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let sid = kui_ui::eid_hash("demo_agent_recap_state");
    let sid2 = kui_ui::eid_hash("demo_agent_recap_state2");
    var packed: i64 = 0;
    var spot: i64 = -1;
    var t_idx: i64 = -1;
    var t_kind: i64 = 0;
    var t_at: f32 = -10.0;
    var started_at: f32 = 0.0;

    {
        let r .= ui.state_of(sid);
        if !r.initialized {
            r.initialized = true;
            r.int_val = 0;
            r.scroll_y = -1.0;
            r.scroll_x = 0.0;
            r.float_val = -10.0;
        }
        packed = r.int_val & 65535;
        spot = ((r.int_val >> 16) & 255) - 1;
        t_idx = r.scroll_y as i64;
        t_kind = r.scroll_x as i64;
        t_at = r.float_val;
    }
    {
        let r2 .= ui.state_of(sid2);
        if !r2.initialized {
            r2.initialized = true;
            r2.float_val = kui_ui::now_secs() as f32;
        }
        started_at = r2.float_val;
    }

    var ar = AgentRecap {
        id_str: "morning-recap",
        since_label: "6:40 PM",
        until_label: "8:10 AM",
        duration_pill: "13h 30m",
        states_packed: packed,
        limit: 3,
        spotlight_idx: spot,
        toast_idx: t_idx,
        toast_kind: t_kind,
        toast_at: t_at,
        started_at: started_at,
        ..
    };
    populate_default_recap(ar);

    let el = render(ui, ar);

    {
        let r .= ui.state_of(sid);
        r.int_val = (ar.states_packed & 65535) | (((ar.spotlight_idx + 1) & 255) << 16);
        r.scroll_y = ar.toast_idx * 1.0;
        r.scroll_x = ar.toast_kind * 1.0;
        r.float_val = ar.toast_at;
    }
    {
        let r2 .= ui.state_of(sid2);
        r2.float_val = ar.started_at;
    }

    el
}
