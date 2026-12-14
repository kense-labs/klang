// Collapsible AI working panel with live timer, brand source pills, and step-by-step trace.
// Pure-K port of KUI registry/src/components/thinking_state.rs.

namespace kui_thinking_state;

import std;
import math;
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
import primitives.pro_icons;
import components.pro_chrome;

enum ThinkingStepKind {
    Search,
    Step,
}

struct ThinkingSourcePill {
    label: u8[..48] = [],
    brand: u8[..24] = [],
    href: u8[..80] = [],
}

struct ThinkingStep {
    kind: ThinkingStepKind = ThinkingStepKind.Step,
    label_en: u8[..80] = [],
    label_zh: u8[..80] = [],
    visible_limit: i64 = 4,
}

root struct ThinkingState {
    initialized: bool = false,
    expanded: bool = true,
    started_at: f64 = 0.0,
    base_offset_ms: i64 = 2400,
    step_ms: i64 = 1600,
    completed: bool = false,
    completed_secs: i64 = 8,
    expanded_more_sources: bool = false,
    toast_at: f64 = -10.0,
    toast_msg: u8[..128] = [],
    body_slide: kui_ui::Slide = kui_ui::Slide {},
}

fn c24(dst: u8[..24]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 24 { dst.push(b); } } }
fn c48(dst: u8[..48]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 48 { dst.push(b); } } }
fn c80(dst: u8[..80]&, s: const u8[:]) { dst.clear(); for b in s { if dst.len < 80 { dst.push(b); } } }

fn append_str_128(dst: u8[..128]&, s: const u8[:]) {
    for b in s { if dst.len < 128 { dst.push(b); } }
}

fn append_i64_128(dst: u8[..128]&, v_in: i64) {
    var v = v_in;
    if v == 0 { if dst.len < 128 { dst.push('0'); } return; }
    var tmp: u8[..20] = [];
    while v > 0 && tmp.len < 20 {
        tmp.push(('0' + (v % 10)) as u8);
        v = v / 10;
    }
    var i = tmp.len;
    while i > 0 { i -= 1; if dst.len < 128 { dst.push(tmp[i]); } }
}

fn format_thinking_timer(seconds: i64) -> u8[..16] {
    var out: u8[..16] = [];
    let mins = seconds / 60;
    let secs = seconds % 60;
    var tmp: u8[..16] = [];
    var m = mins;
    if m == 0 {
        out.push('0');
    } else {
        while m > 0 && tmp.len < 10 {
            tmp.push(('0' + (m % 10)) as u8);
            m = m / 10;
        }
        var i = tmp.len;
        while i > 0 { i -= 1; out.push(tmp[i]); }
    }
    out.push(':');
    out.push(('0' + (secs / 10)) as u8);
    out.push(('0' + (secs % 10)) as u8);
    out
}

fn default_search_pills() -> ThinkingSourcePill[..8] {
    var out: ThinkingSourcePill[..8] = [];
    let labels: (const u8[:])[7] = [
        "Notion · Q4 Launch Spec",
        "Slack · #release-readiness",
        "GitHub · PR #418 benchmarks",
        "Linear · KUI-209 blockers",
        "Drive · Latency matrix.xlsx",
        "Stripe · Billing webhook logs",
        "Figma · Chat chrome v4",
    ];
    let brands: (const u8[:])[7] = [
        "notion", "slack", "github", "linear", "google drive", "stripe", "figma",
    ];
    let hrefs: (const u8[:])[7] = [
        "https://notion.so/kense/q4-launch-spec",
        "https://slack.com/archives/C08RELEASE",
        "https://github.com/kense-labs/kui/pull/418",
        "https://linear.app/kense/issue/KUI-209",
        "https://drive.google.com/file/d/latency-matrix",
        "https://dashboard.stripe.com/webhooks",
        "https://figma.com/file/kui-chat-chrome",
    ];
    for i in 0..7 {
        var sp = ThinkingSourcePill {};
        c48(sp.label, labels[i]);
        c24(sp.brand, brands[i]);
        c80(sp.href, hrefs[i]);
        out.push(sp);
    }
    out
}

fn default_steps() -> ThinkingStep[..4] {
    var out: ThinkingStep[..4] = [];
    var s0 = ThinkingStep { kind: ThinkingStepKind.Search, visible_limit: 4, .. };
    c80(s0.label_en, "Searched workspace & web");
    c80(s0.label_zh, "已检索工作区与网页来源");
    out.push(s0);

    var s1 = ThinkingStep { kind: ThinkingStepKind.Step, visible_limit: 4, .. };
    c80(s1.label_en, "Reading 7 sources on Q4 launch readiness");
    c80(s1.label_zh, "正在研读 7 份 Q4 发布就绪度相关资料");
    out.push(s1);

    var s2 = ThinkingStep { kind: ThinkingStepKind.Step, visible_limit: 4, .. };
    c80(s2.label_en, "Cross-checking p95 latency budgets against open Linear blockers");
    c80(s2.label_zh, "正在交叉核对 p95 延迟预算与 Linear 阻塞项");
    out.push(s2);

    var s3 = ThinkingStep { kind: ThinkingStepKind.Step, visible_limit: 4, .. };
    c80(s3.label_en, "Synthesizing rollout checklist and cited recommendations");
    c80(s3.label_zh, "正在汇总上线核对清单与引用建议");
    out.push(s3);
    out
}

fn render_pixel_mark(ui: kui_ui::Ui&, color: kgpui::Hsla, working: bool, elapsed_ms: f32, reduced: bool) -> kui_ui::El {
    let cells = kui::agent_pixel_cells("kense-think");
    var grid = kui_ui::div(ui).size(16.0).flex_none().flex_col().justify_center().gap(1.5);
    for r in 0..3 {
        var row = kui_ui::div(ui).flex_row().items_center().justify_center().gap(1.5);
        for c in 0..3 {
            let idx = r * 3 + c;
            let on = cells[idx];
            let alpha: f32 = if working && !reduced {
                let phase = ((elapsed_ms + kui::AGENT_WAVE_MS[idx]) / 1200.0) * 6.2831853;
                let wave = (0.55 + 0.45 * cos(phase)) as f32;
                if on { wave } else { 0.15 * wave }
            } else if on {
                1.0
            } else {
                0.0
            };
            row = row.child(kui_ui::div(ui).size(3.2).rounded(0.8).bg(color.opacity(alpha)));
        }
        grid = grid.child(row);
    }
    grid
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::pro_palette();
    let now = kui_ui::now_secs();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let steps = default_steps();
    let pills = default_search_pills();

    let base_eid = kui_ui::eid_hash("thinking_state_root");
    let aux_eid = kui_ui::eid_child(base_eid, "aux");
    let head_eid = kui_ui::eid_child(base_eid, "head");
    let action_eid = kui_ui::eid_child(base_eid, "action");
    let more_eid = kui_ui::eid_child(base_eid, "more");
    let pill_base = kui_ui::eid_child(base_eid, "pill");

    // 1. Collect interactions before mutating per-session retained state.
    let head_clicked = ui.was_clicked(head_eid);
    let action_clicked = ui.was_clicked(action_eid);
    let more_clicked = ui.was_clicked(more_eid);

    var hovered_pill: i64 = -1;
    var clicked_pill: i64 = -1;
    for pi in 0..pills.len {
        let peid = kui_ui::eid_index(pill_base, pi);
        if ui.is_hovered(peid) { hovered_pill = pi; }
        if ui.was_clicked(peid) { clicked_pill = pi; }
    }

    // 2. Per-session timeline & expand state (no sticky global completion across sessions).
    let step_ms: i64 = 1600;
    let total_run_ms: i64 = (steps.len + 1) * step_ms;
    var expanded = true;
    var is_done = false;
    var completed_secs: i64 = 8;
    var elapsed_ms: i64 = 2400;
    var body_t: f32 = 1.0;
    var needs_raf = false;

    {
        let r .= ui.state_of(base_eid);
        if !r.initialized {
            r.initialized = true;
            r.bool_val = true;
            r.int_val = 0;
            r.float_val = 2400.0;
            r.float_val2 = 8.0;
            r.clock.restart(rm);
            r.primary_slide = kui_ui::slide_new(1.0);
        }

        if head_clicked {
            r.bool_val = !r.bool_val;
        }
        if action_clicked {
            if r.int_val != 0 {
                r.int_val = 0;
                r.float_val = 0.0;
                r.bool_val = true;
                r.clock.restart(rm);
            } else {
                r.int_val = 1;
                r.float_val2 = 8.0;
            }
        }

        let elapsed_s, _ = r.clock.time(120.0, rm);
        elapsed_ms = (r.float_val as i64) + ((elapsed_s * 1000.0) as i64);
        if elapsed_ms < 0 { elapsed_ms = 0; }

        if r.int_val == 0 {
            if rm || elapsed_ms >= total_run_ms {
                var final_s = total_run_ms / 1000;
                if final_s < 8 { final_s = 8; }
                r.int_val = 1;
                r.float_val2 = final_s as f32;
            } else {
                needs_raf = true;
            }
        }

        r.primary_slide.duration(if r.bool_val { 1.0 } else { 0.0 }, 0.22, rm);
        let bv, ba = r.primary_slide.value(rm);
        body_t = kui_ui::clamp01(bv);
        if ba { needs_raf = true; }

        expanded = r.bool_val;
        is_done = r.int_val != 0;
        completed_secs = r.float_val2 as i64;
    }

    var expanded_more = false;
    var show_toast = false;
    var toast_pill_idx: i64 = -1;
    {
        let r2 .= ui.state_of(aux_eid);
        if !r2.initialized {
            r2.initialized = true;
            r2.bool_val = false;
            r2.int_val = -1;
        }
        if more_clicked {
            r2.bool_val = true;
        }
        if clicked_pill >= 0 {
            r2.int_val = clicked_pill;
            r2.clock.restart(rm);
        }
        if r2.int_val >= 0 {
            let tage, tanim = r2.clock.time(2.4, rm);
            if tage < 2.4 {
                show_toast = true;
                toast_pill_idx = r2.int_val;
                if tanim && !rm { needs_raf = true; }
            }
        }
        expanded_more = r2.bool_val;
    }

    if needs_raf { ui.request_animation_frame(); }

    var toast_msg: u8[..128] = [];
    if show_toast && toast_pill_idx >= 0 && toast_pill_idx < pills.len {
        append_str_128(toast_msg, pills[toast_pill_idx].label);
        append_str_128(toast_msg, " · ");
        append_str_128(toast_msg, pills[toast_pill_idx].href);
    } else {
        show_toast = false;
    }

    var shown_secs: i64 = if is_done { completed_secs } else { elapsed_ms / 1000 };
    if shown_secs > 999 { shown_secs = 999; }
    let timer_str = format_thinking_timer(shown_secs);

    var revealed_steps: i64 = if is_done || rm {
        steps.len
    } else {
        var r = (elapsed_ms / step_ms) + 1;
        if r < 1 { r = 1; }
        if r > steps.len { r = steps.len; }
        r
    };

    // 3. Header row.
    let lead_icon = if is_done {
        kui::pro_icon(ui, kui::ProIcon.Check, 15.0, p.green)
    } else {
        render_pixel_mark(ui, p.blue, true, elapsed_ms as f32, rm)
    };

    let status_lbl: const u8[:] = if is_done {
        kui::tr(ui, "Worked for", "思考耗时")
    } else {
        kui::tr(ui, "Thinking", "正在思考")
    };

    let head_btn = kui_ui::div(ui)
        .id_u64(head_eid)
        .role(kgpui::Role.Button)
        .aria_label(status_lbl)
        .tab_index(0)
        .h(36.0)
        .px_pad(8.0)
        .flex_none()
        .rounded(8.0)
        .hover_bg(p.hover)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(lead_icon)
        .child(kui_ui::text_el(ui, status_lbl).text_size(13.0).font_medium().text_color(if is_done { p.ink } else { p.strong }).whitespace_nowrap())
        .child(kui_ui::text_el(ui, timer_str).text_size(13.0).text_color(if is_done { p.muted } else { p.faint }).whitespace_nowrap())
        .child(kui::pro_icon(ui, if expanded { kui::ProIcon.ChevronDown } else { kui::ProIcon.ChevronRight }, 14.0, p.muted));

    let action_btn = kui_ui::div(ui)
        .id_u64(action_eid)
        .role(kgpui::Role.Button)
        .aria_label(if is_done { kui::tr(ui, "Replay", "重播") } else { kui::tr(ui, "Done", "完成") })
        .tab_index(0)
        .h(28.0)
        .px_pad(10.0)
        .flex_none()
        .rounded(7.0)
        .bg(p.card)
        .hover_bg(p.chip_hover)
        .border_1()
        .border_color(p.line_strong)
        .cursor_pointer()
        .focus_ring(p.focus)
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, if is_done { kui::ProIcon.Refresh } else { kui::ProIcon.Check }, 13.0, p.ink))
        .child(
            kui_ui::text_el(ui, if is_done { kui::tr(ui, "Replay", "重播") } else { kui::tr(ui, "Done", "完成") })
                .text_size(12.5)
                .font_medium()
                .text_color(p.ink)
                .whitespace_nowrap()
        );

    let header_row = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(head_btn)
        .child(action_btn);

    // 4. Collapsible step timeline.
    var card = kui_ui::div(ui)
        .w_full()
        .max_w(480.0)
        .p(16.0)
        .rounded(10.0)
        .bg(p.card)
        .border_1()
        .border_color(p.line)
        .shadow_md()
        .flex_col()
        .child(header_row);

    if body_t > 0.04 {
        let active_step_idx: i64 = if is_done { -1 } else { revealed_steps - 1 };
        let total_rows = revealed_steps + (if is_done { 1 } else { 0 });
        var list = kui_ui::div(ui).pt(8.0).opacity(body_t).flex_col();

        for si in 0..revealed_steps {
            let st_item = steps[si];
            let is_active = active_step_idx == si;
            let has_next_rail = si + 1 < total_rows;

            let step_alpha: f32 = if is_done || rm {
                1.0
            } else {
                let age = (elapsed_ms - si * step_ms) as f32;
                kui::pro_ease(kui_ui::clamp01(age / 380.0))
            };

            let node_icon = if st_item.kind == ThinkingStepKind.Search {
                kui::pro_icon(ui, kui::ProIcon.Globe, 15.0, p.muted)
            } else if is_active {
                let pulse: f32 = if rm { 1.0 } else { (0.45 + 0.55 * (sin(elapsed_ms / 160.0) * 0.5 + 0.5)) as f32 };
                kui_ui::div(ui).size(6.0).rounded(1.5).bg(p.blue.opacity(pulse))
            } else {
                kui_ui::div(ui).size(5.0).rounded_full().bg(p.blue.opacity(0.65))
            };

            let step_txt: const u8[:] = if ui.chinese { st_item.label_zh } else { st_item.label_en };
            var right_col = kui_ui::div(ui)
                .flex_1()
                .min_w(0.0)
                .flex_col()
                .child(
                    kui_ui::text_el(ui, step_txt)
                        .text_size(13.0)
                        .line_height(20.0)
                        .text_color(if is_active { p.strong } else { p.text })
                );

            // Source pills on the search step.
            if st_item.kind == ThinkingStepKind.Search {
                let limit: i64 = if expanded_more { pills.len } else { st_item.visible_limit };
                let hidden_n = pills.len - limit;
                var pills_row = kui_ui::div(ui).mt(7.0).flex_row().flex_wrap().items_center().gap(6.0);
                for pi in 0..limit {
                    let pill = pills[pi];
                    let peid = kui_ui::eid_index(pill_base, pi);
                    let lit = hovered_pill == pi;
                    pills_row = pills_row.child(
                        kui_ui::div(ui)
                            .id_u64(peid)
                            .role(kgpui::Role.Button)
                            .aria_label(pill.label)
                            .tab_index(0)
                            .h(26.0)
                            .pl(6.0)
                            .pr(8.0)
                            .flex_none()
                            .rounded(6.0)
                            .bg(if lit { p.subtle } else { p.card })
                            .hover_bg(p.subtle)
                            .border_1()
                            .border_color(if lit { p.blue.opacity(0.45) } else { p.line })
                            .cursor_pointer()
                            .focus_ring(p.focus)
                            .flex_row()
                            .items_center()
                            .gap(6.0)
                            .child(kui::pro_app_tile(ui, pill.brand, 14.0))
                            .child(kui_ui::text_el(ui, pill.label).text_size(12.0).text_color(p.ink).whitespace_nowrap())
                    );
                }
                if hidden_n > 0 {
                    var more_lbl: u8[..128] = [];
                    append_str_128(more_lbl, "+");
                    append_i64_128(more_lbl, hidden_n);
                    append_str_128(more_lbl, " ");
                    append_str_128(more_lbl, kui::tr(ui, "more", "更多"));
                    pills_row = pills_row.child(
                        kui_ui::div(ui)
                            .id_u64(more_eid)
                            .role(kgpui::Role.Button)
                            .aria_label(more_lbl)
                            .tab_index(0)
                            .h(26.0)
                            .px_pad(8.0)
                            .flex_none()
                            .rounded(6.0)
                            .hover_bg(p.hover)
                            .border_1()
                            .border_color(p.line_strong)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, more_lbl).text_size(12.0).font_medium().text_color(p.text).whitespace_nowrap())
                    );
                }
                right_col = right_col.child(pills_row);

                if hovered_pill >= 0 && hovered_pill < pills.len {
                    right_col = right_col.child(
                        kui_ui::div(ui)
                            .mt(5.0)
                            .px_pad(8.0)
                            .py_pad(4.0)
                            .rounded(6.0)
                            .bg(p.subtle)
                            .border_1()
                            .border_color(p.line)
                            .flex_row()
                            .items_center()
                            .gap(5.0)
                            .child(kui::pro_icon(ui, kui::ProIcon.Link, 11.0, p.blue))
                            .child(kui_ui::text_el(ui, pills[hovered_pill].href).flex_1().min_w(0.0).truncate().text_size(11.0).text_color(p.muted))
                    );
                }
            }

            var rail_col = kui_ui::div(ui)
                .w(16.0)
                .flex_none()
                .flex_col()
                .items_center()
                .child(
                    kui_ui::div(ui)
                        .w(16.0)
                        .h(20.0)
                        .flex_none()
                        .flex_row()
                        .items_center()
                        .justify_center()
                        .child(node_icon)
                );
            if has_next_rail {
                rail_col = rail_col.child(kui_ui::div(ui).flex_1().w(1.0).min_h(10.0).mt(2.0).bg(p.line_strong));
            }

            list = list.child(
                kui_ui::div(ui)
                    .opacity(step_alpha)
                    .pb(if has_next_rail { 10.0 } else { 2.0 })
                    .flex_row()
                    .items_stretch()
                    .gap(10.0)
                    .child(rail_col)
                    .child(right_col)
            );
        }

        if is_done {
            list = list.child(
                kui_ui::div(ui)
                    .flex_row()
                    .items_center()
                    .gap(10.0)
                    .child(
                        kui_ui::div(ui)
                            .w(16.0).h(20.0).flex_none()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Check, 14.5, p.blue))
                    )
                    .child(
                        kui_ui::text_el(ui, kui::tr(ui, "Finished thinking", "思考完成"))
                            .text_size(13.0)
                            .font_medium()
                            .text_color(p.strong)
                    )
            );
        }
        card = card.child(list);
    }

    var root = kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Region)
        .aria_label(kui::tr(ui, "AI thinking state", "AI 思考工作面板"))
        .w_full()
        .min_w(0.0)
        .p(16.0)
        .flex_col()
        .items_center()
        .gap(10.0)
        .child(card);

    if show_toast { root = root.child(kui::pro_toast_banner(ui, toast_msg, p.blue)); }
    root
}
