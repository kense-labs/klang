// Comprehensive parity tests for KUI `agent-queue` (AgentQueue):
//   1. Direct port of Rust `concurrency_rate_limit_promote_and_cancel_work` + default 6-job dataset (`j6 attempt=1`)
//   2. Live `step_simulation()` engine: kind-specific progress deltas, completions, tick-11 transient retries (`attempt=2`),
//      tick-14 automatic rate limit, live countdown, faster rate-limit spawning, and rolling 48-sample depth history
//   3. Uncapped `enqueue_job` / `+ Urgent` + `sort_queued_jobs()`, `promote_job` moving to front, `cancel_job` NOT
//      incrementing `failed_total`, and smooth `pro_fold` inspector (click + `Escape`)
//   4. Lane filter dimming (`0.46` inactive columns), `pro_pill_indicator`, DONE bin toggle, and keyboard Tab arrows
//   5. Proportional `w_pct(prog)` worker progress bars, vertical Gouraud gradient depth chart (`0.24 -> 0.0`),
//      animated `agent_avatar(..., !paused)` for custom workers, and ARIA/focus/keyboard accessibility
//   6. `loading` skeleton (shimmer + RAF gating), `empty` state (`"Seed live workload"` CTA, EN/ZH), and `reduced_motion`
//   7. Responsive Desktop `1280x720` (760px centered 3-column + `shadow_sm`) & Mobile `390x844` (zero 560px overflow!)
//   8. `demo()` session isolation across `preview_slot` (`previews[16]` + `kui_ui::begin_demo`)

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_queue;

fn queue_frame(
    aq: kui_agent_queue::AgentQueue&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = aq.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_queue::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn click_bounds(ui: kui_ui::Ui&, b: kui_ui::Bounds) {
    click_at(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn find_node_by_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx as i32; }
        idx += 1;
    }
    -1
}

fn find_job_prog_bar_bounds(ui: const kui_ui::Ui&, chip_eid: u64) -> kui_ui::Bounds {
    let chip_idx = find_node_by_eid(ui, chip_eid);
    if chip_idx < 0 { return kui_ui::Bounds {}; }
    let inner_dy = ui.nodes[chip_idx].first_child;
    if inner_dy < 0 { return kui_ui::Bounds {}; }
    let inner_box = ui.nodes[inner_dy].first_child;
    if inner_box < 0 { return kui_ui::Bounds {}; }
    let bar_idx = ui.nodes[inner_box].first_child;
    if bar_idx < 0 { return kui_ui::Bounds {}; }
    ui.nodes[bar_idx].layout_bounds
}

fn node_aria(ui: const kui_ui::Ui&, idx: i32) -> const u8[:] {
    if idx < 0 || idx >= ui.nodes.len { return ""; }
    let n = ui.nodes[idx];
    if n.aria_len <= 0 { return ""; }
    ui.node_str(n.aria_offset, n.aria_len)
}

fn count_status(jobs: const kui_agent_queue::QueueJob[:], want: kui_agent_queue::QueueJobStatus) -> i64 {
    var cnt: i64 = 0;
    var idx: i64 = 0;
    while idx < jobs.len {
        if jobs[idx].status == want { cnt += 1; }
        idx += 1;
    }
    cnt
}

fn first_queued_idx(jobs: const kui_agent_queue::QueueJob[:]) -> i64 {
    var idx: i64 = 0;
    while idx < jobs.len {
        if jobs[idx].status == kui_agent_queue::QueueJobStatus.Queued { return idx; }
        idx += 1;
    }
    -1
}

// 1. Direct port of Rust `concurrency_rate_limit_promote_and_cancel_work` + default 6-job dataset check
fn test_concurrency_rate_limit_promote_and_cancel_work() {
    var aq = kui_agent_queue::new("test-queue").with_live_flow(false);

    // Exact Rust default_jobs: 6 jobs, j6 is Queued with attempt=1 and NO error
    assert(aq.jobs().len == 6);
    assert(aq.jobs()[5].id == "j6");
    assert(aq.jobs()[5].attempt == 1);
    assert(!aq.jobs()[5].has_error);
    assert(aq.concurrency() == 4);
    assert(!aq.is_rate_limited());
    assert(!aq.is_paused());
    let done0, fail0 = aq.totals();
    assert(done0 == 131 && fail0 == 3);

    // Scaling down concurrency returns excess running jobs cleanly to Queued
    aq.set_concurrency(2);
    assert(aq.concurrency() == 2);
    assert(count_status(aq.jobs(), kui_agent_queue::QueueJobStatus.Running) == 2);
    assert(count_status(aq.jobs(), kui_agent_queue::QueueJobStatus.Queued) == 4);

    // Promoting a queued job moves it to High priority at index 0 (first Queued job)
    assert(aq.promote_job("j6"));
    let first_q = first_queued_idx(aq.jobs());
    assert(first_q == 0);
    assert(aq.jobs()[first_q].id == "j6");
    assert(aq.jobs()[first_q].priority == kui_agent_queue::QueuePriority.High);

    // Promoting a running job returns false
    assert(!aq.promote_job("j1"));

    // Rate limit pauses workers and builds backlog on step_simulation
    aq.toggle_rate_limit();
    assert(aq.is_rate_limited());
    let before_q = count_status(aq.jobs(), kui_agent_queue::QueueJobStatus.Queued);
    aq.step_simulation();
    let after_q = count_status(aq.jobs(), kui_agent_queue::QueueJobStatus.Queued);
    assert(after_q > before_q);

    // Cancelling removes the job and MUST NOT increment `failed_total`
    aq.enqueue_job(kui_agent_queue::job_new("custom-j", "Custom job", kui_agent_queue::QueueJobKind.Tool));
    let done_before, fail_before = aq.totals();
    assert(aq.cancel_job("custom-j"));
    let done_after, fail_after = aq.totals();
    assert(done_after == done_before);
    assert(fail_after == fail_before);
    assert(!aq.cancel_job("custom-j"));

    // Verify typed event payloads were emitted
    let evs = aq.events();
    var saw_conc = false;
    var saw_prom = false;
    var saw_rl = false;
    var saw_enq = false;
    var saw_canc = false;
    var ei: i64 = 0;
    while ei < evs.len {
        let m_conc = match evs[ei] { ConcurrencyChanged c => c.concurrency == 2, _ => false };
        let m_prom = match evs[ei] { JobPromoted p => p.job_id == "j6", _ => false };
        let m_rl = match evs[ei] { RateLimitToggled r => r.limited, _ => false };
        let m_enq = match evs[ei] { JobEnqueued j => j.job.id == "custom-j", _ => false };
        let m_canc = match evs[ei] { JobCancelled c => c.job_id == "custom-j", _ => false };
        if m_conc { saw_conc = true; }
        if m_prom { saw_prom = true; }
        if m_rl { saw_rl = true; }
        if m_enq { saw_enq = true; }
        if m_canc { saw_canc = true; }
        ei += 1;
    }
    assert(saw_conc && saw_prom && saw_rl && saw_enq && saw_canc);
}

// 2. Live `step_simulation()` engine: completions, tick-11 retries, tick-14 auto-rate-limit, countdown, 48-sample rolling depth
fn test_step_simulation_engine_and_depth_history() {
    var aq = kui_agent_queue::new("sim-queue").with_live_flow(false);
    assert(aq.depth_history_slice().len == 26);

    // Tick 1: j1 (Tool, 0.78 + 0.26 >= 1.0) completes -> done_total becomes 132, j5 gets assigned to w1 at progress 0.08
    aq.step_simulation();
    let done1, fail1 = aq.totals();
    assert(done1 == 132 && fail1 == 3);
    assert(aq.depth_history_slice().len == 27);
    assert(aq.throughput_per_min > 0);

    // Run through tick 11 (transient retry) and tick 14 (automatic 7-tick rate-limit spike -> 6 left after tick 14)
    var saw_retry_attempt2 = false;
    var t: i64 = 2;
    while t <= 14 {
        aq.step_simulation();
        var ji: i64 = 0;
        while ji < aq.jobs().len {
            if aq.jobs()[ji].attempt == 2 && aq.jobs()[ji].has_error {
                saw_retry_attempt2 = true;
            }
            ji += 1;
        }
        t += 1;
    }
    assert(saw_retry_attempt2);
    assert(aq.is_rate_limited());
    assert(aq.rate_limit_ticks_left == 6);
    assert(aq.throughput_per_min == 0);
    assert(aq.depth_history_slice()[aq.depth_history_slice().len - 1].limited);

    // Count down the remaining 6 rate-limit ticks -> rate limit clears automatically!
    var c: i64 = 0;
    while c < 6 {
        aq.step_simulation();
        c += 1;
    }
    assert(!aq.is_rate_limited());
    assert(aq.rate_limit_ticks_left == 0);

    // Run 35 more ticks -> depth_history caps cleanly at 48 samples (rolling FIFO window)
    var m: i64 = 0;
    while m < 35 {
        aq.step_simulation();
        m += 1;
    }
    assert(aq.depth_history_slice().len == 48);
    let done_end, _ = aq.totals();
    assert(done_end > 140);
}

// 3. Uncapped `+ Urgent`, `sort_queued_jobs()`, UI `promote_job`, `cancel_job` (no failed_total bump), & `pro_fold` inspector
fn test_urgent_uncapped_promote_cancel_and_fold_inspector() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var aq = kui_agent_queue::new("act-queue").with_live_flow(false);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.05);
    queue_frame(aq, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("act-queue");

    // Click `+ Urgent` 5 times (verifies NO old 2-job cap + High jobs sorted ahead of Normal queued jobs!)
    let urg_b = ui.bounds_of(kui_agent_queue::enqueue_high_btn_eid(base));
    assert(urg_b.size.width > 30.0 && urg_b.size.height >= 19.0);
    var u: i64 = 0;
    while u < 5 {
        click_bounds(ui, urg_b);
        queue_frame(aq, ui, dl, 1280.0, 720.0);
        u += 1;
    }
    // 4 running + 2 original queued + 5 urgent = 11 jobs (7 queued -> "+3 more waiting" pill)
    assert(aq.jobs().len == 11);
    assert(count_status(aq.jobs(), kui_agent_queue::QueueJobStatus.Queued) == 7);
    let fq = first_queued_idx(aq.jobs());
    assert(aq.jobs()[fq].priority == kui_agent_queue::QueuePriority.High);
    assert(aq.jobs()[fq].id == "urgent-503");
    assert(kui_ui::drawlist_has_text(dl, "+3 more waiting"));

    // Select a fresh queue with only j5 & j6 queued so j6 is visible and Normal priority
    var aq2 = kui_agent_queue::new("insp-queue").with_live_flow(false);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.05);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    let base2 = kui_ui::eid_hash("insp-queue");

    // Click j6 chip -> opens `pro_fold` inspector on same frame!
    let j6_b = ui.bounds_of(kui_agent_queue::job_chip_eid(base2, "j6"));
    assert(j6_b.size.width > 100.0);
    click_bounds(ui, j6_b);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    let sel_s, has_sel = aq2.selected_job_id();
    assert(has_sel && sel_s == "j6");
    assert(find_node_by_eid(ui, kui_agent_queue::promote_job_btn_eid(base2)) >= 0);
    assert(find_node_by_eid(ui, kui_agent_queue::cancel_job_btn_eid(base2)) >= 0);
    assert(ui.needs_redraw); // pro_fold opening spring active!

    // Advance clock to settle inspector open and verify rendered text + height
    kui_ui::advance_test_clock(0.35);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Move to front"));
    assert(kui_ui::drawlist_has_text(dl, "Cancel job"));
    let fold_open_b = ui.bounds_of(kui_agent_queue::inspector_fold_eid(base2));
    assert(fold_open_b.size.height > 40.0);

    // Click `Move to front` -> j6 moves to index 0 with High priority & Move to front button disappears on same frame!
    let prom_b = ui.bounds_of(kui_agent_queue::promote_job_btn_eid(base2));
    click_bounds(ui, prom_b);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    assert(aq2.jobs()[0].id == "j6");
    assert(aq2.jobs()[0].priority == kui_agent_queue::QueuePriority.High);
    assert(find_node_by_eid(ui, kui_agent_queue::promote_job_btn_eid(base2)) < 0);

    // Click `Cancel job` -> removes j6, failed_total remains 3 (NOT incremented!), inspector closes smoothly!
    let canc_b = ui.bounds_of(kui_agent_queue::cancel_job_btn_eid(base2));
    click_bounds(ui, canc_b);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    let _, fail_after_cancel = aq2.totals();
    assert(fail_after_cancel == 3);
    assert(aq2.jobs().len == 5);
    let _, still_sel = aq2.selected_job_id();
    assert(!still_sel);

    // Settle closing fold -> inspector collapses completely
    kui_ui::advance_test_clock(0.50);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_queue::inspector_fold_eid(base2)) < 0);

    // Select j1 and press `Escape` -> closes inspector!
    let j1_b = ui.bounds_of(kui_agent_queue::job_chip_eid(base2, "j1"));
    click_bounds(ui, j1_b);
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    let sel_j1, has_j1 = aq2.selected_job_id();
    assert(has_j1 && sel_j1 == "j1");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Escape");
    queue_frame(aq2, ui, dl, 1280.0, 720.0);
    let _, has_after_esc = aq2.selected_job_id();
    assert(!has_after_esc);
}

// 4. Lane filter dimming (`0.46`), DONE bin toggle, and keyboard ArrowRight/ArrowLeft on lane tabs
fn test_lane_filter_dimming_and_keyboard_tabs() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var aq = kui_agent_queue::new("lane-queue").with_live_flow(false);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.05);
    queue_frame(aq, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("lane-queue");
    let q_idx0 = find_node_by_eid(ui, kui_agent_queue::queue_col_eid(base));
    let w_idx0 = find_node_by_eid(ui, kui_agent_queue::workers_col_eid(base));
    let b_idx0 = find_node_by_eid(ui, kui_agent_queue::bins_col_eid(base));
    assert(abs(ui.nodes[q_idx0].style.opacity - 1.0) < 0.01);
    assert(abs(ui.nodes[w_idx0].style.opacity - 1.0) < 0.01);
    assert(abs(ui.nodes[b_idx0].style.opacity - 1.0) < 0.01);

    // Click "Running" tab -> QUEUE and BINS dim smoothly to 0.46, WORKERS stays 1.0
    let run_tab_b = ui.bounds_of(kui_agent_queue::lane_tab_eid(base, "running"));
    click_bounds(ui, run_tab_b);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    assert(aq.lane_filter_str() == "running");
    assert(ui.needs_redraw); // opacity springs + pill indicator animating!

    kui_ui::advance_test_clock(0.50);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    let q_idx1 = find_node_by_eid(ui, kui_agent_queue::queue_col_eid(base));
    let w_idx1 = find_node_by_eid(ui, kui_agent_queue::workers_col_eid(base));
    let b_idx1 = find_node_by_eid(ui, kui_agent_queue::bins_col_eid(base));
    assert(abs(ui.nodes[q_idx1].style.opacity - 0.46) < 0.02);
    assert(abs(ui.nodes[w_idx1].style.opacity - 1.0) < 0.02);
    assert(abs(ui.nodes[b_idx1].style.opacity - 0.46) < 0.02);

    // Click DONE bin -> switches lane filter to "done": QUEUE & WORKERS dim to 0.46, BINS lights to 1.0
    let done_bin_b = ui.bounds_of(kui_agent_queue::bin_done_card_eid(base));
    click_bounds(ui, done_bin_b);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    assert(aq.lane_filter_str() == "done");
    kui_ui::advance_test_clock(0.50);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    let q_idx2 = find_node_by_eid(ui, kui_agent_queue::queue_col_eid(base));
    let w_idx2 = find_node_by_eid(ui, kui_agent_queue::workers_col_eid(base));
    let b_idx2 = find_node_by_eid(ui, kui_agent_queue::bins_col_eid(base));
    assert(abs(ui.nodes[q_idx2].style.opacity - 0.46) < 0.02);
    assert(abs(ui.nodes[w_idx2].style.opacity - 0.46) < 0.02);
    assert(abs(ui.nodes[b_idx2].style.opacity - 1.0) < 0.02);

    // Click DONE bin again -> returns to "all"
    click_bounds(ui, done_bin_b);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    assert(aq.lane_filter_str() == "all");

    // Keyboard ArrowRight from focused "all" tab -> selects "needs" and filters out Normal queued jobs!
    ui.set_focus(kui_agent_queue::lane_tab_eid(base, "all"), true);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "ArrowRight");
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    assert(aq.lane_filter_str() == "needs");
    assert(ui.is_focused(kui_agent_queue::lane_tab_eid(base, "needs")));
    assert(kui_ui::drawlist_has_text(dl, "No jobs waiting"));
}

// 5. Proportional `w_pct(prog)` bars, vertical gradient depth chart, custom worker `agent_avatar`, & ARIA roles
fn test_progress_pct_gradient_avatar_and_aria() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var aq = kui_agent_queue::new("viz-queue").with_live_flow(false);
    queue_frame(aq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.05);
    queue_frame(aq, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("viz-queue");

    // Verify `w_pct(prog)` on running worker chip j1 (progress = 0.78)
    let j1_chip_eid = kui_agent_queue::job_chip_eid(base, "j1");
    let j1_chip_b = ui.bounds_of(j1_chip_eid);
    let j1_prog_b = find_job_prog_bar_bounds(ui, j1_chip_eid);
    assert(j1_chip_b.size.width > 120.0);
    let ratio = j1_prog_b.size.width / (j1_chip_b.size.width - 2.0);
    assert(abs(ratio - 0.78) < 0.04);

    // Verify vertical Gouraud gradient in depth chart vertices: both a == 0.0 bottom vertices and 0.20..0.25 top peak vertices
    var saw_zero_a = false;
    var saw_peak_grad_a = false;
    var vi: i64 = 0;
    while vi < dl.vertices.len {
        let a_val = dl.vertices[vi].a;
        if a_val <= 0.001 { saw_zero_a = true; }
        if a_val >= 0.20 && a_val <= 0.26 { saw_peak_grad_a = true; }
        vi += 1;
    }
    assert(saw_zero_a && saw_peak_grad_a);

    // Verify ARIA roles & labels
    let root_idx = find_node_by_eid(ui, base);
    let step_idx = find_node_by_eid(ui, kui_agent_queue::workers_stepper_eid(base));
    let tabs_idx = find_node_by_eid(ui, kui_agent_queue::lane_tabs_eid(base));
    let tab0_idx = find_node_by_eid(ui, kui_agent_queue::lane_tab_eid(base, "all"));
    let rl_idx = find_node_by_eid(ui, kui_agent_queue::rate_limit_btn_eid(base));
    let plot_idx = find_node_by_eid(ui, kui_agent_queue::depth_plot_eid(base));
    assert(root_idx >= 0 && ui.nodes[root_idx].style.role == kgpui::Role.Group);
    assert(step_idx >= 0 && ui.nodes[step_idx].style.role == kgpui::Role.Group);
    assert(tabs_idx >= 0 && ui.nodes[tabs_idx].style.role == kgpui::Role.TabList);
    assert(tab0_idx >= 0 && ui.nodes[tab0_idx].style.role == kgpui::Role.Tab);
    assert(rl_idx >= 0 && ui.nodes[rl_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[rl_idx].style.tab_index == 0 && ui.nodes[rl_idx].style.has_focus_ring);
    assert(plot_idx >= 0 && ui.nodes[plot_idx].style.role == kgpui::Role.Image);
    assert(node_aria(ui, plot_idx).len > 10);

    // Custom worker WITHOUT provider uses animated `agent_avatar(..., !paused)`
    var custom_workers: kui_agent_queue::QueueWorker[..8] = [];
    custom_workers.push(kui_agent_queue::worker_new("custom-bot", "Custom Worker"));
    var custom_aq = kui_agent_queue::new("avatar-queue")
        .with_workers(custom_workers)
        .with_live_flow(false);
    // Frame 1 + settle frame
    queue_frame(custom_aq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.40);
    queue_frame(custom_aq, ui, dl, 1280.0, 720.0);
    assert(ui.needs_redraw); // animated `agent_avatar` active while !paused!

    // Pausing stops `agent_avatar` animation and yields zero idle RAF once settled
    custom_aq.set_paused(true);
    queue_frame(custom_aq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.60);
    queue_frame(custom_aq, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);
}

// 6. `loading` skeleton, `empty` state + `"Seed live workload"` CTA (EN/ZH), and `reduced_motion`
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    // Loading state: renders 3 skeleton bars & requests RAF when motion enabled
    var load_aq = kui_agent_queue::new("load-queue").with_loading(true);
    queue_frame(load_aq, ui, dl, 1280.0, 720.0);
    let lbase = kui_ui::eid_hash("load-queue");
    let lbody_b = ui.bounds_of(kui_agent_queue::loading_body_eid(lbase));
    assert(lbody_b.size.height > 300.0);
    assert(ui.needs_redraw);

    // Reduced motion halts loading shimmer RAF
    ui.reduced_motion = true;
    queue_frame(load_aq, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);

    // Empty state in EN & ZH + clicking `"Seed live workload"` seeds default jobs & exits empty state!
    ui.reduced_motion = false;
    var empty_jobs: kui_agent_queue::QueueJob[..64] = [];
    var emp_aq = kui_agent_queue::new("empty-queue").with_jobs(empty_jobs).with_empty(true);
    queue_frame(emp_aq, ui, dl, 1280.0, 720.0);
    let ebase = kui_ui::eid_hash("empty-queue");
    assert(find_node_by_eid(ui, kui_agent_queue::empty_body_eid(ebase)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "Queue is idle"));
    assert(kui_ui::drawlist_has_text(dl, "Seed live workload"));

    ui.chinese = true;
    queue_frame(emp_aq, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "任务队列为空"));
    assert(kui_ui::drawlist_has_text(dl, "载入实时任务流"));
    ui.chinese = false;

    let seed_b = ui.bounds_of(kui_agent_queue::seed_queue_btn_eid(ebase));
    click_bounds(ui, seed_b);
    queue_frame(emp_aq, ui, dl, 1280.0, 720.0);
    assert(!emp_aq.empty);
    assert(emp_aq.jobs().len == 6);
    assert(kui_ui::drawlist_has_text(dl, "Embed 240 docs · 4/5"));

    // Reduced motion halts `live_flow` simulation ticks & RAF, and snaps lane filter opacity immediately!
    ui.reduced_motion = true;
    var rm_aq = kui_agent_queue::new("rm-queue").with_live_flow(true);
    queue_frame(rm_aq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(3.0);
    queue_frame(rm_aq, ui, dl, 1280.0, 720.0);
    assert(rm_aq.applied_ticks == 0);
    assert(!ui.needs_redraw);

    rm_aq.set_lane_filter("done");
    queue_frame(rm_aq, ui, dl, 1280.0, 720.0);
    let rm_base = kui_ui::eid_hash("rm-queue");
    let rm_q_idx = find_node_by_eid(ui, kui_agent_queue::queue_col_eid(rm_base));
    assert(abs(ui.nodes[rm_q_idx].style.opacity - 0.46) < 0.01);
    assert(!ui.needs_redraw);
}

// 7. Responsive Desktop `1280x720` & Mobile `390x844` layout (NO 560px overflow!)
fn test_desktop_1280_and_mobile_390_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280x720 light mode: centered 760px card, 3-column horizontal flow, shadow_sm present
    var aq_desk = kui_agent_queue::new("desk-queue").with_live_flow(false);
    queue_frame(aq_desk, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.05);
    queue_frame(aq_desk, ui, dl, 1280.0, 720.0);
    let dbase = kui_ui::eid_hash("desk-queue");
    let dcard_b = ui.bounds_of(kui_agent_queue::card_eid(dbase));
    let dq_b = ui.bounds_of(kui_agent_queue::queue_col_eid(dbase));
    let dw_b = ui.bounds_of(kui_agent_queue::workers_col_eid(dbase));
    let db_b = ui.bounds_of(kui_agent_queue::bins_col_eid(dbase));
    assert(abs(dcard_b.size.width - 760.0) < 1.0);
    assert(abs(dcard_b.origin.x - 260.0) < 1.0);
    assert(abs(dq_b.size.width - 214.0) < 1.0);
    assert(abs(db_b.size.width - 108.0) < 1.0);
    assert(dq_b.origin.x + dq_b.size.width <= dw_b.origin.x + 0.5);
    assert(dw_b.origin.x + dw_b.size.width <= db_b.origin.x + 0.5);
    assert(dl.shadows.len > 0);
    assert(!ui.needs_redraw);

    // Mobile 390x844 dark mode: card <= 390px (no 560px overflow!), columns stack cleanly without overlap!
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui);
    var aq_mob = kui_agent_queue::new("mob-queue").with_live_flow(false);
    queue_frame(aq_mob, ui, dl, 390.0, 844.0);
    kui_ui::advance_test_clock(0.05);
    queue_frame(aq_mob, ui, dl, 390.0, 844.0);
    let mbase = kui_ui::eid_hash("mob-queue");
    let mcard_b = ui.bounds_of(kui_agent_queue::card_eid(mbase));
    let mq_b = ui.bounds_of(kui_agent_queue::queue_col_eid(mbase));
    let mw_b = ui.bounds_of(kui_agent_queue::workers_col_eid(mbase));
    let mb_b = ui.bounds_of(kui_agent_queue::bins_col_eid(mbase));
    let mplot_b = ui.bounds_of(kui_agent_queue::depth_canvas_wrap_eid(mbase));
    assert(mcard_b.size.width > 300.0 && mcard_b.size.width <= 390.0);
    assert(mq_b.origin.x + mq_b.size.width <= 390.5);
    assert(mw_b.origin.x + mw_b.size.width <= 390.5);
    assert(mb_b.origin.x + mb_b.size.width <= 390.5);
    assert(mplot_b.size.width > 200.0 && mplot_b.origin.x + mplot_b.size.width <= 390.5);
    assert(mq_b.origin.y + mq_b.size.height <= mw_b.origin.y + 0.5);
    assert(mw_b.origin.y + mw_b.size.height <= mb_b.origin.y + 0.5);

    // Also verify `w_pct(prog)` stays proportional on mobile width too
    let mj1_chip_eid = kui_agent_queue::job_chip_eid(mbase, "j1");
    let mj1_chip_b = ui.bounds_of(mj1_chip_eid);
    let mj1_prog_b = find_job_prog_bar_bounds(ui, mj1_chip_eid);
    assert(mj1_chip_b.size.width > 120.0);
    let mratio = mj1_prog_b.size.width / (mj1_chip_b.size.width - 2.0);
    assert(abs(mratio - 0.78) < 0.04);
}

// 8. `demo()` session isolation across `preview_slot` + live clock simulation tick progression
fn test_demo_session_isolation_and_live_flow() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    kui::init(ui_a);
    ui_a.preview_slot = 0;

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_b);
    ui_b.preview_slot = 1;

    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(ui_a.needs_redraw); // live_flow enabled by default -> active RAF!
    assert(kui_ui::drawlist_has_text(dl_a, "Queue"));
    assert(kui_ui::drawlist_has_text(dl_a, "agent-jobs"));
    assert(kui_ui::drawlist_has_text(dl_a, "Live"));

    // Pause in session A (`preview_slot = 0`) -> session B (`preview_slot = 1`) stays Live!
    let base_a = kui_ui::eid_hash("agent-queue");
    let pause_a_b = ui_a.bounds_of(kui_agent_queue::pause_btn_eid(base_a));
    click_bounds(ui_a, pause_a_b);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    // Advance 0.20s for `pro_swap_label` 180ms glide (< 0.55s tick threshold)
    kui_ui::advance_test_clock(0.20);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Paused"));
    assert(kui_ui::drawlist_has_text(dl_b, "Live"));

    // Advance +0.40s (elapsed=0.60s -> tick 1 on session B; paused session A stays at 131), then +0.30s (0.90s < 1.10s) to settle rolling number!
    kui_ui::advance_test_clock(0.40);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Done · 131"));
    assert(kui_ui::drawlist_has_text(dl_b, "Done · 132"));
    kui_ui::advance_test_clock(0.30);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_a, "131"));
    assert(kui_ui::drawlist_has_text(dl_b, "132"));

    // Trigger rate limit on session B and verify live countdown label updates across ticks (`6s -> 5s`)
    let base_b = kui_ui::eid_hash("agent-queue-1");
    let rl_b_bounds = ui_b.bounds_of(kui_agent_queue::rate_limit_btn_eid(base_b));
    click_bounds(ui_b, rl_b_bounds);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.19);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_b, "Rate limited · 6s"));
    // Advance 2 ticks (1.10s) + swap settle (0.20s) -> ticks_left drops from 10 to 8 (ceil(8*0.55)=5s)
    kui_ui::advance_test_clock(1.10);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.20);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_b, "Rate limited · 5s"));

    // Fresh Ui on slot 0 cleanly reinitializes via `begin_demo` (back to Live, 131)
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Live"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "131"));
}

fn main() {
    test_concurrency_rate_limit_promote_and_cancel_work();
    test_step_simulation_engine_and_depth_history();
    test_urgent_uncapped_promote_cancel_and_fold_inspector();
    test_lane_filter_dimming_and_keyboard_tabs();
    test_progress_pct_gradient_avatar_and_aria();
    test_loading_empty_and_reduced_motion();
    test_desktop_1280_and_mobile_390_layout();
    test_demo_session_isolation_and_live_flow();
    print("agent_queue_test: ALL 8 TESTS PASSED\n");
}
