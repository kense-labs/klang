// ParallelAttempts — Best-of-N parallel agent attempts racer with live spring progress bars,
// judge scores, automatic winner crowning, and unified diff inspector.
// Source-level 1:1 port of KUI registry/src/components/parallel_attempts.rs.

namespace kui_parallel_attempts;

import std;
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

let PANEL_MAX_W: f32 = 756.0;
let ROW_H: f32 = 52.0;
let BAR_W: f32 = 176.0;
let BAR_H: f32 = 6.0;

let PARALLEL_MARK_SVG: const u8[:] = "<rect x=\"1.5\" y=\"2.5\" width=\"9\" height=\"2.4\" rx=\"1.2\" fill=\"currentColor\"></rect><rect x=\"1.5\" y=\"6.8\" width=\"12\" height=\"2.4\" rx=\"1.2\" fill=\"currentColor\" opacity=\"0.55\"></rect><rect x=\"1.5\" y=\"11.1\" width=\"6\" height=\"2.4\" rx=\"1.2\" fill=\"currentColor\" opacity=\"0.3\"></rect>";

enum AttemptStatus {
    Running,
    Done,
    Failed,
}

struct ParallelAttempt {
    id: const u8[:],
    name: const u8[:],
    approach: const u8[:],
    approach_zh: const u8[:],
    icon: const u8[:],
    status: AttemptStatus,
    progress: f32,
    score: i64,
    has_score: bool,
    note: const u8[:],
    note_zh: const u8[:],
    took_ms: i64,
    cost: f64,
    diff_file: const u8[:],
    diff_lines: const u8[:][..8],
}

fn default_attempts() -> ParallelAttempt[..4] {
    var list: ParallelAttempt[..4] = [];

    var d0: const u8[:][..8] = [];
    d0.push("  let key = IdempotencyKey::from_order(order.id);");
    d0.push("- gateway.charge(&order).await?;");
    d0.push("+ retry_with_jitter(3, Duration::from_millis(80), || {");
    d0.push("+     gateway.charge_idempotent(&order, &key)");
    d0.push("+ }).await?;");
    d0.push("  assert_eq!(ledger.settled_count(order.id), 1);");
    list.push(ParallelAttempt {
        id: "att-claude",
        name: "Claude Opus 4.6",
        approach: "Idempotency key + jittered webhook retry",
        approach_zh: "幂等键去重 + 带抖动 Webhook 重试",
        icon: "claude",
        status: AttemptStatus.Done,
        progress: 1.0,
        score: 96,
        has_score: true,
        note: "20/20 stress runs green · zero duplicate charges",
        note_zh: "20/20 压测全绿 · 零重复扣款",
        took_ms: 21000,
        cost: 0.26,
        diff_file: "tests/checkout_webhook.rs",
        diff_lines: d0,
    });

    var d1: const u8[:][..8] = [];
    d1.push("- tokio::time::sleep(Duration::from_millis(250)).await;");
    d1.push("+ tokio::time::pause();");
    d1.push("+ tokio::time::advance(Duration::from_secs(2)).await;");
    d1.push("+ mock_stripe.flush_pending_webhooks().await;");
    d1.push("  assert!(checkout.is_confirmed());");
    list.push(ParallelAttempt {
        id: "att-openai",
        name: "GPT-5",
        approach: "Deterministic mock clock for Stripe webhook",
        approach_zh: "注入确定性虚拟时钟模拟回调",
        icon: "openai",
        status: AttemptStatus.Done,
        progress: 1.0,
        score: 89,
        has_score: true,
        note: "20/20 unit runs green · skips live socket path",
        note_zh: "20/20 单测通过 · 绕过真实套接字路径",
        took_ms: 17000,
        cost: 0.19,
        diff_file: "tests/checkout_webhook.rs",
        diff_lines: d1,
    });

    var d2: const u8[:][..8] = [];
    d2.push("  checkout.submit_payment(&card).await?;");
    d2.push("+ outbox.wait_until_drained(Duration::from_secs(3)).await?;");
    d2.push("  assert_eq!(checkout.status(), OrderStatus::Paid);");
    list.push(ParallelAttempt {
        id: "att-gemini",
        name: "Gemini 2.5 Pro",
        approach: "Wait for outbox barrier before assertion",
        approach_zh: "断言前等待发件箱排空屏障",
        icon: "gemini",
        status: AttemptStatus.Done,
        progress: 1.0,
        score: 84,
        has_score: true,
        note: "19/20 runs green · +40ms tail latency in CI",
        note_zh: "19/20 通过 · CI 尾延迟增加 40ms",
        took_ms: 24000,
        cost: 0.16,
        diff_file: "tests/checkout_webhook.rs",
        diff_lines: d2,
    });

    var d3: const u8[:][..8] = [];
    d3.push("- let mut tx = pool.begin().await?;");
    d3.push("+ let _guard = CHECKOUT_MUTEX.lock().await;");
    d3.push("+ let mut tx = pool.begin().await?; // blocks re-entrant ack");
    list.push(ParallelAttempt {
        id: "att-deepseek",
        name: "DeepSeek R1",
        approach: "Serialize checkout handler behind process mutex",
        approach_zh: "使用进程级互斥锁串行化结账回调",
        icon: "deepseek",
        status: AttemptStatus.Failed,
        progress: 0.62,
        score: 0,
        has_score: false,
        note: "Deadlocked under concurrent webhook burst (test 13/20)",
        note_zh: "并发回调峰值下触发死锁（第 13/20 轮超时）",
        took_ms: 14000,
        cost: 0.09,
        diff_file: "src/checkout/handler.rs",
        diff_lines: d3,
    });

    list
}

fn race_duration_for(idx: i64) -> f32 {
    if idx == 0 { return 2.15; }
    if idx == 1 { return 1.75; }
    if idx == 2 { return 2.65; }
    1.45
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

fn fmt_usd2(val: f64) -> u8[..24] {
    var cents: i64 = (val * 100.0 + 0.5) as i64;
    if cents < 0 { cents = 0; }
    let d = cents / 100;
    let c = cents % 100;
    var out: u8[..24] = [];
    out.append("$");
    out.append(str(d));
    out.append(".");
    if c < 10 { out.append("0"); }
    out.append(str(c));
    out
}

fn fmt_took(ms: i64) -> u8[..20] {
    var out: u8[..20] = [];
    if ms < 1000 {
        out.append(str(ms));
        out.append("ms");
        return out;
    }
    let s = (ms + 500) / 1000;
    if s >= 60 {
        let m = s / 60;
        let rem = s % 60;
        out.append(str(m));
        out.append("m ");
        if rem < 10 { out.append("0"); }
        out.append(str(rem));
        out.append("s");
        return out;
    }
    out.append(str(s));
    out.append("s");
    out
}

fn render_progress_bar(
    ui: kui_ui::Ui&,
    prog: f32,
    track_c: kgpui::Hsla,
    fill_c: kgpui::Hsla,
    is_running: bool,
    sweep_phase: f32,
    dark: bool,
    rm: bool,
) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var bg_pb = kui_ui::PathBuilder { .. };
    bg_pb.add_rounded_rect(0.0, 0.0, BAR_W, BAR_H, 3.0, 3.0);
    bg_pb.fill_into(dl, track_c);

    let clamped = if prog < 0.0 { 0.0 } else if prog > 1.0 { 1.0 } else { prog };
    let fill_w = BAR_W * clamped;
    if fill_w > 1.0 {
        var fg_pb = kui_ui::PathBuilder { .. };
        fg_pb.add_rounded_rect(0.0, 0.0, fill_w, BAR_H, 3.0, 3.0);
        fg_pb.fill_into(dl, fill_c);

        if is_running && !rm && fill_w > 6.0 {
            let max_band = fill_w * 0.65;
            let band = if 38.0 < max_band { 38.0 } else { max_band };
            let bx = -band + sweep_phase * (fill_w + band);
            let cl_l = if bx > 0.0 { bx } else { 0.0 };
            let cl_r = if bx + band < fill_w { bx + band } else { fill_w };
            if cl_r > cl_l + 1.0 {
                let sheen_c = if dark { kui_ui::rgba(0xffffff40) } else { kui_ui::rgba(0xffffff8c) };
                var sh_pb = kui_ui::PathBuilder { .. };
                sh_pb.add_rounded_rect(cl_l, 0.0, cl_r - cl_l, BAR_H, 3.0, 3.0);
                sh_pb.fill_into(dl, sheen_c);
            }
        }
    }
    kui_ui::canvas_el(ui, BAR_W, BAR_H, dl.vertices).flex_none()
}

fn render_parallel_attempts(ui: kui_ui::Ui&, id_name: const u8[:]) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = kui::disabled_motion();
    let base_eid = kui_ui::eid_hash(id_name);
    let now_t = kui_ui::now_secs();

    let targets = default_attempts();
    let n_total = targets.len;

    // State layout:
    // st.int_val = picked_override (-1 = auto best, 0..3 = explicit pick)
    // st.scroll_x as i64 (stored in st.float_val as i64) = inspected_idx (-1 = follow picked)
    // st.bool_val = race_active
    // st.clock.start_secs = race_start_secs (f64)
    var picked_ov: i64 = -1;
    var inspected_ov: i64 = -1;
    var race_active = false;
    var race_start: f64 = 0.0;
    {
        let st .= ui.state_of(base_eid);
        if !st.initialized {
            st.initialized = true;
            st.int_val = -1;
            st.float_val = -1.0;
            st.bool_val = false;
            st.clock.start_secs = now_t;
        }
        picked_ov = st.int_val;
        inspected_ov = st.float_val as i64;
        race_active = st.bool_val;
        race_start = st.clock.start_secs;
    }

    // Handle Re-run button click
    let replay_eid = kui_ui::eid_child(base_eid, "replay-race");
    if ui.was_clicked(replay_eid) {
        race_active = !rm;
        race_start = now_t;
        picked_ov = -1;
    }

    // Compute live race states
    var eff_status: AttemptStatus[4] = [
        AttemptStatus.Done, AttemptStatus.Done, AttemptStatus.Done, AttemptStatus.Failed
    ];
    var eff_prog: f32[4] = [1.0, 1.0, 1.0, 0.62];
    var eff_cost: f64[4] = [0.26, 0.19, 0.16, 0.09];
    var eff_step_n: i64[4] = [20, 20, 20, 13];
    var any_running = false;
    var elapsed_race: f32 = 0.0;

    if race_active {
        elapsed_race = (now_t - race_start) as f32;
        if rm || elapsed_race >= 2.85 {
            race_active = false;
        } else {
            ui.request_animation_frame();
        }
    }

    for i in 0..4 {
        let t = targets[i];
        eff_status[i] = t.status;
        eff_prog[i] = t.progress;
        eff_cost[i] = t.cost;
        if race_active {
            let dur = race_duration_for(i);
            if elapsed_race < dur {
                var frac = elapsed_race / dur;
                if frac < 0.04 { frac = 0.04; }
                if frac > 0.98 { frac = 0.98; }
                let end_p = if t.status == AttemptStatus.Failed {
                    if t.progress > 0.45 { t.progress } else { 0.45 }
                } else {
                    1.0
                };
                var p_val = frac * end_p;
                if p_val < 0.05 { p_val = 0.05; }
                if p_val > 0.96 { p_val = 0.96; }
                eff_status[i] = AttemptStatus.Running;
                eff_prog[i] = p_val;
                var sn = (frac * 20.0 + 0.99) as i64;
                if sn < 1 { sn = 1; }
                if sn > 19 { sn = 19; }
                eff_step_n[i] = sn;
                var c_val = t.cost * frac;
                if c_val < 0.02 { c_val = 0.02; }
                eff_cost[i] = c_val;
                any_running = true;
            }
        }
    }

    // Handle row clicks
    for i in 0..4 {
        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "row"), i);
        if ui.was_clicked(row_eid) {
            inspected_ov = i;
            if eff_status[i] == AttemptStatus.Done {
                picked_ov = i;
            }
        }
    }

    {
        let st .= ui.state_of(base_eid);
        st.int_val = picked_ov;
        st.float_val = inspected_ov;
        st.bool_val = race_active;
        st.clock.start_secs = race_start;
    }

    // Best Done attempt
    var best_idx: i64 = -1;
    var best_score: i64 = -1;
    var done_count: i64 = 0;
    var total_cost: f64 = 0.0;
    for i in 0..4 {
        total_cost += eff_cost[i];
        if eff_status[i] == AttemptStatus.Done || eff_status[i] == AttemptStatus.Failed {
            done_count += 1;
        }
        if eff_status[i] == AttemptStatus.Done && targets[i].has_score {
            if targets[i].score > best_score {
                best_score = targets[i].score;
                best_idx = i;
            }
        }
    }

    var picked_idx: i64 = best_idx;
    if picked_ov >= 0 && picked_ov < 4 && eff_status[picked_ov] == AttemptStatus.Done {
        picked_idx = picked_ov;
    }
    var inspected_idx: i64 = 0;
    if inspected_ov >= 0 && inspected_ov < 4 {
        inspected_idx = inspected_ov;
    } else if picked_idx >= 0 {
        inspected_idx = picked_idx;
    }

    let panel_bg = if p.dark { kui_ui::rgb(0x1c1c1f) } else { p.panel };
    let panel_border = if p.dark { kui_ui::rgba(0xffffff1a) } else { kui_ui::rgba(0x00000010) };
    let track_c = if p.dark { kui_ui::rgba(0xffffff10) } else { kui_ui::rgba(0x0000000c) };
    let running_ink = if p.dark { kui_ui::rgb(0x8bcbfe) } else { p.accent_info };
    let mark_c = if p.dark { p.blue } else { p.accent_info };

    // Header bar
    var heading: u8[..48] = [];
    if ui.chinese {
        heading.append(str(n_total));
        heading.append(" 路择优");
    } else {
        heading.append("Best of ");
        heading.append(str(n_total));
    }

    var done_str: u8[..40] = [];
    if ui.chinese {
        done_str.append(str(done_count));
        done_str.append(" / ");
        done_str.append(str(n_total));
        done_str.append(" 已完成");
    } else {
        done_str.append(str(done_count));
        done_str.append(" of ");
        done_str.append(str(n_total));
        done_str.append(" done");
    }
    let cost_str = fmt_usd2(total_cost);

    let replay_btn = kui_ui::div(ui)
        .id_u64(replay_eid)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(26.0)
        .px_pad(8.0)
        .rounded(6.0)
        .hover_bg(p.hover)
        .cursor_pointer()
        .flex_none()
        .flex_row()
        .items_center()
        .gap(5.0)
        .child(kui::pro_icon(ui, kui::ProIcon.Refresh, 12.5, p.muted))
        .child(kui_ui::text_el(ui, kui::tr(ui, "Re-run", "重跑")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap());

    let header = kui_ui::div(ui)
        .w_full()
        .mb(8.0)
        .flex_row()
        .items_center()
        .gap(8.0)
        .child(kui::pro_svg(ui, PARALLEL_MARK_SVG, 16.0, 16.0, mark_c))
        .child(kui_ui::text_el(ui, heading).text_size(13.0).font_medium().text_color(p.strong).whitespace_nowrap().flex_none())
        .child(
            kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                .child(kui_ui::text_el(ui, kui::tr(ui, "Fix the flaky checkout test", "修复结账页偶发失败测试")).text_size(13.0).text_color(p.muted).truncate())
        )
        .child(
            kui_ui::div(ui).flex_none().flex_row().items_center().gap(10.0)
                .child(kui_ui::text_el(ui, done_str).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                .child(kui_ui::text_el(ui, cost_str).text_size(12.0).font_medium().text_color(p.muted).whitespace_nowrap())
                .child(replay_btn)
        );

    // Rows
    var rows_col = kui_ui::div(ui).w_full().flex_col().gap(6.0);
    for i in 0..4 {
        let att = targets[i];
        let st_i = eff_status[i];
        let is_best = i == best_idx;
        let is_picked = i == picked_idx;
        let is_inspected = i == inspected_idx;
        let is_running = st_i == AttemptStatus.Running;

        let smooth_prog = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "bar"), i), eff_prog[i], 0.24, rm);
        let quiet = picked_idx >= 0 && !is_picked && !is_inspected;
        let row_op = spring_val(ui, kui_ui::eid_index(kui_ui::eid_child(base_eid, "op"), i), if quiet { 0.66 } else { 1.0 }, 0.22, rm);

        let row_bg = if is_picked {
            kui::pro_mix_color(panel_bg, p.green, if p.dark { 0.08 } else { 0.045 })
        } else {
            panel_bg
        };
        let row_hover_bg = kui::pro_mix_color(row_bg, p.hover, 0.85);
        let row_border = if is_picked {
            p.green.opacity(if p.dark { 0.45 } else { 0.36 })
        } else if is_inspected {
            p.blue.opacity(0.45)
        } else {
            panel_border
        };

        let bar_fill = match st_i {
            Running => p.blue.opacity(if p.dark { 0.56 } else { 0.42 }),
            Done => if is_best { p.green.opacity(if p.dark { 0.62 } else { 0.50 }) } else { p.green.opacity(if p.dark { 0.38 } else { 0.32 }) },
            Failed => p.red.opacity(if p.dark { 0.48 } else { 0.40 }),
        };

        var step_buf: u8[..48] = [];
        if ui.chinese {
            step_buf.append("正在运行测试 ");
            step_buf.append(str(eff_step_n[i]));
            step_buf.append("/20");
        } else {
            step_buf.append("Running tests ");
            step_buf.append(str(eff_step_n[i]));
            step_buf.append("/20");
        }

        let sub_el = match st_i {
            Running => kui_ui::text_el(ui, step_buf).text_size(11.5).text_color(running_ink).truncate(),
            Done => kui_ui::text_el(ui, kui::tr(ui, att.note, att.note_zh)).text_size(11.5).text_color(p.text).truncate(),
            Failed => kui_ui::text_el(ui, kui::tr(ui, att.note, att.note_zh)).text_size(11.5).text_color(p.red_ink).truncate(),
        };

        let sweep_raw = ((now_t + i * 0.23) / 1.35) as f32;
        let sweep_phase = sweep_raw - (sweep_raw as i64);
        let bar_el = render_progress_bar(ui, smooth_prog, track_c, bar_fill, is_running, sweep_phase, p.dark, rm);

        // Score line
        var score_row = kui_ui::div(ui).flex_row().items_center().justify_end().gap(5.0);
        if st_i == AttemptStatus.Done {
            if is_best {
                score_row = score_row.child(
                    kui_ui::div(ui).h(17.0).px_pad(6.0).rounded(5.0).bg(p.green_soft)
                        .border_1().border_color(p.green.opacity(0.28)).flex_none()
                        .flex_row().items_center()
                        .child(kui_ui::text_el(ui, kui::tr(ui, "Best", "最佳")).text_size(10.5).font_semibold().text_color(p.green_ink).whitespace_nowrap())
                );
            }
            score_row = score_row.child(kui_ui::text_el(ui, str(att.score)).text_size(12.5).font_semibold().text_color(p.ink).whitespace_nowrap());
        } else if st_i == AttemptStatus.Running {
            var pct_s: u8[..12] = [];
            pct_s.append(str((smooth_prog * 100.0 + 0.5) as i64));
            pct_s.append("%");
            score_row = score_row.child(kui_ui::text_el(ui, pct_s).text_size(12.5).text_color(p.muted).whitespace_nowrap());
        } else {
            score_row = score_row.child(kui_ui::text_el(ui, kui::tr(ui, "Failed", "失败")).text_size(12.0).font_medium().text_color(p.red_ink).whitespace_nowrap());
        }

        // Bottom right meta / Using indicator
        var meta_buf: u8[..32] = [];
        if !is_running {
            meta_buf.append(fmt_took(att.took_ms));
            meta_buf.append(" · ");
        }
        meta_buf.append(fmt_usd2(eff_cost[i]));

        let bottom_right = if is_picked {
            kui_ui::div(ui).flex_row().items_center().justify_end().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 12.0, p.green))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Using", "已采用")).text_size(11.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
        } else {
            kui_ui::div(ui).flex_row().items_center().justify_end()
                .child(kui_ui::text_el(ui, meta_buf).text_size(11.5).text_color(p.muted).whitespace_nowrap())
        };

        let row_eid = kui_ui::eid_index(kui_ui::eid_child(base_eid, "row"), i);
        let row_el = kui_ui::div(ui)
            .id_u64(row_eid)
            .role(kgpui::Role.Button)
            .tab_index(0)
            .w_full()
            .min_h(ROW_H)
            .pl(11.0).pr(14.0).py_pad(7.0)
            .rounded(10.0)
            .bg(row_bg)
            .hover_bg(row_hover_bg)
            .border_1()
            .border_color(row_border)
            .opacity(row_op)
            .cursor_pointer()
            .flex_row()
            .items_center()
            .gap(12.0)
            .child(kui::pro_agent_avatar(ui, att.icon, 26.0))
            .child(
                kui_ui::div(ui).flex_1().min_w_0().flex_col().gap(2.0)
                    .child(
                        kui_ui::div(ui).w_full().min_w_0().flex_row().items_center().gap(6.0)
                            .child(kui_ui::text_el(ui, att.name).text_size(12.5).font_medium().text_color(p.ink).whitespace_nowrap().flex_none())
                            .child(kui_ui::text_el(ui, "·").text_size(12.0).text_color(p.faint).flex_none())
                            .child(
                                kui_ui::div(ui).flex_1().min_w_0().overflow_hidden()
                                    .child(kui_ui::text_el(ui, kui::tr(ui, att.approach, att.approach_zh)).text_size(12.5).text_color(p.muted).truncate())
                            )
                    )
                    .child(kui_ui::div(ui).w_full().min_w_0().overflow_hidden().child(sub_el))
            )
            .child(bar_el)
            .child(
                kui_ui::div(ui).w(96.0).flex_none().flex_col().items_end().gap(2.0)
                    .child(score_row)
                    .child(bottom_right)
            );
        rows_col = rows_col.child(row_el);
    }

    // Unified diff inspector for the inspected attempt
    let insp = targets[inspected_idx];
    let is_winner = inspected_idx == picked_idx;
    var adds: i64 = 0;
    var dels: i64 = 0;
    for li in 0..insp.diff_lines.len {
        let ln = insp.diff_lines[li];
        if ln.len > 0 && ln[0] == '+' { adds += 1; }
        if ln.len > 0 && ln[0] == '-' { dels += 1; }
    }
    var adds_s: u8[..12] = [];
    adds_s.append("+");
    adds_s.append(str(adds));
    var dels_s: u8[..12] = [];
    dels_s.append("-");
    dels_s.append(str(dels));

    var code_col = kui_ui::div(ui).w_full().px_pad(10.0).py_pad(6.0).flex_col().gap(2.0);
    let max_lines = if insp.diff_lines.len > 4 { 4 } else { insp.diff_lines.len };
    for li in 0..max_lines {
        let ln = insp.diff_lines[li];
        let is_add = ln.len > 0 && ln[0] == '+';
        let is_del = ln.len > 0 && ln[0] == '-';
        let lbg = if is_add { p.green_soft.opacity(0.65) } else if is_del { p.red_soft.opacity(0.65) } else { kgpui::transparent_black() };
        let lfg = if is_add { p.green_ink } else if is_del { p.red_ink } else { p.text };
        code_col = code_col.child(
            kui_ui::div(ui).w_full().px_pad(6.0).py_pad(2.0).rounded(3.5).bg(lbg).overflow_hidden()
                .child(kui_ui::text_el(ui, ln).text_size(11.0).text_color(lfg).truncate())
        );
    }

    var diff_right = kui_ui::div(ui).flex_none().flex_row().items_center().gap(7.0)
        .child(kui_ui::text_el(ui, adds_s).text_size(11.0).font_medium().text_color(p.green_ink).whitespace_nowrap())
        .child(kui_ui::text_el(ui, dels_s).text_size(11.0).font_medium().text_color(p.red_ink).whitespace_nowrap());
    if is_winner {
        diff_right = diff_right.child(
            kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(4.0).bg(p.green_soft).flex_none()
                .flex_row().items_center().gap(4.0)
                .child(kui::pro_icon(ui, kui::ProIcon.Check, 11.0, p.green))
                .child(kui_ui::text_el(ui, kui::tr(ui, "Active patch", "当前采用补丁")).text_size(10.5).font_medium().text_color(p.green_ink).whitespace_nowrap())
        );
    }

    var author_s: u8[..40] = [];
    author_s.append("— ");
    author_s.append(insp.name);

    let inspector = kui_ui::div(ui)
        .w_full()
        .mt(8.0)
        .rounded(10.0)
        .bg(panel_bg)
        .border_1()
        .border_color(panel_border)
        .overflow_hidden()
        .flex_col()
        .child(
            kui_ui::div(ui).w_full().px_pad(11.0).py_pad(6.0).bg(p.subtle)
                .border_b_1().border_color(p.line)
                .flex_row().items_center().justify_between().gap(8.0)
                .child(
                    kui_ui::div(ui).flex_1().min_w_0().flex_row().items_center().gap(7.0)
                        .child(kui::pro_icon(ui, kui::ProIcon.Code, 12.5, p.muted))
                        .child(kui_ui::text_el(ui, insp.diff_file).text_size(11.5).font_medium().text_color(p.ink).whitespace_nowrap())
                        .child(kui_ui::div(ui).flex_1().min_w_0().overflow_hidden().child(kui_ui::text_el(ui, author_s).text_size(11.5).text_color(p.muted).truncate()))
                )
                .child(diff_right)
        )
        .child(code_col);

    kui_ui::div(ui)
        .w_full()
        .flex_row()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .w_full()
                .max_w(PANEL_MAX_W)
                .flex_col()
                .child(header)
                .child(rows_col)
                .child(inspector)
        )
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    render_parallel_attempts(ui, "parallel-attempts-demo")
}
