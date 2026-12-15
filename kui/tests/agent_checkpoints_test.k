// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `agent-checkpoints`:
//   1. Port of Rust unit test 1: `parent_links_open_parallel_lanes_and_dim_abandoned_branches`
//   2. Port of Rust unit test 2: `rewind_preserves_checkpoints_marks_running_stopped_and_branches`
//   3. Dynamic capacities: >4 rewinds (no 4-rewind bit-pack cap) & >16 checkpoints (no [16] panic)
//      + MAX_VISIBLE_ROWS=14 scroll container (`overflow_y_scroll`, `max_h(420.0)`)
//   4. Full public API builders (`with_title`, `with_task`, `with_checkpoints`, `with_head`,
//      `with_auto_branch_on_rewind`, `with_loading`, `with_empty`, `Checkpoint` optional parent/cost/
//      files/summary/duration/status/time/title_zh/icon) & typed `AgentCheckpointsEvent.Rewind`
//   5. Same-frame rewind (header count/cost & new branch on click frame) & same-frame inspector
//      open/fold/close (`#id`/file chips `font_mono()`, 22px close button, zero 1-frame stale)
//   6. Keyboard navigation (`Up`/`Down`/`Home`/`End`/`Return`/`Space`/`Escape`) & ARIA roles
//      (`Role.List`, `Role.ListItem`, `tab_index(0)`, `aria_label`)
//   7. Loading skeleton shimmer & Empty states (both `with_empty(true)` & empty checkpoints)
//   8. Motion & RAF gating: progressive edge draw-in (`sample_edge_points`), one-shot arrival glint
//      (stops RAF after 0.72s), `pro_shimmer_text` on Running title, `pro_spring_f32` gutter & height,
//      `pro_rolling_value`, `pro_fold` inspector disclosure
//   9. Strict reduced-motion compliance for BOTH `ui.reduced_motion` AND `kui::disabled_motion()`
//  10. Responsive Desktop 1280px & Mobile 390px layout (no >390px overflow, light/dark colors,
//      `pro_card_shadow`, light-mode Rewind `shadow_xs`, NO extra header Refresh button, EN/ZH)
//  11. Session-isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_checkpoints;

fn ac_frame(
    ac: kui_agent_checkpoints::AgentCheckpoints&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = ac.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn ac_boxed_frame(
    ac: kui_agent_checkpoints::AgentCheckpoints&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = ac.render(ui);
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
    let el = kui_agent_checkpoints::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return true; }
        idx += 1;
    }
    false
}

fn find_node_idx(ui: const kui_ui::Ui&, id: u64) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == id { return idx; }
        idx += 1;
    }
    -1
}

fn find_text_node_idx(ui: const kui_ui::Ui&, target: const u8[:]) -> i64 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].payload == kui_ui::NodePayloadKind.Text {
            let txt = ui.node_str(ui.nodes[idx].data_offset, ui.nodes[idx].data_len);
            if txt == target { return idx; }
        }
        idx += 1;
    }
    -1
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

// 1. Direct port of Rust `parent_links_open_parallel_lanes_and_dim_abandoned_branches`
fn test_parent_links_open_parallel_lanes_and_dim_abandoned_branches() {
    var items: kui_agent_checkpoints::Checkpoint[..96] = [];
    items.push(kui_agent_checkpoints::new("c1", "Read the brief").with_at_ms(9000));
    items.push(
        kui_agent_checkpoints::new("c2", "Built pricing")
            .with_parent("c1")
            .with_at_ms(64000),
    );
    items.push(
        kui_agent_checkpoints::new("c3", "Tests failing")
            .with_parent("c2")
            .with_status(kui_agent_checkpoints::CheckpointStatus.Failed),
    );
    items.push(
        kui_agent_checkpoints::new("c4", "Switched to Stripe Elements")
            .with_parent("c2")
            .with_status(kui_agent_checkpoints::CheckpointStatus.Running),
    );

    let graph = kui_agent_checkpoints::compute_checkpoint_graph(items, "c4");
    assert(graph.num_lanes == 2);
    assert(graph.nodes[0].lane == 0);
    assert(graph.nodes[1].lane == 0);
    assert(graph.nodes[2].lane == 0);
    assert(graph.nodes[3].lane == 1);
    assert(graph.nodes[3].attempt_badge == 2);

    // Ancestors of head ("c4") are c1 -> c2 -> c4; failed sibling c3 is off-branch.
    assert(graph.nodes[0].is_live);
    assert(graph.nodes[1].is_live);
    assert(!graph.nodes[2].is_live);
    assert(graph.nodes[3].is_live);
    assert(graph.nodes[3].is_head);
    assert(kui_agent_checkpoints::format_checkpoint_ms(9000) == "0:09");
    assert(kui_agent_checkpoints::format_checkpoint_ms(81000) == "1:21");
    assert(kui_agent_checkpoints::format_checkpoint_ms(3661000) == "1:01:01");
}

// 2. Direct port of Rust `rewind_preserves_checkpoints_marks_running_stopped_and_branches`
fn test_rewind_preserves_checkpoints_marks_running_stopped_and_branches() {
    kui::reset_theme();
    var items: kui_agent_checkpoints::Checkpoint[..96] = [];
    items.push(kui_agent_checkpoints::checkpoint_new("c1", "Read the brief"));
    items.push(kui_agent_checkpoints::checkpoint_new("c2", "Scaffolded page").with_parent("c1"));
    items.push(
        kui_agent_checkpoints::checkpoint_new("c3", "Drafting table")
            .with_parent("c2")
            .with_status(kui_agent_checkpoints::CheckpointStatus.Running),
    );

    var ac = kui_agent_checkpoints::new("test-checkpoints").with_checkpoints(items);
    assert(ac.checkpoints().len == 3);
    let head0, has0 = ac.head();
    assert(has0 && head0 == "c3");

    let branched, ok = ac.rewind_to("c1");
    assert(ok);
    assert(ac.checkpoints().len == 4);
    assert(ac.checkpoints()[2].status == kui_agent_checkpoints::CheckpointStatus.Stopped);
    let head1, has1 = ac.head();
    assert(has1 && head1 == branched);
    let par3, has_par3 = ac.checkpoints()[3].parent_id();
    assert(has_par3 && par3 == "c1");
    assert(ac.checkpoints()[3].status == kui_agent_checkpoints::CheckpointStatus.Running);

    // Typed Rewind event carries parent_id, new_head_id, attempt
    assert(ac.events().len == 1);
    match ac.events()[0] {
        Rewind ev => {
            assert(ev.parent_id == "c1");
            assert(ev.has_new_head && ev.new_head_id == branched);
            assert(ev.attempt == 2);
        },
    }
}

// 3. Dynamic capacities: >4 rewinds (no 4-rewind bit-pack cap) & >16 checkpoints (no [16] panic)
//    + scroll container (`MAX_VISIBLE_ROWS = 14`, `max_h(420.0)`, `overflow_y_scroll`)
fn test_many_rewinds_many_checkpoints_and_scroll_container() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Build 22 checkpoints (> 16!) to verify zero stack panic and scroll container activation
    var many: kui_agent_checkpoints::Checkpoint[..96] = [];
    var idx: i64 = 0;
    while idx < 22 {
        var cp = kui_agent_checkpoints::checkpoint_new(str("step-", idx), str("Completed step ", idx))
            .with_time((idx + 1) * 5000)
            .with_files((idx % 4) + 1)
            .with_cost(0.02);
        if idx > 0 {
            cp = cp.with_parent(str("step-", idx - 1));
        }
        if idx == 21 {
            cp = cp.with_status(kui_agent_checkpoints::CheckpointStatus.Running);
        }
        many.push(cp);
        idx += 1;
    }

    var ac = kui_agent_checkpoints::new("many-cp").with_checkpoints(many);
    assert(ac.checkpoints().len == 22);

    // Perform 7 consecutive rewinds (> 4!) across different & repeated parents
    let r1, ok1 = ac.rewind_to("step-2");
    let r2, ok2 = ac.rewind_to("step-2");
    let r3, ok3 = ac.rewind_to("step-5");
    let r4, ok4 = ac.rewind_to("step-10");
    let r5, ok5 = ac.rewind_to("step-15");
    let r6, ok6 = ac.rewind_to("step-2");
    let r7, ok7 = ac.rewind_to(r5);
    assert(ok1 && ok2 && ok3 && ok4 && ok5 && ok6 && ok7);
    assert(r1 == "c-rw-1");
    assert(r5 == "c-rw-5");
    assert(r6 == "c-rw-6");
    assert(r7 == "c-rw-7");
    assert(ac.checkpoints().len == 29);

    let g = kui_agent_checkpoints::compute_checkpoint_graph(ac.checkpoints(), ac.head_str());
    assert(g.nodes.len == 29);
    assert(g.num_lanes >= 6);
    assert(g.nodes[28].is_head && g.nodes[28].is_live);
    // Ancestors of r7 (parent r5 -> step-15 -> ... -> step-0) are live; step-21 is dimmed
    assert(g.nodes[0].is_live);
    assert(g.nodes[15].is_live);
    assert(!g.nodes[21].is_live);

    // Verify scroll container kicks in when rows > MAX_VISIBLE_ROWS (14), caps at 420px, and scrolls on wheel
    let base = kui_ui::eid_hash("many-cp");
    ac_frame(ac, ui, dl, 1280.0, 900.0);
    let list_idx = find_node_idx(ui, kui_agent_checkpoints::list_eid(base));
    assert(list_idx >= 0);
    assert(ui.nodes[list_idx].style.overflow_y == kui_ui::Overflow.Scroll);
    let list_b = ui.bounds_of(kui_agent_checkpoints::list_eid(base));
    assert(list_b.size.height <= 420.5 && list_b.size.height >= 418.0);
    move_mouse(ui, list_b.origin.x + list_b.size.width * 0.5, list_b.origin.y + list_b.size.height * 0.5);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseWheel, dy: -3.0, .. }, "");
    ac_frame(ac, ui, dl, 1280.0, 900.0);
    assert(ui.state_of(kui_agent_checkpoints::list_eid(base)).scroll_y > 1.0);

    // Verify full >= 64 checkpoint capacity without truncation or panic
    var sixty_four: kui_agent_checkpoints::Checkpoint[..96] = [];
    var k: i64 = 0;
    while k < 64 {
        var cp64 = kui_agent_checkpoints::checkpoint_new(str("n-", k), str("Snapshot ", k))
            .with_at_ms((k + 1) * 1000)
            .with_cost(0.01);
        if k > 0 { cp64 = cp64.with_parent(str("n-", k - 1)); }
        sixty_four.push(cp64);
        k += 1;
    }
    var ac64 = kui_agent_checkpoints::new("cp-64").with_checkpoints(sixty_four);
    assert(ac64.checkpoints().len == 64);
    let rw65, ok65 = ac64.rewind_to("n-10");
    let rw66, ok66 = ac64.rewind_to("n-20");
    assert(ok65 && ok66 && rw65 == "c-rw-1" && rw66 == "c-rw-2");
    assert(ac64.checkpoints().len == 66);
    let g66 = kui_agent_checkpoints::compute_checkpoint_graph(ac64.checkpoints(), ac64.head_str());
    assert(g66.nodes.len == 66 && g66.num_lanes == 3 && g66.nodes[65].is_head);
}

// 4. Full Public API Builders + `with_auto_branch_on_rewind(false)` + optional fields
fn test_builders_and_auto_branch_disabled() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 15.0);
    defer kui_ui::set_test_clock(false);

    var cps: kui_agent_checkpoints::Checkpoint[..96] = [];
    cps.push(
        kui_agent_checkpoints::checkpoint_new("a1", "Parsed schema")
            .with_duration(12000)
            .with_summary("Loaded 14 tables from Postgres"),
    );
    cps.push(
        kui_agent_checkpoints::checkpoint_new("a2", "Generated migration")
            .with_parent("a1")
            .with_time(28000)
            .with_files(2)
            .with_cost(0.09)
            .with_status(kui_agent_checkpoints::CheckpointStatus.Running),
    );

    var ac = kui_agent_checkpoints::new("custom-run")
        .with_title("Snapshots")
        .with_task("Migrate billing schema")
        .with_checkpoints(cps)
        .with_head("a2")
        .with_auto_branch_on_rewind(false);

    assert(ac.checkpoints()[0].has_duration && ac.checkpoints()[0].duration_ms == 12000);
    assert(ac.checkpoints()[0].has_at_ms && ac.checkpoints()[0].at_ms == 12000);
    assert(ac.checkpoints()[0].has_summary);
    assert(!ac.checkpoints()[0].has_cost);
    assert(!ac.checkpoints()[0].has_files);

    // Render and confirm custom title/task/cost appear
    let base = kui_ui::eid_hash("custom-run");
    ac_frame(ac, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Snapshots"));
    assert(kui_ui::drawlist_has_text(dl, "Migrate billing schema"));
    assert(kui_ui::drawlist_has_text(dl, "$0.09"));
    // Non-scrolling list when <= 14 rows
    let list_idx = find_node_idx(ui, kui_agent_checkpoints::list_eid(base));
    assert(list_idx >= 0 && ui.nodes[list_idx].style.overflow_y == kui_ui::Overflow.Hidden);

    // Rewind with auto_branch_on_rewind(false) does not append; moves head to "a1", stops "a2"
    let _, branched = ac.rewind_to("a1");
    assert(!branched);
    assert(ac.checkpoints().len == 2);
    assert(ac.head_str() == "a1");
    assert(ac.checkpoints()[1].status == kui_agent_checkpoints::CheckpointStatus.Stopped);
    assert(ac.events().len == 1);
    match ac.events()[0] {
        Rewind ev => {
            assert(ev.parent_id == "a1");
            assert(!ev.has_new_head);
            assert(ev.attempt == 2);
        },
    }

    // Clicking head row "a1" opens inspector showing optional summary
    ac_frame(ac, ui, dl);
    click_eid(ui, kui_agent_checkpoints::row_eid(base, "a1"));
    ac_frame(ac, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "#a1"));
    assert(kui_ui::drawlist_has_text(dl, "Loaded 14 tables from Postgres"));
}

// 5. Same-Frame Rewind, Hover Rewind Button (`shadow_xs`), & Same-Frame Inspector Open/Close + Mono Fonts
fn test_same_frame_rewind_and_inspector() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_checkpoints::new("sf-cp");
    let base = kui_ui::eid_hash("sf-cp");

    ac_frame(ac, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "4"));
    assert(kui_ui::drawlist_has_text(dl, "$0.24"));
    // Confirm NO extra Refresh button exists in header
    assert(!has_node_eid(ui, kui_ui::eid_index(base, 2)));

    // Hover row "c2" -> Rewind button appears on the SAME frame with light-mode shadow_xs
    hover_eid(ui, kui_agent_checkpoints::row_eid(base, "c2"));
    ac_frame(ac, ui, dl);
    assert(has_node_eid(ui, kui_agent_checkpoints::rw_btn_eid(base, "c2")));
    let rw_idx = find_node_idx(ui, kui_agent_checkpoints::rw_btn_eid(base, "c2"));
    assert(rw_idx >= 0 && ui.nodes[rw_idx].style.has_shadow);

    // Click Rewind button -> header count (5), cost ($0.32), "Attempt 2", "Stopped", and new row appear on THAT EXACT FRAME!
    click_eid(ui, kui_agent_checkpoints::rw_btn_eid(base, "c2"));
    ac_frame(ac, ui, dl);
    assert(ac.checkpoints().len == 5);
    assert(ac.head_str() == "c-rw-1");
    assert(kui_ui::drawlist_has_text(dl, "5"));
    assert(kui_ui::drawlist_has_text(dl, "$0.32"));
    assert(kui_ui::drawlist_has_text(dl, "Switched to Stripe Elements"));
    assert(kui_ui::drawlist_has_text(dl, "Attempt 2"));
    assert(kui_ui::drawlist_has_text(dl, "Stopped"));

    // Click head row "c-rw-1" -> inspector opens on the SAME frame with mono `#c-rw-1`, mono file chips, 22x22 close btn
    click_eid(ui, kui_agent_checkpoints::row_eid(base, "c-rw-1"));
    ac_frame(ac, ui, dl);
    assert(ac.has_expanded && ac.expanded_id == "c-rw-1");
    assert(has_node_eid(ui, kui_agent_checkpoints::close_insp_eid(base)));
    let close_b = ui.bounds_of(kui_agent_checkpoints::close_insp_eid(base));
    assert(abs(close_b.size.width - 22.0) < 0.5 && abs(close_b.size.height - 22.0) < 0.5);

    let id_node = find_text_node_idx(ui, "#c-rw-1");
    assert(id_node >= 0 && ui.nodes[id_node].style.font_family == kui_ui::FontFamily.Mono);
    let chip_node = find_text_node_idx(ui, "src/pricing/page.tsx");
    assert(chip_node >= 0 && ui.nodes[chip_node].style.font_family == kui_ui::FontFamily.Mono);

    // Click inspector Close button -> inspector closes immediately on the SAME frame (no 1-frame stale!)
    click_eid(ui, kui_agent_checkpoints::close_insp_eid(base));
    ac_frame(ac, ui, dl);
    assert(!ac.has_expanded);
    assert(!has_node_eid(ui, kui_agent_checkpoints::close_insp_eid(base)));
    assert(!kui_ui::drawlist_has_text(dl, "#c-rw-1"));

    // Click files button on "c4" -> opens inspector for "c4" WITHOUT triggering a rewind!
    move_mouse(ui, 5.0, 5.0);
    ac_frame(ac, ui, dl);
    // Moving pointer away hides Rewind button on non-head rows
    assert(ac.hovered_idx == -1);
    assert(!has_node_eid(ui, kui_agent_checkpoints::rw_btn_eid(base, "c2")));
    click_eid(ui, kui_agent_checkpoints::files_btn_eid(base, "c4"));
    ac_frame(ac, ui, dl);
    assert(ac.checkpoints().len == 5);
    assert(ac.has_expanded && ac.expanded_id == "c4");
    assert(kui_ui::drawlist_has_text(dl, "#c4"));
}

// 6. Keyboard Navigation (`Up`/`Down`/`Home`/`End`/`Return`/`Space`/`Escape`) & ARIA Roles
fn test_keyboard_and_aria() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var ac = kui_agent_checkpoints::new("kb-cp");
    let base = kui_ui::eid_hash("kb-cp");
    ac_frame(ac, ui, dl);

    // Verify ARIA roles & tab_index
    let list_idx = find_node_idx(ui, kui_agent_checkpoints::list_eid(base));
    assert(list_idx >= 0);
    assert(ui.nodes[list_idx].style.role == kgpui::Role.List);
    assert(ui.nodes[list_idx].style.tab_index == 0);
    let r0_idx = find_node_idx(ui, kui_agent_checkpoints::row_eid(base, "c1"));
    assert(r0_idx >= 0 && ui.nodes[r0_idx].style.role == kgpui::Role.ListItem);
    assert(ui.nodes[r0_idx].aria_len > 0);

    // Focus list container and navigate Up from head (idx 3 -> 2)
    ui.set_focus(kui_agent_checkpoints::list_eid(base), true);
    press_key(ui, "Up");
    ac_frame(ac, ui, dl);
    assert(ac.focused_idx == 2);
    assert(has_node_eid(ui, kui_agent_checkpoints::rw_btn_eid(base, "c3")));

    // Home -> idx 0
    press_key(ui, "Home");
    ac_frame(ac, ui, dl);
    assert(ac.focused_idx == 0);

    // Down -> idx 1
    press_key(ui, "Down");
    ac_frame(ac, ui, dl);
    assert(ac.focused_idx == 1);

    // Return -> rewinds to idx 1 ("c2") on SAME frame!
    press_key(ui, "Return");
    ac_frame(ac, ui, dl);
    assert(ac.checkpoints().len == 5);
    assert(ac.head_str() == "c-rw-1");

    // End -> idx 4 (the new head)
    press_key(ui, "End");
    ac_frame(ac, ui, dl);
    assert(ac.focused_idx == 4);

    // Space on head does not create spurious rewind; Up -> idx 3 -> Space rewinds to "c4"
    press_key(ui, "Space");
    ac_frame(ac, ui, dl);
    assert(ac.checkpoints().len == 5);

    press_key(ui, "Up");
    ac_frame(ac, ui, dl);
    assert(ac.focused_idx == 3);
    press_key(ui, "Space");
    ac_frame(ac, ui, dl);
    assert(ac.checkpoints().len == 6);
    assert(ac.head_str() == "c-rw-2");

    // Open inspector then Escape closes inspector first, second Escape clears keyboard focus
    click_eid(ui, kui_agent_checkpoints::row_eid(base, "c-rw-2"));
    ac_frame(ac, ui, dl);
    assert(ac.has_expanded);
    press_key(ui, "Escape");
    ac_frame(ac, ui, dl);
    assert(!ac.has_expanded);
    assert(ac.focused_idx >= 0);
    press_key(ui, "Escape");
    ac_frame(ac, ui, dl);
    assert(ac.focused_idx == -1);
}

// 7. Loading Skeleton & Empty States
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer {
        kui::set_ui_language(kui::UiLanguage.English);
        kui_ui::set_test_clock(false);
    }

    // Loading state renders header + 3 skeleton shimmer rows & requests RAF in normal motion
    var ac_load = kui_agent_checkpoints::new("cp-load").with_loading(true);
    let lbase = kui_ui::eid_hash("cp-load");
    ac_frame(ac_load, ui, dl);
    assert(has_node_eid(ui, kui_agent_checkpoints::loading_eid(lbase)));
    let root_l = find_node_idx(ui, lbase);
    assert(root_l >= 0 && ui.nodes[root_l].style.busy);
    assert(ui.needs_redraw);

    // Reduced motion halts loading RAF
    ui.reduced_motion = true;
    ac_frame(ac_load, ui, dl);
    assert(!ui.needs_redraw);

    // Explicit empty state (`with_empty(true)`)
    var ac_empty = kui_agent_checkpoints::new("cp-empty").with_empty(true);
    let ebase = kui_ui::eid_hash("cp-empty");
    ac_frame(ac_empty, ui, dl);
    assert(has_node_eid(ui, kui_agent_checkpoints::empty_eid(ebase)));
    assert(kui_ui::drawlist_has_text(dl, "No checkpoints yet"));
    assert(kui_ui::drawlist_has_text(dl, "$0.00"));
    assert(!ui.needs_redraw);

    // Empty checkpoints slice also shows empty state
    var none_cps: kui_agent_checkpoints::Checkpoint[..96] = [];
    var ac_zero = kui_agent_checkpoints::new("cp-zero").with_checkpoints(none_cps);
    let zbase = kui_ui::eid_hash("cp-zero");
    ac_frame(ac_zero, ui, dl);
    assert(has_node_eid(ui, kui_agent_checkpoints::empty_eid(zbase)));

    // Chinese empty state localization
    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    ac_frame(ac_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无检查点"));
}

// 8. Motion & RAF Gating: Edge Draw-In, One-Shot Arrival Glint, Gutter/Height Springs, Running Shimmer, Inspector Fold
fn test_motion_edge_draw_in_springs_and_raf_gating() {
    // Unit-test `sample_edge_points` progressive sampling
    let s0 = kui_agent_checkpoints::sample_edge_points(22.0, 15.0, 36.0, 105.0, 0.0);
    assert(s0.pts.len == 0);
    let s_mid = kui_agent_checkpoints::sample_edge_points(22.0, 15.0, 36.0, 105.0, 0.5);
    assert(s_mid.pts.len >= 2);
    let last_mid = s_mid.pts[s_mid.pts.len - 1];
    assert(last_mid.y > 15.0 && last_mid.y < 105.0);
    let s_full = kui_agent_checkpoints::sample_edge_points(22.0, 15.0, 36.0, 105.0, 1.0);
    assert(s_full.pts.len >= 36);
    let last_full = s_full.pts[s_full.pts.len - 1];
    assert(abs(last_full.x - 36.0) < 0.01 && abs(last_full.y - 105.0) < 0.01);

    // Straight vertical edge sampling
    let sv = kui_agent_checkpoints::sample_edge_points(22.0, 15.0, 22.0, 45.0, 0.5);
    assert(sv.pts.len >= 2);
    assert(abs(sv.pts[sv.pts.len - 1].x - 22.0) < 0.01);
    assert(abs(sv.pts[sv.pts.len - 1].y - 30.0) < 0.5);

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    // All-Done checkpoints should NOT request RAF infinitely (NO infinite head ring pulse!)
    var done_cps: kui_agent_checkpoints::Checkpoint[..96] = [];
    done_cps.push(kui_agent_checkpoints::checkpoint_new("d1", "First").with_at_ms(5000));
    done_cps.push(kui_agent_checkpoints::checkpoint_new("d2", "Second").with_parent("d1").with_at_ms(12000));
    var ac_done = kui_agent_checkpoints::new("done-cp").with_checkpoints(done_cps);
    ac_frame(ac_done, ui, dl);
    assert(!ui.needs_redraw);

    // Running head calls `pro_shimmer_text` -> requests RAF in normal motion
    var ac = kui_agent_checkpoints::new("mot-cp");
    let base = kui_ui::eid_hash("mot-cp");
    ac_frame(ac, ui, dl);
    assert(ui.needs_redraw);
    let h0 = ui.bounds_of(kui_agent_checkpoints::list_eid(base)).size.height;
    assert(abs(h0 - 130.0) < 1.0);

    // Trigger rewind at t=50.0 -> frame 1 starts springs, then t+0.06s samples mid-flight!
    let _, ok = ac.rewind_to("c2");
    assert(ok);
    ac_frame(ac, ui, dl);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.06);
    ac_frame(ac, ui, dl);
    assert(ui.needs_redraw);
    let h_mid = ui.bounds_of(kui_agent_checkpoints::list_eid(base)).size.height;
    assert(h_mid > 130.5 && h_mid < 159.5);
    let r0_mid = find_node_idx(ui, kui_agent_checkpoints::row_eid(base, "c1"));
    assert(r0_mid >= 0);
    let g_mid = ui.nodes[r0_mid].style.padding.left;
    assert(g_mid > 38.2 && g_mid < 51.8);

    // Advance past animation window (t+1.5s) -> springs settle at 52px gutter & 160px height
    kui_ui::advance_test_clock(1.5);
    // Mark new head Done so we can verify one-shot arrival glint STOPS requesting RAF!
    ac.items[4].status = kui_agent_checkpoints::CheckpointStatus.Done;
    ac_frame(ac, ui, dl);
    ac_frame(ac, ui, dl);
    let h_end = ui.bounds_of(kui_agent_checkpoints::list_eid(base)).size.height;
    assert(abs(h_end - 160.0) < 1.0);
    let r0_end = find_node_idx(ui, kui_agent_checkpoints::row_eid(base, "c1"));
    assert(r0_end >= 0 && abs(ui.nodes[r0_end].style.padding.left - 52.0) < 0.5);
    assert(!ui.needs_redraw);

    // Smooth `pro_fold` inspector height transition when clicking head row
    let card_h_closed = ui.bounds_of(kui_agent_checkpoints::card_eid(base)).size.height;
    click_eid(ui, kui_agent_checkpoints::row_eid(base, "c-rw-1"));
    ac_frame(ac, ui, dl);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.08);
    ac_frame(ac, ui, dl);
    let card_h_mid = ui.bounds_of(kui_agent_checkpoints::card_eid(base)).size.height;
    assert(card_h_mid > card_h_closed + 4.0);
    kui_ui::advance_test_clock(1.0);
    ac_frame(ac, ui, dl);
    let card_h_open = ui.bounds_of(kui_agent_checkpoints::card_eid(base)).size.height;
    assert(card_h_open > card_h_mid);
}

// 9. Strict Reduced-Motion Compliance (both `kui::disabled_motion()` AND `ui.reduced_motion`)
fn test_reduced_motion_compliance() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    // Enable global theme `reduced_motion` (`kui::disabled_motion() == true`) while `ui.reduced_motion == false`!
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    kui_ui::set_test_clock(true, 70.0);
    defer {
        kui::reset_theme();
        kui_ui::set_test_clock(false);
    }

    var ac = kui_agent_checkpoints::new("rm-cp");
    let base = kui_ui::eid_hash("rm-cp");
    // Even with a `Running` checkpoint, `disabled_motion()` suppresses shimmer RAF
    ac_frame(ac, ui, dl);
    assert(!ui.needs_redraw);

    // Rewind snaps gutter (52px) & list height (160px) immediately with ZERO RAF!
    let _, ok = ac.rewind_to("c2");
    assert(ok);
    ac_frame(ac, ui, dl);
    assert(!ui.needs_redraw);
    let h_snap = ui.bounds_of(kui_agent_checkpoints::list_eid(base)).size.height;
    assert(abs(h_snap - 160.0) < 1.0);
    let r0_snap = find_node_idx(ui, kui_agent_checkpoints::row_eid(base, "c1"));
    assert(r0_snap >= 0 && abs(ui.nodes[r0_snap].style.padding.left - 52.0) < 0.5);

    // Inspector open & close snap immediately with ZERO RAF
    click_eid(ui, kui_agent_checkpoints::row_eid(base, "c-rw-1"));
    ac_frame(ac, ui, dl);
    assert(has_node_eid(ui, kui_agent_checkpoints::close_insp_eid(base)));
    assert(!ui.needs_redraw);

    click_eid(ui, kui_agent_checkpoints::close_insp_eid(base));
    ac_frame(ac, ui, dl);
    assert(!has_node_eid(ui, kui_agent_checkpoints::close_insp_eid(base)));
    assert(!ui.needs_redraw);
}

// 10. Responsive Desktop 1280px & Mobile 390px Layout, Light/Dark, Shadows, Typography & EN/ZH
fn test_responsive_desktop_mobile_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 80.0);
    defer {
        kui::reset_theme();
        kui::set_ui_language(kui::UiLanguage.English);
        kui_ui::set_test_clock(false);
    }

    // Desktop 1280px (Light mode)
    var ac = kui_agent_checkpoints::new("resp-cp");
    let base = kui_ui::eid_hash("resp-cp");
    ac_frame(ac, ui, dl, 1280.0, 800.0);

    let desk_card = ui.bounds_of(kui_agent_checkpoints::card_eid(base));
    assert(desk_card.size.width <= 480.5 && desk_card.size.width >= 478.0);
    // Centered horizontally in 1280px viewport
    assert(abs((desk_card.origin.x + desk_card.size.width * 0.5) - 640.0) < 2.0);
    let card_idx = find_node_idx(ui, kui_agent_checkpoints::card_eid(base));
    assert(card_idx >= 0 && ui.nodes[card_idx].style.has_shadow);

    // Exact typography sizes: task=13, title=13, files=11.5, time=12
    let task_idx = find_text_node_idx(ui, "Ship the pricing page");
    assert(task_idx >= 0 && abs(ui.nodes[task_idx].style.text_size - 13.0) < 0.05);
    let title_idx = find_text_node_idx(ui, "Read the brief");
    assert(title_idx >= 0 && abs(ui.nodes[title_idx].style.text_size - 13.0) < 0.05);
    let files_idx = find_text_node_idx(ui, "4 files");
    assert(files_idx >= 0 && abs(ui.nodes[files_idx].style.text_size - 11.5) < 0.05);
    let time_idx = find_text_node_idx(ui, "1:21");
    assert(time_idx >= 0 && abs(ui.nodes[time_idx].style.text_size - 12.0) < 0.05);

    // Mobile 390px (AffectProStage 358px inner container, Dark mode) -> ZERO overflow!
    var ui_mob = kui_ui::Ui { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui_mob);
    ui_mob.dark_mode = true;
    ui_mob.reduced_motion = true;
    var ac_mob = kui_agent_checkpoints::new("mob-cp");
    let mbase = kui_ui::eid_hash("mob-cp");
    ac_boxed_frame(ac_mob, ui_mob, dl, 358.0, 390.0, 844.0);

    let mob_card = ui_mob.bounds_of(kui_agent_checkpoints::card_eid(mbase));
    assert(mob_card.size.width <= 358.5 && mob_card.size.width > 300.0);
    assert(mob_card.origin.x + mob_card.size.width <= 358.5);

    // Even after 2 parallel rewinds on mobile (3 lanes, Attempt/Stopped pills, Running shimmer),
    // card width stays <= 358px and every row keeps exact 30px height!
    let _, mob_rw1 = ac_mob.rewind_to("c2");
    let _, mob_rw2 = ac_mob.rewind_to("c1");
    assert(mob_rw1 && mob_rw2);
    ac_boxed_frame(ac_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    let mob_card2 = ui_mob.bounds_of(kui_agent_checkpoints::card_eid(mbase));
    assert(mob_card2.size.width <= 358.5);
    let mob_head_row = ui_mob.bounds_of(kui_agent_checkpoints::row_eid(mbase, "c-rw-2"));
    assert(abs(mob_head_row.size.height - 30.0) < 0.5);

    // Chinese localization renders translated heading, task, and checkpoint titles
    ui_mob.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    ac_boxed_frame(ac_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "检查点"));
    assert(kui_ui::drawlist_has_text(dl, "上线定价页面"));
    assert(kui_ui::drawlist_has_text(dl, "阅读需求简报"));
    assert(kui_ui::drawlist_has_text(dl, "4 个文件"));
    assert(kui_ui::drawlist_has_text(dl, "已停止"));
}

// 11. Session-Isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo`)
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
    kui_ui::set_test_clock(true, 90.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl);
    demo_frame(ui1, dl);

    let base0 = kui_ui::eid_hash("agent-checkpoints");
    let base1 = kui_ui::eid_hash("agent-checkpoints-1");
    assert(has_node_eid(ui0, kui_agent_checkpoints::row_eid(base0, "c4")));
    assert(has_node_eid(ui1, kui_agent_checkpoints::row_eid(base1, "c4")));

    // Rewind slot 0 by clicking row "c2"
    click_eid(ui0, kui_agent_checkpoints::row_eid(base0, "c2"));
    demo_frame(ui0, dl);
    assert(has_node_eid(ui0, kui_agent_checkpoints::row_eid(base0, "c-rw-1")));
    assert(kui_ui::drawlist_has_text(dl, "$0.32"));

    // Slot 1 must remain completely untouched at 4 checkpoints & $0.24!
    demo_frame(ui1, dl);
    assert(!has_node_eid(ui1, kui_agent_checkpoints::row_eid(base1, "c-rw-1")));
    assert(kui_ui::drawlist_has_text(dl, "$0.24"));

    // Fresh Ui on slot 0 resets cleanly via `begin_demo`!
    var ui0_fresh = kui_ui::Ui { .. };
    kui::init(ui0_fresh);
    ui0_fresh.preview_slot = 0;
    ui0_fresh.reduced_motion = true;
    demo_frame(ui0_fresh, dl);
    assert(!has_node_eid(ui0_fresh, kui_agent_checkpoints::row_eid(base0, "c-rw-1")));
    assert(kui_ui::drawlist_has_text(dl, "$0.24"));
}

fn main() {
    test_parent_links_open_parallel_lanes_and_dim_abandoned_branches();
    test_rewind_preserves_checkpoints_marks_running_stopped_and_branches();
    test_many_rewinds_many_checkpoints_and_scroll_container();
    test_builders_and_auto_branch_disabled();
    test_same_frame_rewind_and_inspector();
    test_keyboard_and_aria();
    test_loading_and_empty_states();
    test_motion_edge_draw_in_springs_and_raf_gating();
    test_reduced_motion_compliance();
    test_responsive_desktop_mobile_and_i18n();
    test_demo_session_isolation();
}
