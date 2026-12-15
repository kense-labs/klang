// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `project-card`:
//   1. Port of Rust unit test 1: `polar_ring_hit_test_maps_all_five_segments_around_clock`
//      + exact 7.0..=17.5 radius boundaries & dynamic segment counts (0, 1, 5, 8)
//   2. Port of Rust unit test 2: `subtask_ticks_status_picker_and_member_filter_sync`
//      + dynamic tasks & members (no hardcoded 5-bit mask or 3-member cap) + typed events
//   3. Builders (`with_title`, `with_due`, `with_status`, `with_members`, `with_tasks`,
//      `with_action_label`, `with_trigger`, `with_default_open`, `with_loading`, `with_empty`),
//      Open action floating `pro_timed_toast` without overwriting footer caption
//   4. Hover-to-unfold (`Hover` vs `Click` trigger), click pin, full 3-step `"Escape"` cascade,
//      keyboard `"Return"`/`"Space"` activation & `.tab_index(0)` + focus ring
//   5. `pro_fold` body & status picker height+opacity springs, `pro_pill_indicator`,
//      per-segment `pro_spring_f32` (`seg-d`, `seg-w`, `seg-a`), `pro_rolling_value`,
//      `pro_swap_label`, circular `pro_check_draw`, keyed `pro_spring_bar_keyed`,
//      always-mounted trailing subtask avatar (zero text width jump), 3-way cross-links
//   6. Loading skeleton & `ProIcon.ProjectFolder` empty state
//   7. Reduced-motion compliance for BOTH `ui.reduced_motion` and `kui::disabled_motion()`
//   8. Responsive Desktop 1280px, Mobile 390px, Narrow `< 290px` breakpoint, Light/Dark & ZH i18n
//   9. Session-isolated `demo(ui)` (`previews[16]` + `begin_demo` + `.with_default_open(true)`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.project_card;

fn pc_frame(
    pc: kui_project_card::ProjectCard&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = pc.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn pc_boxed_frame(
    pc: kui_project_card::ProjectCard&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = pc.render(ui);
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
    let el = kui_project_card::demo(ui);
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

// 1. Direct port of Rust `polar_ring_hit_test_maps_all_five_segments_around_clock`
fn test_polar_ring_hit_test_maps_all_five_segments_around_clock() {
    // Segment 0 starts at top (-90 deg -> slightly clockwise, e.g. (+4, -12))
    assert(kui_project_card::hit_test_ring_segment(4.0, -12.0, 5) == 0);
    // Right-lower quadrant -> segment 1
    assert(kui_project_card::hit_test_ring_segment(12.0, 4.0, 5) == 1);
    // Bottom -> segment 2
    assert(kui_project_card::hit_test_ring_segment(0.0, 12.5, 5) == 2);
    // Left-lower quadrant -> segment 3
    assert(kui_project_card::hit_test_ring_segment(-12.0, 4.0, 5) == 3);
    // Top-left quadrant -> segment 4
    assert(kui_project_card::hit_test_ring_segment(-4.0, -12.0, 5) == 4);
    // Center deadzone returns -1 (None)
    assert(kui_project_card::hit_test_ring_segment(1.0, 1.0, 5) == -1);

    // Exact Rust radius boundaries: 7.0..=17.5
    assert(kui_project_card::hit_test_ring_segment(6.9, 0.0, 5) == -1);
    assert(kui_project_card::hit_test_ring_segment(7.0, 0.0, 5) == 1);
    assert(kui_project_card::hit_test_ring_segment(17.5, 0.0, 5) == 1);
    assert(kui_project_card::hit_test_ring_segment(17.6, 0.0, 5) == -1);

    // Dynamic counts (0, 1, 8)
    assert(kui_project_card::hit_test_ring_segment(0.0, 12.5, 0) == -1);
    assert(kui_project_card::hit_test_ring_segment(0.0, 12.5, 1) == 0);
    assert(kui_project_card::hit_test_ring_segment(1.0, -12.0, 8) == 0);
    assert(kui_project_card::hit_test_ring_segment(0.0, 12.5, 8) == 4);
    assert(kui_project_card::hit_test_ring_segment(-1.0, -12.0, 8) == 7);
}

// 2. Direct port of Rust `subtask_ticks_status_picker_and_member_filter_sync` + dynamic lists
fn test_subtask_ticks_status_picker_and_member_filter_sync() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);

    var pc = kui_project_card::new("pc-test");
    // Rust ::new defaults to pinned_open = false, Hover trigger, OnTrack, 3 of 5 done
    assert(!pc.is_open());
    let done0, total0 = pc.progress_counts();
    assert(done0 == 3 && total0 == 5);
    assert(pc.status() == kui_project_card::ProjectStatus.OnTrack);
    assert(pc.tasks().len == 5);
    assert(pc.members().len == 3);

    pc.toggle_task(3);
    let done1, total1 = pc.progress_counts();
    assert(done1 == 4 && total1 == 5);
    assert(pc.events().len == 1);
    match pc.events()[0] {
        TaskToggled ev => {
            assert(ev.id == "invites");
            assert(ev.done);
            assert(ev.tasks.len == 5);
        },
        _ => { assert(false); },
    }

    pc.set_status(kui_project_card::ProjectStatus.AtRisk);
    assert(pc.status() == kui_project_card::ProjectStatus.AtRisk);
    assert(pc.events().len == 2);
    match pc.events()[1] {
        StatusChanged ev => { assert(ev.status == kui_project_card::ProjectStatus.AtRisk); },
        _ => { assert(false); },
    }

    pc.toggle_member_pin("Mara");
    let flt1, has1 = pc.active_member_filter();
    assert(has1 && flt1 == "Mara");
    match pc.events()[2] {
        AssigneeFilterChanged ev => { assert(ev.has_member && ev.member == "Mara"); },
        _ => { assert(false); },
    }

    pc.toggle_member_pin("Mara");
    let _, has2 = pc.active_member_filter();
    assert(!has2);
    match pc.events()[3] {
        AssigneeFilterChanged ev => { assert(!ev.has_member); },
        _ => { assert(false); },
    }

    // Dynamic list support: 8 subtasks & 4 custom members (no 5-bit mask or 3-member hardcoding!)
    var custom_tasks: kui_project_card::ProjectSubtask[..24] = [];
    var i: i64 = 0;
    while i < 8 {
        let who: const u8[:] = if i % 4 == 0 { "Alice" } else if i % 4 == 1 { "Bob" } else if i % 4 == 2 { "Cara" } else { "Dan" };
        custom_tasks.push(
            kui_project_card::subtask_new(str("t", i), str("Milestone ", i))
                .with_done(i < 5)
                .with_assignee(who)
        );
        i += 1;
    }
    let names: const u8[:][4] = ["Alice", "Bob", "Cara", "Dan"];
    var pc_dyn = kui_project_card::new("pc-dyn")
        .with_members(names)
        .with_tasks(custom_tasks);
    assert(pc_dyn.members().len == 4);
    assert(pc_dyn.tasks().len == 8);
    let d_dyn, t_dyn = pc_dyn.progress_counts();
    assert(d_dyn == 5 && t_dyn == 8);
    pc_dyn.toggle_task(7);
    let d_dyn2, t_dyn2 = pc_dyn.progress_counts();
    assert(d_dyn2 == 6 && t_dyn2 == 8);

    // Also verify ProjectMember slice overload of with_members
    var mlist: kui_project_card::ProjectMember[..16] = [];
    mlist.push(kui_project_card::member_new("Lin"));
    mlist.push(kui_project_card::member_new("Nora"));
    let pc_m = kui_project_card::new("pc-m").with_members(mlist);
    assert(pc_m.members().len == 2);
    assert(pc_m.members()[0].name == "Lin" && pc_m.members()[1].name == "Nora");
}

// 3. Builders, ActionClicked event & floating pro_timed_toast (never overwrites footer caption!)
fn test_builders_and_action_toast() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var pc = kui_project_card::new("pc-build")
        .with_title("Q4 billing migration")
        .with_due("Nov 12")
        .with_status(kui_project_card::ProjectStatus.Completed)
        .with_action_label("Inspect")
        .with_default_open(true);
    let base = kui_ui::eid_hash("pc-build");

    pc_frame(pc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Q4 billing migration"));
    assert(kui_ui::drawlist_has_text(dl, "Due Nov 12"));
    assert(kui_ui::drawlist_has_text(dl, "Completed"));
    assert(kui_ui::drawlist_has_text(dl, "Inspect"));
    assert(kui_ui::drawlist_has_text(dl, "2 left"));
    assert(!has_node_eid(ui, kui_project_card::toast_eid(base)));

    // Click Open/Inspect CTA -> emits ActionClicked + shows floating pro_timed_toast, footer stays "2 left"
    click_eid(ui, kui_project_card::open_action_eid(base));
    pc_frame(pc, ui, dl);
    assert(pc.events().len == 1);
    match pc.events()[0] {
        ActionClicked => {},
        _ => { assert(false); },
    }
    assert(has_node_eid(ui, kui_project_card::toast_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "Opened Q4 billing migration"));
    // Footer caption must remain "2 left" (NOT rewritten to "Opened ...")
    assert(kui_ui::drawlist_has_text(dl, "2 left"));

    // Toast expires cleanly after 2.6s
    kui_ui::advance_test_clock(3.0);
    pc_frame(pc, ui, dl);
    assert(!has_node_eid(ui, kui_project_card::toast_eid(base)));
    assert(!ui.needs_redraw);
}

// 4. Hover-to-unfold, Click trigger, 3-step "Escape" cascade & keyboard Return/Space
fn test_hover_unfold_click_trigger_escape_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    // Default Hover trigger starts closed
    var pc = kui_project_card::new("pc-hov");
    let base = kui_ui::eid_hash("pc-hov");
    pc_frame(pc, ui, dl);
    assert(!pc.is_open());
    assert(!has_node_eid(ui, kui_project_card::open_action_eid(base)));

    // Hovering card header unfolds automatically and emits OpenChanged(true)
    hover_eid(ui, kui_project_card::head_eid(base));
    pc_frame(pc, ui, dl);
    assert(pc.is_open());
    assert(has_node_eid(ui, kui_project_card::open_action_eid(base)));
    assert(pc.events().len == 1);
    match pc.events()[0] {
        OpenChanged ev => { assert(ev.open); },
        _ => { assert(false); },
    }

    // Moving mouse outside card folds it back closed
    move_mouse(ui, 5.0, 5.0);
    pc_frame(pc, ui, dl);
    assert(!pc.is_open());
    assert(!has_node_eid(ui, kui_project_card::open_action_eid(base)));

    // Hover then click header pins open; moving mouse outside keeps it open!
    hover_eid(ui, kui_project_card::head_eid(base));
    pc_frame(pc, ui, dl);
    click_eid(ui, kui_project_card::head_eid(base));
    pc_frame(pc, ui, dl);
    move_mouse(ui, 5.0, 5.0);
    pc_frame(pc, ui, dl);
    assert(pc.is_open());
    assert(has_node_eid(ui, kui_project_card::open_action_eid(base)));

    // Open status picker & pin Mara, then verify 3-step "Escape" cascade!
    click_eid(ui, kui_project_card::status_pill_eid(base));
    pc_frame(pc, ui, dl);
    assert(pc.status_picker_open);
    assert(has_node_eid(ui, kui_project_card::status_opt_eid(base, kui_project_card::ProjectStatus.AtRisk)));

    click_eid(ui, kui_project_card::member_btn_eid(base, 0)); // Mara
    pc_frame(pc, ui, dl);
    let flt_m, has_m = pc.active_member_filter();
    assert(has_m && flt_m == "Mara");

    // Keep mouse inside card while pressing Escape to test hover suppression!
    hover_eid(ui, kui_project_card::head_eid(base));
    pc_frame(pc, ui, dl);

    // Escape #1: closes status picker only
    press_key(ui, "Escape");
    pc_frame(pc, ui, dl);
    assert(!pc.status_picker_open);
    assert(pc.has_pinned_member);
    assert(pc.is_open());

    // Escape #2: clears pinned member only
    press_key(ui, "Escape");
    pc_frame(pc, ui, dl);
    assert(!pc.has_pinned_member);
    assert(pc.is_open());

    // Escape #3: folds card closed AND suppresses re-open while pointer remains stationary!
    press_key(ui, "Escape");
    pc_frame(pc, ui, dl);
    assert(!pc.is_open());
    pc_frame(pc, ui, dl);
    assert(!pc.is_open());

    // Leaving card and re-entering re-enables hover-unfold
    move_mouse(ui, 5.0, 5.0);
    pc_frame(pc, ui, dl);
    hover_eid(ui, kui_project_card::head_eid(base));
    pc_frame(pc, ui, dl);
    assert(pc.is_open());

    // Click trigger ignores hover and toggles only on click or Return/Space
    var ui_c = kui_ui::Ui { .. };
    kui::init(ui_c);
    ui_c.reduced_motion = true;
    var pc_click = kui_project_card::new("pc-click")
        .with_trigger(kui_project_card::ProjectCardTrigger.Click);
    let cbase = kui_ui::eid_hash("pc-click");
    pc_frame(pc_click, ui_c, dl);
    assert(!pc_click.is_open());

    hover_eid(ui_c, kui_project_card::head_eid(cbase));
    pc_frame(pc_click, ui_c, dl);
    assert(!pc_click.is_open());

    // Verify tab_index(0) & focus_ring on head-toggle and Return/Space activation!
    let head_node = find_node_idx(ui_c, kui_project_card::head_eid(cbase));
    assert(head_node >= 0);
    assert(ui_c.nodes[head_node].style.tab_index == 0);
    assert(ui_c.nodes[head_node].style.has_focus_ring);

    ui_c.set_focus(kui_project_card::head_eid(cbase), true);
    press_key(ui_c, "Return");
    pc_frame(pc_click, ui_c, dl);
    assert(pc_click.is_open());

    // Keyboard Space on focused subtask row toggles completion
    let row_id = kui_project_card::subtask_row_eid(cbase, "invites");
    let row_node = find_node_idx(ui_c, row_id);
    assert(row_node >= 0 && ui_c.nodes[row_node].style.tab_index == 0 && ui_c.nodes[row_node].style.has_focus_ring);
    ui_c.set_focus(row_id, true);
    press_key(ui_c, "Space");
    pc_frame(pc_click, ui_c, dl);
    let d_k, _ = pc_click.progress_counts();
    assert(d_k == 4);

    // Space on focused head-toggle closes again
    ui_c.set_focus(kui_project_card::head_eid(cbase), true);
    press_key(ui_c, "Space");
    pc_frame(pc_click, ui_c, dl);
    assert(!pc_click.is_open());
}

// 5. pro_fold body & status picker springs, circular check, ring segment hit/springs, zero text width jump
fn test_pro_fold_motion_ring_springs_and_cross_links() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var pc = kui_project_card::new("pc-anim");
    let base = kui_ui::eid_hash("pc-anim");

    // Frame 1: closed card
    pc_frame(pc, ui, dl);
    let closed_h = ui.bounds_of(kui_project_card::card_eid(base)).size.height;
    assert(closed_h > 50.0 && closed_h < 80.0);

    // Click header to open -> pro_fold animates height & opacity smoothly over 0.24s!
    click_eid(ui, kui_project_card::head_eid(base));
    pc_frame(pc, ui, dl);
    assert(pc.is_open());
    assert(ui.needs_redraw);

    // Mid-fold (t = 0.08s): card height strictly between closed & full expanded height!
    kui_ui::advance_test_clock(0.08);
    pc_frame(pc, ui, dl);
    let mid_h = ui.bounds_of(kui_project_card::card_eid(base)).size.height;
    assert(ui.needs_redraw);

    // Settled (t = 0.80s): full height reached!
    kui_ui::advance_test_clock(0.72);
    pc_frame(pc, ui, dl);
    let open_h = ui.bounds_of(kui_project_card::card_eid(base)).size.height;
    assert(mid_h > closed_h + 5.0);
    assert(mid_h < open_h - 5.0);

    // Status picker pro_fold smooth height animation
    click_eid(ui, kui_project_card::status_pill_eid(base));
    pc_frame(pc, ui, dl);
    assert(pc.status_picker_open);
    kui_ui::advance_test_clock(0.07);
    pc_frame(pc, ui, dl);
    let picker_mid_h = ui.bounds_of(kui_project_card::card_eid(base)).size.height;
    kui_ui::advance_test_clock(0.80);
    pc_frame(pc, ui, dl);
    let picker_open_h = ui.bounds_of(kui_project_card::card_eid(base)).size.height;
    assert(picker_mid_h > open_h + 2.0);
    assert(picker_mid_h < picker_open_h - 2.0);

    // Verify status picker pro_pill_indicator mounts and glides across options when switching status
    let strip_idx = find_node_idx(ui, kui_project_card::status_strip_eid(base));
    assert(strip_idx >= 0);
    let pill_idx = ui.nodes[strip_idx].first_child as i64;
    assert(pill_idx >= 0);
    let pill_x_on_track = ui.nodes[pill_idx].layout_bounds.origin.x;

    // Click AtRisk inside status picker -> updates status + picker closes
    click_eid(ui, kui_project_card::status_opt_eid(base, kui_project_card::ProjectStatus.AtRisk));
    pc_frame(pc, ui, dl);
    assert(pc.status() == kui_project_card::ProjectStatus.AtRisk);
    assert(!pc.status_picker_open);
    // Re-open picker briefly to confirm pro_pill_indicator tracks AtRisk bounds cleanly
    click_eid(ui, kui_project_card::status_pill_eid(base));
    pc_frame(pc, ui, dl);
    kui_ui::advance_test_clock(0.60);
    pc_frame(pc, ui, dl);
    let strip_idx2 = find_node_idx(ui, kui_project_card::status_strip_eid(base));
    assert(strip_idx2 >= 0);
    let pill_idx2 = ui.nodes[strip_idx2].first_child as i64;
    assert(pill_idx2 >= 0);
    assert(ui.nodes[pill_idx2].layout_bounds.origin.x > pill_x_on_track + 10.0);
    // Close picker via Escape
    press_key(ui, "Escape");
    pc_frame(pc, ui, dl);
    kui_ui::advance_test_clock(0.80);
    pc_frame(pc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "At risk"));

    // Verify keyed inline progress bar (`h = 2.5, r = 1.25`) is present
    let row0_id = kui_project_card::subtask_row_eid(base, "welcome");
    let row0_idx = find_node_idx(ui, row0_id);
    assert(row0_idx >= 0);
    let tasks_col_idx = ui.nodes[row0_idx].parent as i64;
    assert(tasks_col_idx >= 0);
    let prog_wrap_idx = ui.nodes[tasks_col_idx].first_child as i64;
    assert(prog_wrap_idx >= 0);
    let prog_bar_idx = ui.nodes[prog_wrap_idx].first_child as i64;
    assert(prog_bar_idx >= 0);
    assert(abs(ui.nodes[prog_bar_idx].layout_bounds.size.height - 2.5) < 0.1);
    assert(abs(ui.nodes[prog_bar_idx].style.corners.top_left - 1.25) < 0.1);

    // Verify circular checkbox (pro_check_draw 15.5px, NOT square rounded(4)) & zero text width jump!
    // Child 0 = pro_check_draw wrap (15.5x15.5); inner disc has radius = 7.75 (circular!)
    let chk_wrap = ui.nodes[row0_idx].first_child as i64;
    assert(chk_wrap >= 0);
    let chk_disc = ui.nodes[chk_wrap].first_child as i64;
    assert(chk_disc >= 0);
    assert(abs(ui.nodes[chk_disc].style.corners.top_left - 7.75) < 0.5);
    // Child 1 = label text; Child 2 = trailing assignee avatar ALWAYS mounted!
    let lbl_node = ui.nodes[chk_wrap].next_sibling as i64;
    assert(lbl_node >= 0);
    let av_node = ui.nodes[lbl_node].next_sibling as i64;
    assert(av_node >= 0);
    let rest_lbl_w = ui.nodes[lbl_node].layout_bounds.size.width;
    assert(ui.nodes[av_node].style.opacity < 0.05);

    // Hover ring segment 0 (+4, -12 from ring center) -> highlights task 0, reveals trailing avatar, ZERO label width jump!
    let rb = ui.bounds_of(kui_project_card::ring_eid(base));
    let rcx = rb.origin.x + rb.size.width * 0.5;
    let rcy = rb.origin.y + rb.size.height * 0.5;
    move_mouse(ui, rcx + 4.0, rcy - 12.0);
    pc_frame(pc, ui, dl);
    assert(pc.hovered_task_idx == 0);
    kui_ui::advance_test_clock(0.10);
    pc_frame(pc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Assigned to Mara"));
    // Per-segment stroke width spring actively thickening from 3.0 -> 4.25
    let seg_w0 = kui::pro_spring_f32(ui, kui_project_card::seg_width_eid(base, 0), 4.25, 0.22);
    assert(seg_w0 > 3.1);
    let row0_idx_hov = find_node_idx(ui, row0_id);
    let chk_hov = ui.nodes[row0_idx_hov].first_child as i64;
    let lbl_hov = ui.nodes[chk_hov].next_sibling as i64;
    let av_hov = ui.nodes[lbl_hov].next_sibling as i64;
    assert(ui.nodes[av_hov].style.opacity > 0.2);
    assert(abs(ui.nodes[lbl_hov].layout_bounds.size.width - rest_lbl_w) < 0.5);

    // Click ring segment 3 (-12, +4 from ring center) -> toggles task 3 ("invites"), rolling ring counter 3 -> 4!
    click_point(ui, rcx - 12.0, rcy + 4.0);
    pc_frame(pc, ui, dl);
    let d_ring, _ = pc.progress_counts();
    assert(d_ring == 4);
    assert(kui_ui::drawlist_has_text(dl, "1 left") || kui_ui::drawlist_has_text(dl, "Assigned to Mara"));

    // Hover teammate avatar Mara -> dims non-Mara tasks & shows "Mara · 2 of 2 done"
    hover_eid(ui, kui_project_card::member_btn_eid(base, 0));
    pc_frame(pc, ui, dl);
    kui_ui::advance_test_clock(0.40);
    pc_frame(pc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Mara · 2 of 2 done"));
    let row1_idx = find_node_idx(ui, kui_project_card::subtask_row_eid(base, "workspace")); // Jonas
    assert(row1_idx >= 0 && ui.nodes[row1_idx].style.opacity < 0.5);

    // Click ring center deadzone -> toggles pinned_open off!
    click_point(ui, rcx, rcy);
    pc_frame(pc, ui, dl);
    assert(!pc.pinned_open);
}

// 6. Loading Skeleton & Empty States
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    // Loading state: requests shimmer RAF in normal motion, zero RAF under reduced motion
    var pc_load = kui_project_card::new("pc-load").with_loading(true);
    let lbase = kui_ui::eid_hash("pc-load");
    pc_frame(pc_load, ui, dl);
    assert(has_node_eid(ui, kui_project_card::loading_card_eid(lbase)));
    let root_l = find_node_idx(ui, lbase);
    assert(root_l >= 0 && ui.nodes[root_l].style.busy);
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    pc_frame(pc_load, ui, dl);
    assert(!ui.needs_redraw);

    // Empty state: ProIcon.ProjectFolder + bilingual title/caption
    var pc_empty = kui_project_card::new("pc-empty").with_empty(true);
    let ebase = kui_ui::eid_hash("pc-empty");
    pc_frame(pc_empty, ui, dl);
    assert(has_node_eid(ui, kui_project_card::empty_state_eid(ebase)));
    assert(kui_ui::drawlist_has_text(dl, "No project milestones"));
    assert(!ui.needs_redraw);

    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    pc_frame(pc_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无项目子任务"));

    kui::set_ui_language(kui::UiLanguage.English);
}

// 7. Strict Reduced-Motion Compliance (both `ui.reduced_motion` AND `kui::disabled_motion()`)
fn test_reduced_motion_compliance() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    // Test global theme reduced_motion (`kui::disabled_motion() == true`) while `ui.reduced_motion == false`!
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    kui_ui::set_test_clock(true, 50.0);
    defer {
        kui::reset_theme();
        kui_ui::set_test_clock(false);
    }

    var pc = kui_project_card::new("pc-rm");
    let base = kui_ui::eid_hash("pc-rm");
    pc_frame(pc, ui, dl);
    let closed_h = ui.bounds_of(kui_project_card::card_eid(base)).size.height;
    assert(!ui.needs_redraw);

    // Click header -> snaps to full height on SAME frame with ZERO RAF!
    click_eid(ui, kui_project_card::head_eid(base));
    pc_frame(pc, ui, dl);
    let open_h1 = ui.bounds_of(kui_project_card::card_eid(base)).size.height;
    assert(open_h1 > closed_h + 150.0);
    assert(!ui.needs_redraw);

    // Toggle task -> ring counter, progress bar, circular check snap immediately with ZERO RAF!
    click_eid(ui, kui_project_card::subtask_row_eid(base, "invites"));
    pc_frame(pc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "4"));
    assert(kui_ui::drawlist_has_text(dl, "Assigned to Mara"));
    assert(!ui.needs_redraw);
    move_mouse(ui, 5.0, 5.0);
    pc_frame(pc, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "1 left"));
    assert(!ui.needs_redraw);

    // Open status picker -> frame 1 measures strip for pro_pill_indicator, frame 2 settles with ZERO RAF!
    click_eid(ui, kui_project_card::status_pill_eid(base));
    pc_frame(pc, ui, dl);
    pc_frame(pc, ui, dl);
    assert(!ui.needs_redraw);
}

// 8. Responsive Desktop 1280px, Mobile 390px, Narrow < 290px, Light/Dark & ZH i18n
fn test_responsive_narrow_desktop_mobile_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);
    defer {
        kui::reset_theme();
        kui::set_ui_language(kui::UiLanguage.English);
        kui_ui::set_test_clock(false);
    }

    // Desktop 1280px (Light mode)
    var pc = kui_project_card::new("pc-resp").with_default_open(true);
    let base = kui_ui::eid_hash("pc-resp");
    pc_frame(pc, ui, dl, 1280.0, 800.0);
    pc_frame(pc, ui, dl, 1280.0, 800.0);

    let desk_card = ui.bounds_of(kui_project_card::card_eid(base));
    assert(desk_card.size.width <= 332.5 && desk_card.size.width >= 330.0);
    // Horizontally centered on 1280px viewport
    assert(abs((desk_card.origin.x + desk_card.size.width * 0.5) - 640.0) < 2.0);
    // Light card border alpha == 0.06
    let card_idx = find_node_idx(ui, kui_project_card::card_eid(base));
    assert(card_idx >= 0 && abs(ui.nodes[card_idx].style.border_color.a - 0.06) < 0.005);
    // Normal breakpoint (>= 290px): p=12, gap=10, avatar ml=-5, "Due Oct 24", row bleed ml=-6
    let head_d = find_node_idx(ui, kui_project_card::head_eid(base));
    assert(head_d >= 0 && abs(ui.nodes[head_d].style.padding.left - 12.0) < 0.5);
    assert(abs(ui.nodes[head_d].style.gap_x - 10.0) < 0.5);
    let mem1_d = find_node_idx(ui, kui_project_card::member_btn_eid(base, 1));
    assert(mem1_d >= 0 && abs(ui.nodes[mem1_d].style.margin.left - (-5.0)) < 0.5);
    let row0_d = find_node_idx(ui, kui_project_card::subtask_row_eid(base, "welcome"));
    assert(row0_d >= 0 && abs(ui.nodes[row0_d].style.margin.left - (-6.0)) < 0.5);
    // Verify negative -6px horizontal bleed lays out wider than the 12px-inset tasks_col (318px inside 332px card)
    let row0_b = ui.nodes[row0_d].layout_bounds;
    assert(row0_b.size.width > 312.0 && row0_b.size.width <= 322.0);
    assert(row0_b.origin.x >= desk_card.origin.x + 4.0);
    assert(row0_b.origin.x + row0_b.size.width <= desk_card.origin.x + desk_card.size.width - 4.0);
    assert(kui_ui::drawlist_has_text(dl, "Due Oct 24"));

    // Zero-subtask safety (empty tasks slice without empty=true -> no div-by-zero, shows "All done")
    var empty_tasks: kui_project_card::ProjectSubtask[..24] = [];
    var pc_zero = kui_project_card::new("pc-zero").with_tasks(empty_tasks).with_default_open(true);
    pc_frame(pc_zero, ui, dl, 1280.0, 800.0);
    let dz0, tz0 = pc_zero.progress_counts();
    assert(dz0 == 0 && tz0 == 0);
    assert(kui_ui::drawlist_has_text(dl, "All done"));

    // Mobile 390px (AffectProStage 358px inner container, Dark mode)
    var ui_mob = kui_ui::Ui { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui_mob);
    ui_mob.dark_mode = true;
    ui_mob.reduced_motion = true;
    var pc_mob = kui_project_card::new("pc-mob").with_default_open(true);
    let mbase = kui_ui::eid_hash("pc-mob");
    pc_boxed_frame(pc_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    pc_boxed_frame(pc_mob, ui_mob, dl, 358.0, 390.0, 844.0);

    let mob_card = ui_mob.bounds_of(kui_project_card::card_eid(mbase));
    let mob_open = ui_mob.bounds_of(kui_project_card::open_action_eid(mbase));
    assert(mob_card.size.width <= 332.5);
    assert(mob_card.origin.x + mob_card.size.width <= 358.5);
    assert(mob_open.origin.x + mob_open.size.width <= mob_card.origin.x + mob_card.size.width + 0.5);

    // Narrow < 290px (260px container): p=10, gap=8, avatar ml=-7, "Oct 24" (drops "Due ")
    pc_boxed_frame(pc_mob, ui_mob, dl, 260.0, 390.0, 844.0);
    pc_boxed_frame(pc_mob, ui_mob, dl, 260.0, 390.0, 844.0);
    let nar_card = ui_mob.bounds_of(kui_project_card::card_eid(mbase));
    assert(nar_card.size.width <= 260.5);
    let head_n = find_node_idx(ui_mob, kui_project_card::head_eid(mbase));
    assert(head_n >= 0 && abs(ui_mob.nodes[head_n].style.padding.left - 10.0) < 0.5);
    assert(abs(ui_mob.nodes[head_n].style.gap_x - 8.0) < 0.5);
    let mem1_n = find_node_idx(ui_mob, kui_project_card::member_btn_eid(mbase, 1));
    assert(mem1_n >= 0 && abs(ui_mob.nodes[mem1_n].style.margin.left - (-7.0)) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Oct 24"));
    assert(!kui_ui::drawlist_has_text(dl, "Due Oct 24"));

    // Chinese localization + task completion preservation across EN <-> ZH switch
    pc_mob.toggle_task(3); // 4 of 5 done
    ui_mob.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    pc_boxed_frame(pc_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    pc_boxed_frame(pc_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "新用户引导改版"));
    assert(kui_ui::drawlist_has_text(dl, "进展正常"));
    assert(kui_ui::drawlist_has_text(dl, "截止 10 月 24 日"));
    assert(kui_ui::drawlist_has_text(dl, "剩余 1 项"));
    assert(kui_ui::drawlist_has_text(dl, "打开"));
    let d_zh, t_zh = pc_mob.progress_counts();
    assert(d_zh == 4 && t_zh == 5);
}

// 9. Session-Isolated `demo(ui)` across preview slots (`previews[16]` + `begin_demo` + default open)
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
    kui_ui::set_test_clock(true, 80.0);
    defer kui_ui::set_test_clock(false);

    demo_frame(ui0, dl);
    demo_frame(ui1, dl);

    let base0 = kui_ui::eid_hash("project-card");
    let base1 = kui_ui::eid_hash("project-card-1");

    // Story demo starts OPEN by default (matching Rust affect_pro.rs .with_default_open(true))!
    assert(has_node_eid(ui0, kui_project_card::open_action_eid(base0)));
    assert(has_node_eid(ui1, kui_project_card::open_action_eid(base1)));

    // Mutate slot 0: tick subtask "invites" & switch status to AtRisk
    click_eid(ui0, kui_project_card::subtask_row_eid(base0, "invites"));
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "Assigned to Mara"));
    move_mouse(ui0, 5.0, 5.0);
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "1 left"));

    click_eid(ui0, kui_project_card::status_pill_eid(base0));
    demo_frame(ui0, dl);
    click_eid(ui0, kui_project_card::status_opt_eid(base0, kui_project_card::ProjectStatus.AtRisk));
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "At risk"));

    // Slot 1 must remain completely untouched ("2 left" & "On track")!
    demo_frame(ui1, dl);
    assert(kui_ui::drawlist_has_text(dl, "2 left"));
    assert(kui_ui::drawlist_has_text(dl, "On track"));
    assert(!kui_ui::drawlist_has_text(dl, "At risk"));
}

fn main() {
    test_polar_ring_hit_test_maps_all_five_segments_around_clock();
    test_subtask_ticks_status_picker_and_member_filter_sync();
    test_builders_and_action_toast();
    test_hover_unfold_click_trigger_escape_and_keyboard();
    test_pro_fold_motion_ring_springs_and_cross_links();
    test_loading_and_empty_states();
    test_reduced_motion_compliance();
    test_responsive_narrow_desktop_mobile_and_i18n();
    test_demo_session_isolation();
}
