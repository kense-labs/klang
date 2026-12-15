// Comprehensive unit, layout, motion, live time-window, and interaction parity tests
// for KUI Pro `agent-lanes`:
//   1. Direct port of Rust `agent_lanes_tracks_running_and_waiting_tasks_and_handles_inline_approvals`
//      + generic per-task approval/rejection (no hardcoded stripe slot or 1500000 timestamp)
//      + full public builders & typed events (`TaskApproved`, `TaskRejected`, `OpenTask`, `TaskSelected`)
//   2. Unique element IDs (inline vs popover buttons strictly distinct, zero duplicate EIDs in tree),
//      stop-propagation (inline Approve/Reject never toggles popover), and zero 1-frame stale updates
//   3. Multiple tools rendered (`tool0`, `tool1`, `tool2` up to 3 via `pro_app_artwork`/`brand_mark` 12px),
//      running block `border_r_2` leading edge (NOT full `border_1`), narrow waiting `"Needs you"` badge
//   4. Summary popover (`max_w <= 248`), duration subtitle `"{ag} · {m}m"`, dynamic bullet dot divs,
//      `"Open run"` (`OpenTask`) button, native keyboard (`Return`/`Space`/`Escape`), ARIA roles & `tab_index(0)`
//   5. Live sliding time window (`current_now_ms` +1500ms/s + RAF), interactive hover time-scrubber
//      crosshair + `−Xm` pill, hover/selection spotlight dimming, hot height lift, animated popover presence
//   6. Real `loading` shimmer skeleton, `empty` state (explicit & zero agents), and `pro_app_tile` avatar fallback
//   7. Reduced-motion compliance for BOTH `ui.reduced_motion` and `kui::disabled_motion()`
//   8. Responsive Desktop 1280px & Mobile 390px layout (zero 560px overflow!), Dark mode & ZH i18n
//   9. Session-isolated `demo(ui)` (`previews[16]` + `kui_ui::begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_lanes;

fn al_frame(
    al: kui_agent_lanes::AgentLanes&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = al.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn al_boxed_frame(
    al: kui_agent_lanes::AgentLanes&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = al.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_start()
        .child(kui_ui::div(ui).w(box_w).flex_col().child(el));
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_lanes::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    find_node_idx(ui, id) >= 0
}

fn assert_unique_eids(ui: const kui_ui::Ui&) {
    var i: i64 = 0;
    while i < ui.nodes.len {
        let a = ui.nodes[i].eid;
        if a != 0 {
            var j: i64 = i + 1;
            while j < ui.nodes.len {
                assert(ui.nodes[j].eid != a);
                j += 1;
            }
        }
        i += 1;
    }
}

fn count_descendant_svgs(ui: const kui_ui::Ui&, root_idx: i64) -> i64 {
    if root_idx < 0 || root_idx >= ui.nodes.len { return 0; }
    var stack: i32[..256] = [];
    stack.push(root_idx as i32);
    var svgs: i64 = 0;
    while stack.len > 0 {
        let cur = stack[stack.len - 1];
        stack.resize(stack.len - 1);
        if ui.nodes[cur].payload == kui_ui::NodePayloadKind.Svg {
            svgs += 1;
        }
        var ch = ui.nodes[cur].first_child;
        while ch >= 0 {
            if stack.len < 256 { stack.push(ch); }
            ch = ui.nodes[ch].next_sibling;
        }
    }
    svgs
}

fn count_descendant_dot_divs(ui: const kui_ui::Ui&, root_idx: i64) -> i64 {
    if root_idx < 0 || root_idx >= ui.nodes.len { return 0; }
    var stack: i32[..256] = [];
    stack.push(root_idx as i32);
    var dots: i64 = 0;
    while stack.len > 0 {
        let cur = stack[stack.len - 1];
        stack.resize(stack.len - 1);
        let b = ui.nodes[cur].layout_bounds;
        if ui.nodes[cur].payload == kui_ui::NodePayloadKind.Container
            && abs(b.size.width - 3.5) < 0.25
            && abs(b.size.height - 3.5) < 0.25
        {
            dots += 1;
        }
        var ch = ui.nodes[cur].first_child;
        while ch >= 0 {
            if stack.len < 256 { stack.push(ch); }
            ch = ui.nodes[ch].next_sibling;
        }
    }
    dots
}

fn click_point(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    click_point(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn hover_eid(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    move_mouse(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn press_key(ui: kui_ui::Ui&, name: const u8[:]) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, name);
}

// 1. Direct port of Rust `agent_lanes_tracks_running_and_waiting_tasks_and_handles_inline_approvals`
//    plus generic per-task approval/rejection & full builders.
fn test_agent_lanes_tracks_running_and_waiting_tasks_and_handles_inline_approvals() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var lanes = kui_agent_lanes::new("test-lanes");
    let r0, w0 = lanes.active_counts();
    assert(r0 == 2 && w0 == 1);
    assert(lanes.agents().len == 4);
    assert(lanes.tasks().len == 6);

    assert(lanes.approve_task("t-stripe"));
    let r1, w1 = lanes.active_counts();
    assert(r1 == 3 && w1 == 0);
    assert(lanes.tasks()[5].status == kui_agent_lanes::LaneTaskStatus.Running);
    assert(lanes.events().len == 1);
    match lanes.events()[0] {
        TaskApproved ev => { assert(ev.task_id == "t-stripe"); },
        _ => { assert(false); },
    }

    var lanes_rej = kui_agent_lanes::new("test-lanes-rej");
    assert(lanes_rej.reject_task("t-stripe", 1800000));
    let r2, w2 = lanes_rej.active_counts();
    assert(r2 == 2 && w2 == 0);
    assert(lanes_rej.tasks()[5].status == kui_agent_lanes::LaneTaskStatus.Failed);
    assert(lanes_rej.tasks()[5].has_end_ms && lanes_rej.tasks()[5].end_ms == 1800000);
    assert(lanes_rej.events().len == 1);
    match lanes_rej.events()[0] {
        TaskRejected ev => { assert(ev.task_id == "t-stripe"); },
        _ => { assert(false); },
    }

    // Generic per-task approvals across custom agents & multiple waiting tasks (no hardcoded slot or 1500000!)
    var custom_agents: kui_agent_lanes::LaneAgent[..12] = [];
    custom_agents.push(kui_agent_lanes::lane_agent_new("deploy", "Deployer").with_model("Opus 5.5").with_avatar("claude"));
    custom_agents.push(kui_agent_lanes::lane_agent_new("sec", "Security").with_model("Gemini 3 Pro").with_avatar("kense"));

    var custom_tasks: kui_agent_lanes::LaneTask[..16] = [];
    custom_tasks.push(
        kui_agent_lanes::lane_task_new("t-wait-a", "deploy", "Deploy canary", kui_agent_lanes::LaneTaskStatus.Waiting, 200000)
            .with_ask("Roll out canary to 5% traffic?"),
    );
    custom_tasks.push(
        kui_agent_lanes::lane_task_new("t-wait-b", "sec", "Rotate webhook key", kui_agent_lanes::LaneTaskStatus.Waiting, 300000)
            .with_ask("Rotate production signing key now?"),
    );

    var custom = kui_agent_lanes::new("custom-lanes")
        .with_title("Release Train")
        .with_agents(custom_agents)
        .with_tasks(custom_tasks)
        .with_span(1200000)
        .with_now(1200000)
        .with_live(false);

    let cr0, cw0 = custom.active_counts();
    assert(cr0 == 0 && cw0 == 2);
    assert(custom.approve_task("t-wait-a"));
    let cr1, cw1 = custom.active_counts();
    assert(cr1 == 1 && cw1 == 1);
    assert(custom.reject_task("t-wait-b", 1123456));
    let cr2, cw2 = custom.active_counts();
    assert(cr2 == 1 && cw2 == 0);
    assert(custom.tasks()[1].has_end_ms && custom.tasks()[1].end_ms == 1123456);
    assert(!custom.approve_task("non-existent-id"));
}

// 2. Unique inline vs popover button IDs, zero duplicate EIDs, stop-propagation, and 0-frame stale updates
fn test_unique_ids_stop_propagation_and_same_frame_updates() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var al = kui_agent_lanes::new("al-ids").with_live(false);
    let base = kui_ui::eid_hash("al-ids");

    let inl_app = kui_agent_lanes::inline_approve_eid(base, "t-stripe");
    let inl_rej = kui_agent_lanes::inline_reject_eid(base, "t-stripe");
    let pop_app = kui_agent_lanes::pop_approve_eid(base, "t-stripe");
    let pop_rej = kui_agent_lanes::pop_reject_eid(base, "t-stripe");
    assert(inl_app != pop_app);
    assert(inl_rej != pop_rej);
    assert(inl_app != inl_rej);
    assert(pop_app != pop_rej);

    al_frame(al, ui, dl);
    al_frame(al, ui, dl);
    assert_unique_eids(ui);
    assert(has_node_eid(ui, inl_app));
    assert(has_node_eid(ui, inl_rej));
    assert(!has_node_eid(ui, pop_app));

    // Open the waiting task decision popover -> BOTH inline & popover buttons exist simultaneously with unique IDs!
    let stripe_blk = kui_agent_lanes::task_blk_eid(base, "t-stripe");
    let stripe_b = ui.bounds_of(stripe_blk);
    // Click left side of t-stripe block (away from inline buttons) to open popover
    click_point(ui, stripe_b.origin.x + 28.0, stripe_b.origin.y + stripe_b.size.height * 0.5);
    al_frame(al, ui, dl);
    assert_unique_eids(ui);
    assert(has_node_eid(ui, inl_app));
    assert(has_node_eid(ui, inl_rej));
    assert(has_node_eid(ui, pop_app));
    assert(has_node_eid(ui, pop_rej));
    assert(has_node_eid(ui, kui_agent_lanes::ask_dialog_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "Create live Stripe price IDs"));

    // Close button closes popover on the VERY SAME frame (0-frame stale!)
    click_eid(ui, kui_agent_lanes::pop_close_eid(base));
    al_frame(al, ui, dl);
    assert(!has_node_eid(ui, kui_agent_lanes::ask_dialog_eid(base)));
    let _, has_sel = al.selected_task();
    assert(!has_sel);

    // Inline Approve on unselected t-stripe approves WITHOUT toggling popover and updates header counts SAME frame!
    al.clear_events();
    click_eid(ui, inl_app);
    al_frame(al, ui, dl);
    let _, still_sel = al.selected_task();
    assert(!still_sel);
    assert(!has_node_eid(ui, kui_agent_lanes::ask_dialog_eid(base)));
    let rc, wc = al.active_counts();
    assert(rc == 3 && wc == 0);
    assert(kui_ui::drawlist_has_text(dl, "3"));
    assert(!kui_ui::drawlist_has_text(dl, "needs you"));
    assert(has_node_eid(ui, kui_agent_lanes::toast_eid(base)));
    assert(al.events().len == 1);
    match al.events()[0] {
        TaskApproved ev => { assert(ev.task_id == "t-stripe"); },
        _ => { assert(false); },
    }

    // Now test popover Reject on a fresh instance -> closes popover & updates counts on SAME frame!
    var ui2 = kui_ui::Ui { .. };
    kui::init(ui2);
    ui2.reduced_motion = true;
    var al2 = kui_agent_lanes::new("al-pop-rej").with_live(false).with_now(1920000);
    let base2 = kui_ui::eid_hash("al-pop-rej");
    al_frame(al2, ui2, dl);
    al_frame(al2, ui2, dl);
    let sb2 = ui2.bounds_of(kui_agent_lanes::task_blk_eid(base2, "t-stripe"));
    click_point(ui2, sb2.origin.x + 28.0, sb2.origin.y + sb2.size.height * 0.5);
    al_frame(al2, ui2, dl);
    assert(has_node_eid(ui2, kui_agent_lanes::pop_reject_eid(base2, "t-stripe")));

    click_eid(ui2, kui_agent_lanes::pop_reject_eid(base2, "t-stripe"));
    al_frame(al2, ui2, dl);
    assert(!has_node_eid(ui2, kui_agent_lanes::ask_dialog_eid(base2)));
    assert(al2.tasks()[5].status == kui_agent_lanes::LaneTaskStatus.Failed);
    assert(al2.tasks()[5].end_ms == 1920000);
    assert(!kui_ui::drawlist_has_text(dl, "needs you"));
}

// 3. Multiple tools rendered (tool0 + tool1 + tool2), running border_r_2 leading edge, narrow waiting badge
fn test_multiple_tools_running_leading_edge_and_narrow_waiting_badge() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    // Default dataset: t-audit (drive+notion), t-copy (slack+figma), t-verify (github+linear) each render 2 SVGs!
    var al = kui_agent_lanes::new("al-tools").with_live(false);
    let base = kui_ui::eid_hash("al-tools");
    al_frame(al, ui, dl);
    al_frame(al, ui, dl);

    let audit_idx = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base, "t-audit"));
    let copy_idx = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base, "t-copy"));
    let verify_idx = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base, "t-verify"));
    let sla_idx = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base, "t-sla"));
    assert(audit_idx >= 0 && copy_idx >= 0 && verify_idx >= 0 && sla_idx >= 0);

    // Note: Done blocks use pro_check_draw (Canvas, not Svg), so SVG count == exact rendered tool count!
    assert(count_descendant_svgs(ui, audit_idx) == 2);
    assert(count_descendant_svgs(ui, copy_idx) == 2);
    assert(count_descendant_svgs(ui, verify_idx) == 2);
    assert(count_descendant_svgs(ui, sla_idx) == 1);

    // Running block matches Rust GPUI `.border_1().when(is_running, |d| d.border_r_2().border_color(run_edge))`:
    // 1px perimeter border + 2px right leading edge in `run_edge`!
    let sla_bw = ui.nodes[sla_idx].style.border_widths;
    assert(abs(sla_bw.right - 2.0) < 0.01);
    assert(abs(sla_bw.top - 1.0) < 0.01 && abs(sla_bw.left - 1.0) < 0.01 && abs(sla_bw.bottom - 1.0) < 0.01);

    // Custom task with 4 tools -> caps cleanly at 3 and renders all 3 SVG tool icons!
    // Plus a short waiting block (`width_frac < 0.30`) renders pulsing "Needs you" badge instead of inline buttons!
    var agents: kui_agent_lanes::LaneAgent[..12] = [];
    agents.push(kui_agent_lanes::lane_agent_new("a1", "Builder").with_avatar("claude"));
    var tasks: kui_agent_lanes::LaneTask[..16] = [];
    let four_tools: (const u8[:])[4] = ["drive", "slack", "figma", "github"];
    tasks.push(
        kui_agent_lanes::lane_task_new("t-3tools", "a1", "Multi-tool sync", kui_agent_lanes::LaneTaskStatus.Done, 100000)
            .with_end_ms(900000)
            .with_tools(four_tools),
    );
    tasks.push(
        kui_agent_lanes::lane_task_new("t-narrow-wait", "a1", "Quick gate", kui_agent_lanes::LaneTaskStatus.Waiting, 1500000),
    );
    var al3 = kui_agent_lanes::new("al-3tools")
        .with_agents(agents)
        .with_tasks(tasks)
        .with_live(false);
    let base3 = kui_ui::eid_hash("al-3tools");
    assert(al3.tasks()[0].tools.len == 3);
    al_frame(al3, ui, dl);
    al_frame(al3, ui, dl);
    let t3_idx = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base3, "t-3tools"));
    assert(t3_idx >= 0);
    assert(count_descendant_svgs(ui, t3_idx) == 3);

    // Narrow waiting task (300_000 / 1_800_000 = 0.167 < 0.30) hides inline Reject/Approve and shows "Needs you"!
    assert(!has_node_eid(ui, kui_agent_lanes::inline_approve_eid(base3, "t-narrow-wait")));
    assert(!has_node_eid(ui, kui_agent_lanes::inline_reject_eid(base3, "t-narrow-wait")));
    assert(kui_ui::drawlist_has_text(dl, "Needs you"));
}

// 4. Summary popover (`max_w 248`, `"{ag} · {m}m"`, dynamic bullet dot divs, `"Open run"` event)
//    + native keyboard (`Return`/`Space`/`Escape`) + ARIA roles & `tab_index(0)`
fn test_summary_popover_open_run_and_keyboard_a11y() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    // Add a 4-bullet summary on t-audit to verify dynamic summaries (>2 lines!)
    var tasks = kui_agent_lanes::default_lane_tasks();
    let bullets4: (const u8[:])[4] = [
        "Compared 6 SaaS tier tables and seat models",
        "Saved structured matrix to Notion brief",
        "Flagged enterprise overage multipliers",
        "Exported CSV comparison sheet",
    ];
    tasks[0] = tasks[0].with_summary(bullets4);

    var al = kui_agent_lanes::new("al-sum").with_tasks(tasks).with_live(false);
    let base = kui_ui::eid_hash("al-sum");
    al_frame(al, ui, dl);
    al_frame(al, ui, dl);

    // Verify ARIA role & tab_index(0) on task blocks
    let audit_eid = kui_agent_lanes::task_blk_eid(base, "t-audit");
    let audit_n = find_node_idx(ui, audit_eid);
    assert(audit_n >= 0);
    assert(ui.nodes[audit_n].style.role == kgpui::Role.Button);
    assert(ui.nodes[audit_n].style.tab_index == 0);

    // Open via keyboard Return!
    ui.set_focus(audit_eid, true);
    press_key(ui, "Return");
    al_frame(al, ui, dl);

    let sum_card = kui_agent_lanes::sum_card_eid(base);
    let sum_idx = find_node_idx(ui, sum_card);
    assert(sum_idx >= 0);
    assert(ui.nodes[sum_idx].style.role == kgpui::Role.Dialog);
    let sum_b = ui.bounds_of(sum_card);
    assert(sum_b.size.width <= 248.5);
    assert(kui_ui::drawlist_has_text(dl, "Researcher · 11m"));
    assert(kui_ui::drawlist_has_text(dl, "Competitor pricing audit"));
    assert(kui_ui::drawlist_has_text(dl, "Exported CSV comparison sheet"));
    assert(kui_ui::drawlist_has_text(dl, "Open run"));
    // Verify 4 bullet dot divs (3.5 x 3.5) rendered!
    assert(count_descendant_dot_divs(ui, sum_idx) == 4);

    // Press Escape -> closes summary popover immediately and emits TaskSelected { has_task: false }
    al.clear_events();
    press_key(ui, "Escape");
    al_frame(al, ui, dl);
    assert(!has_node_eid(ui, sum_card));
    assert(al.events().len == 1);
    match al.events()[0] {
        TaskSelected ev => { assert(!ev.has_task); },
        _ => { assert(false); },
    }

    // Reopen via keyboard Space, then click "Open run" -> emits OpenTask, closes popover, shows toast!
    ui.set_focus(audit_eid, true);
    press_key(ui, "Space");
    al_frame(al, ui, dl);
    assert(has_node_eid(ui, kui_agent_lanes::open_run_eid(base, "t-audit")));

    al.clear_events();
    click_eid(ui, kui_agent_lanes::open_run_eid(base, "t-audit"));
    al_frame(al, ui, dl);
    assert(!has_node_eid(ui, sum_card));
    assert(has_node_eid(ui, kui_agent_lanes::toast_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "Opened run · Competitor pricing audit"));
    assert(al.events().len == 1);
    match al.events()[0] {
        OpenTask ev => { assert(ev.task_id == "t-audit"); },
        _ => { assert(false); },
    }
}

// 5. Live sliding time window (`current_now_ms` +1500ms/s + RAF), hover time-scrubber crosshair + `−Xm` pill,
//    spotlight dimming, hot height lift, and animated popover presence
fn test_live_window_scrubber_spotlight_and_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var al = kui_agent_lanes::new("al-live").with_live(true);
    let base = kui_ui::eid_hash("al-live");

    // Live clock starts at 1_800_000ms and advances +1500ms/s!
    assert(al.current_now_ms(false) == 1800000);
    al_frame(al, ui, dl);
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(10.0);
    assert(al.current_now_ms(false) == 1815000);
    assert(al.current_now_ms(true) == 1800000);

    al_frame(al, ui, dl);
    assert(ui.needs_redraw);

    // Interactive hover time-scrubber crosshair + `−Xm` pill across measured track bounds
    let tb = ui.bounds_of(kui_agent_lanes::track_area_eid(base));
    assert(tb.size.width > 500.0);
    move_mouse(ui, tb.origin.x + tb.size.width * 0.50, tb.origin.y + 40.0);
    al_frame(al, ui, dl);
    assert(al.has_scrubber);
    kui_ui::advance_test_clock(0.35);
    al_frame(al, ui, dl);
    assert(has_node_eid(ui, kui_agent_lanes::scrub_pill_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "−15m"));

    // Move scrubber right to 80% -> springs smoothly to `−6m`
    move_mouse(ui, tb.origin.x + tb.size.width * 0.80, tb.origin.y + 40.0);
    al_frame(al, ui, dl);
    kui_ui::advance_test_clock(0.35);
    al_frame(al, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "−6m"));

    // Leave track area -> scrubber fades out
    move_mouse(ui, 4.0, 4.0);
    al_frame(al, ui, dl);
    assert(!al.has_scrubber);
    kui_ui::advance_test_clock(0.50);
    al_frame(al, ui, dl);
    assert(!has_node_eid(ui, kui_agent_lanes::scrub_pill_eid(base)));

    // Hover agent row ("research") -> spotlight dims other agent rows ("writer") & unrelated blocks ("t-crm")
    hover_eid(ui, kui_agent_lanes::agent_row_eid(base, "research"));
    al_frame(al, ui, dl);
    kui_ui::advance_test_clock(0.18);
    al_frame(al, ui, dl);
    let res_idx = find_node_idx(ui, kui_agent_lanes::agent_row_eid(base, "research"));
    let wri_idx = find_node_idx(ui, kui_agent_lanes::agent_row_eid(base, "writer"));
    let crm_idx = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base, "t-crm"));
    assert(res_idx >= 0 && wri_idx >= 0 && crm_idx >= 0);
    assert(ui.nodes[res_idx].style.opacity > 0.95);
    assert(ui.nodes[wri_idx].style.opacity < 0.80);
    assert(ui.nodes[crm_idx].style.opacity < 0.80);

    // Hover task block ("t-audit") -> hot height lift (> 28px), connected handoff ("t-copy") stays bright, unrelated ("t-crm") dims!
    hover_eid(ui, kui_agent_lanes::task_blk_eid(base, "t-audit"));
    al_frame(al, ui, dl);
    kui_ui::advance_test_clock(0.25);
    al_frame(al, ui, dl);
    let audit_b = ui.bounds_of(kui_agent_lanes::task_blk_eid(base, "t-audit"));
    let copy_idx = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base, "t-copy"));
    let crm_idx2 = find_node_idx(ui, kui_agent_lanes::task_blk_eid(base, "t-crm"));
    assert(audit_b.size.height > kui_agent_lanes::BLOCK_H + 0.5);
    assert(ui.nodes[copy_idx].style.opacity > 0.90);
    assert(ui.nodes[crm_idx2].style.opacity < 0.70);

    // Animated popover presence: open -> fades in; close -> still mounted mid-exit, then unmounts!
    click_eid(ui, kui_agent_lanes::task_blk_eid(base, "t-audit"));
    al_frame(al, ui, dl);
    kui_ui::advance_test_clock(0.25);
    al_frame(al, ui, dl);
    assert(has_node_eid(ui, kui_agent_lanes::sum_card_eid(base)));

    press_key(ui, "Escape");
    al_frame(al, ui, dl);
    kui_ui::advance_test_clock(0.05);
    al_frame(al, ui, dl);
    // Mid-exit (50ms into 150ms fade): still fading out smoothly
    assert(has_node_eid(ui, kui_agent_lanes::sum_card_eid(base)));
    kui_ui::advance_test_clock(0.40);
    al_frame(al, ui, dl);
    assert(!has_node_eid(ui, kui_agent_lanes::sum_card_eid(base)));
}

// 6. Real `loading` shimmer skeleton, `empty` state, and `pro_app_tile` avatar fallback
fn test_loading_empty_and_avatar_fallback() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 200.0);
    defer kui_ui::set_test_clock(false);

    var al = kui_agent_lanes::new("al-states").with_loading(true);
    let base = kui_ui::eid_hash("al-states");
    al_frame(al, ui, dl);
    assert(has_node_eid(ui, kui_agent_lanes::loading_eid(base)));
    assert(ui.needs_redraw);
    let root_idx = find_node_idx(ui, base);
    assert(root_idx >= 0 && ui.nodes[root_idx].style.busy);

    // Toggle loading off, empty on
    al.set_loading(false);
    al.set_empty(true);
    al_frame(al, ui, dl);
    assert(!has_node_eid(ui, kui_agent_lanes::loading_eid(base)));
    assert(has_node_eid(ui, kui_agent_lanes::empty_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "No active agent lanes"));

    // Zero agents also renders empty state cleanly
    var no_ag: kui_agent_lanes::LaneAgent[..12] = [];
    var al_zero = kui_agent_lanes::new("al-zero").with_agents(no_ag);
    al_frame(al_zero, ui, dl);
    assert(has_node_eid(ui, kui_agent_lanes::empty_eid(kui_ui::eid_hash("al-zero"))));

    // Non-model avatar (`"slack"`, `"kense"`) falls back cleanly to `pro_app_tile` without crashing
    var mixed_agents: kui_agent_lanes::LaneAgent[..12] = [];
    mixed_agents.push(kui_agent_lanes::lane_agent_new("bot", "Slack Bot").with_avatar("slack"));
    mixed_agents.push(kui_agent_lanes::lane_agent_new("core", "Kense Core").with_avatar("kense"));
    var al_mix = kui_agent_lanes::new("al-mix").with_agents(mixed_agents).with_live(false);
    al_frame(al_mix, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Slack Bot"));
    assert(kui_ui::drawlist_has_text(dl, "Kense Core"));
}

// 7. Reduced-motion compliance for BOTH `ui.reduced_motion` and `kui::disabled_motion()`
fn test_reduced_motion_compliance() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 300.0);
    defer kui_ui::set_test_clock(false);
    defer { kui::theme_global_mut().reduced_motion = false; }

    // Case A: ui.reduced_motion = true
    ui.reduced_motion = true;
    var al = kui_agent_lanes::new("al-rm-a").with_live(true);
    al_frame(al, ui, dl);
    kui_ui::advance_test_clock(5.0);
    al_frame(al, ui, dl);
    assert(!ui.needs_redraw);
    assert(al.current_now_ms(true) == 1800000);

    // Case B: global theme reduced_motion (`kui::disabled_motion()`)
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    var al_b = kui_agent_lanes::new("al-rm-b").with_live(true);
    al_frame(al_b, ui, dl);
    kui_ui::advance_test_clock(5.0);
    al_frame(al_b, ui, dl);
    assert(!ui.needs_redraw);
}

// 8. Responsive Desktop 1280px & Mobile 390px layout + Dark mode & ZH i18n
fn test_responsive_desktop_mobile_dark_and_i18n() {
    var ui_d = kui_ui::Ui { .. };
    var ui_m = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui_d);
    kui::init(ui_m);
    ui_d.reduced_motion = true;
    ui_m.reduced_motion = true;
    kui_ui::set_test_clock(true, 400.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280x800: exact max_w 800.0, all 4 lanes, inline Reject & Approve visible
    var al_d = kui_agent_lanes::new("al-desk").with_live(false);
    let base_d = kui_ui::eid_hash("al-desk");
    al_frame(al_d, ui_d, dl, 1280.0, 800.0);
    al_frame(al_d, ui_d, dl, 1280.0, 800.0);
    let card_d = ui_d.bounds_of(kui_agent_lanes::card_eid(base_d));
    assert(abs(card_d.size.width - 800.0) < 1.5);
    assert(has_node_eid(ui_d, kui_agent_lanes::inline_approve_eid(base_d, "t-stripe")));
    assert(kui_ui::drawlist_has_text(dl, "Agents"));
    assert(kui_ui::drawlist_has_text(dl, "Last 30m"));
    assert(kui_ui::drawlist_has_text(dl, "Researcher"));
    assert(kui_ui::drawlist_has_text(dl, "Writer"));
    assert(kui_ui::drawlist_has_text(dl, "Reviewer"));
    assert(kui_ui::drawlist_has_text(dl, "Ops"));
    assert(kui_ui::drawlist_has_text(dl, "now"));

    // Mobile 390x844 (boxed 358px inside stage padding): ZERO 560px overflow!
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    ui_m.dark_mode = true;
    var al_m = kui_agent_lanes::new("al-mob").with_live(false);
    let base_m = kui_ui::eid_hash("al-mob");
    al_boxed_frame(al_m, ui_m, dl, 358.0, 390.0, 844.0);
    al_boxed_frame(al_m, ui_m, dl, 358.0, 390.0, 844.0);
    let card_m = ui_m.bounds_of(kui_agent_lanes::card_eid(base_m));
    assert(card_m.size.width <= 358.5);
    assert(card_m.origin.x + card_m.size.width <= 390.0);
    // On narrow mobile, t-stripe block width < 170 -> hides inline buttons and shows pulsing "Needs you" badge!
    assert(!has_node_eid(ui_m, kui_agent_lanes::inline_approve_eid(base_m, "t-stripe")));
    assert(kui_ui::drawlist_has_text(dl, "Needs you"));

    // Chinese localization check
    kui::set_ui_language(kui::UiLanguage.Chinese);
    ui_m.chinese = true;
    al_boxed_frame(al_m, ui_m, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "智能体泳道"));
    assert(kui_ui::drawlist_has_text(dl, "研究智能体"));
    assert(kui_ui::drawlist_has_text(dl, "写作智能体"));
    assert(kui_ui::drawlist_has_text(dl, "审查智能体"));
    assert(kui_ui::drawlist_has_text(dl, "运维智能体"));
    assert(kui_ui::drawlist_has_text(dl, "最近 30 分钟"));
    assert(kui_ui::drawlist_has_text(dl, "此刻"));
    kui::set_ui_language(kui::UiLanguage.English);
}

// 9. Session-isolated `demo(ui)` (`previews[16]` + `kui_ui::begin_demo`)
fn test_demo_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    ui0.reduced_motion = true;
    ui1.reduced_motion = true;
    kui_ui::set_test_clock(true, 500.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl);
    demo_frame(ui0, dl);
    demo_frame(ui1, dl);
    demo_frame(ui1, dl);

    let base0 = kui_ui::eid_hash("agent-lanes");
    let base1 = kui_ui::eid_hash("agent-lanes-1");

    assert(has_node_eid(ui0, kui_agent_lanes::inline_approve_eid(base0, "t-stripe")));
    assert(has_node_eid(ui1, kui_agent_lanes::inline_approve_eid(base1, "t-stripe")));

    // Approve t-stripe in Slot 0 -> Slot 0 becomes 3 running, 0 needs you
    click_eid(ui0, kui_agent_lanes::inline_approve_eid(base0, "t-stripe"));
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "3"));
    assert(!kui_ui::drawlist_has_text(dl, "needs you"));

    // Slot 1 remains completely untouched (2 running, 1 needs you)!
    demo_frame(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "2"));
    assert(kui_ui::drawlist_has_text(dl, "needs you"));
    assert(has_node_eid(ui1, kui_agent_lanes::inline_approve_eid(base1, "t-stripe")));

    // Fresh Ui on Slot 0 triggers `begin_demo` and resets Slot 0 cleanly back to 1 needs you!
    var ui0_fresh = kui_ui::Ui { .. };
    kui::init(ui0_fresh);
    ui0_fresh.preview_slot = 0;
    ui0_fresh.reduced_motion = true;
    demo_frame(ui0_fresh, dl);
    assert(kui_ui::drawlist_has_text(dl, "needs you"));
}

fn main() {
    test_agent_lanes_tracks_running_and_waiting_tasks_and_handles_inline_approvals();
    test_unique_ids_stop_propagation_and_same_frame_updates();
    test_multiple_tools_running_leading_edge_and_narrow_waiting_badge();
    test_summary_popover_open_run_and_keyboard_a11y();
    test_live_window_scrubber_spotlight_and_motion();
    test_loading_empty_and_avatar_fallback();
    test_reduced_motion_compliance();
    test_responsive_desktop_mobile_dark_and_i18n();
    test_demo_session_isolation();
}
