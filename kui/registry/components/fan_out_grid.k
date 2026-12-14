// FanOutGrid — Dense live worker matrix for fan-out batch jobs with inspection, filtering, and retry.
// Direct pure-K port of upstream KUI `registry/src/components/fan_out_grid.rs`
// and `apps/story/src/extra_story/affect_pro.rs` ("fan-out-grid").

namespace kui_fan_out_grid;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.draw;
import engine.path;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.pro_icons;
import primitives.brand_mark;
import components.pro_chrome;

let DEFAULT_PANEL_W: f32 = 608.0;
let PANEL_PAD_X: f32 = 14.0;
let CELL_SIDE: f32 = 11.5;
let CELL_GAP: f32 = 3.0;
let FOOT_H: f32 = 22.0;
let TAU: f32 = 6.2831853;

let FAN_OUT_MARK_SVG: const u8[:] = "<circle cx=\"3\" cy=\"8\" r=\"1.9\" fill=\"currentColor\"></circle><rect x=\"10.2\" y=\"1.6\" width=\"3.6\" height=\"3.6\" rx=\"1\" fill=\"currentColor\" opacity=\"0.9\"></rect><rect x=\"10.2\" y=\"6.2\" width=\"3.6\" height=\"3.6\" rx=\"1\" fill=\"currentColor\" opacity=\"0.6\"></rect><rect x=\"10.2\" y=\"10.8\" width=\"3.6\" height=\"3.6\" rx=\"1\" fill=\"currentColor\" opacity=\"0.3\"></rect><path d=\"M4.9 8H7c.6 0 .9-.3 1-.9l.4-2.4c.1-.6.4-.9 1-.9h.6M4.9 8h5.1M4.9 8H7c.6 0 .9.3 1 .9l.4 2.4c.1.6.4.9 1 .9h.6\" stroke=\"currentColor\" stroke-width=\"1.1\" stroke-linecap=\"round\"></path>";

enum FanOutStatus {
    Queued,
    Running,
    Retrying,
    Done,
    Failed,
}

struct StatusColors {
    bg: kgpui::Hsla,
    edge: kgpui::Hsla,
    ink: kgpui::Hsla,
}

struct FanOutTask {
    idx: i64,
    label: u8[..40],
    status: FanOutStatus,
    worker: u8[..16],
    has_start: bool,
    start_ms: i64,
    has_end: bool,
    end_ms: i64,
    has_cost: bool,
    cost: f32,
    attempts: i64,
    result_idx: i64,
    err_kind: i64,
}

struct FanOutCounts {
    queued: i64,
    running: i64,
    retrying: i64,
    done: i64,
    failed: i64,
    total: i64,
    total_cost: f32,
    has_eta: bool,
    eta_secs: i64,
    has_finished: bool,
    finished_secs: i64,
}

struct MatrixMetrics {
    cols: i64,
    rows: i64,
    step_x: f32,
    step_y: f32,
    height: f32,
}

enum FanOutGridEvent {
    Select,
    Retry,
    FilterChanged,
}

struct FanOutGrid {
    workers: i64,
    now_ms: i64,
    retried_failed: bool,
    active_filter: i64,
    pinned_idx: i64,
}

fn status_label(ui: const kui_ui::Ui&, st: FanOutStatus) -> const u8[:] {
    match st {
        Queued => kui::tr(ui, "Queued", "排队中"),
        Running => kui::tr(ui, "Running", "运行中"),
        Retrying => kui::tr(ui, "Retrying", "重试中"),
        Done => kui::tr(ui, "Done", "已完成"),
        Failed => kui::tr(ui, "Failed", "失败"),
    }
}

fn status_legend_word(ui: const kui_ui::Ui&, st: FanOutStatus) -> const u8[:] {
    match st {
        Queued => kui::tr(ui, "queued", "排队"),
        Running => kui::tr(ui, "running", "运行中"),
        Retrying => kui::tr(ui, "retrying", "重试中"),
        Done => kui::tr(ui, "done", "已完成"),
        Failed => kui::tr(ui, "failed", "失败"),
    }
}

fn status_colors(status: FanOutStatus, p: kui::ProPalette) -> StatusColors {
    if p.dark {
        match status {
            Queued => StatusColors {
                bg: kgpui::hsla(0.0, 0.0, 1.0, 0.095),
                edge: kgpui::hsla(0.0, 0.0, 1.0, 0.16),
                ink: p.muted,
            },
            Running => StatusColors {
                bg: p.blue.opacity(0.46),
                edge: p.blue.opacity(0.74),
                ink: kui_ui::rgb(0x8bcbfe),
            },
            Retrying => StatusColors {
                bg: p.orange.opacity(0.46),
                edge: p.orange.opacity(0.74),
                ink: p.amber_ink,
            },
            Done => StatusColors {
                bg: p.green.opacity(0.44),
                edge: p.green.opacity(0.66),
                ink: kui_ui::rgb(0x5fc88a),
            },
            Failed => StatusColors {
                bg: p.red.opacity(0.48),
                edge: p.red.opacity(0.76),
                ink: p.red_ink,
            },
        }
    } else {
        match status {
            Queued => StatusColors {
                bg: kgpui::hsla(240.0 / 360.0, 0.05, 0.12, 0.075),
                edge: kgpui::hsla(0.0, 0.0, 0.0, 0.13),
                ink: p.muted,
            },
            Running => StatusColors {
                bg: kgpui::hsla(215.0 / 360.0, 1.0, 0.48, 0.34),
                edge: kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.56),
                ink: p.accent_info,
            },
            Retrying => StatusColors {
                bg: kgpui::hsla(37.0 / 360.0, 1.0, 0.50, 0.36),
                edge: p.orange.opacity(0.62),
                ink: p.amber_ink,
            },
            Done => StatusColors {
                bg: p.green.opacity(0.40),
                edge: p.green.opacity(0.58),
                ink: kgpui::hsla(142.0 / 360.0, 1.0, 0.25, 0.88),
            },
            Failed => StatusColors {
                bg: kgpui::hsla(11.0 / 360.0, 1.0, 0.48, 0.35),
                edge: p.red.opacity(0.64),
                ink: kgpui::hsla(10.0 / 360.0, 1.0, 0.42, 0.86),
            },
        }
    }
}

fn domain_name(i: i64) -> const u8[:] {
    let m = i % 24;
    if m == 0 { return "linear.app"; }
    if m == 1 { return "stripe.com"; }
    if m == 2 { return "vercel.com"; }
    if m == 3 { return "supabase.com"; }
    if m == 4 { return "raycast.com"; }
    if m == 5 { return "figma.com"; }
    if m == 6 { return "retool.com"; }
    if m == 7 { return "notion.so"; }
    if m == 8 { return "intercom.com"; }
    if m == 9 { return "posthog.com"; }
    if m == 10 { return "planetscale.com"; }
    if m == 11 { return "resend.com"; }
    if m == 12 { return "clerk.com"; }
    if m == 13 { return "turso.tech"; }
    if m == 14 { return "neon.tech"; }
    if m == 15 { return "fly.io"; }
    if m == 16 { return "railway.app"; }
    if m == 17 { return "render.com"; }
    if m == 18 { return "workos.com"; }
    if m == 19 { return "sentry.io"; }
    if m == 20 { return "datadoghq.com"; }
    if m == 21 { return "loom.com"; }
    if m == 22 { return "attio.com"; }
    "ramp.com"
}

fn result_text(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    if idx == 100 {
        return kui::tr(ui, "Fetching LinkedIn headcount & Crunchbase funding signals…", "正在抓取团队规模与融资信号…");
    }
    let m = idx % 6;
    if m == 0 { return kui::tr(ui, "Series B · 180 employees · DevTools · ICP score 94%", "B 轮 · 180 人 · 开发者工具 · ICP 匹配度 94%"); }
    if m == 1 { return kui::tr(ui, "Enterprise · 840 employees · FinTech · ICP score 91%", "企业级 · 840 人 · 金融科技 · ICP 匹配度 91%"); }
    if m == 2 { return kui::tr(ui, "Series A · 65 employees · Infra SaaS · ICP score 89%", "A 轮 · 65 人 · 基础设施 SaaS · ICP 匹配度 89%"); }
    if m == 3 { return kui::tr(ui, "Series C · 410 employees · Collaboration · ICP score 87%", "C 轮 · 410 人 · 协同办公 · ICP 匹配度 87%"); }
    if m == 4 { return kui::tr(ui, "Growth · 290 employees · Cloud Platform · ICP score 92%", "成长期 · 290 人 · 云平台 · ICP 匹配度 92%"); }
    kui::tr(ui, "Seed+ · 42 employees · AI Tooling · ICP score 88%", "种子轮+ · 42 人 · AI 工具链 · ICP 匹配度 88%")
}

fn error_text(ui: const kui_ui::Ui&, err_kind: i64) -> const u8[:] {
    if err_kind == 1 {
        return kui::tr(ui, "429 rate_limit_exceeded on enrichment upstream after 3 attempts", "上游富化接口连续 3 次返回 429 速率限制错误");
    }
    if err_kind == 2 {
        return kui::tr(ui, "WHOIS socket timeout — retrying with exponential backoff (1.6s)", "WHOIS 连接超时 — 正在指数退避重试 (1.6s)");
    }
    ""
}

fn is_failed_idx(idx: i64) -> bool {
    idx == 31 || idx == 58 || idx == 93 || idx == 119 || idx == 134
}

fn is_retrying_idx(idx: i64) -> bool {
    idx == 108 || idx == 127 || idx == 141 || idx == 149 || idx == 154 || idx == 161
}

fn task_at(idx: i64, retried_failed: bool, now_ms: i64) -> FanOutTask {
    let base = domain_name(idx);
    let cohort = idx / 24;
    var lbl: u8[..40] = [];
    if cohort == 0 {
        lbl.append(base);
    } else {
        format(lbl, base, " #", cohort);
    }

    let w_num = (idx % 16) + 1;
    var wk: u8[..16] = [];
    if w_num < 10 {
        format(wk, "worker-0", w_num);
    } else {
        format(wk, "worker-", w_num);
    }

    let dur_ms = 920 + ((idx * 173) % 1450);
    let start_ms = (idx / 16) * 1150 + ((idx % 7) * 90);

    if is_failed_idx(idx) {
        if retried_failed {
            return FanOutTask {
                idx: idx,
                label: lbl,
                status: FanOutStatus.Running,
                worker: wk,
                has_start: true,
                start_ms: now_ms,
                has_end: false,
                end_ms: 0,
                has_cost: true,
                cost: 0.018,
                attempts: 4,
                result_idx: 100,
                err_kind: 0,
            };
        }
        return FanOutTask {
            idx: idx,
            label: lbl,
            status: FanOutStatus.Failed,
            worker: wk,
            has_start: true,
            start_ms: start_ms,
            has_end: true,
            end_ms: start_ms + dur_ms + 1800,
            has_cost: true,
            cost: 0.018,
            attempts: 3,
            result_idx: -1,
            err_kind: 1,
        };
    }

    if is_retrying_idx(idx) {
        return FanOutTask {
            idx: idx,
            label: lbl,
            status: FanOutStatus.Retrying,
            worker: wk,
            has_start: true,
            start_ms: 17200,
            has_end: false,
            end_ms: 0,
            has_cost: true,
            cost: 0.014,
            attempts: 2,
            result_idx: -1,
            err_kind: 2,
        };
    }

    if idx < 146 {
        let att_c: i64 = if (idx % 19) == 0 { 2 } else { 1 };
        let cost_v: f32 = 0.012 + (idx % 5) * 0.002;
        return FanOutTask {
            idx: idx,
            label: lbl,
            status: FanOutStatus.Done,
            worker: wk,
            has_start: true,
            start_ms: start_ms,
            has_end: true,
            end_ms: start_ms + dur_ms,
            has_cost: true,
            cost: cost_v,
            attempts: att_c,
            result_idx: idx % 6,
            err_kind: 0,
        };
    }

    if idx < 168 {
        return FanOutTask {
            idx: idx,
            label: lbl,
            status: FanOutStatus.Running,
            worker: wk,
            has_start: true,
            start_ms: 17900 + (idx % 9) * 140,
            has_end: false,
            end_ms: 0,
            has_cost: true,
            cost: 0.006,
            attempts: 1,
            result_idx: 100,
            err_kind: 0,
        };
    }

    var empty_wk: u8[..16] = [];
    FanOutTask {
        idx: idx,
        label: lbl,
        status: FanOutStatus.Queued,
        worker: empty_wk,
        has_start: false,
        start_ms: 0,
        has_end: false,
        end_ms: 0,
        has_cost: false,
        cost: 0.0,
        attempts: 1,
        result_idx: -1,
        err_kind: 0,
    }
}

fn compute_fan_out_counts(retried_failed: bool, workers: i64, now_ms: i64) -> FanOutCounts {
    var c = FanOutCounts {
        queued: 0,
        running: 0,
        retrying: 0,
        done: 0,
        failed: 0,
        total: 240,
        total_cost: 0.0,
        has_eta: false,
        eta_secs: 0,
        has_finished: false,
        finished_secs: 0,
    };
    var dur_sum_ms: i64 = 0;
    var dur_count: i64 = 0;
    var max_end_ms: i64 = 0;

    for i in 0..240 {
        let t = task_at(i, retried_failed, now_ms);
        match t.status {
            Queued => { c.queued += 1; },
            Running => { c.running += 1; },
            Retrying => { c.retrying += 1; },
            Done => { c.done += 1; },
            Failed => { c.failed += 1; },
        }
        if t.has_cost {
            c.total_cost += t.cost;
        }
        if (t.status == FanOutStatus.Done || t.status == FanOutStatus.Failed) && t.has_start && t.has_end && t.end_ms >= t.start_ms {
            dur_sum_ms += t.end_ms - t.start_ms;
            dur_count += 1;
            if t.end_ms > max_end_ms { max_end_ms = t.end_ms; }
        }
    }

    let remaining = c.queued + c.running + c.retrying;
    if remaining == 0 {
        let end_ref = max(max_end_ms, now_ms);
        c.has_finished = true;
        c.finished_secs = max(1, (end_ref + 500) / 1000);
    } else if dur_count >= 3 {
        let avg_ms: f32 = dur_sum_ms / (dur_count as f32);
        let active_slots: f32 = max(1, workers);
        let rem_ms = (remaining * avg_ms) / active_slots;
        c.has_eta = true;
        c.eta_secs = max(1, (rem_ms / 1000.0 + 0.999) as i64);
    }
    c
}

fn filter_code_matches(code: i64, st: FanOutStatus) -> bool {
    if code == 0 { return true; }
    if code == 1 { return st == FanOutStatus.Done; }
    if code == 2 { return st == FanOutStatus.Running; }
    if code == 3 { return st == FanOutStatus.Retrying; }
    if code == 4 { return st == FanOutStatus.Failed; }
    true
}

fn format_duration_ms(ms: i64) -> u8[..16] {
    var out: u8[..16] = [];
    if ms < 1000 {
        format(out, ms, "ms");
    } else {
        let tenths = (ms + 50) / 100;
        let whole = tenths / 10;
        let frac = tenths % 10;
        format(out, whole, ".", frac, "s");
    }
    out
}

fn format_usd_2(v: f32) -> u8[..16] {
    let cents = (v * 100.0 + 0.5) as i64;
    let dollars = cents / 100;
    let rem = cents % 100;
    var out: u8[..16] = [];
    if rem < 10 {
        format(out, "$", dollars, ".0", rem);
    } else {
        format(out, "$", dollars, ".", rem);
    }
    out
}

fn format_usd_3(v: f32) -> u8[..16] {
    let mills = (v * 1000.0 + 0.5) as i64;
    let d0 = mills / 1000;
    let rem = mills % 1000;
    let d1 = rem / 100;
    let d2 = (rem / 10) % 10;
    let d3 = rem % 10;
    var out: u8[..16] = [];
    format(out, "$", d0, ".", d1, d2, d3);
    out
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving {
        ui.request_animation_frame();
    }
    v
}

fn find_next_matching_task(cur: i64, delta: i64, active_filter: i64, retried_failed: bool, now_ms: i64) -> i64 {
    var start = cur;
    if start < 0 {
        // Jump straight to a representative interesting task on first click
        if active_filter == 4 && !retried_failed { return 31; }
        if active_filter == 3 { return 108; }
        if active_filter == 2 { return 146; }
        if active_filter == 1 { return 0; }
        return if !retried_failed { 31 } else { 146 };
    }
    for step in 1..241 {
        var cand = (start + delta * step) % 240;
        if cand < 0 { cand += 240; }
        let t = task_at(cand, retried_failed, now_ms);
        if filter_code_matches(active_filter, t.status) {
            return cand;
        }
    }
    0
}

fn build_matrix_canvas(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    retried_failed: bool,
    now_ms: i64,
    active_filter: i64,
    pinned_idx: i64,
    elapsed_s: f32,
    rm: bool,
) -> kui_ui::El {
    let cols: i64 = 40;
    let rows: i64 = 6;
    let grid_w: f32 = DEFAULT_PANEL_W - 2.0 * PANEL_PAD_X;
    let denom_cols: f32 = cols - 1;
    let step_x: f32 = (grid_w - cols * CELL_SIDE) / denom_cols + CELL_SIDE;
    let step_y: f32 = CELL_SIDE + CELL_GAP;
    let grid_h: f32 = rows * CELL_SIDE + (rows - 1) * CELL_GAP;

    let pin_ring = if p.dark {
        p.blue.opacity(0.45)
    } else {
        kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.35)
    };

    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };

    for idx in 0..240 {
        let t = task_at(idx, retried_failed, now_ms);
        let col = idx % cols;
        let row = idx / cols;
        let x: f32 = col * step_x;
        let y: f32 = row * step_y;

        let is_pinned = pinned_idx == idx;
        let dimmed = !filter_code_matches(active_filter, t.status);

        var breathe: f32 = 1.0;
        if !rm && t.status == FanOutStatus.Retrying {
            let ph = (elapsed_s / 1.10 + idx * 0.13) * TAU;
            breathe = 0.58 + 0.42 * (0.5 + 0.5 * sin(ph));
        }
        let alpha = breathe * (if dimmed { 0.18 } else { 1.0 });
        let side = if is_pinned { CELL_SIDE * 1.24 } else { CELL_SIDE };
        let delta = (side - CELL_SIDE) * 0.5;
        let rx = x - delta;
        let ry = y - delta;
        let sc = status_colors(t.status, p);

        if is_pinned {
            pb.reset();
            pb.add_rounded_rect(rx - 2.0, ry - 2.0, side + 4.0, side + 4.0, 4.5, 4.5);
            pb.fill_into(dl, pin_ring);
        }

        pb.reset();
        pb.add_rounded_rect(rx, ry, side, side, 2.4, 2.4);
        pb.fill_into(dl, sc.bg.opacity(alpha));

        let stroke_c = if is_pinned { sc.ink } else { sc.edge.opacity(alpha * 0.78) };
        pb.reset();
        pb.add_rounded_rect(rx, ry, side, side, 2.4, 2.4);
        pb.stroke_into(dl, 1.0, stroke_c, true);

        // Live sweep sheen across running cells
        if !rm && t.status == FanOutStatus.Running && !dimmed {
            let sweep_raw = (elapsed_s + idx * 0.097) / 1.30;
            let sweep = sweep_raw - floor(sweep_raw);
            let band_w = max(3.0, side * 0.46);
            let band_x = -band_w + sweep * (side + band_w * 1.4);
            let cl_left = max(1.0, band_x);
            let cl_right = min(side - 1.0, band_x + band_w);
            if cl_right > cl_left + 0.5 {
                let shine_a: f32 = (if p.dark { 0.28 } else { 0.62 }) * alpha;
                pb.reset();
                pb.add_rounded_rect(rx + cl_left, ry + 1.0, cl_right - cl_left, max(1.0, side - 2.0), 1.5, 1.5);
                pb.fill_into(dl, kgpui::hsla(0.0, 0.0, 1.0, shine_a));
            }
        }
    }

    kui_ui::canvas_el(ui, grid_w, grid_h, dl.vertices)
}

fn render_inspector_card(
    ui: kui_ui::Ui&,
    p: kui::ProPalette,
    t: FanOutTask,
    now_ms: i64,
    eid_prev: u64,
    eid_next: u64,
    eid_close: u64,
) -> kui_ui::El {
    let tip_bg = if p.dark { kui_ui::rgb(0x232326) } else { p.card };
    let sc = status_colors(t.status, p);
    let failed_sc = status_colors(FanOutStatus.Failed, p);

    var meta: u8[..96] = [];
    if t.worker.len > 0 {
        meta.append(t.worker);
    }
    if t.has_start {
        let end_v = if t.has_end { t.end_ms } else { max(now_ms, t.start_ms) };
        if end_v > t.start_ms {
            if meta.len > 0 { meta.append(" · "); }
            meta.append(format_duration_ms(end_v - t.start_ms));
        }
    }
    if t.attempts >= 2 {
        if meta.len > 0 { meta.append(" · "); }
        if ui.chinese {
            format(meta, "第 ", t.attempts, " 次尝试");
        } else {
            format(meta, "attempt ", t.attempts);
        }
    }
    if t.has_cost {
        if meta.len > 0 { meta.append(" · "); }
        meta.append(format_usd_3(t.cost));
    }

    var idx_lbl: u8[..24] = [];
    format(idx_lbl, "#", t.idx + 1, " / 240");

    let prev_btn = kui_ui::div(ui)
        .id_u64(eid_prev).cursor_pointer().h(20.0).px_pad(5.0).rounded(5.0)
        .bg(if ui.is_hovered(eid_prev) { p.hover } else { kgpui::transparent_black() })
        .flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 11.0, p.muted));

    let next_btn = kui_ui::div(ui)
        .id_u64(eid_next).cursor_pointer().h(20.0).px_pad(5.0).rounded(5.0)
        .bg(if ui.is_hovered(eid_next) { p.hover } else { kgpui::transparent_black() })
        .flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 11.0, p.muted));

    let close_btn = kui_ui::div(ui)
        .id_u64(eid_close).cursor_pointer().h(20.0).w(20.0).rounded(5.0)
        .bg(if ui.is_hovered(eid_close) { p.hover } else { kgpui::transparent_black() })
        .flex_none().flex_row().items_center().justify_center()
        .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted));

    var card = kui_ui::div(ui)
        .w_full()
        .mt(8.0)
        .px_pad(12.0)
        .py_pad(9.0)
        .rounded(10.0)
        .bg(tip_bg)
        .border_1()
        .border_color(if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.14) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.09) })
        .flex_col()
        .gap(4.0)
        .child(
            kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w(0.0).overflow_hidden()
                        .child(kui_ui::text_el(ui, t.label).text_size(12.5).font_medium().text_color(p.ink).truncate())
                )
                .child(
                    kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(sc.bg).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, status_label(ui, t.status)).text_size(11.0).font_medium().text_color(sc.ink).whitespace_nowrap())
                )
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center().gap(2.0)
                        .child(prev_btn)
                        .child(kui_ui::text_el(ui, idx_lbl).text_size(10.5).font_mono().text_color(p.muted).whitespace_nowrap())
                        .child(next_btn)
                        .child(close_btn)
                )
        );

    if meta.len > 0 {
        card = card.child(kui_ui::text_el(ui, meta).text_size(11.5).font_mono().text_color(p.muted).truncate());
    }
    if t.err_kind > 0 {
        card = card.child(kui_ui::text_el(ui, error_text(ui, t.err_kind)).text_size(12.0).text_color(failed_sc.ink));
    }
    if t.result_idx >= 0 {
        card = card.child(kui_ui::text_el(ui, result_text(ui, t.result_idx)).text_size(12.0).text_color(p.text));
    }
    card = card.child(
        kui_ui::text_el(ui, kui::tr(ui, "Pinned · click cell or × to release", "已固定 · 点击单元格或 × 取消"))
            .text_size(10.5).text_color(kui::pro_mix_color(p.muted, p.blue, 0.45))
    );
    card
}

fn render_fan_out_grid(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base = kui_ui::eid_hash(id_name);
    let eid_state = kui_ui::eid_child(base, "fog-st");
    let eid_grid = kui_ui::eid_child(base, "fog-grid");
    let eid_flt_done = kui_ui::eid_child(base, "fog-flt-done");
    let eid_flt_run = kui_ui::eid_child(base, "fog-flt-run");
    let eid_flt_ret = kui_ui::eid_child(base, "fog-flt-ret");
    let eid_flt_fail = kui_ui::eid_child(base, "fog-flt-fail");
    let eid_retry = kui_ui::eid_child(base, "fog-retry");
    let eid_reset = kui_ui::eid_child(base, "fog-reset");
    let eid_prev = kui_ui::eid_child(base, "fog-prev");
    let eid_next = kui_ui::eid_child(base, "fog-next");
    let eid_close = kui_ui::eid_child(base, "fog-close");

    let now_t = kui_ui::now_secs();
    let workers: i64 = 16;
    let now_ms: i64 = 19400;

    // Retained state: int_val = pinned_idx (-1 none), bool_val = retried_failed, float_val = active_filter (0..4)
    var pinned_idx: i64 = -1;
    var retried_failed = false;
    var active_filter: i64 = 0;
    {
        let st .= ui.state_of(eid_state);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
            st.bool_val = false;
            st.float_val = 0.0;
        }
        pinned_idx = st.int_val;
        retried_failed = st.bool_val;
        active_filter = st.float_val as i64;
    }

    // Handle interactions
    if ui.was_clicked(eid_flt_done) { active_filter = if active_filter == 1 { 0 } else { 1 }; }
    if ui.was_clicked(eid_flt_run) { active_filter = if active_filter == 2 { 0 } else { 2 }; }
    if ui.was_clicked(eid_flt_ret) { active_filter = if active_filter == 3 { 0 } else { 3 }; }
    if ui.was_clicked(eid_flt_fail) { active_filter = if active_filter == 4 { 0 } else { 4 }; }

    if ui.was_clicked(eid_retry) && !retried_failed {
        retried_failed = true;
        if active_filter == 4 { active_filter = 0; }
    }
    if ui.was_clicked(eid_reset) && retried_failed {
        retried_failed = false;
    }
    if ui.was_clicked(eid_grid) {
        pinned_idx = find_next_matching_task(pinned_idx, 1, active_filter, retried_failed, now_ms);
    }
    if ui.was_clicked(eid_prev) {
        pinned_idx = find_next_matching_task(pinned_idx, -1, active_filter, retried_failed, now_ms);
    }
    if ui.was_clicked(eid_next) {
        pinned_idx = find_next_matching_task(pinned_idx, 1, active_filter, retried_failed, now_ms);
    }
    if ui.was_clicked(eid_close) {
        pinned_idx = -1;
    }

    // Save state
    {
        let st .= ui.state_of(eid_state);
        st.int_val = pinned_idx;
        st.bool_val = retried_failed;
        st.float_val = active_filter;
    }

    let counts = compute_fan_out_counts(retried_failed, workers, now_ms);
    if !rm && (counts.running > 0 || counts.retrying > 0) {
        ui.request_animation_frame();
    }

    let panel_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { p.panel };
    let panel_border = if p.dark { kgpui::hsla(0.0, 0.0, 1.0, 0.10) } else { kgpui::hsla(0.0, 0.0, 0.0, 0.07) };
    let mark_accent = if p.dark { p.blue } else { kgpui::hsla(215.0 / 360.0, 1.0, 0.44, 0.78) };

    let anim_done = (spring_val(ui, kui_ui::eid_child(base, "done-n"), counts.done, 0.30, rm) + 0.5) as i64;
    let anim_cost = spring_val(ui, kui_ui::eid_child(base, "cost-n"), counts.total_cost, 0.30, rm);

    var done_buf: u8[..16] = [];
    format(done_buf, anim_done);
    var tot_buf: u8[..16] = [];
    format(tot_buf, " / ", counts.total);
    let cost_buf = format_usd_2(anim_cost);

    let done_sc = status_colors(FanOutStatus.Done, p);
    var eta_txt: u8[..32] = [];
    var eta_col = p.muted;
    if counts.has_finished {
        eta_col = done_sc.ink;
        format(eta_txt, kui::tr(ui, "Done", "已完成"), " · ", counts.finished_secs, "s");
    } else if counts.has_eta {
        if ui.chinese {
            format(eta_txt, "剩余约 ", counts.eta_secs, "s");
        } else {
            format(eta_txt, "~", counts.eta_secs, "s left");
        }
    } else {
        eta_txt.append(kui::tr(ui, "Estimating…", "估算中…"));
    }

    // 1. Header
    let header = kui_ui::div(ui)
        .w_full()
        .mb(8.0)
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::div(ui).flex_1().min_w(0.0).flex_row().items_center().gap(7.0)
                .child(kui::pro_svg(ui, FAN_OUT_MARK_SVG, 16.0, 16.0, mark_accent))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Fan-out", "并发扇出")).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, kui::tr(ui, "Enrich 240 leads", "补全 240 条线索")).text_size(13.0).text_color(p.muted).truncate())
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(12.0)
                .child(
                    kui_ui::div(ui).flex_none().flex_row().items_center()
                        .child(kui_ui::text_el(ui, done_buf).text_size(12.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::text_el(ui, tot_buf).text_size(12.0).font_mono().text_color(p.muted).whitespace_nowrap())
                )
                .child(kui_ui::text_el(ui, cost_buf).text_size(12.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, eta_txt).text_size(12.0).text_color(eta_col).whitespace_nowrap())
        );

    // 2. 240-cell Matrix Canvas
    let matrix_box = kui_ui::div(ui)
        .id_u64(eid_grid)
        .cursor_pointer()
        .w_full()
        .rounded(6.0)
        .child(build_matrix_canvas(ui, p, retried_failed, now_ms, active_filter, pinned_idx, now_t as f32, rm));

    // 3. Legend filter pills + Retry failed button
    var legend = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    let flt_statuses = [FanOutStatus.Done, FanOutStatus.Running, FanOutStatus.Retrying, FanOutStatus.Failed];
    let flt_counts = [counts.done, counts.running, counts.retrying, counts.failed];
    let flt_eids = [eid_flt_done, eid_flt_run, eid_flt_ret, eid_flt_fail];
    let flt_codes = [1, 2, 3, 4];

    for fi in 0..4 {
        let cnt = flt_counts[fi];
        let code = flt_codes[fi];
        if cnt == 0 && active_filter != code { continue; }
        let st = flt_statuses[fi];
        let feid = flt_eids[fi];
        let sc = status_colors(st, p);
        let pressed = active_filter == code;
        let other = active_filter != 0 && !pressed;
        let op: f32 = if other { 0.45 } else { 1.0 };

        var cnt_s: u8[..12] = [];
        format(cnt_s, cnt);

        legend = legend.child(
            kui_ui::div(ui)
                .id_u64(feid)
                .cursor_pointer()
                .h(FOOT_H)
                .px_pad(6.0)
                .rounded(6.0)
                .bg(if pressed { p.chip } else if ui.is_hovered(feid) { p.chip_hover } else { kgpui::transparent_black() })
                .border_1()
                .border_color(if pressed { p.line } else { kgpui::transparent_black() })
                .opacity(op)
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui_ui::div(ui).w(8.0).h(8.0).rounded(2.5).bg(sc.bg).border_1().border_color(sc.edge.opacity(0.6)))
                .child(kui_ui::text_el(ui, cnt_s).text_size(12.0).font_medium().font_mono().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, status_legend_word(ui, st)).text_size(12.0).text_color(if pressed { p.ink } else { p.muted }).whitespace_nowrap())
        );
    }

    let failed_sc = status_colors(FanOutStatus.Failed, p);
    var footer = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(legend);

    if counts.failed > 0 {
        var retry_lbl: u8[..32] = [];
        if ui.chinese {
            format(retry_lbl, "重试 ", counts.failed, " 个失败项");
        } else {
            format(retry_lbl, "Retry ", counts.failed, " failed");
        }
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(eid_retry)
                .cursor_pointer()
                .h(FOOT_H)
                .px_pad(7.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(eid_retry) { failed_sc.bg } else { kgpui::transparent_black() })
                .border_1()
                .border_color(if ui.is_hovered(eid_retry) { failed_sc.edge } else { kgpui::transparent_black() })
                .flex_none()
                .flex_row()
                .items_center()
                .gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.5, failed_sc.ink))
                .child(kui_ui::text_el(ui, retry_lbl).text_size(12.0).font_medium().text_color(failed_sc.ink).whitespace_nowrap())
        );
    } else if retried_failed {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(eid_reset)
                .cursor_pointer()
                .h(FOOT_H)
                .px_pad(7.0)
                .rounded(6.0)
                .bg(if ui.is_hovered(eid_reset) { p.hover } else { kgpui::transparent_black() })
                .flex_none()
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Undo, 11.5, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Reset", "重置")).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        );
    }

    let panel = kui_ui::div(ui)
        .w_full()
        .px_pad(PANEL_PAD_X)
        .pt(12.0)
        .pb(10.0)
        .rounded(10.0)
        .bg(panel_bg)
        .border_1()
        .border_color(panel_border)
        .flex_col()
        .gap(10.0)
        .child(matrix_box)
        .child(footer);

    var outer = kui_ui::div(ui)
        .w_full()
        .max_w(DEFAULT_PANEL_W)
        .flex_col()
        .child(header)
        .child(panel);

    if pinned_idx >= 0 && pinned_idx < 240 {
        let pinned_task = task_at(pinned_idx, retried_failed, now_ms);
        outer = outer.child(render_inspector_card(ui, p, pinned_task, now_ms, eid_prev, eid_next, eid_close));
    }

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(outer)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_fan_out_grid(ui, "story-fan-out-grid")
}
