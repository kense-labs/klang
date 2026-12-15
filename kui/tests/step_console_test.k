import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.step_console;

fn render_console_frame(
    sc: kui_step_console::StepConsole&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = sc.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn render_demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_step_console::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_text_node_idx(ui: const kui_ui::Ui&, needle: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        let nd = ui.nodes[i];
        if nd.payload == kui_ui::NodePayloadKind.Text {
            let txt = ui.node_str(nd.data_offset, nd.data_len);
            if txt == needle {
                return i;
            }
        }
        i += 1;
    }
    -1
}

fn find_node_idx_by_eid(ui: const kui_ui::Ui&, target: u64) -> i64 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == target { return i; }
        i += 1;
    }
    -1
}

// Port of Rust unit test `follow_stage_prefers_failed_then_running_then_latest_completed`.
fn test_follow_stage_prefers_failed_then_running_then_latest_completed() {
    var running: kui_step_console::StepStage[>..] = [];
    running.push(kui_step_console::stage_new("s1", "Build", kui_step_console::StepStatus.Succeeded));
    running.push(kui_step_console::stage_new("s2", "Boot", kui_step_console::StepStatus.Running));
    running.push(kui_step_console::stage_new("s3", "Verify", kui_step_console::StepStatus.Pending));
    assert(kui_step_console::pick_follow_stage(running) == "s2");
    assert(kui_step_console::pick_follow_idx(running) == 1);

    var failed: kui_step_console::StepStage[>..] = [];
    failed.push(kui_step_console::stage_new("s1", "Build", kui_step_console::StepStatus.Failed));
    failed.push(kui_step_console::stage_new("s2", "Boot", kui_step_console::StepStatus.Running));
    assert(kui_step_console::pick_follow_stage(failed) == "s1");
    assert(kui_step_console::pick_follow_idx(failed) == 0);

    // First Failed beats later Failed.
    var multi_fail: kui_step_console::StepStage[>..] = [];
    multi_fail.push(kui_step_console::stage_new("f1", "First fail", kui_step_console::StepStatus.Failed));
    multi_fail.push(kui_step_console::stage_new("f2", "Second fail", kui_step_console::StepStatus.Failed));
    assert(kui_step_console::pick_follow_stage(multi_fail) == "f1");

    // Last Running beats earlier Running.
    var multi_run: kui_step_console::StepStage[>..] = [];
    multi_run.push(kui_step_console::stage_new("r1", "Run 1", kui_step_console::StepStatus.Running));
    multi_run.push(kui_step_console::stage_new("r2", "Run 2", kui_step_console::StepStatus.Running));
    multi_run.push(kui_step_console::stage_new("p3", "Pending", kui_step_console::StepStatus.Pending));
    assert(kui_step_console::pick_follow_stage(multi_run) == "r2");

    // Last non-Pending when no Failed/Running.
    var completed: kui_step_console::StepStage[>..] = [];
    completed.push(kui_step_console::stage_new("c1", "Done", kui_step_console::StepStatus.Succeeded));
    completed.push(kui_step_console::stage_new("c2", "Warn", kui_step_console::StepStatus.Warning));
    completed.push(kui_step_console::stage_new("c3", "Pend", kui_step_console::StepStatus.Pending));
    assert(kui_step_console::pick_follow_stage(completed) == "c2");

    // First Pending when all Pending.
    var all_pending: kui_step_console::StepStage[>..] = [];
    all_pending.push(kui_step_console::stage_new("p1", "P1", kui_step_console::StepStatus.Pending));
    all_pending.push(kui_step_console::stage_new("p2", "P2", kui_step_console::StepStatus.Pending));
    assert(kui_step_console::pick_follow_stage(all_pending) == "p1");

    // Empty stages -> none.
    var none_stages: kui_step_console::StepStage[>..] = [];
    assert(kui_step_console::pick_follow_stage(none_stages) == "");
    assert(kui_step_console::pick_follow_idx(none_stages) == -1);
}

// Port of Rust unit test `visible_logs_respects_stage_and_error_filters`.
fn test_visible_logs_respects_stage_and_error_filters() {
    var stages: kui_step_console::StepStage[>..] = [];
    stages.push(kui_step_console::stage_new("a", "A", kui_step_console::StepStatus.Succeeded));
    stages.push(kui_step_console::stage_new("b", "B", kui_step_console::StepStatus.Running));

    var logs: kui_step_console::StepLogLine[>..] = [];
    logs.push(kui_step_console::log_line_new("1", "10:00:01", kui_step_console::StepLogLevel.Info, "cli", "ok").with_stage("a"));
    logs.push(kui_step_console::log_line_new("2", "10:00:02", kui_step_console::StepLogLevel.Info, "vmm", "boot").with_stage("b"));
    logs.push(kui_step_console::log_line_new("3", "10:00:03", kui_step_console::StepLogLevel.Error, "vmm", "boom").with_stage("b"));

    var console = kui_step_console::new("test", "Pipeline", stages, logs);
    assert(console.selected_stage_id() == "b");
    let v0 = console.visible_logs();
    assert(v0.len == 2);

    console.errors_only = true;
    let v1 = console.visible_logs();
    assert(v1.len == 1);
    assert(v1[0].id == "3");

    console.errors_only = false;
    console.show_all_logs = true;
    let v2 = console.visible_logs();
    assert(v2.len == 3);

    // Unstaged logs appear only when show_all_logs or when no stage is selected.
    console.show_all_logs = false;
    console.push_log(kui_step_console::log_line_new("4", "10:00:04", kui_step_console::StepLogLevel.Debug, "sys", "global"));
    assert(console.visible_logs().len == 2);
    console.show_all_logs = true;
    assert(console.visible_logs().len == 4);
    console.show_all_logs = false;
    var empty_stages: kui_step_console::StepStage[>..] = [];
    console.set_stages(empty_stages);
    assert(!console.has_selected_stage());
    assert(console.selected_stage_id() == "");
    assert(console.visible_logs().len == 4);
}

fn test_fmt_ms_and_stage_builders_finite_edge_cases() {
    let pos_inf: f64 = 1.0 / 0.0;
    let neg_inf: f64 = -1.0 / 0.0;
    let nan_val: f64 = 0.0 / 0.0;

    assert(kui_step_console::fmt_ms(false, 50.0) == "—");
    assert(kui_step_console::fmt_ms(true, 0.0) == "0ms");
    assert(kui_step_console::fmt_ms(true, 180.0) == "180ms");
    assert(kui_step_console::fmt_ms(true, 999.4) == "999ms");
    assert(kui_step_console::fmt_ms(true, 1000.0) == "1.00s");
    assert(kui_step_console::fmt_ms(true, 1050.0) == "1.05s");
    assert(kui_step_console::fmt_ms(true, 1420.0) == "1.42s");
    assert(kui_step_console::fmt_ms(true, 1600.0) == "1.60s");
    assert(kui_step_console::fmt_ms(true, pos_inf) == "—");
    assert(kui_step_console::fmt_ms(true, neg_inf) == "—");
    assert(kui_step_console::fmt_ms(true, nan_val) == "—");
    assert(kui_step_console::format_ms(true, pos_inf) == "—");

    // Non-finite offset/duration ignored; negative finite clamped to 0.0.
    let s_bad = kui_step_console::stage_new("bad", "Bad", kui_step_console::StepStatus.Pending)
        .with_offset_ms(pos_inf)
        .with_duration_ms(nan_val);
    assert(!s_bad.has_offset && !s_bad.has_duration);

    let s_neg_inf = kui_step_console::stage_new("ninf", "NegInf", kui_step_console::StepStatus.Pending)
        .with_offset_ms(neg_inf)
        .with_duration_ms(pos_inf);
    assert(!s_neg_inf.has_offset && !s_neg_inf.has_duration);

    let s_clamped = kui_step_console::stage_new("clamped", "Clamped", kui_step_console::StepStatus.Succeeded)
        .with_offset_ms(-25.0)
        .with_duration_ms(-10.0)
        .with_summary("Done")
        .with_detail("Notes")
        .with_metric("cpu", "12%")
        .with_metric("mem", "42 MB");
    assert(s_clamped.has_offset && s_clamped.offset_ms == 0.0);
    assert(s_clamped.has_duration && s_clamped.duration_ms == 0.0);
    assert(s_clamped.summary == "Done" && s_clamped.detail == "Notes");
    assert(s_clamped.metrics.len == 2 && s_clamped.metrics[1].name == "mem" && s_clamped.metrics[1].value == "42 MB");

    // Positional stage() helper also rejects Inf/NaN.
    var empty_m: kui_step_console::StepMetric[>..] = [];
    let s_pos = kui_step_console::stage("p", "P", kui_step_console::StepStatus.Running, pos_inf, nan_val, "", "", empty_m);
    assert(!s_pos.has_offset && !s_pos.has_duration);

    // Overloaded new(...) constructors for StepStage, StepLogLine, and 1-arg StepConsole.
    let s_ov = kui_step_console::new("ov-s", "Overload Stage", kui_step_console::StepStatus.Warning);
    assert(s_ov.id == "ov-s" && s_ov.status == kui_step_console::StepStatus.Warning);
    let l_ov = kui_step_console::new("ov-l", "10:00:00", kui_step_console::StepLogLevel.Warn, "src", "msg").with_stage("ov-s");
    assert(l_ov.has_stage && l_ov.stage_id == "ov-s" && kui_step_console::tag(l_ov.level) == "WARN");
    let c_ov = kui_step_console::new("ov-console");
    assert(c_ov.id == "ov-console" && !c_ov.has_selected_stage() && c_ov.auto_follow);
}

fn test_dynamic_set_stages_push_log_and_auto_follow() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var stages: kui_step_console::StepStage[>..] = [];
    stages.push(kui_step_console::stage_new("init", "Init", kui_step_console::StepStatus.Succeeded));
    stages.push(kui_step_console::stage_new("build", "Build", kui_step_console::StepStatus.Running));
    stages.push(kui_step_console::stage_new("deploy", "Deploy", kui_step_console::StepStatus.Pending));

    var logs: kui_step_console::StepLogLine[>..] = [];
    logs.push(kui_step_console::log_line_new("l1", "10:00:01", kui_step_console::StepLogLevel.Info, "builder", "compiling").with_stage("build"));

    var sc = kui_step_console::new("dyn", "Deploy pipeline", stages, logs);
    assert(sc.auto_follow && sc.selected_stage_id() == "build");

    // Update stages while auto_follow == true -> follows new Running stage ("deploy").
    var stages2: kui_step_console::StepStage[>..] = [];
    stages2.push(kui_step_console::stage_new("init", "Init", kui_step_console::StepStatus.Succeeded));
    stages2.push(kui_step_console::stage_new("build", "Build", kui_step_console::StepStatus.Succeeded));
    stages2.push(kui_step_console::stage_new("deploy", "Deploy", kui_step_console::StepStatus.Running));
    sc.set_stages(stages2);
    assert(sc.selected_stage_id() == "deploy");

    // Direct mutation while auto_follow == true + render() -> follows Failed stage immediately.
    sc.stages[0].status = kui_step_console::StepStatus.Failed;
    render_console_frame(sc, ui, dl);
    assert(sc.selected_stage_id() == "init");

    // Programmatic select_stage disables auto_follow and emits StepSelected.
    assert(!sc.select_stage("nonexistent"));
    assert(sc.events.len == 0 && sc.auto_follow);
    assert(sc.select_stage("build"));
    assert(!sc.auto_follow && sc.selected_stage_id() == "build");
    assert(sc.events.len == 1 && sc.events[0].stage_id == "build");

    // With auto_follow == false, set_stages preserves selected stage if still present.
    var stages3: kui_step_console::StepStage[>..] = [];
    stages3.push(kui_step_console::stage_new("init", "Init", kui_step_console::StepStatus.Failed));
    stages3.push(kui_step_console::stage_new("build", "Build", kui_step_console::StepStatus.Succeeded));
    stages3.push(kui_step_console::stage_new("deploy", "Deploy", kui_step_console::StepStatus.Running));
    sc.set_stages(stages3);
    assert(sc.selected_stage_id() == "build");

    // If selected stage disappears while auto_follow == false, fall back to pick_follow_stage.
    var stages4: kui_step_console::StepStage[>..] = [];
    stages4.push(kui_step_console::stage_new("init", "Init", kui_step_console::StepStatus.Succeeded));
    stages4.push(kui_step_console::stage_new("deploy", "Deploy", kui_step_console::StepStatus.Running));
    sc.set_stages(stages4);
    assert(sc.selected_stage_id() == "deploy");

    // with_auto_follow(false) builder + set_logs + push_log.
    var sc_manual = kui_step_console::new("manual", "Manual", stages4, logs).with_auto_follow(false);
    assert(!sc_manual.auto_follow && sc_manual.selected_stage_id() == "deploy");
    var new_logs: kui_step_console::StepLogLine[>..] = [];
    sc_manual.set_logs(new_logs);
    assert(sc_manual.visible_logs().len == 0);
    sc_manual.push_log(kui_step_console::log_line_new("d1", "10:01:00", kui_step_console::StepLogLevel.Error, "ship", "rollback triggered").with_stage("deploy"));
    assert(sc_manual.visible_logs().len == 1);
    render_console_frame(sc_manual, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "rollback triggered"));
    assert(kui_ui::drawlist_has_text(dl, "1 err"));
}

fn test_desktop_and_mobile_layout_typography_and_hover() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.preview_slot = 3;

    let root_eid = kui_ui::eid_hash("story-step-console");
    let stages_eid = kui_step_console::stages_scroll_eid(root_eid);
    let console_eid = kui_step_console::console_scroll_eid(root_eid);
    let sel_card_eid = kui_step_console::stage_card_eid(root_eid, 2);

    // Desktop 1280x800: demo wraps in p(24.0), card max_w(920.0) centered at x=180.0, y=24.0.
    render_demo_frame(ui, dl, 1280.0, 800.0);
    let root_b = ui.bounds_of(root_eid);
    let stages_b = ui.bounds_of(stages_eid);
    let console_b = ui.bounds_of(console_eid);
    assert(abs(root_b.size.width - 920.0) < 0.5);
    assert(abs(root_b.origin.x - 180.0) < 0.5);
    assert(abs(root_b.origin.y - 24.0) < 0.5);
    // Left stepper width is exact 280px, right column sits to its right with 12px gap and min_h 220px.
    assert(abs(stages_b.size.width - 280.0) < 0.5);
    assert(console_b.origin.x >= stages_b.origin.x + 280.0 + 11.5);
    assert(abs(console_b.size.width - 594.0) < 1.5);
    assert(console_b.size.height >= 220.0);

    // Stage card gap is exact 4px.
    let card_idx = find_node_idx_by_eid(ui, sel_card_eid);
    assert(card_idx >= 0);
    assert(abs(ui.nodes[card_idx].style.gap_y - 4.0) < 0.1);

    // Hover border applies even on the selected stage card (matching Rust `.hover(|s| border_strong)`).
    let c = kui::theme_global().tokens.colors;
    assert(kui_ui::hsla_eq(ui.nodes[card_idx].style.border_color, c.accent));
    assert(kui_ui::hover_eid(ui, sel_card_eid));
    render_demo_frame(ui, dl, 1280.0, 800.0);
    let card_idx2 = find_node_idx_by_eid(ui, sel_card_eid);
    assert(card_idx2 >= 0);
    assert(kui_ui::hsla_eq(ui.nodes[card_idx2].style.border_color, c.border_strong));

    // Uniform 12px non-mono log rows: timestamp w(72), level w(42), source w(96), message flex_1.
    let ts_idx = find_text_node_idx(ui, "10:12:02.600");
    let lvl_idx = find_text_node_idx(ui, "INFO");
    let src_idx = find_text_node_idx(ui, "client");
    let msg_idx = find_text_node_idx(ui, "session attached over local transport");
    assert(ts_idx >= 0 && lvl_idx >= 0 && src_idx >= 0 && msg_idx >= 0);
    assert(abs(ui.nodes[ts_idx].style.text_size - 12.0) < 0.1 && ui.nodes[ts_idx].style.font_family == kui_ui::FontFamily.Sans);
    assert(abs(ui.nodes[lvl_idx].style.text_size - 12.0) < 0.1 && ui.nodes[lvl_idx].style.font_family == kui_ui::FontFamily.Sans);
    assert(abs(ui.nodes[src_idx].style.text_size - 12.0) < 0.1 && ui.nodes[src_idx].style.font_family == kui_ui::FontFamily.Sans);
    assert(abs(ui.nodes[msg_idx].style.text_size - 12.0) < 0.1 && ui.nodes[msg_idx].style.font_family == kui_ui::FontFamily.Sans);
    assert(abs(ui.nodes[ts_idx].layout_bounds.size.width - 72.0) < 0.5);
    assert(abs(ui.nodes[lvl_idx].layout_bounds.size.width - 42.0) < 0.5);
    assert(abs(ui.nodes[src_idx].layout_bounds.size.width - 96.0) < 0.5);
    assert(ui.nodes[msg_idx].layout_bounds.size.width > 200.0);

    // Mobile 390x844: immediate transition on frame 1 (zero stale frame), stacked with zero horizontal overflow.
    render_demo_frame(ui, dl, 390.0, 844.0);
    let mob_root = ui.bounds_of(root_eid);
    let mob_stages = ui.bounds_of(stages_eid);
    let mob_console = ui.bounds_of(console_eid);
    assert(abs(mob_root.origin.x - 24.0) < 0.5);
    assert(abs(mob_root.size.width - 342.0) < 0.5);
    assert(mob_console.origin.y > mob_stages.origin.y + mob_stages.size.height);
    assert(mob_stages.size.width <= 342.0 && mob_console.size.width <= 342.0);
    assert(mob_console.size.height >= 220.0);
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        let nb = ui.nodes[ni].layout_bounds;
        assert(nb.origin.x + nb.size.width <= 390.5);
        ni += 1;
    }

    // Resize back to desktop 1280x800: immediate side-by-side restoration on frame 1.
    render_demo_frame(ui, dl, 1280.0, 800.0);
    assert(abs(ui.bounds_of(stages_eid).size.width - 280.0) < 0.5);
    assert(ui.bounds_of(console_eid).origin.x > ui.bounds_of(stages_eid).origin.x + 280.0);

    // Exact responsive boundary for standalone StepConsole: inner 612px => card 646px side-by-side, 645px stacked.
    var sc_bound = kui_step_console::demo_sample(ui);
    let b_root = kui_ui::eid_hash("story-step-console");
    let b_stages = kui_step_console::stages_scroll_eid(b_root);
    let b_console = kui_step_console::console_scroll_eid(b_root);
    render_console_frame(sc_bound, ui, dl, 646.0, 800.0);
    assert(abs(ui.bounds_of(b_stages).size.width - 280.0) < 0.5);
    assert(ui.bounds_of(b_console).origin.x >= ui.bounds_of(b_stages).origin.x + 280.0 + 11.5);
    assert(abs(ui.bounds_of(b_console).size.width - 320.0) < 1.0);
    render_console_frame(sc_bound, ui, dl, 645.0, 800.0);
    assert(ui.bounds_of(b_console).origin.y > ui.bounds_of(b_stages).origin.y + ui.bounds_of(b_stages).size.height);

    // Dark mode also renders cleanly with all expected text.
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    render_demo_frame(ui, dl, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl, "Pipeline execution"));
    assert(kui_ui::drawlist_has_text(dl, "Client attach"));
    kui::reset_theme();
}

fn test_click_stage_and_chip_toggles_zero_stale_frame() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var sc = kui_step_console::demo_sample(ui);
    let root_eid = kui_ui::eid_hash("story-step-console");
    let stg0 = kui_step_console::stage_card_eid(root_eid, 0);
    let follow_eid = kui_step_console::follow_chip_eid(root_eid);
    let scope_eid = kui_step_console::scope_chip_eid(root_eid);
    let errors_eid = kui_step_console::errors_chip_eid(root_eid);

    render_console_frame(sc, ui, dl);
    assert(sc.auto_follow && sc.selected_stage_id() == "attach");
    assert(kui_ui::drawlist_has_text(dl, "session attached over local transport"));
    assert(!kui_ui::drawlist_has_text(dl, "image checksum verified"));

    // Click stage 0 ("preflight"): updates selection, metrics, logs, and emits StepSelected on same frame.
    assert(kui_ui::click_eid(ui, stg0));
    render_console_frame(sc, ui, dl);
    assert(!sc.auto_follow && sc.selected_stage_id() == "preflight");
    assert(sc.events.len == 1 && sc.events[0].stage_id == "preflight");
    assert(kui_ui::drawlist_has_text(dl, "image checksum verified"));
    assert(kui_ui::drawlist_has_text(dl, "14 GB"));
    assert(!kui_ui::drawlist_has_text(dl, "session attached over local transport"));

    // Click scope chip ("Current step" -> "All logs") on same frame.
    assert(kui_ui::click_eid(ui, scope_eid));
    render_console_frame(sc, ui, dl);
    assert(sc.show_all_logs);
    assert(sc.events.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "All logs"));
    assert(kui_ui::drawlist_has_text(dl, "image checksum verified"));
    assert(kui_ui::drawlist_has_text(dl, "worker process spawned pid=4821"));
    assert(kui_ui::drawlist_has_text(dl, "subscribed to live event stream"));

    // Click errors chip ("Errors"): immediately shows empty filter message.
    assert(kui_ui::click_eid(ui, errors_eid));
    render_console_frame(sc, ui, dl);
    assert(sc.errors_only);
    assert(kui_ui::drawlist_has_text(dl, "No logs match the current stage filter."));

    // Click errors chip again to turn off, then click follow chip to jump back to "attach".
    assert(kui_ui::click_eid(ui, errors_eid));
    render_console_frame(sc, ui, dl);
    assert(!sc.errors_only);
    assert(kui_ui::click_eid(ui, follow_eid));
    render_console_frame(sc, ui, dl);
    assert(sc.auto_follow && sc.selected_stage_id() == "attach");
}

fn test_scroll_ids_stable_across_metrics_and_stages() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var stages: kui_step_console::StepStage[>..] = [];
    stages.push(
        kui_step_console::stage_new("with-metrics", "With Metrics", kui_step_console::StepStatus.Succeeded)
            .with_offset_ms(0.0)
            .with_duration_ms(120.0)
            .with_metric("k1", "v1")
            .with_metric("k2", "v2")
    );
    stages.push(
        kui_step_console::stage_new("no-metrics", "No Metrics", kui_step_console::StepStatus.Running)
            .with_offset_ms(120.0)
            .with_duration_ms(220.0)
    );
    var extra: i64 = 2;
    while extra < 10 {
        stages.push(
            kui_step_console::stage_new(str("s", extra), str("Stage ", extra), kui_step_console::StepStatus.Pending)
                .with_offset_ms((extra * 100) as f64)
                .with_duration_ms(50.0)
        );
        extra += 1;
    }

    var logs: kui_step_console::StepLogLine[>..] = [];
    var li: i64 = 0;
    while li < 24 {
        logs.push(
            kui_step_console::log_line_new(str("wm-", li), "10:00:01", kui_step_console::StepLogLevel.Info, "svc", str("with-metrics line ", li))
                .with_stage("with-metrics")
        );
        logs.push(
            kui_step_console::log_line_new(str("nm-", li), "10:00:02", kui_step_console::StepLogLevel.Info, "svc", str("no-metrics line ", li))
                .with_stage("no-metrics")
        );
        li += 1;
    }

    var sc = kui_step_console::new("scroll-test", "Scroll stability", stages, logs);
    let root_eid = kui_ui::eid_hash("scroll-test");
    let stages_eid = kui_step_console::stages_scroll_eid(root_eid);
    let console_eid = kui_step_console::console_scroll_eid(root_eid);

    render_console_frame(sc, ui, dl, 1280.0, 800.0);
    // Both scroll containers have explicit IDs mounted in UiNode tree.
    let s_node = find_node_idx_by_eid(ui, stages_eid);
    let c_node = find_node_idx_by_eid(ui, console_eid);
    assert(s_node >= 0 && c_node >= 0);
    assert(kui_ui::scroll_state_key(ui, s_node) == stages_eid);
    assert(kui_ui::scroll_state_key(ui, c_node) == console_eid);

    // Scroll log_box down while on "no-metrics".
    let cb = ui.bounds_of(console_eid);
    kui_ui::wheel_at(ui, cb.origin.x + 20.0, cb.origin.y + 40.0, -4.0);
    render_console_frame(sc, ui, dl, 1280.0, 800.0);
    let log_scroll_y = ui.state_of(console_eid).scroll_y;
    assert(log_scroll_y > 0.0);
    assert(ui.state_of(stages_eid).scroll_y == 0.0);

    // Switch to "with-metrics" (stage 0 has metric chips) -> log scroll key & offset stay anchored to console_eid!
    assert(kui_ui::click_eid(ui, kui_step_console::stage_card_eid(root_eid, 0)));
    render_console_frame(sc, ui, dl, 1280.0, 800.0);
    assert(sc.selected_stage_id() == "with-metrics");
    assert(abs(ui.state_of(console_eid).scroll_y - log_scroll_y) < 0.5);

    // Scroll stepper_list independently without affecting log_box.
    let sb = ui.bounds_of(stages_eid);
    kui_ui::wheel_at(ui, sb.origin.x + 20.0, sb.origin.y + 40.0, -4.0);
    render_console_frame(sc, ui, dl, 1280.0, 800.0);
    assert(ui.state_of(stages_eid).scroll_y > 0.0);
    assert(abs(ui.state_of(console_eid).scroll_y - log_scroll_y) < 0.5);
}

fn test_demo_session_isolation_and_localization() {
    var ui_a = kui_ui::Ui { .. };
    var ui_b = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.preview_slot = 4;
    ui_b.preview_slot = 5;
    ui_a.chinese = false;
    ui_b.chinese = true;

    let root_eid = kui_ui::eid_hash("story-step-console");
    let stg0 = kui_step_console::stage_card_eid(root_eid, 0);
    let errors_eid = kui_step_console::errors_chip_eid(root_eid);

    render_demo_frame(ui_a, dl_a, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Pipeline execution"));
    assert(kui_ui::drawlist_has_text(dl_a, "Client attach"));
    assert(kui_ui::drawlist_has_text(dl_a, "Auto-follow"));

    render_demo_frame(ui_b, dl_b, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_b, "流水线执行"));
    assert(kui_ui::drawlist_has_text(dl_b, "客户端连接"));
    assert(kui_ui::drawlist_has_text(dl_b, "自动跟随"));

    // Mutate session A (click stage 0 + errors filter) -> session B stays isolated.
    assert(kui_ui::click_eid(ui_a, stg0));
    render_demo_frame(ui_a, dl_a, 1280.0, 800.0);
    assert(kui_ui::click_eid(ui_a, errors_eid));
    render_demo_frame(ui_a, dl_a, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_a, "No logs match the current stage filter."));

    render_demo_frame(ui_b, dl_b, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_b, "客户端连接"));
    assert(kui_ui::drawlist_has_text(dl_b, "session attached over local transport"));
    assert(!kui_ui::drawlist_has_text(dl_b, "当前步骤暂无匹配日志。"));

    // Switching language in session A re-localizes cleanly via begin_demo(..., true).
    ui_a.chinese = true;
    render_demo_frame(ui_a, dl_a, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl_a, "流水线执行"));
    assert(kui_ui::drawlist_has_text(dl_a, "自动跟随"));
}
