// RateLimitPlanner — 24-hour API TPM capacity scheduler with aggregate load curve,
// -45deg red PathBuilder overflow hatching above ceiling, selectable per-run curves,
// interactive time-shift nudges, "+ Add run", and one-click "Spread out" peak elimination.
// Source-level 1:1 port of KUI registry/src/components/rate_limit_planner.rs.

namespace kui_rate_limit_planner;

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
import primitives.pro_icons;
import components.pro_chrome;

let CARD_MAX_W: f32 = 760.0;
let WHO_COL_W: f32 = 206.0;
let CHART_W: f32 = 536.0;
let CHART_H: f32 = 142.0;
let LANE_H: f32 = 34.0;
let SAMPLE_COUNT: i64 = 145;
let START_HOUR: i64 = 6;
let LIMIT_TPM: f32 = 120000.0;
let BUFFER_RATIO: f32 = 0.80;

enum LimitHealth {
    Under,
    Close,
    Over,
}

struct PlannedRun {
    id: const u8[:],
    name: const u8[:],
    name_zh: const u8[:],
    avatar_seed: const u8[:],
    start_min: i64,
    peak_tpm: f32,
    rise_min: f32,
    half_life_min: f32,
    color_idx: i64,
    pinned_running: bool,
    active: bool,
}

fn rem_1440(m: i64) -> i64 {
    var r = m % 1440;
    if r < 0 { r += 1440; }
    r
}

fn rem_1440_f(m: f32) -> f32 {
    var r = m;
    while r < 0.0 { r += 1440.0; }
    while r >= 1440.0 { r -= 1440.0; }
    r
}

fn visual_span(r: PlannedRun) -> f32 {
    var v = r.rise_min + r.half_life_min * 2.1;
    if v < 60.0 { v = 60.0; }
    if v > 480.0 { v = 480.0; }
    v
}

fn pow_half(x_in: f32) -> f32 {
    if x_in <= 0.0 { return 1.0; }
    var x = x_in;
    var res: f32 = 1.0;
    while x >= 1.0 {
        res *= 0.5;
        x -= 1.0;
        if res < 0.0005 { return 0.0; }
    }
    // 2^(-x) = exp(-ln2 * x) on [0, 1): 4-term Taylor series accurate to <0.0002
    let u = -0.69314718 * x;
    let u2 = u * u;
    let u3 = u2 * u;
    let u4 = u3 * u;
    res * (1.0 + u + u2 * 0.5 + u3 * 0.1666667 + u4 * 0.0416667)
}

fn load_at_minute(r: PlannedRun, minute_of_day: f32) -> f32 {
    if !r.active { return 0.0; }
    let sm: f32 = r.start_min;
    let dt = rem_1440_f(minute_of_day - sm);
    let cutoff = r.rise_min + r.half_life_min * 6.0;
    if dt > cutoff { return 0.0; }
    if dt <= r.rise_min {
        let denom = if r.rise_min > 1.0 { r.rise_min } else { 1.0 };
        var u = dt / denom;
        if u < 0.0 { u = 0.0; }
        if u > 1.0 { u = 1.0; }
        let s = u * u * (3.0 - 2.0 * u);
        return r.peak_tpm * s;
    }
    let hl = if r.half_life_min > 1.0 { r.half_life_min } else { 1.0 };
    let decay = pow_half((dt - r.rise_min) / hl);
    r.peak_tpm * decay
}

fn run_color(slot: i64, p: kui::ProPalette) -> kgpui::Hsla {
    let m = slot % 6;
    if m == 0 { return p.blue; }
    if m == 1 { return p.purple; }
    if m == 2 { return p.teal; }
    if m == 3 { return p.pink; }
    if m == 4 { return p.orange; }
    p.green
}

fn format_clock_hhmm(min_of_day: i64) -> u8[..12] {
    let m = rem_1440(min_of_day);
    let hh = m / 60;
    let mm = m % 60;
    var out: u8[..12] = [];
    if hh < 10 { out.append("0"); }
    out.append(str(hh));
    out.append(":");
    if mm < 10 { out.append("0"); }
    out.append(str(mm));
    out
}

fn format_k(tpm: f32) -> u8[..16] {
    var out: u8[..16] = [];
    if tpm >= 1000000.0 {
        let tenths = (tpm / 100000.0 + 0.5) as i64;
        out.append(str(tenths / 10));
        out.append(".");
        out.append(str(tenths % 10));
        out.append("M");
        return out;
    }
    if tpm >= 1000.0 {
        let k = (tpm / 1000.0 + 0.5) as i64;
        out.append(str(k));
        out.append("k");
        return out;
    }
    out.append(str((tpm + 0.5) as i64));
    out
}

fn spread_wave_icon(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var wv = kui_ui::PathBuilder { .. };
    wv.move_to(kui_ui::point(2.2, 10.6));
    wv.quad_to(kui_ui::point(4.0, 10.6), kui_ui::point(5.6, 5.1));
    wv.quad_to(kui_ui::point(7.3, 5.1), kui_ui::point(8.9, 10.6));
    wv.quad_to(kui_ui::point(10.6, 10.6), kui_ui::point(12.4, 5.1));
    wv.stroke_into(dl, 1.35, color, false);

    var bs = kui_ui::PathBuilder { .. };
    bs.move_to(kui_ui::point(2.2, 12.8));
    bs.line_to(kui_ui::point(12.8, 12.8));
    bs.stroke_into(dl, 1.35, color, false);
    kui_ui::canvas_el(ui, 15.0, 15.0, dl.vertices).flex_none()
}

fn spring_val(ui: kui_ui::Ui&, eid: u64, target: f32, dur: f32, rm: bool) -> f32 {
    let st .= ui.state_of(eid);
    if !st.initialized {
        st.initialized = true;
        st.primary_slide = kui_ui::slide_new(target);
    }
    st.primary_slide.duration(target, dur, rm);
    let v, moving = st.primary_slide.value(rm);
    if moving { ui.request_animation_frame(); }
    v
}

fn default_runs() -> PlannedRun[..7] {
    var runs: PlannedRun[..7] = [];
    runs.push(PlannedRun {
        id: "triage", name: "Inbox triage", name_zh: "收件箱分流", avatar_seed: "gemini Inbox triage",
        start_min: 8 * 60, peak_tpm: 46000.0, rise_min: 45.0, half_life_min: 70.0,
        color_idx: 0, pinned_running: true, active: true,
    });
    runs.push(PlannedRun {
        id: "research", name: "Lead research", name_zh: "潜客背景调研", avatar_seed: "claude Lead research",
        start_min: 11 * 60, peak_tpm: 82000.0, rise_min: 55.0, half_life_min: 85.0,
        color_idx: 1, pinned_running: false, active: true,
    });
    runs.push(PlannedRun {
        id: "report", name: "Report writer", name_zh: "周报自动撰写", avatar_seed: "gpt Report writer",
        start_min: 11 * 60 + 30, peak_tpm: 74000.0, rise_min: 50.0, half_life_min: 90.0,
        color_idx: 2, pinned_running: false, active: true,
    });
    runs.push(PlannedRun {
        id: "review", name: "Code review", name_zh: "代码巡检", avatar_seed: "claude Code review",
        start_min: 18 * 60 + 30, peak_tpm: 36000.0, rise_min: 40.0, half_life_min: 65.0,
        color_idx: 3, pinned_running: false, active: true,
    });
    runs.push(PlannedRun {
        id: "evals", name: "Nightly evals", name_zh: "夜间评测跑批", avatar_seed: "grok Nightly evals",
        start_min: 22 * 60, peak_tpm: 48000.0, rise_min: 45.0, half_life_min: 75.0,
        color_idx: 4, pinned_running: false, active: false,
    });
    runs.push(PlannedRun {
        id: "docs", name: "Docs sync", name_zh: "知识库增量同步", avatar_seed: "gemini Docs sync",
        start_min: 1 * 60, peak_tpm: 38000.0, rise_min: 45.0, half_life_min: 75.0,
        color_idx: 5, pinned_running: false, active: false,
    });
    runs.push(PlannedRun {
        id: "churn", name: "Churn signals", name_zh: "流失风险扫描", avatar_seed: "gpt Churn signals",
        start_min: 3 * 60, peak_tpm: 52000.0, rise_min: 45.0, half_life_min: 75.0,
        color_idx: 0, pinned_running: false, active: false,
    });
    runs
}

fn eval_peak_for_subset(runs: const PlannedRun[:], mask: i64, base_min: i64) -> f32 {
    var pk: f32 = 0.0;
    for i in 0..SAMPLE_COUNT {
        let m = rem_1440(base_min + i * 10);
        let mf: f32 = m;
        var sum: f32 = 0.0;
        for r_i in 0..runs.len {
            if (mask & (1 << r_i)) != 0 {
                sum += load_at_minute(runs[r_i], mf);
            }
        }
        if sum > pk { pk = sum; }
    }
    pk
}

fn render_rate_limit_planner(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();
    let base_min = START_HOUR * 60;

    var runs = default_runs();

    // Per-run persisted start_min & active flags stored in per-run keyed state slots
    var selected_idx: i64 = -1;
    var has_toast = false;
    var toast_pct: i64 = 0;
    var toast_at: f64 = 0.0;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1; // selected_idx
            st.bool_val = false; // has_toast
            st.float_val = 0.0; // toast_pct
            st.clock.start_secs = 0.0;
        }
        selected_idx = st.int_val;
        has_toast = st.bool_val;
        toast_pct = st.float_val as i64;
        toast_at = st.clock.start_secs;
    }

    for i in 0..7 {
        let r_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "run-st"), i);
        let rs .= ui.state_of(r_eid);
        if !rs.initialized {
            rs.initialized = true;
            rs.int_val = runs[i].start_min;
            rs.bool_val = runs[i].active;
        }
        runs[i].start_min = rs.int_val;
        runs[i].active = rs.bool_val;
    }

    // Handle interactions
    let spread_eid = kui_ui::eid_child(base_eid, "spread");
    let add_eid = kui_ui::eid_child(base_eid, "add-run");

    for i in 0..7 {
        let who_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "who"), i);
        let bar_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "bar"), i);
        let left_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "nudge-l"), i);
        let right_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "nudge-r"), i);
        let rm_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rm"), i);

        if ui.was_clicked(who_eid) || ui.was_clicked(bar_eid) {
            selected_idx = if selected_idx == i { -1 } else { i };
        }
        if ui.was_clicked(left_eid) && !runs[i].pinned_running {
            let max_off = (1440.0 - visual_span(runs[i])) as i64;
            let cur_off = rem_1440(runs[i].start_min - base_min);
            var next_off = cur_off - 45;
            if next_off < 0 { next_off = 0; }
            if next_off > max_off { next_off = max_off; }
            runs[i].start_min = rem_1440(base_min + next_off);
            selected_idx = i;
        }
        if ui.was_clicked(right_eid) && !runs[i].pinned_running {
            let max_off = (1440.0 - visual_span(runs[i])) as i64;
            let cur_off = rem_1440(runs[i].start_min - base_min);
            var next_off = cur_off + 45;
            if next_off < 0 { next_off = 0; }
            if next_off > max_off { next_off = max_off; }
            runs[i].start_min = rem_1440(base_min + next_off);
            selected_idx = i;
        }
        if ui.was_clicked(rm_eid) && !runs[i].pinned_running {
            runs[i].active = false;
            if selected_idx == i { selected_idx = -1; }
        }
    }

    // "+ Add run": find first inactive slot and place in lowest-load valley
    if ui.was_clicked(add_eid) {
        var slot: i64 = -1;
        for i in 0..7 {
            if !runs[i].active { slot = i; break; }
        }
        if slot >= 0 {
            var best_idx: i64 = 12;
            var best_v: f32 = 9999999.0;
            for si in 6..120 {
                let m = rem_1440(base_min + si * 10);
                let mf: f32 = m;
                var sum: f32 = 0.0;
                for ri in 0..7 { sum += load_at_minute(runs[ri], mf); }
                if sum < best_v { best_v = sum; best_idx = si; }
            }
            runs[slot].start_min = rem_1440(base_min + best_idx * 10);
            runs[slot].active = true;
            selected_idx = slot;
        }
    }

    // "Spread out": greedy peak-minimizing redistribution of movable active runs
    if ui.was_clicked(spread_eid) {
        var placed_mask: i64 = 0;
        for i in 0..7 {
            if runs[i].active && runs[i].pinned_running {
                placed_mask = placed_mask | (1 << i);
            }
        }
        // Place heaviest movable active runs first
        var done_mask = placed_mask;
        for _step in 0..7 {
            var pick: i64 = -1;
            var max_pk: f32 = -1.0;
            for i in 0..7 {
                if runs[i].active && (done_mask & (1 << i)) == 0 {
                    if runs[i].peak_tpm > max_pk {
                        max_pk = runs[i].peak_tpm;
                        pick = i;
                    }
                }
            }
            if pick < 0 { break; }
            let orig_off = rem_1440(runs[pick].start_min - base_min);
            var max_off = (1440.0 - visual_span(runs[pick])) as i64;
            if max_off < 60 { max_off = 60; }
            var best_min = runs[pick].start_min;
            var best_score: f32 = 99999999.0;
            let try_mask = placed_mask | (1 << pick);

            var off: i64 = 30;
            while off <= max_off {
                let try_min = rem_1440(base_min + off);
                runs[pick].start_min = try_min;
                let sim_pk = eval_peak_for_subset(runs, try_mask, base_min);
                var d_off = off - orig_off;
                if d_off < 0 { d_off = -d_off; }
                let shift_pen: f32 = d_off * 4.5;
                let excess = sim_pk - LIMIT_TPM * BUFFER_RATIO;
                let over_pen: f32 = if excess > 0.0 { excess * 8.0 } else { 0.0 };
                let score = sim_pk + over_pen + shift_pen;
                if score < best_score {
                    best_score = score;
                    best_min = try_min;
                }
                off += 30;
            }
            runs[pick].start_min = best_min;
            placed_mask = try_mask;
            done_mask = done_mask | (1 << pick);
        }
        let after_pk = eval_peak_for_subset(runs, placed_mask, base_min);
        toast_pct = ((after_pk / LIMIT_TPM) * 100.0 + 0.5) as i64;
        has_toast = true;
        toast_at = now_t;
    }

    if has_toast && (now_t - toast_at) > 3.5 {
        has_toast = false;
    } else if has_toast && !rm {
        ui.request_animation_frame();
    }

    // Save state back
    for i in 0..7 {
        let r_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "run-st"), i);
        let rs .= ui.state_of(r_eid);
        rs.int_val = runs[i].start_min;
        rs.bool_val = runs[i].active;
    }
    {
        let st .= ui.state_of(base_eid);
        st.int_val = selected_idx;
        st.bool_val = has_toast;
        st.float_val = toast_pct;
        st.clock.start_secs = toast_at;
    }

    // Smoothly spring each run's start offset for visual curves & bars
    var anim_runs = runs;
    var smooth_offs: f32[7] = [0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0];
    var active_count: i64 = 0;
    for i in 0..7 {
        let target_off: f32 = rem_1440(runs[i].start_min - base_min);
        let sm_off = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "roff"), i), target_off, 0.36, rm);
        smooth_offs[i] = sm_off;
        anim_runs[i].start_min = rem_1440(base_min + ((sm_off + 0.5) as i64));
        if runs[i].active { active_count += 1; }
    }

    // Evaluate 24h aggregate curve
    var samples: f32[145] = [0.0; 145];
    var sel_samples: f32[145] = [0.0; 145];
    var peak_tpm: f32 = 0.0;
    var peak_min: i64 = base_min;
    var peak_idx: i64 = 0;
    var total_tokens_f: f64 = 0.0;

    for si in 0..SAMPLE_COUNT {
        let m = rem_1440(base_min + si * 10);
        let mf: f32 = m;
        var sum: f32 = 0.0;
        for ri in 0..7 {
            if anim_runs[ri].active {
                let v = load_at_minute(anim_runs[ri], mf);
                sum += v;
                if ri == selected_idx { sel_samples[si] = v; }
            }
        }
        samples[si] = sum;
        if sum > peak_tpm {
            peak_tpm = sum;
            peak_min = m;
            peak_idx = si;
        }
        if si + 1 < SAMPLE_COUNT {
            total_tokens_f += (sum as f64) * 10.0;
        }
    }

    let health = if peak_tpm > LIMIT_TPM {
        LimitHealth.Over
    } else if peak_tpm > LIMIT_TPM * BUFFER_RATIO {
        LimitHealth.Close
    } else {
        LimitHealth.Under
    };
    let peak_pct = ((peak_tpm / LIMIT_TPM) * 100.0 + 0.5) as i64;
    var total_m = (total_tokens_f / 1000000.0 + 0.5) as i64;
    if total_m < 1 { total_m = 1; }

    let card_bg = if p.dark { kui_ui::rgb(0x1c1c1e) } else { p.panel };
    let card_border = if p.dark { kui_ui::rgba(0xffffff1a) } else { kui_ui::rgba(0x00000010) };

    let badge_bg = match health {
        Under => p.green_soft,
        Close => p.amber_soft,
        Over => p.red_soft,
    };
    let badge_fg = match health {
        Under => p.green_ink,
        Close => p.amber_ink,
        Over => p.red_ink,
    };
    let badge_status: const u8[:] = match health {
        Under => kui::tr(ui, "Under limit", "低于限额"),
        Close => kui::tr(ui, "Close to limit", "接近限额"),
        Over => kui::tr(ui, "Over limit", "超出限额"),
    };

    var sub_line: u8[..80] = [];
    sub_line.append(str(active_count));
    sub_line.append(kui::tr(ui, " runs · ", " 个任务 · "));
    sub_line.append(str(total_m));
    sub_line.append(kui::tr(ui, "M tokens · ", "M Tokens · "));
    sub_line.append(format_k(LIMIT_TPM));
    sub_line.append(kui::tr(ui, " / min", " / 分钟"));

    var badge_txt: u8[..48] = [];
    badge_txt.append(badge_status);
    badge_txt.append(" · ");
    badge_txt.append(kui::tr(ui, "peak ", "峰值 "));
    badge_txt.append(str(peak_pct));
    badge_txt.append("%");

    var status_pill = kui_ui::div(ui)
        .h(22.0).px_pad(8.0).rounded(7.0).bg(badge_bg).flex_none()
        .flex_row().items_center().gap(5.0);
    if health == LimitHealth.Under {
        status_pill = status_pill.child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green));
    }
    status_pill = status_pill.child(kui_ui::text_el(ui, badge_txt).text_size(12.0).font_medium().text_color(badge_fg).whitespace_nowrap());

    let spread_btn = kui_ui::div(ui)
        .id_u64(spread_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(28.0).pl(8.0).pr(10.0).rounded(7.0)
        .bg(card_bg).hover_bg(p.chip_hover)
        .border_1().border_color(p.line_strong)
        .cursor_pointer().flex_none()
        .flex_row().items_center().gap(6.0)
        .child(spread_wave_icon(ui, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Spread out", "一键错峰")).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap());

    let header = kui_ui::div(ui)
        .w_full().px_pad(16.0).pt(16.0)
        .flex_row().items_start().justify_between().gap(12.0)
        .child(
            kui_ui::div(ui).flex_col().gap(2.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Rate limit", "速率限额规划")).text_size(15.0).font_medium().text_color(p.strong).whitespace_nowrap())
                .child(kui_ui::text_el(ui, sub_line).text_size(12.0).text_color(p.muted).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(8.0)
                .child(status_pill)
                .child(spread_btn)
        );

    // Chart geometry & PathBuilder drawing
    var y_max = LIMIT_TPM * 1.28;
    if peak_tpm * 1.12 > y_max { y_max = peak_tpm * 1.12; }
    let pad_top: f32 = 6.0;
    let plot_h = CHART_H - pad_top;
    let y_lim = pad_top + (1.0 - LIMIT_TPM / y_max) * plot_h;
    let y_buf = pad_top + (1.0 - (LIMIT_TPM * BUFFER_RATIO) / y_max) * plot_h;

    var chart_dl = kui_ui::DrawList { .. };

    // 1. Vertical 3-hour guide lines
    for stp in 0..9 {
        let sf: f32 = stp;
        let gx = (sf / 8.0) * CHART_W;
        var vl = kui_ui::PathBuilder { .. };
        vl.move_to(kui_ui::point(gx, 0.0));
        vl.line_to(kui_ui::point(gx, CHART_H));
        vl.stroke_into(chart_dl, 1.0, p.line_soft, false);
    }

    // 2. Buffer dashed line (80% of limit)
    var bx: f32 = 0.0;
    while bx < CHART_W {
        let ex = if bx + 2.5 < CHART_W { bx + 2.5 } else { CHART_W };
        var seg = kui_ui::PathBuilder { .. };
        seg.move_to(kui_ui::point(bx, y_buf));
        seg.line_to(kui_ui::point(ex, y_buf));
        seg.stroke_into(chart_dl, 1.0, p.line_strong.opacity(0.6), false);
        bx += 6.0;
    }

    // 3. Soft area fill under aggregate curve
    var area = kui_ui::PathBuilder { .. };
    area.move_to(kui_ui::point(0.0, CHART_H));
    for si in 0..SAMPLE_COUNT {
        let sf: f32 = si;
        let x = (sf / 144.0) * CHART_W;
        var norm = samples[si] / y_max;
        if norm > 1.0 { norm = 1.0; }
        let y = pad_top + (1.0 - norm) * plot_h;
        area.line_to(kui_ui::point(x, y));
    }
    area.line_to(kui_ui::point(CHART_W, CHART_H));
    area.close();
    area.fill_into(chart_dl, p.blue.opacity(if p.dark { 0.14 } else { 0.09 }));

    // 4. Red tint + crisp -45deg PathBuilder diagonal hatch above ceiling!
    let has_overflow = peak_tpm > LIMIT_TPM + 10.0;
    if has_overflow {
        var over_fill = kui_ui::PathBuilder { .. };
        over_fill.move_to(kui_ui::point(0.0, y_lim));
        for si in 0..SAMPLE_COUNT {
            let sf: f32 = si;
            let x = (sf / 144.0) * CHART_W;
            let v = if samples[si] > LIMIT_TPM { samples[si] } else { LIMIT_TPM };
            var norm = v / y_max;
            if norm > 1.0 { norm = 1.0; }
            over_fill.line_to(kui_ui::point(x, pad_top + (1.0 - norm) * plot_h));
        }
        over_fill.line_to(kui_ui::point(CHART_W, y_lim));
        over_fill.close();
        over_fill.fill_into(chart_dl, p.red.opacity(if p.dark { 0.14 } else { 0.10 }));

        let hatch_c = p.red.opacity(if p.dark { 0.56 } else { 0.44 });
        var c_off: f32 = -CHART_H;
        while c_off <= CHART_W + CHART_H {
            var active_seg = false;
            var st_x: f32 = 0.0;
            var st_y: f32 = 0.0;
            var en_x: f32 = 0.0;
            var en_y: f32 = 0.0;
            var sx: f32 = 0.0;
            while sx <= CHART_W {
                let sy = sx - c_off;
                if sy >= 0.0 && sy <= y_lim {
                    let u = (sx / CHART_W) * 144.0;
                    var i0 = u as i64;
                    if i0 < 0 { i0 = 0; }
                    if i0 > 144 { i0 = 144; }
                    let i1 = if i0 < 144 { i0 + 1 } else { 144 };
                    let frac = u - i0;
                    let iv = samples[i0] + (samples[i1] - samples[i0]) * frac;
                    var nrm = iv / y_max;
                    if nrm > 1.0 { nrm = 1.0; }
                    let cy = pad_top + (1.0 - nrm) * plot_h;
                    if sy >= cy && sy <= y_lim {
                        if !active_seg {
                            active_seg = true;
                            st_x = sx;
                            st_y = sy;
                        }
                        en_x = sx;
                        en_y = sy;
                    } else if active_seg {
                        if en_x - st_x > 1.0 {
                            var hl = kui_ui::PathBuilder { .. };
                            hl.move_to(kui_ui::point(st_x, st_y));
                            hl.line_to(kui_ui::point(en_x, en_y));
                            hl.stroke_into(chart_dl, 1.2, hatch_c, false);
                        }
                        active_seg = false;
                    }
                } else if active_seg {
                    if en_x - st_x > 1.0 {
                        var hl = kui_ui::PathBuilder { .. };
                        hl.move_to(kui_ui::point(st_x, st_y));
                        hl.line_to(kui_ui::point(en_x, en_y));
                        hl.stroke_into(chart_dl, 1.2, hatch_c, false);
                    }
                    active_seg = false;
                }
                sx += 2.0;
            }
            if active_seg && en_x - st_x > 1.0 {
                var hl = kui_ui::PathBuilder { .. };
                hl.move_to(kui_ui::point(st_x, st_y));
                hl.line_to(kui_ui::point(en_x, en_y));
                hl.stroke_into(chart_dl, 1.2, hatch_c, false);
            }
            c_off += 6.0;
        }
    }

    // 5. Dashed API limit ceiling line
    let ceil_c = if has_overflow { p.red.opacity(0.88) } else { p.line_strong };
    var lx: f32 = 0.0;
    while lx < CHART_W {
        let ex = if lx + 4.5 < CHART_W { lx + 4.5 } else { CHART_W };
        var seg = kui_ui::PathBuilder { .. };
        seg.move_to(kui_ui::point(lx, y_lim));
        seg.line_to(kui_ui::point(ex, y_lim));
        seg.stroke_into(chart_dl, 1.25, ceil_c, false);
        lx += 8.0;
    }

    // 6. Selected single-run curve overlay
    if selected_idx >= 0 && selected_idx < 7 && anim_runs[selected_idx].active {
        let scol = run_color(anim_runs[selected_idx].color_idx, p);
        var sl = kui_ui::PathBuilder { .. };
        for si in 0..SAMPLE_COUNT {
            let sf: f32 = si;
            let x = (sf / 144.0) * CHART_W;
            var nrm = sel_samples[si] / y_max;
            if nrm > 1.0 { nrm = 1.0; }
            let y = pad_top + (1.0 - nrm) * plot_h;
            if si == 0 { sl.move_to(kui_ui::point(x, y)); } else { sl.line_to(kui_ui::point(x, y)); }
        }
        sl.stroke_into(chart_dl, 1.75, scol.opacity(0.90), false);
    }

    // 7. Aggregate curve stroke
    let base_stroke = if p.dark { kui_ui::rgba(0xffffffc7) } else { kui_ui::rgba(0x000000c2) };
    for si in 0..SAMPLE_COUNT - 1 {
        let v0 = samples[si];
        let v1 = samples[si + 1];
        let over = v0 > LIMIT_TPM || v1 > LIMIT_TPM;
        let sf0: f32 = si;
        let sf1: f32 = si + 1;
        let x0 = (sf0 / 144.0) * CHART_W;
        let x1 = (sf1 / 144.0) * CHART_W;
        var n0 = v0 / y_max;
        if n0 > 1.0 { n0 = 1.0; }
        var n1 = v1 / y_max;
        if n1 > 1.0 { n1 = 1.0; }
        var seg = kui_ui::PathBuilder { .. };
        seg.move_to(kui_ui::point(x0, pad_top + (1.0 - n0) * plot_h));
        seg.line_to(kui_ui::point(x1, pad_top + (1.0 - n1) * plot_h));
        seg.stroke_into(chart_dl, if over { 2.0 } else { 1.65 }, if over { p.red } else { base_stroke }, false);
    }

    // 8. Peak dot marker
    let pk_sf: f32 = peak_idx;
    let pk_x = (pk_sf / 144.0) * CHART_W;
    var pk_n = peak_tpm / y_max;
    if pk_n > 1.0 { pk_n = 1.0; }
    let pk_y = pad_top + (1.0 - pk_n) * plot_h;
    var pk_dot = kui_ui::PathBuilder { .. };
    pk_dot.add_circle(pk_x, pk_y, 3.5, 14);
    pk_dot.fill_into(chart_dl, if peak_tpm > LIMIT_TPM { p.red } else { p.blue });

    // Peak callout badge
    var peak_lbl: u8[..40] = [];
    peak_lbl.append(kui::tr(ui, "Peak ", "峰值 "));
    peak_lbl.append(format_k(peak_tpm));
    peak_lbl.append(" · ");
    peak_lbl.append(format_clock_hhmm(peak_min));

    var call_x = pk_x - 46.0;
    if call_x < 6.0 { call_x = 6.0; }
    if call_x > CHART_W - 118.0 { call_x = CHART_W - 118.0; }
    var call_y = pk_y - 24.0;
    if call_y < 2.0 { call_y = 2.0; }

    let peak_pill_bg = if health == LimitHealth.Over { p.red_soft } else if p.dark { p.logo_tile } else { card_bg };
    let peak_pill_fg = if health == LimitHealth.Over { p.red_ink } else { p.ink };
    let peak_pill_bdr = if health == LimitHealth.Over { p.red.opacity(0.32) } else { p.line_strong };

    let chart_row = kui_ui::div(ui)
        .w_full().h(CHART_H).mt(14.0).pr(16.0)
        .flex_row()
        .child(
            kui_ui::div(ui).w(WHO_COL_W).h(CHART_H).relative().flex_none()
                .child(kui_ui::div(ui).absolute().right(10.0).top(y_lim - 7.0).child(kui_ui::text_el(ui, format_k(LIMIT_TPM)).text_size(11.0).font_medium().text_color(if health == LimitHealth.Over { p.red_ink } else { p.muted })))
                .child(kui_ui::div(ui).absolute().right(10.0).top(y_buf - 6.0).child(kui_ui::text_el(ui, format_k(LIMIT_TPM * BUFFER_RATIO)).text_size(10.5).text_color(p.faint)))
                .child(kui_ui::div(ui).absolute().right(10.0).bottom(2.0).child(kui_ui::text_el(ui, "0").text_size(10.5).text_color(p.faint)))
        )
        .child(
            kui_ui::div(ui).w(CHART_W).h(CHART_H).relative().flex_none()
                .border_b_1().border_color(p.line_strong)
                .child(kui_ui::canvas_el(ui, CHART_W, CHART_H, chart_dl.vertices))
                .child(
                    kui_ui::div(ui).absolute().left(call_x).top(call_y).h(19.0).px_pad(6.0).rounded(5.0)
                        .bg(peak_pill_bg).border_1().border_color(peak_pill_bdr)
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, peak_lbl).text_size(10.5).font_medium().text_color(peak_pill_fg).whitespace_nowrap())
                )
        );

    // 24h axis ticks
    var axis_ticks = kui_ui::div(ui).w(CHART_W).h(26.0).flex_none().flex_row().items_center().justify_between();
    for stp in 0..8 {
        let hr = (START_HOUR + stp * 3) % 24;
        var h_s: u8[..8] = [];
        if hr < 10 { h_s.append("0"); }
        h_s.append(str(hr));
        h_s.append(":00");
        axis_ticks = axis_ticks.child(kui_ui::text_el(ui, h_s).text_size(11.0).text_color(p.faint).whitespace_nowrap());
    }
    let axis_row = kui_ui::div(ui).w_full().pr(16.0).flex_row()
        .child(kui_ui::div(ui).w(WHO_COL_W).flex_none())
        .child(axis_ticks);

    // Run lanes
    var lanes_col = kui_ui::div(ui).w_full().flex_col();
    for i in 0..7 {
        if !runs[i].active { continue; }
        let r = anim_runs[i];
        let real_start = runs[i].start_min;
        let r_col = run_color(r.color_idx, p);
        let is_sel = selected_idx == i;
        let lane_op: f32 = if selected_idx >= 0 && !is_sel { 0.56 } else { 1.0 };

        let off_min = smooth_offs[i];
        let span_min = visual_span(r);
        let left_x = (off_min / 1440.0) * CHART_W;
        var bar_w = (span_min / 1440.0) * CHART_W;
        if bar_w < 36.0 { bar_w = 36.0; }
        if left_x + bar_w > CHART_W { bar_w = CHART_W - left_x; }

        // Check overflow contribution
        var s0 = (off_min / 10.0) as i64;
        var s1 = ((off_min + span_min) / 10.0 + 0.99) as i64;
        if s0 < 0 { s0 = 0; }
        if s1 > 144 { s1 = 144; }
        var contributes_over = false;
        for si in s0..s1 + 1 {
            if samples[si] > LIMIT_TPM { contributes_over = true; break; }
        }

        let bar_bg = if contributes_over {
            kui::pro_mix_color(r_col.opacity(0.14), p.red.opacity(0.22), 0.55)
        } else {
            r_col.opacity(if is_sel { 0.22 } else { 0.12 })
        };
        let bar_border = if contributes_over { p.red.opacity(0.62) } else { r_col.opacity(if is_sel { 0.65 } else { 0.38 }) };
        let bar_fg = if contributes_over { p.red_ink } else { kui::pro_mix_color(r_col, p.ink, 0.28) };

        let clk_buf = format_clock_hhmm(real_start);
        let time_s: const u8[:] = if r.pinned_running {
            kui::tr(ui, "Running", "运行中")
        } else {
            clk_buf
        };

        let who_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "who"), i);
        let bar_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "bar"), i);

        let who_pill = kui_ui::div(ui)
            .id_u64(who_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .w_full().h(28.0).px_pad(8.0).rounded(6.0)
            .bg(if is_sel { p.hover } else { kgpui::transparent_black() })
            .hover_bg(p.hover)
            .cursor_pointer()
            .flex_row().items_center().gap(7.0)
            .child(kui::pro_agent_avatar(ui, r.avatar_seed, 18.0))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                    .child(kui_ui::text_el(ui, kui::tr(ui, r.name, r.name_zh)).text_size(12.5).text_color(if r.pinned_running { p.muted } else { p.ink }).truncate())
            )
            .child(kui_ui::text_el(ui, time_s).text_size(11.5).text_color(if is_sel { r_col } else { p.muted }).whitespace_nowrap().flex_none());

        var track_box = kui_ui::div(ui).w(CHART_W).h(LANE_H).relative().flex_none()
            .child(
                kui_ui::div(ui)
                    .id_u64(bar_eid)
                    .role(kgpui::Role.Button)
                    .tab_index(0)
                    .absolute().top(8.0).left(left_x).w(bar_w).h(18.0).px_pad(6.0)
                    .rounded(5.0).bg(bar_bg).border_1().border_color(bar_border)
                    .cursor_pointer()
                    .flex_row().items_center().justify_end()
                    .child(kui_ui::text_el(ui, format_k(r.peak_tpm)).text_size(10.5).font_medium().text_color(bar_fg).whitespace_nowrap())
            );

        if is_sel && !r.pinned_running {
            let left_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "nudge-l"), i);
            let right_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "nudge-r"), i);
            let rm_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "rm"), i);

            track_box = track_box.child(
                kui_ui::div(ui).absolute().right(0.0).top(6.0).flex_row().items_center().gap(3.0)
                    .child(
                        kui_ui::div(ui).id_u64(left_eid).role(kgpui::Role.Button).tab_index(0)
                            .h(20.0).px_pad(5.0).rounded(5.0).bg(card_bg).hover_bg(p.chip_hover).border_1().border_color(p.line_strong).cursor_pointer()
                            .flex_row().items_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronLeft, 11.0, p.ink))
                    )
                    .child(
                        kui_ui::div(ui).id_u64(right_eid).role(kgpui::Role.Button).tab_index(0)
                            .h(20.0).px_pad(5.0).rounded(5.0).bg(card_bg).hover_bg(p.chip_hover).border_1().border_color(p.line_strong).cursor_pointer()
                            .flex_row().items_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.ChevronRight, 11.0, p.ink))
                    )
                    .child(
                        kui_ui::div(ui).id_u64(rm_eid).role(kgpui::Role.Button).tab_index(0)
                            .w(20.0).h(20.0).rounded(5.0).bg(card_bg).hover_bg(p.red_soft).border_1().border_color(p.line_strong).cursor_pointer()
                            .flex_row().items_center().justify_center()
                            .child(kui::pro_icon(ui, kui::ProIcon.Close, 11.0, p.muted))
                    )
            );
        }

        let lane = kui_ui::div(ui)
            .w_full().h(LANE_H).pr(16.0).opacity(lane_op)
            .flex_row().items_center()
            .child(kui_ui::div(ui).w(WHO_COL_W).flex_none().pl(8.0).pr(2.0).child(who_pill))
            .child(track_box);
        lanes_col = lanes_col.child(lane);
    }

    // "+ Add run" row
    let can_add = active_count < 7;
    var add_row = kui_ui::div(ui).w_full().h(32.0).pl(12.0).flex_row().items_center();
    if can_add {
        add_row = add_row.child(
            kui_ui::div(ui)
                .id_u64(add_eid)
                .role(kgpui::Role.Button)
                .tab_index(0)
                .h(24.0).px_pad(6.0).rounded(5.0).hover_bg(p.chip_hover).cursor_pointer()
                .flex_row().items_center().gap(5.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Plus, 12.5, p.muted))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Add run", "添加任务")).text_size(12.5).text_color(p.muted).whitespace_nowrap())
        );
    }

    // Footer verdict sentence
    let peak_clock = format_clock_hhmm(peak_min);
    var verdict: u8[..160] = [];
    if health == LimitHealth.Over {
        if ui.chinese {
            verdict.append(peak_clock);
            verdict.append(" 重叠峰值达 ");
            verdict.append(format_k(peak_tpm));
            verdict.append(" / 分钟，超出 ");
            verdict.append(format_k(LIMIT_TPM));
            verdict.append(" 上限 — 请调整时间或点击“一键错峰”");
        } else {
            verdict.append("Overlapping runs exceed the ");
            verdict.append(format_k(LIMIT_TPM));
            verdict.append(" / min limit at ");
            verdict.append(peak_clock);
            verdict.append(" (");
            verdict.append(format_k(peak_tpm));
            verdict.append(" peak) — shift a bar or click Spread out");
        }
    } else if health == LimitHealth.Close {
        if ui.chinese {
            verdict.append(peak_clock);
            verdict.append(" 峰值达限额的 ");
            verdict.append(str(peak_pct));
            verdict.append("% — 未触发限流，但高于 80% 安全缓冲线");
        } else {
            verdict.append("Peak reaches ");
            verdict.append(str(peak_pct));
            verdict.append("% of the API limit at ");
            verdict.append(peak_clock);
            verdict.append(" — within ceiling, above 80% safety buffer");
        }
    } else {
        if ui.chinese {
            verdict.append("全天任务平稳处于 80% 缓冲线内 — 最高峰为 ");
            verdict.append(peak_clock);
            verdict.append(" 的 ");
            verdict.append(format_k(peak_tpm));
            verdict.append(" / 分钟");
        } else {
            verdict.append("All runs stay below the 80% buffer — daily peak is ");
            verdict.append(format_k(peak_tpm));
            verdict.append(" / min at ");
            verdict.append(peak_clock);
        }
    }

    let footer = kui_ui::div(ui)
        .w_full().px_pad(16.0).py_pad(11.0).mt(4.0)
        .border_t_1().border_color(p.line)
        .flex_row().items_center()
        .child(
            kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                .child(kui_ui::text_el(ui, verdict).text_size(12.0).text_color(if health == LimitHealth.Over { p.red_ink } else { p.muted }).truncate())
        );

    var card = kui_ui::div(ui)
        .w_full().max_w(CARD_MAX_W).rounded(12.0)
        .bg(card_bg).border_1().border_color(card_border)
        .overflow_hidden()
        .flex_col()
        .child(header)
        .child(chart_row)
        .child(axis_row)
        .child(lanes_col)
        .child(add_row)
        .child(footer);

    if has_toast {
        var tmsg: u8[..96] = [];
        if ui.chinese {
            tmsg.append("已错峰排布 — 峰值降至限额的 ");
            tmsg.append(str(toast_pct));
            tmsg.append("%");
        } else {
            tmsg.append("Spread runs — peak lowered to ");
            tmsg.append(str(toast_pct));
            tmsg.append("% of limit");
        }
        card = card.child(kui_ui::div(ui).px_pad(16.0).pb(12.0).child(kui::pro_toast_banner(ui, tmsg, p.green)));
    }

    kui_ui::div(ui)
        .w_full()
        .py_pad(12.0)
        .flex_row()
        .justify_center()
        .child(card)
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_rate_limit_planner(ui, "rate-limit-planner-demo")
}
