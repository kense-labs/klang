// Comprehensive unit, layout, motion, and interaction parity tests for KUI Pro `setup-guide`:
//   1. Port of Rust unit test 1: `default_groups_start_at_three_of_seven_completed`
//      + `SetupGroup::new` auto-open (`!all_done`) & ZH bilingual defaults
//   2. Port of Rust unit test 2: `completing_group_auto_folds_and_opens_next_incomplete_group`
//      + `completed_ids` catalog order & typed `SetupGuideEvent.TaskToggled`
//   3. Cyclic wrap-around auto-open `(group_idx + offset) % total_groups` (both 2->0 wrap AND
//      1->2 forward-before-wrap when group 0 is also incomplete) + custom groups with >8 tasks
//   4. Action button on already-done task emits ONLY `ActionTriggered` (skips toggle & no auto-advance)
//      vs incomplete task action emits `ActionTriggered` + `TaskToggled` + auto-advance
//   5. `EditRequested` + floating `pro_timed_toast`, `Dismissed` + reopen pill exact styling
//      (`"{done}/{total}"`, `14px p.blue`, `px_pad(12)`, `border_1(p.line_strong)`, `12.5px`,
//      `0x1c1c1e`/`0xffffff`, `pro_card_shadow`) & click-to-reopen + builders
//   6. `pro_fold` spring height+opacity collapse on BOTH groups AND body minimize (`est 240.0`),
//      `pro_swap_label`, `pro_spring_bar_keyed`, shared `pro_check_draw`, strikethrough `top(10.0)`
//      & `line_height(20.0)` & `.truncate()`, `!is_next` action hover border shift to `p.line_strong`
//   7. Keyboard `"Return"` / `"Space"` activation, `Role`, ARIA (`expanded`, `checked`, `aria_label`),
//      `.tab_index(0)` + focus ring on every interactive control
//   8. Loading shimmer skeleton (`pro_skeleton_bar_shimmer` + RAF gated on `!reduced`) & empty state
//   9. Strict reduced-motion compliance (`ui.reduced_motion` AND `kui::disabled_motion()`)
//  10. Responsive Desktop 1280px & Mobile 390px layout (zero overflow, truncation), Light/Dark & ZH i18n
//  11. Session-isolated `demo(ui)` across `previews[16]` + `kui_ui::begin_demo`.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.setup_guide;

fn sg_frame(
    sg: kui_setup_guide::SetupGuide&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = sg.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn sg_boxed_frame(
    sg: kui_setup_guide::SetupGuide&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    box_w: f32,
    vp_w: f32 = 390.0,
    vp_h: f32 = 844.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(vp_w, vp_h);
    let el = sg.render(ui);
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
    let el = kui_setup_guide::demo(ui);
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

// 1. Direct port of Rust `default_groups_start_at_three_of_seven_completed`
fn test_default_groups_start_at_three_of_seven_completed() {
    let groups = kui_setup_guide::default_setup_groups(false);
    assert(groups.len == 3);
    var done_sum: i64 = 0;
    var total_sum: i64 = 0;
    var gi: i64 = 0;
    while gi < groups.len {
        let gd, gt = groups[gi].counts();
        done_sum += gd;
        total_sum += gt;
        gi += 1;
    }
    assert(done_sum == 3 && total_sum == 7);
    assert(groups[0].is_complete());
    assert(!groups[1].is_complete());
    assert(!groups[2].is_complete());
    assert(!groups[0].open);
    assert(groups[1].open);
    assert(!groups[2].open);

    // SetupGroup::new auto-sets `open: !all_done`
    var done_tasks: kui_setup_guide::SetupTask[..16] = [];
    done_tasks.push(kui_setup_guide::new("a", "Task A").with_done(true));
    done_tasks.push(kui_setup_guide::new("b", "Task B").with_done(true));
    let grp_done = kui_setup_guide::new("g-done", "All Done", done_tasks);
    assert(grp_done.is_complete());
    assert(!grp_done.open);

    var inc_tasks: kui_setup_guide::SetupTask[..16] = [];
    inc_tasks.push(kui_setup_guide::new("c", "Task C").with_done(true));
    inc_tasks.push(kui_setup_guide::new("d", "Task D").with_action("Run"));
    let grp_inc = kui_setup_guide::new("g-inc", "In Progress", inc_tasks);
    assert(!grp_inc.is_complete());
    assert(grp_inc.open);
    assert(grp_inc.tasks[1].has_action && grp_inc.tasks[1].action_label == "Run");

    // Empty group is NOT complete and defaults to open = true (matches Rust)
    var empty_tasks: kui_setup_guide::SetupTask[..16] = [];
    let grp_empty = kui_setup_guide::new("g-empty", "Empty", empty_tasks);
    assert(!grp_empty.is_complete());
    assert(grp_empty.open);

    // Chinese defaults also start at 3 of 7
    let zh_groups = kui_setup_guide::default_setup_groups(true);
    assert(zh_groups.len == 3);
    assert(zh_groups[0].is_complete() && !zh_groups[0].open);
    assert(!zh_groups[1].is_complete() && zh_groups[1].open);
}

// 2. Direct port of Rust `completing_group_auto_folds_and_opens_next_incomplete_group`
fn test_completing_group_auto_folds_and_opens_next_incomplete_group() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);

    var sg = kui_setup_guide::new("sg-test");
    let d0, t0 = sg.progress_counts();
    assert(d0 == 3 && t0 == 7);
    assert(sg.groups()[1].open);
    assert(!sg.groups()[2].open);

    let cids0 = sg.completed_ids();
    assert(cids0.len == 3);
    assert(cids0[0] == "ws-name" && cids0[1] == "ws-invite" && cids0[2] == "link-github");

    // Complete remaining two tasks in group 1 ("Connect your tools")
    sg.toggle_task(1, 1);
    sg.toggle_task(1, 2);

    let d1, t1 = sg.progress_counts();
    assert(d1 == 5 && t1 == 7);
    assert(sg.groups()[1].is_complete());
    assert(!sg.groups()[1].open);
    assert(sg.groups()[2].open);

    let cids1 = sg.completed_ids();
    assert(cids1.len == 5);
    assert(cids1[3] == "link-slack" && cids1[4] == "webhook-key");

    // Verify typed TaskToggled events
    assert(sg.events().len == 2);
    match sg.events()[1] {
        TaskToggled ev => {
            assert(ev.task_id == "webhook-key");
            assert(ev.done);
            assert(ev.completed_ids.len == 5);
            assert(ev.completed_ids[4] == "webhook-key");
        },
        _ => { assert(false); },
    }
}

// 3. Cyclic wrap-around auto-open `(group_idx + offset) % total_groups` & >8 custom tasks
fn test_cyclic_wrap_around_and_custom_groups_over_8_tasks() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);

    // Case A: Group 2 completes while Group 0 is incomplete & Group 1 is complete -> wraps 2 -> 0!
    var g0_t: kui_setup_guide::SetupTask[..16] = [];
    g0_t.push(kui_setup_guide::task_new("g0-a", "Zero A").with_done(false));
    var g1_t: kui_setup_guide::SetupTask[..16] = [];
    g1_t.push(kui_setup_guide::task_new("g1-a", "One A").with_done(true));
    var g2_t: kui_setup_guide::SetupTask[..16] = [];
    g2_t.push(kui_setup_guide::task_new("g2-a", "Two A").with_done(false));

    var wrap_groups: kui_setup_guide::SetupGroup[..12] = [];
    wrap_groups.push(kui_setup_guide::group_new("g0", "Group 0", g0_t).with_open(false));
    wrap_groups.push(kui_setup_guide::group_new("g1", "Group 1", g1_t).with_open(false));
    wrap_groups.push(kui_setup_guide::group_new("g2", "Group 2", g2_t).with_open(true));

    var sg_wrap = kui_setup_guide::new("sg-wrap").with_groups(wrap_groups);
    sg_wrap.toggle_task(2, 0);
    assert(sg_wrap.groups()[2].is_complete());
    assert(!sg_wrap.groups()[2].open);
    assert(sg_wrap.groups()[0].open);
    assert(!sg_wrap.groups()[1].open);

    // Case B: Group 1 completes while BOTH Group 0 AND Group 2 are incomplete -> MUST open Group 2, NOT Group 0!
    var b0_t: kui_setup_guide::SetupTask[..16] = [];
    b0_t.push(kui_setup_guide::task_new("b0-a", "B0").with_done(false));
    var b1_t: kui_setup_guide::SetupTask[..16] = [];
    b1_t.push(kui_setup_guide::task_new("b1-a", "B1").with_done(false));
    var b2_t: kui_setup_guide::SetupTask[..16] = [];
    b2_t.push(kui_setup_guide::task_new("b2-a", "B2").with_done(false));

    var cyc_groups: kui_setup_guide::SetupGroup[..12] = [];
    cyc_groups.push(kui_setup_guide::group_new("b0", "First", b0_t).with_open(false));
    cyc_groups.push(kui_setup_guide::group_new("b1", "Middle", b1_t).with_open(true));
    cyc_groups.push(kui_setup_guide::group_new("b2", "Last", b2_t).with_open(false));

    var sg_cyc = kui_setup_guide::new("sg-cyc").with_groups(cyc_groups);
    sg_cyc.toggle_task(1, 0);
    assert(!sg_cyc.groups()[1].open);
    assert(sg_cyc.groups()[2].open);
    assert(!sg_cyc.groups()[0].open);

    // Now complete Group 2 -> wraps around to Group 0!
    sg_cyc.toggle_task(2, 0);
    assert(!sg_cyc.groups()[2].open);
    assert(sg_cyc.groups()[0].open);

    // Case C: Custom groups with >8 tasks (4 groups x 3 tasks = 12 tasks, zero bitmask cap!)
    var big_groups: kui_setup_guide::SetupGroup[..12] = [];
    var gi: i64 = 0;
    while gi < 4 {
        var tlist: kui_setup_guide::SetupTask[..16] = [];
        var ti: i64 = 0;
        while ti < 3 {
            let tid = str("step-", gi, "-", ti);
            let lbl = str("Milestone ", gi * 3 + ti + 1);
            tlist.push(kui_setup_guide::task_new(tid, lbl).with_action("Go"));
            ti += 1;
        }
        big_groups.push(kui_setup_guide::group_new(str("phase-", gi), str("Phase ", gi + 1), tlist).with_open(gi == 3));
        gi += 1;
    }

    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = true;
    var sg_big = kui_setup_guide::new("sg-big").with_groups(big_groups);
    let bbase = kui_ui::eid_hash("sg-big");

    sg_frame(sg_big, ui, dl);
    let bd0, bt0 = sg_big.progress_counts();
    assert(bd0 == 0 && bt0 == 12);
    assert(kui_ui::drawlist_has_text(dl, "0 of 12 completed"));
    assert(kui_ui::drawlist_has_text(dl, "Milestone 12"));

    // Click task 10, 11, 12 via UI -> phase-3 completes and wraps around to open phase-0!
    click_eid(ui, kui_setup_guide::task_row_eid(bbase, "step-3-0"));
    sg_frame(sg_big, ui, dl);
    click_eid(ui, kui_setup_guide::task_row_eid(bbase, "step-3-1"));
    sg_frame(sg_big, ui, dl);
    click_eid(ui, kui_setup_guide::task_row_eid(bbase, "step-3-2"));
    sg_frame(sg_big, ui, dl);

    let bd1, bt1 = sg_big.progress_counts();
    assert(bd1 == 3 && bt1 == 12);
    assert(sg_big.groups()[3].is_complete() && !sg_big.groups()[3].open);
    assert(sg_big.groups()[0].open);
    assert(kui_ui::drawlist_has_text(dl, "3 of 12 completed"));
    assert(kui_ui::drawlist_has_text(dl, "Milestone 1"));

    // Language switch must NOT overwrite custom groups
    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    sg_frame(sg_big, ui, dl);
    assert(sg_big.groups().len == 4);
    assert(kui_ui::drawlist_has_text(dl, "Phase 1"));
    kui::set_ui_language(kui::UiLanguage.English);
}

// 4. Already-done action button does NOT toggle or re-trigger auto-collapse/open-next
fn test_already_done_action_no_retrigger() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;

    var sg = kui_setup_guide::new("sg-act");
    let base = kui_ui::eid_hash("sg-act");

    // Open group 0 (already 2/2 done) and close group 1 so ONLY group 0 is open
    sg.toggle_group("workspace");
    sg.toggle_group("integrations");
    sg.clear_events();
    assert(sg.groups()[0].open && sg.groups()[0].is_complete());
    assert(!sg.groups()[1].open && !sg.groups()[2].open);

    sg_frame(sg, ui, dl);
    assert(has_node_eid(ui, kui_setup_guide::task_act_eid(base, "ws-name")));

    // Click "Rename" action on ALREADY-DONE task `ws-name`
    click_eid(ui, kui_setup_guide::task_act_eid(base, "ws-name"));
    sg_frame(sg, ui, dl);

    // Must emit ONLY ActionTriggered (no TaskToggled!), keep ws-name done, keep group 0 open, NOT open group 1!
    assert(sg.events().len == 1);
    match sg.events()[0] {
        ActionTriggered ev => {
            assert(ev.group_id == "workspace");
            assert(ev.task_id == "ws-name");
            assert(ev.action == "Rename");
        },
        _ => { assert(false); },
    }
    let d0, t0 = sg.progress_counts();
    assert(d0 == 3 && t0 == 7);
    assert(sg.groups()[0].tasks[0].done);
    assert(sg.groups()[0].open);
    assert(!sg.groups()[1].open);
    assert(!sg.groups()[2].open);

    // Now open group 1 and click action on INCOMPLETE task `link-slack` -> ActionTriggered + TaskToggled
    sg.toggle_group("integrations");
    sg.clear_events();
    sg_frame(sg, ui, dl);

    click_eid(ui, kui_setup_guide::task_act_eid(base, "link-slack"));
    sg_frame(sg, ui, dl);
    assert(sg.events().len == 2);
    match sg.events()[0] {
        ActionTriggered ev => {
            assert(ev.group_id == "integrations");
            assert(ev.task_id == "link-slack");
            assert(ev.action == "Connect");
        },
        _ => { assert(false); },
    }
    match sg.events()[1] {
        TaskToggled ev => {
            assert(ev.task_id == "link-slack");
            assert(ev.done);
            assert(ev.completed_ids.len == 4);
        },
        _ => { assert(false); },
    }
    let d1, _ = sg.progress_counts();
    assert(d1 == 4);
    assert(sg.groups()[1].open);

    // Click action on final incomplete task `webhook-key` -> finishes group 1, folds group 1, opens group 2!
    click_eid(ui, kui_setup_guide::task_act_eid(base, "webhook-key"));
    sg_frame(sg, ui, dl);
    let d2, _ = sg.progress_counts();
    assert(d2 == 5);
    assert(sg.groups()[1].is_complete() && !sg.groups()[1].open);
    assert(sg.groups()[2].open);
}

// 5. EditRequested + floating pro_timed_toast, Dismissed + Reopen Pill exact visuals, Builders
fn test_edit_toast_dismiss_reopen_pill_and_builders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Builders: custom title, hide edit/close, start minimized
    var sg_min = kui_setup_guide::new("sg-build")
        .with_title("Workspace rollout")
        .with_minimized(true)
        .with_edit_button(false)
        .with_close_button(false);
    let mbase = kui_ui::eid_hash("sg-build");
    assert(sg_min.is_minimized());
    sg_frame(sg_min, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Workspace rollout"));
    assert(!has_node_eid(ui, kui_setup_guide::edit_btn_eid(mbase)));
    assert(!has_node_eid(ui, kui_setup_guide::close_btn_eid(mbase)));
    assert(!has_node_eid(ui, kui_setup_guide::task_row_eid(mbase, "link-slack")));

    // Default guide: Edit click -> EditRequested + floating pro_timed_toast
    var sg = kui_setup_guide::new("sg-edit");
    let base = kui_ui::eid_hash("sg-edit");
    sg_frame(sg, ui, dl);
    let h_before = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(!has_node_eid(ui, kui_setup_guide::toast_eid(base)));

    click_eid(ui, kui_setup_guide::edit_btn_eid(base));
    sg_frame(sg, ui, dl);
    assert(sg.events().len == 1);
    match sg.events()[0] {
        EditRequested => {},
        _ => { assert(false); },
    }
    assert(has_node_eid(ui, kui_setup_guide::toast_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "Editing setup steps"));
    // Floating overlay toast causes zero card height jump
    assert(abs(ui.bounds_of(kui_setup_guide::card_eid(base)).size.height - h_before) < 0.5);

    // Toast expires cleanly after 2.6s
    kui_ui::advance_test_clock(3.0);
    sg_frame(sg, ui, dl);
    assert(!has_node_eid(ui, kui_setup_guide::toast_eid(base)));
    assert(!ui.needs_redraw);

    // Click Close -> emits Dismissed + renders Reopen Pill on SAME frame with exact styling & "3/7"!
    sg.clear_events();
    click_eid(ui, kui_setup_guide::close_btn_eid(base));
    sg_frame(sg, ui, dl);
    assert(sg.is_dismissed());
    assert(sg.events().len == 1);
    match sg.events()[0] {
        Dismissed => {},
        _ => { assert(false); },
    }
    let pill_id = kui_setup_guide::reopen_pill_eid(base);
    assert(has_node_eid(ui, pill_id));
    assert(kui_ui::drawlist_has_text(dl, "Reopen setup guide"));
    assert(kui_ui::drawlist_has_text(dl, "3/7"));

    // Verify exact Reopen Pill chrome: shadow, border_1(p.line_strong), rounded(8.0), light bg 0xffffff
    let pill_idx = find_node_idx(ui, pill_id);
    assert(pill_idx >= 0);
    let pill_st = ui.nodes[pill_idx].style;
    assert(pill_st.has_shadow);
    assert(abs(pill_st.corners.top_left - 8.0) < 0.1);
    assert(abs(pill_st.border_widths.top - 1.0) < 0.1);
    let p_light = kui::pro_palette();
    assert(abs(pill_st.border_color.a - p_light.line_strong.a) < 0.01);
    assert(pill_st.bg.l > 0.98); // #ffffff in light mode

    // Inner pill content: h=34, px_pad=12, icon 14.0 p.blue, text 12.5, count 11.5
    let inner_wrap = ui.nodes[pill_idx].first_child as i64;
    let pill_row = ui.nodes[inner_wrap].first_child as i64;
    assert(abs(ui.nodes[pill_row].style.padding.left - 12.0) < 0.1);
    let icon_node = ui.nodes[pill_row].first_child as i64;
    let lbl_node = ui.nodes[icon_node].next_sibling as i64;
    let cnt_node = ui.nodes[lbl_node].next_sibling as i64;
    assert(abs(ui.nodes[icon_node].layout_bounds.size.width - 14.0) < 0.5);
    assert(abs(ui.nodes[icon_node].svg_color.h - p_light.blue.h) < 0.02);
    assert(abs(ui.nodes[lbl_node].style.text_size - 12.5) < 0.1);
    assert(abs(ui.nodes[cnt_node].style.text_size - 11.5) < 0.1);

    // Click Reopen Pill -> restores full card on SAME frame!
    click_eid(ui, pill_id);
    sg_frame(sg, ui, dl);
    assert(!sg.is_dismissed());
    assert(has_node_eid(ui, kui_setup_guide::card_eid(base)));
    assert(kui_ui::drawlist_has_text(dl, "3 of 7 completed"));
}

// 6. pro_fold group & minimize height+opacity springs, pro_swap_label, pro_spring_bar_keyed,
//    shared pro_check_draw, strikethrough top(10.0), line_height(20.0), truncate, hover border shift
fn test_pro_fold_motion_and_visual_parity() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var sg = kui_setup_guide::new("sg-anim");
    let base = kui_ui::eid_hash("sg-anim");

    // Frame 1: settled initial state
    sg_frame(sg, ui, dl);
    let card_idx = find_node_idx(ui, kui_setup_guide::card_eid(base));
    assert(card_idx >= 0);
    assert(ui.nodes[card_idx].style.has_shadow);
    assert(abs(ui.nodes[card_idx].style.corners.top_left - 10.0) < 0.1);
    let h_init = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(h_init > 200.0);

    // Verify strikethrough bar on done task `link-github`: top(10.0), h(1.0), label line_height(20.0) + truncate
    let done_row = find_node_idx(ui, kui_setup_guide::task_row_eid(base, "link-github"));
    assert(done_row >= 0);
    let left_wrap = ui.nodes[done_row].first_child as i64;
    let chk_wrap = ui.nodes[left_wrap].first_child as i64;
    // Shared pro_check_draw inside 16x16 chk_wrap
    let pro_chk = ui.nodes[chk_wrap].first_child as i64;
    let chk_disc = ui.nodes[pro_chk].first_child as i64;
    assert(abs(ui.nodes[chk_disc].style.corners.top_left - 8.0) < 0.5);

    let title_slot = ui.nodes[chk_wrap].next_sibling as i64;
    let strike_outer = ui.nodes[title_slot].first_child as i64;
    let strike_inner = ui.nodes[strike_outer].first_child as i64;
    let strike_txt = ui.nodes[strike_inner].first_child as i64;
    let strike_bar = ui.nodes[strike_txt].next_sibling as i64;
    assert(strike_bar >= 0);
    assert(abs(ui.nodes[strike_txt].style.line_height - 20.0) < 0.1);
    assert(ui.nodes[strike_txt].style.truncate);
    assert(abs(ui.nodes[strike_bar].style.inset_top - 10.0) < 0.1);
    assert(abs(ui.nodes[strike_bar].layout_bounds.size.height - 1.0) < 0.1);
    // Strikethrough spans ONLY the label text width (not full empty space to the action button)
    let strike_bar_w = ui.nodes[strike_bar].layout_bounds.size.width;
    let strike_outer_w = ui.nodes[strike_outer].layout_bounds.size.width;
    assert(strike_bar_w > 80.0 && strike_bar_w < strike_outer_w - 10.0);

    // Verify tactile active press top(0.75) on group header & task row while pointer is held down
    let gh2_b = ui.bounds_of(kui_setup_guide::grp_head_eid(base, "verify"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: gh2_b.origin.x + 20.0, y: gh2_b.origin.y + 10.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: gh2_b.origin.x + 20.0, y: gh2_b.origin.y + 10.0, button: 1, .. }, "");
    sg_frame(sg, ui, dl);
    let gh2_prs_idx = find_node_idx(ui, kui_setup_guide::grp_head_eid(base, "verify"));
    assert(gh2_prs_idx >= 0 && abs(ui.nodes[gh2_prs_idx].style.inset_top - 0.75) < 0.05);
    // Release pointer off-target so group doesn't open yet
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 5.0, y: 5.0, button: 1, .. }, "");
    sg_frame(sg, ui, dl);

    let tr1_b = ui.bounds_of(kui_setup_guide::task_row_eid(base, "link-slack"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: tr1_b.origin.x + 48.0, y: tr1_b.origin.y + tr1_b.size.height * 0.5, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: tr1_b.origin.x + 48.0, y: tr1_b.origin.y + tr1_b.size.height * 0.5, button: 1, .. }, "");
    sg_frame(sg, ui, dl);
    let tr1_prs_idx = find_node_idx(ui, kui_setup_guide::task_row_eid(base, "link-slack"));
    assert(tr1_prs_idx >= 0 && abs(ui.nodes[tr1_prs_idx].style.inset_top - 0.75) < 0.05);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 5.0, y: 5.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 5.0, y: 5.0, button: 1, .. }, "");
    sg_frame(sg, ui, dl);

    // Verify `!is_next` action button (`webhook-key` -> "Generate") border shifts from p.line -> p.line_strong on hover!
    let p_cur = kui::pro_palette();
    let act_id = kui_setup_guide::task_act_eid(base, "webhook-key");
    let act_idx0 = find_node_idx(ui, act_id);
    assert(act_idx0 >= 0);
    assert(abs(ui.nodes[act_idx0].style.border_color.a - p_cur.line.a) < 0.01);

    hover_eid(ui, act_id);
    sg_frame(sg, ui, dl);
    kui_ui::advance_test_clock(0.35);
    sg_frame(sg, ui, dl);
    let act_idx1 = find_node_idx(ui, act_id);
    assert(act_idx1 >= 0);
    assert(abs(ui.nodes[act_idx1].style.border_color.a - p_cur.line_strong.a) < 0.015);
    move_mouse(ui, 5.0, 5.0);
    kui_ui::advance_test_clock(0.35);
    sg_frame(sg, ui, dl);

    // Group pro_fold animation: open group 2 ("verify") -> height & opacity animate smoothly over 0.24s!
    click_eid(ui, kui_setup_guide::grp_head_eid(base, "verify"));
    sg_frame(sg, ui, dl);
    assert(sg.groups()[2].open);
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.08);
    sg_frame(sg, ui, dl);
    let h_grp_mid = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.70);
    sg_frame(sg, ui, dl);
    let h_grp_open = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(h_grp_mid > h_init + 5.0);
    assert(h_grp_mid < h_grp_open - 5.0);

    // Body minimize pro_fold animation (est 240.0): collapses height smoothly, NOT opacity-only!
    click_eid(ui, kui_setup_guide::min_btn_eid(base));
    sg_frame(sg, ui, dl);
    assert(sg.is_minimized());
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.08);
    sg_frame(sg, ui, dl);
    let h_min_mid = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(ui.needs_redraw);

    kui_ui::advance_test_clock(0.75);
    sg_frame(sg, ui, dl);
    let h_min_done = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(h_min_done < 95.0);
    assert(h_min_mid > h_min_done + 15.0);
    assert(h_min_mid < h_grp_open - 15.0);
    assert(!has_node_eid(ui, kui_setup_guide::grp_head_eid(base, "integrations")));

    // Expand body back open -> animates smoothly back to h_grp_open
    click_eid(ui, kui_setup_guide::min_btn_eid(base));
    sg_frame(sg, ui, dl);
    assert(!sg.is_minimized());
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.08);
    sg_frame(sg, ui, dl);
    let h_exp_mid = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    kui_ui::advance_test_clock(0.75);
    sg_frame(sg, ui, dl);
    let h_exp_done = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(h_exp_mid > h_min_done + 15.0 && h_exp_mid < h_exp_done - 15.0);
    assert(abs(h_exp_done - h_grp_open) < 2.0);

    // Toggle task -> pro_swap_label + pro_spring_bar_keyed animate smoothly over multiple frames
    click_eid(ui, kui_setup_guide::task_row_eid(base, "link-slack"));
    sg_frame(sg, ui, dl);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.06);
    sg_frame(sg, ui, dl);
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.80);
    sg_frame(sg, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "4 of 7 completed"));
    assert(kui_ui::drawlist_has_text(dl, "2/3"));
}

// 7. Keyboard Return / Space activation, Roles, ARIA (expanded/checked/label), tab_index(0), focus_ring
fn test_keyboard_and_accessibility() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;

    var sg = kui_setup_guide::new("sg-kbd");
    let base = kui_ui::eid_hash("sg-kbd");
    sg_frame(sg, ui, dl);

    // Inspect Roles, ARIA attributes, tab_index(0), focus_ring
    let edit_n = find_node_idx(ui, kui_setup_guide::edit_btn_eid(base));
    let min_n = find_node_idx(ui, kui_setup_guide::min_btn_eid(base));
    let close_n = find_node_idx(ui, kui_setup_guide::close_btn_eid(base));
    let gh1_n = find_node_idx(ui, kui_setup_guide::grp_head_eid(base, "integrations"));
    let gh2_n = find_node_idx(ui, kui_setup_guide::grp_head_eid(base, "verify"));
    let tr_done_n = find_node_idx(ui, kui_setup_guide::task_row_eid(base, "link-github"));
    let tr_inc_n = find_node_idx(ui, kui_setup_guide::task_row_eid(base, "link-slack"));
    let ta_n = find_node_idx(ui, kui_setup_guide::task_act_eid(base, "link-slack"));

    assert(edit_n >= 0 && ui.nodes[edit_n].style.role == kgpui::Role.Button && ui.nodes[edit_n].style.tab_index == 0 && ui.nodes[edit_n].style.has_focus_ring);
    assert(min_n >= 0 && ui.nodes[min_n].style.role == kgpui::Role.Button && ui.nodes[min_n].style.tab_index == 0 && ui.nodes[min_n].style.has_focus_ring);
    assert(close_n >= 0 && ui.nodes[close_n].style.role == kgpui::Role.Button && ui.nodes[close_n].style.tab_index == 0 && ui.nodes[close_n].style.has_focus_ring);
    assert(gh1_n >= 0 && ui.nodes[gh1_n].style.role == kgpui::Role.Button && ui.nodes[gh1_n].style.expanded && ui.nodes[gh1_n].style.tab_index == 0 && ui.nodes[gh1_n].style.has_focus_ring);
    assert(gh2_n >= 0 && ui.nodes[gh2_n].style.role == kgpui::Role.Button && !ui.nodes[gh2_n].style.expanded && ui.nodes[gh2_n].style.tab_index == 0);
    assert(tr_done_n >= 0 && ui.nodes[tr_done_n].style.role == kgpui::Role.CheckBox && ui.nodes[tr_done_n].style.has_checked && ui.nodes[tr_done_n].style.checked && ui.nodes[tr_done_n].style.tab_index == 0 && ui.nodes[tr_done_n].style.has_focus_ring);
    assert(tr_inc_n >= 0 && ui.nodes[tr_inc_n].style.role == kgpui::Role.CheckBox && ui.nodes[tr_inc_n].style.has_checked && !ui.nodes[tr_inc_n].style.checked);
    assert(ta_n >= 0 && ui.nodes[ta_n].style.role == kgpui::Role.Button && ui.nodes[ta_n].style.tab_index == 0 && ui.nodes[ta_n].style.has_focus_ring);

    // Focus group 2 header + press Return -> opens group 2
    ui.set_focus(kui_setup_guide::grp_head_eid(base, "verify"), true);
    press_key(ui, "Return");
    sg_frame(sg, ui, dl);
    assert(sg.groups()[2].open);
    let gh2_open_n = find_node_idx(ui, kui_setup_guide::grp_head_eid(base, "verify"));
    assert(gh2_open_n >= 0 && ui.nodes[gh2_open_n].style.expanded);

    // Focus task row `custom-domain` + press Space -> toggles done
    ui.set_focus(kui_setup_guide::task_row_eid(base, "custom-domain"), true);
    press_key(ui, "Space");
    sg_frame(sg, ui, dl);
    let dk1, _ = sg.progress_counts();
    assert(dk1 == 4);
    assert(sg.groups()[2].tasks[0].done);

    // Focus action button on `first-check` + press Return -> triggers action & completes group 2!
    ui.set_focus(kui_setup_guide::task_act_eid(base, "first-check"), true);
    press_key(ui, "Return");
    sg_frame(sg, ui, dl);
    let dk2, _ = sg.progress_counts();
    assert(dk2 == 5);
    assert(sg.groups()[2].is_complete() && !sg.groups()[2].open);

    // Focus min-btn + press Space -> minimizes
    ui.set_focus(kui_setup_guide::min_btn_eid(base), true);
    press_key(ui, "Space");
    sg_frame(sg, ui, dl);
    assert(sg.is_minimized());

    // Focus close-btn + press Return -> dismisses
    ui.set_focus(kui_setup_guide::close_btn_eid(base), true);
    press_key(ui, "Return");
    sg_frame(sg, ui, dl);
    assert(sg.is_dismissed());

    // Focus reopen-pill + press Space -> reopens
    let rpill = kui_setup_guide::reopen_pill_eid(base);
    let rp_n = find_node_idx(ui, rpill);
    assert(rp_n >= 0 && ui.nodes[rp_n].style.role == kgpui::Role.Button && ui.nodes[rp_n].style.tab_index == 0);
    ui.set_focus(rpill, true);
    press_key(ui, "Space");
    sg_frame(sg, ui, dl);
    assert(!sg.is_dismissed());
}

// 8. Loading Skeleton & Empty State
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer {
        kui::reset_theme();
        kui::set_ui_language(kui::UiLanguage.English);
        kui_ui::set_test_clock(false);
    }

    // Loading state: requests RAF in normal motion, ZERO RAF under reduced motion
    var sg_load = kui_setup_guide::new("sg-load").with_loading(true);
    let lbase = kui_ui::eid_hash("sg-load");
    sg_frame(sg_load, ui, dl);
    assert(has_node_eid(ui, kui_setup_guide::loading_card_eid(lbase)));
    let lcard = find_node_idx(ui, kui_setup_guide::loading_card_eid(lbase));
    assert(lcard >= 0 && ui.nodes[lcard].style.has_shadow);
    let lroot = find_node_idx(ui, lbase);
    assert(lroot >= 0 && ui.nodes[lroot].style.busy);
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    sg_frame(sg_load, ui, dl);
    assert(!ui.needs_redraw);

    // Also gate RAF on global `kui::disabled_motion()`
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    sg_frame(sg_load, ui, dl);
    assert(!ui.needs_redraw);
    kui::reset_theme();

    // Empty state: ProIcon.Tasks + bilingual title/caption + zero RAF
    var sg_empty = kui_setup_guide::new("sg-empty").with_empty(true);
    let ebase = kui_ui::eid_hash("sg-empty");
    sg_frame(sg_empty, ui, dl);
    assert(has_node_eid(ui, kui_setup_guide::empty_state_eid(ebase)));
    assert(kui_ui::drawlist_has_text(dl, "No setup steps"));
    assert(!ui.needs_redraw);

    ui.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    sg_frame(sg_empty, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "暂无初始化任务"));
}

// 9. Strict Reduced-Motion Compliance (both `ui.reduced_motion` AND `kui::disabled_motion()`)
fn test_reduced_motion_compliance() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    // Global disabled_motion() == true while ui.reduced_motion == false
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    kui_ui::set_test_clock(true, 50.0);
    defer {
        kui::reset_theme();
        kui_ui::set_test_clock(false);
    }

    var sg = kui_setup_guide::new("sg-rm");
    let base = kui_ui::eid_hash("sg-rm");
    sg_frame(sg, ui, dl);
    let h0 = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(!ui.needs_redraw);

    // Open group 2 -> snaps to full height on SAME frame with ZERO RAF!
    click_eid(ui, kui_setup_guide::grp_head_eid(base, "verify"));
    sg_frame(sg, ui, dl);
    let h_open = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(h_open > h0 + 50.0);
    assert(!ui.needs_redraw);

    // Minimize -> snaps to compact header height on SAME frame with ZERO RAF!
    click_eid(ui, kui_setup_guide::min_btn_eid(base));
    sg_frame(sg, ui, dl);
    let h_min = ui.bounds_of(kui_setup_guide::card_eid(base)).size.height;
    assert(h_min < 95.0);
    assert(!ui.needs_redraw);

    // Expand -> snaps back on SAME frame with ZERO RAF!
    click_eid(ui, kui_setup_guide::min_btn_eid(base));
    sg_frame(sg, ui, dl);
    assert(abs(ui.bounds_of(kui_setup_guide::card_eid(base)).size.height - h_open) < 1.0);
    assert(!ui.needs_redraw);

    // Toggle task -> check, strikethrough, progress bar, swap label snap immediately with ZERO RAF!
    click_eid(ui, kui_setup_guide::task_row_eid(base, "link-slack"));
    sg_frame(sg, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "4 of 7 completed"));
    assert(!ui.needs_redraw);
}

// 10. Responsive Desktop 1280px & Mobile 390px, Light/Dark & ZH i18n preservation
fn test_responsive_desktop_mobile_and_i18n() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);
    defer {
        kui::reset_theme();
        kui::set_ui_language(kui::UiLanguage.English);
        kui_ui::set_test_clock(false);
    }

    // Desktop 1280px (Light mode)
    var sg = kui_setup_guide::new("sg-desk");
    let dbase = kui_ui::eid_hash("sg-desk");
    sg_frame(sg, ui, dl, 1280.0, 800.0);

    let desk_card = ui.bounds_of(kui_setup_guide::card_eid(dbase));
    assert(desk_card.size.width <= 368.5 && desk_card.size.width >= 366.0);
    assert(abs((desk_card.origin.x + desk_card.size.width * 0.5) - 640.0) < 2.0);
    let d_idx = find_node_idx(ui, kui_setup_guide::card_eid(dbase));
    assert(d_idx >= 0 && abs(ui.nodes[d_idx].style.border_color.a - 0.06) < 0.005);
    let act_b = ui.bounds_of(kui_setup_guide::task_act_eid(dbase, "link-slack"));
    assert(act_b.origin.x + act_b.size.width <= desk_card.origin.x + desk_card.size.width - 4.0);

    // Mobile 390px (358px inner stage, Dark mode) + long label truncation check
    var ui_mob = kui_ui::Ui { .. };
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui_mob);
    ui_mob.dark_mode = true;
    ui_mob.reduced_motion = true;

    var long_tasks: kui_setup_guide::SetupTask[..16] = [];
    long_tasks.push(
        kui_setup_guide::task_new(
            "long-task",
            "Configure multi-region production webhook verification and automated rollout alerts",
        )
        .with_action("Configure"),
    );
    var long_groups: kui_setup_guide::SetupGroup[..12] = [];
    long_groups.push(
        kui_setup_guide::group_new(
            "long-grp",
            "Very long onboarding checklist section title for narrow mobile viewports",
            long_tasks,
        )
        .with_open(true),
    );
    var sg_mob = kui_setup_guide::new("sg-mob")
        .with_title("Enterprise Production Workspace Onboarding Guide")
        .with_groups(long_groups);
    let mbase = kui_ui::eid_hash("sg-mob");

    sg_boxed_frame(sg_mob, ui_mob, dl, 358.0, 390.0, 844.0);
    let mob_card = ui_mob.bounds_of(kui_setup_guide::card_eid(mbase));
    let mob_act = ui_mob.bounds_of(kui_setup_guide::task_act_eid(mbase, "long-task"));
    assert(mob_card.size.width <= 358.5);
    assert(mob_card.origin.x + mob_card.size.width <= 358.5);
    assert(mob_act.origin.x + mob_act.size.width <= mob_card.origin.x + mob_card.size.width - 4.0);
    let m_idx = find_node_idx(ui_mob, kui_setup_guide::card_eid(mbase));
    assert(m_idx >= 0 && abs(ui_mob.nodes[m_idx].style.border_color.a - 0.10) < 0.005);

    // Chinese localization + task completion & group open preservation across EN <-> ZH switch
    var sg_zh = kui_setup_guide::new("sg-zh");
    sg_zh.toggle_task(1, 1); // 4 of 7 done
    ui_mob.chinese = true;
    kui::set_ui_language(kui::UiLanguage.Chinese);
    sg_boxed_frame(sg_zh, ui_mob, dl, 358.0, 390.0, 844.0);
    assert(kui_ui::drawlist_has_text(dl, "配置向导"));
    assert(kui_ui::drawlist_has_text(dl, "编辑"));
    assert(kui_ui::drawlist_has_text(dl, "已完成 4 / 7 项"));
    assert(kui_ui::drawlist_has_text(dl, "接入研发与沟通工具"));
    let dz, tz = sg_zh.progress_counts();
    assert(dz == 4 && tz == 7);
    assert(sg_zh.groups()[1].open);

    // Dark-mode reopen pill background color matches rgb(0x1c1c1e)
    sg_zh.dismiss();
    sg_boxed_frame(sg_zh, ui_mob, dl, 358.0, 390.0, 844.0);
    let dark_pill_idx = find_node_idx(ui_mob, kui_setup_guide::reopen_pill_eid(kui_ui::eid_hash("sg-zh")));
    assert(dark_pill_idx >= 0);
    let dark_pill_rgb = kui_ui::to_rgba(ui_mob.nodes[dark_pill_idx].style.bg);
    let expected_dark_bg = kui_ui::to_rgba(kui_ui::rgb(0x1c1c1e));
    assert(abs(dark_pill_rgb.r - expected_dark_bg.r) < 0.02);
    assert(abs(dark_pill_rgb.g - expected_dark_bg.g) < 0.02);
    assert(abs(dark_pill_rgb.b - expected_dark_bg.b) < 0.02);

    // All-completed state ("7 of 7 completed", green bar fill & green_ink caption) + 0-group safety
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    var ui_all = kui_ui::Ui { .. };
    kui::init(ui_all);
    ui_all.reduced_motion = true;
    var sg_all = kui_setup_guide::new("sg-all");
    sg_all.toggle_task(1, 1);
    sg_all.toggle_task(1, 2);
    sg_all.toggle_task(2, 0);
    sg_all.toggle_task(2, 1);
    sg_frame(sg_all, ui_all, dl, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl, "7 of 7 completed"));
    let p_en = kui::pro_palette();
    let card_all_idx = find_node_idx(ui_all, kui_setup_guide::card_eid(kui_ui::eid_hash("sg-all")));
    let hdr_all = ui_all.nodes[card_all_idx].first_child as i64;
    let prog_row_all = ui_all.nodes[hdr_all].next_sibling as i64;
    let bar_slot_all = ui_all.nodes[prog_row_all].first_child as i64;
    let bar_track_all = ui_all.nodes[bar_slot_all].first_child as i64;
    let bar_fill_all = ui_all.nodes[bar_track_all].first_child as i64;
    assert(abs(ui_all.nodes[bar_fill_all].style.bg.h - p_en.green.h) < 0.02);
    let cnt_slot_all = ui_all.nodes[bar_slot_all].next_sibling as i64;
    let cnt_txt_all = ui_all.nodes[cnt_slot_all].first_child as i64;
    assert(abs(ui_all.nodes[cnt_txt_all].style.text_color.h - p_en.green_ink.h) < 0.02);

    // Zero-group safety (no division by zero, renders "0 of 0 completed")
    var zero_groups: kui_setup_guide::SetupGroup[..12] = [];
    var sg_zero = kui_setup_guide::new("sg-zero").with_groups(zero_groups);
    sg_frame(sg_zero, ui_all, dl, 1280.0, 800.0);
    let dz0, tz0 = sg_zero.progress_counts();
    assert(dz0 == 0 && tz0 == 0);
    assert(kui_ui::drawlist_has_text(dl, "0 of 0 completed"));
}

// 11. Session-isolated `demo(ui)` across `previews[16]` + `kui_ui::begin_demo`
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

    let base0 = kui_ui::eid_hash("setup-guide");
    let base1 = kui_ui::eid_hash("setup-guide-1");

    assert(has_node_eid(ui0, kui_setup_guide::card_eid(base0)));
    assert(has_node_eid(ui1, kui_setup_guide::card_eid(base1)));

    // Mutate slot 0: tick `link-slack`, trigger Edit, then dismiss to reopen pill
    click_eid(ui0, kui_setup_guide::task_row_eid(base0, "link-slack"));
    demo_frame(ui0, dl);
    assert(kui_ui::drawlist_has_text(dl, "4 of 7 completed"));

    click_eid(ui0, kui_setup_guide::close_btn_eid(base0));
    demo_frame(ui0, dl);
    assert(has_node_eid(ui0, kui_setup_guide::reopen_pill_eid(base0)));
    assert(kui_ui::drawlist_has_text(dl, "4/7"));

    // Slot 1 MUST remain completely isolated ("3 of 7 completed", NOT dismissed, open card)!
    demo_frame(ui1, dl);
    assert(has_node_eid(ui1, kui_setup_guide::card_eid(base1)));
    assert(!has_node_eid(ui1, kui_setup_guide::reopen_pill_eid(base1)));
    assert(kui_ui::drawlist_has_text(dl, "3 of 7 completed"));
}

fn main() {
    test_default_groups_start_at_three_of_seven_completed();
    test_completing_group_auto_folds_and_opens_next_incomplete_group();
    test_cyclic_wrap_around_and_custom_groups_over_8_tasks();
    test_already_done_action_no_retrigger();
    test_edit_toast_dismiss_reopen_pill_and_builders();
    test_pro_fold_motion_and_visual_parity();
    test_keyboard_and_accessibility();
    test_loading_and_empty_states();
    test_reduced_motion_compliance();
    test_responsive_desktop_mobile_and_i18n();
    test_demo_session_isolation();
}
