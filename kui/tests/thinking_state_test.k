// Comprehensive parity tests for KUI Pro `thinking-state` (ThinkingState):
//   1. Port of Rust unit test 1: `formats_tabular_minutes_and_seconds_cleanly` (+ >120s & negative clamping)
//   2. Port of Rust unit test 2: `default_steps_start_with_branded_search_and_more_overflow`
//   3. Builders, getters, mutators, non-hardcoded Done duration, >120s clock (no 120s cap), & typed events
//   4. Step progression timing, 6px vertical arrival glide + fade, complete_now, replay, & with_loop(true) 3.0s auto-replay
//   5. Per-step "+N more" source expansion (independent per Search step, zero global shared flag)
//   6. Source pill hover URL banner (`0.20s/0.15s` + 5px settle) & floating `pro_timed_toast` in BOTH normal AND reduced-motion mode
//   7. Collapse/expand `pro_fold` (0.24s measured-height spring + reduced-motion snap) & zero 1-frame stale state
//   8. Loading skeleton (480px, 3 bars) & empty state ("No active reasoning trace" + "Start thinking trace" CTA)
//   9. Desktop 1280 & Mobile 390 layout parity (p(20), flush ml(-10) pixel-mark-to-rail alignment, continuous rail, small pro_btn) + Dark/ZH
//  10. `demo(ui)` `preview_slot` session isolation and fresh session reset via `begin_demo`.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.thinking_state;

fn ts_frame(
    s: kui_thinking_state::ThinkingState&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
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
    let el = kui_thinking_state::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn find_node_idx(ui: const kui_ui::Ui&, target: u64) -> i64 {
    var i: i64 = 0;
    while i < ui.nodes.len {
        if ui.nodes[i].eid == target { return i; }
        i += 1;
    }
    -1
}

fn has_node_eid(ui: const kui_ui::Ui&, target: u64) -> bool {
    find_node_idx(ui, target) >= 0
}

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

// 1. Direct port of Rust unit test `formats_tabular_minutes_and_seconds_cleanly`.
fn test_formats_tabular_minutes_and_seconds_cleanly() {
    assert(kui_thinking_state::format_thinking_timer(0) == "0:00");
    assert(kui_thinking_state::format_thinking_timer(8) == "0:08");
    assert(kui_thinking_state::format_thinking_timer(65) == "1:05");
    assert(kui_thinking_state::format_thinking_timer(612) == "10:12");
    assert(kui_thinking_state::format_thinking_timer(136) == "2:16");
    assert(kui_thinking_state::format_thinking_timer(-5) == "0:00");
}

// 2. Direct port of Rust unit test `default_steps_start_with_branded_search_and_more_overflow`.
fn test_default_steps_start_with_branded_search_and_more_overflow() {
    let steps = kui_thinking_state::default_steps();
    assert(steps.len == 4);
    assert(steps[0].kind == kui_thinking_state::ThinkingStepKind.Search);
    assert(steps[0].sources.len == 7);
    assert(steps[0].visible_source_limit == 4);
    assert(steps[0].sources[0].label == "Notion · Q4 Launch Spec");
    assert(steps[0].sources[0].brand == "notion");
    assert(steps[0].sources[0].has_href && steps[0].sources[0].href == "https://notion.so/kense/q4-launch-spec");
    assert(steps[0].sources[6].brand == "figma");
    assert(steps[1].kind == kui_thinking_state::ThinkingStepKind.Step && steps[1].sources.len == 0);
    assert(steps[2].kind == kui_thinking_state::ThinkingStepKind.Step && steps[2].sources.len == 0);
    assert(steps[3].kind == kui_thinking_state::ThinkingStepKind.Step && steps[3].sources.len == 0);
}

// 3. Builders, non-hardcoded Done duration, >120s custom run (no 120s clock cap), and typed events.
fn test_builders_custom_duration_and_no_120s_cap() {
    kui_ui::set_test_clock(true, 100.0);
    kui::reset_theme();

    // ThinkingSourcePill & ThinkingStep builders + clamping.
    let pill_plain = kui_thinking_state::new("Internal Spec", "notion");
    assert(pill_plain.label == "Internal Spec" && pill_plain.brand == "notion" && !pill_plain.has_href);
    let pill_linked = pill_plain.with_href("https://notion.so/spec");
    assert(pill_linked.has_href && pill_linked.href == "https://notion.so/spec");

    var srcs: kui_thinking_state::ThinkingSourcePill[..10] = [];
    srcs.push(pill_linked);
    let clamped_search = kui_thinking_state::search("Custom search", srcs).with_visible_limit(0);
    assert(clamped_search.visible_source_limit == 1);
    assert(clamped_search.sources.len == 1);

    // step_ms clamping [250..=8000] + non-hardcoded Done seconds (5 steps * 3000ms => (5+1)*3000/1000 = 18s).
    var custom_steps: kui_thinking_state::ThinkingStep[..16] = [];
    var idx: i64 = 0;
    while idx < 5 {
        custom_steps.push(kui_thinking_state::step(str("Step ", idx)));
        idx += 1;
    }
    var panel = kui_thinking_state::new("custom-dur")
        .with_steps(custom_steps)
        .with_step_ms(3000)
        .with_done_label("Audit complete");
    assert(panel.step_ms == 3000);
    assert(panel.is_expanded());
    assert(!panel.is_done());
    assert(panel.elapsed_seconds() == 2); // base_offset_ms = 2400

    let low_clamp = kui_thinking_state::new("c-lo").with_step_ms(50);
    let hi_clamp = kui_thinking_state::new("c-hi").with_step_ms(50000);
    assert(low_clamp.step_ms == 250);
    assert(hi_clamp.step_ms == 8000);

    // complete_now computes max(8, (steps.len + 1) * step_ms / 1000) = 18 (NOT hardcoded 8!).
    panel.complete_now();
    assert(panel.is_done());
    assert(panel.elapsed_seconds() == 18);
    assert(panel.events().len == 1);
    var saw_done_18 = false;
    match panel.events()[0] {
        Done d => { saw_done_18 = d.elapsed_seconds == 18; },
        _ => {},
    }
    assert(saw_done_18);

    // Calling complete_now again does not duplicate Done event.
    panel.complete_now();
    assert(panel.events().len == 1);

    // with_completed(true) computes max(8, steps.len * step_ms / 1000) = 15 for 5 * 3000ms, 8 for default 4 * 1600ms.
    let pre_done_custom = kui_thinking_state::new("pre-custom")
        .with_steps(custom_steps)
        .with_step_ms(3000)
        .with_completed(true);
    assert(pre_done_custom.is_done() && pre_done_custom.elapsed_seconds() == 15);
    let pre_done_default = kui_thinking_state::new("pre-default").with_completed(true);
    assert(pre_done_default.is_done() && pre_done_default.elapsed_seconds() == 8);

    // >120s custom run: 16 steps * 8000ms => total_run_ms = 17 * 8000 = 136_000ms (136s > 120s!).
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    var long_steps: kui_thinking_state::ThinkingStep[..16] = [];
    var li: i64 = 0;
    while li < 16 {
        long_steps.push(kui_thinking_state::step(str("Long step ", li)));
        li += 1;
    }
    var long_panel = kui_thinking_state::new("long-run")
        .with_steps(long_steps)
        .with_step_ms(8000);
    ts_frame(long_panel, ui, dl);
    assert(!long_panel.is_done());

    // Advance 125 seconds (past old 120s cap): must STILL be live at 127s ("2:07")!
    kui_ui::advance_test_clock(125.0);
    ts_frame(long_panel, ui, dl);
    assert(!long_panel.is_done());
    assert(long_panel.elapsed_seconds() == 127);
    assert(kui_ui::drawlist_has_text(dl, "2:07"));

    // Advance another 10 seconds (raw = 2400 + 135000 = 137400 >= 136000): completes at 136s ("2:16")!
    kui_ui::advance_test_clock(10.0);
    ts_frame(long_panel, ui, dl);
    assert(long_panel.is_done());
    assert(long_panel.elapsed_seconds() == 136);
    assert(kui_ui::drawlist_has_text(dl, "2:16"));
    assert(kui_ui::drawlist_has_text(dl, "Worked for"));

    kui_ui::set_test_clock(false);
}

// 4. Step progression timing, 6px vertical arrival glide + fade, Done/Replay clicks, and with_loop(true) 3.0s auto-replay.
fn test_step_progression_arrival_glide_and_loop_playback() {
    kui_ui::set_test_clock(true, 10.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var panel = kui_thinking_state::new("prog-panel").with_loop(true);
    let base = kui_thinking_state::root_eid("prog-panel");

    // Frame 0 (raw = 2400ms): 2 steps revealed, timer 0:02, Done button visible, completion row not painted.
    ts_frame(panel, ui, dl);
    assert(!panel.is_done());
    assert(ui.needs_redraw);
    assert(has_node_eid(ui, kui_thinking_state::step_row_eid(base, 0)));
    assert(has_node_eid(ui, kui_thinking_state::step_row_eid(base, 1)));
    assert(!has_node_eid(ui, kui_thinking_state::step_row_eid(base, 2)));
    assert(kui_ui::drawlist_has_text(dl, "0:02"));
    assert(kui_ui::drawlist_has_text(dl, "Done"));
    assert(!kui_ui::drawlist_has_text(dl, "Finished thinking"));

    // Advance +0.90s -> raw = 3300ms: step 2 just arrived (birth = 3200ms, age = 100ms < 380ms).
    // Verify 6px vertical arrival glide (0 < inset_top < 6) and fade (0 < opacity < 1).
    kui_ui::advance_test_clock(0.90);
    ts_frame(panel, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "0:03"));
    let row2_idx = find_node_idx(ui, kui_thinking_state::step_row_eid(base, 2));
    assert(row2_idx >= 0);
    assert(ui.nodes[row2_idx].style.opacity > 0.05 && ui.nodes[row2_idx].style.opacity < 0.98);
    assert(ui.nodes[row2_idx].style.has_top);
    assert(ui.nodes[row2_idx].style.inset_top > 0.1 && ui.nodes[row2_idx].style.inset_top < 6.0);

    // Advance +0.40s -> step 2 settled (age = 500ms >= 380ms): opacity == 1.0, inset_top == 0.0.
    kui_ui::advance_test_clock(0.40);
    ts_frame(panel, ui, dl);
    let row2_settled = find_node_idx(ui, kui_thinking_state::step_row_eid(base, 2));
    assert(row2_settled >= 0);
    assert(abs(ui.nodes[row2_settled].style.opacity - 1.0) < 0.01);
    assert(abs(ui.nodes[row2_settled].style.inset_top) < 0.01);

    // Advance to raw >= 8000ms -> natural auto-completion at 0:08!
    kui_ui::advance_test_clock(4.50);
    ts_frame(panel, ui, dl);
    assert(panel.is_done());
    assert(panel.elapsed_seconds() == 8);
    assert(has_node_eid(ui, kui_thinking_state::step_row_eid(base, 3)));
    assert(kui_ui::drawlist_has_text(dl, "Worked for"));
    assert(kui_ui::drawlist_has_text(dl, "0:08"));
    assert(kui_ui::drawlist_has_text(dl, "Finished thinking"));
    assert(kui_ui::drawlist_has_text(dl, "Replay"));

    // with_loop(true): at +2.5s after settling, still done and still requesting animation frames.
    kui_ui::advance_test_clock(2.50);
    ts_frame(panel, ui, dl);
    assert(panel.is_done());
    assert(ui.needs_redraw);

    // At +3.1s since settling: auto-replays immediately on the same frame!
    panel.clear_events();
    kui_ui::advance_test_clock(0.60);
    ts_frame(panel, ui, dl);
    assert(!panel.is_done());
    assert(panel.elapsed_seconds() == 0);
    assert(kui_ui::drawlist_has_text(dl, "0:00"));
    assert(kui_ui::drawlist_has_text(dl, "Done"));
    assert(has_node_eid(ui, kui_thinking_state::step_row_eid(base, 0)));
    assert(!has_node_eid(ui, kui_thinking_state::step_row_eid(base, 1)));
    assert(panel.events().len == 1);
    var saw_loop_replay = false;
    match panel.events()[0] {
        Replayed => { saw_loop_replay = true; },
        _ => {},
    }
    assert(saw_loop_replay);

    // Click Done button -> zero 1-frame stale state: immediately Done on the same frame!
    panel.clear_events();
    assert(kui_ui::click_eid(ui, kui_thinking_state::finish_btn_eid("prog-panel")));
    ts_frame(panel, ui, dl);
    assert(panel.is_done());
    assert(kui_ui::drawlist_has_text(dl, "Worked for"));
    assert(kui_ui::drawlist_has_text(dl, "Replay"));
    assert(kui_ui::drawlist_has_text(dl, "Finished thinking"));
    assert(panel.events().len == 1);

    // Click Replay button -> zero 1-frame stale state: immediately live at 0:00 on the same frame!
    panel.clear_events();
    assert(kui_ui::click_eid(ui, kui_thinking_state::replay_btn_eid("prog-panel")));
    ts_frame(panel, ui, dl);
    assert(!panel.is_done());
    assert(panel.elapsed_seconds() == 0);
    assert(kui_ui::drawlist_has_text(dl, "0:00"));
    assert(kui_ui::drawlist_has_text(dl, "Done"));
    assert(!kui_ui::drawlist_has_text(dl, "Finished thinking"));

    kui_ui::set_test_clock(false);
}

// 5. Per-step "+N more" expansion (independent per Search step, no global shared expanded_more).
fn test_per_step_more_sources_expansion() {
    kui_ui::set_test_clock(true, 20.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var s0_pills: kui_thinking_state::ThinkingSourcePill[..10] = [];
    s0_pills.push(kui_thinking_state::new("Docs A", "notion").with_href("https://a.example/1"));
    s0_pills.push(kui_thinking_state::new("Docs B", "slack").with_href("https://a.example/2"));
    s0_pills.push(kui_thinking_state::new("Docs C", "github").with_href("https://a.example/3"));
    s0_pills.push(kui_thinking_state::new("Docs D", "linear").with_href("https://a.example/4"));

    var s1_pills: kui_thinking_state::ThinkingSourcePill[..10] = [];
    s1_pills.push(kui_thinking_state::new("Web X", "stripe").with_href("https://b.example/1"));
    s1_pills.push(kui_thinking_state::new("Web Y", "figma").with_href("https://b.example/2"));
    s1_pills.push(kui_thinking_state::new("Web Z", "google drive").with_href("https://b.example/3"));

    var two_searches: kui_thinking_state::ThinkingStep[..16] = [];
    two_searches.push(kui_thinking_state::search("Workspace search", s0_pills).with_visible_limit(2));
    two_searches.push(kui_thinking_state::search("External search", s1_pills).with_visible_limit(1));

    var panel = kui_thinking_state::new("multi-search")
        .with_steps(two_searches)
        .with_completed(true);
    let base = kui_thinking_state::root_eid("multi-search");

    ts_frame(panel, ui, dl);
    assert(!panel.is_more_expanded(0) && !panel.is_more_expanded(1));
    assert(kui_ui::drawlist_has_text(dl, "Docs A") && kui_ui::drawlist_has_text(dl, "Docs B"));
    assert(!kui_ui::drawlist_has_text(dl, "Docs C"));
    assert(kui_ui::drawlist_has_text(dl, "Web X") && !kui_ui::drawlist_has_text(dl, "Web Y"));
    assert(has_node_eid(ui, kui_thinking_state::more_srcs_eid(base, 0)));
    assert(has_node_eid(ui, kui_thinking_state::more_srcs_eid(base, 1)));

    // Expand step 0 ONLY -> step 1 must stay collapsed!
    assert(kui_ui::click_eid(ui, kui_thinking_state::more_srcs_eid(base, 0)));
    ts_frame(panel, ui, dl);
    assert(panel.is_more_expanded(0) && !panel.is_more_expanded(1));
    assert(kui_ui::drawlist_has_text(dl, "Docs C") && kui_ui::drawlist_has_text(dl, "Docs D"));
    assert(!has_node_eid(ui, kui_thinking_state::more_srcs_eid(base, 0)));
    assert(has_node_eid(ui, kui_thinking_state::more_srcs_eid(base, 1)));
    assert(!kui_ui::drawlist_has_text(dl, "Web Y") && !kui_ui::drawlist_has_text(dl, "Web Z"));
    assert(panel.events().len == 1);
    var saw_step0 = false;
    match panel.events()[0] {
        MoreSourcesExpanded ev => { saw_step0 = ev.step_index == 0; },
        _ => {},
    }
    assert(saw_step0);

    // Now expand step 1 -> step 1 reveals Web Y and Web Z on the same frame!
    panel.clear_events();
    assert(kui_ui::click_eid(ui, kui_thinking_state::more_srcs_eid(base, 1)));
    ts_frame(panel, ui, dl);
    assert(panel.is_more_expanded(1));
    assert(kui_ui::drawlist_has_text(dl, "Web Y") && kui_ui::drawlist_has_text(dl, "Web Z"));
    assert(!has_node_eid(ui, kui_thinking_state::more_srcs_eid(base, 1)));
    var saw_step1 = false;
    match panel.events()[0] {
        MoreSourcesExpanded ev => { saw_step1 = ev.step_index == 1; },
        _ => {},
    }
    assert(saw_step1);

    kui_ui::set_test_clock(false);
}

// 6. Source pill hover URL banner & floating pro_timed_toast in BOTH normal AND reduced-motion mode.
fn test_source_pill_hover_and_toast_normal_and_reduced_motion() {
    kui_ui::set_test_clock(true, 30.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var panel = kui_thinking_state::new("toast-normal").with_completed(true);
    let base = kui_thinking_state::root_eid("toast-normal");
    let pill0 = kui_thinking_state::src_pill_eid(base, 0, 0);
    let tip0 = kui_thinking_state::src_tip_eid(base, 0);
    let toast_id = kui_thinking_state::toast_eid(base);

    // Initially no hover URL banner and no toast.
    ts_frame(panel, ui, dl);
    assert(!has_node_eid(ui, tip0));
    assert(!has_node_eid(ui, toast_id));

    // Hover pill 0 -> animated hover URL banner opens (0.20s + 5px settle).
    assert(kui_ui::hover_eid(ui, pill0));
    ts_frame(panel, ui, dl);
    kui_ui::advance_test_clock(0.08);
    ts_frame(panel, ui, dl);
    let tip_mid = find_node_idx(ui, tip0);
    assert(tip_mid >= 0);
    assert(ui.nodes[tip_mid].style.opacity > 0.05 && ui.nodes[tip_mid].style.opacity < 0.99);
    assert(ui.nodes[tip_mid].style.inset_top > 0.05 && ui.nodes[tip_mid].style.inset_top < 5.0);
    assert(kui_ui::drawlist_has_text(dl, "https://notion.so/kense/q4-launch-spec"));

    // Settle hover banner, then move mouse away -> exit animates over 0.15s with last URL, then unmounts.
    kui_ui::advance_test_clock(0.60);
    ts_frame(panel, ui, dl);
    move_mouse(ui, 4.0, 4.0);
    ts_frame(panel, ui, dl);
    kui_ui::advance_test_clock(0.05);
    ts_frame(panel, ui, dl);
    assert(has_node_eid(ui, tip0));
    kui_ui::advance_test_clock(0.70);
    ts_frame(panel, ui, dl);
    assert(!has_node_eid(ui, tip0));

    // Click pill 0 in normal mode -> floating absolute pro_timed_toast displays on SAME frame + SourceOpened event!
    assert(kui_ui::click_eid(ui, pill0));
    ts_frame(panel, ui, dl);
    assert(panel.events().len == 1);
    var opened_ok = false;
    match panel.events()[0] {
        SourceOpened ev => {
            opened_ok = ev.source.label == "Notion · Q4 Launch Spec"
                && ev.source.brand == "notion"
                && ev.source.has_href
                && ev.source.href == "https://notion.so/kense/q4-launch-spec";
        },
        _ => {},
    }
    assert(opened_ok);

    // Advance 0.30s so toast reaches full opacity; verify absolute positioning & text.
    kui_ui::advance_test_clock(0.30);
    ts_frame(panel, ui, dl);
    let toast_idx = find_node_idx(ui, toast_id);
    assert(toast_idx >= 0);
    assert(ui.nodes[toast_idx].style.position == kui_ui::Position.Absolute);
    assert(kui_ui::drawlist_has_text(dl, "Notion · Q4 Launch Spec · https://notion.so/kense/q4-launch-spec"));

    // Hovering toast pauses auto-dismissal even past 2.60s!
    assert(kui_ui::hover_eid(ui, toast_id));
    ts_frame(panel, ui, dl);
    kui_ui::advance_test_clock(3.0);
    ts_frame(panel, ui, dl);
    assert(has_node_eid(ui, toast_id));

    // Move mouse away and advance 2.5s -> toast dismisses cleanly.
    move_mouse(ui, 4.0, 4.0);
    ts_frame(panel, ui, dl);
    kui_ui::advance_test_clock(2.50);
    ts_frame(panel, ui, dl);
    assert(!has_node_eid(ui, toast_id));

    // Pill without href falls back to "workspace" in toast and pill.label in hover banner.
    var no_href_pills: kui_thinking_state::ThinkingSourcePill[..10] = [];
    no_href_pills.push(kui_thinking_state::new("Local Memo", "notion"));
    var no_href_steps: kui_thinking_state::ThinkingStep[..16] = [];
    no_href_steps.push(kui_thinking_state::search("Local lookup", no_href_pills));
    var nh_panel = kui_thinking_state::new("no-href").with_steps(no_href_steps).with_completed(true);
    let nh_base = kui_thinking_state::root_eid("no-href");
    ts_frame(nh_panel, ui, dl);
    assert(kui_ui::click_eid(ui, kui_thinking_state::src_pill_eid(nh_base, 0, 0)));
    ts_frame(nh_panel, ui, dl);
    kui_ui::advance_test_clock(0.30);
    ts_frame(nh_panel, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Local Memo · workspace"));

    // CRITICAL REGRESSION TEST: Reduced-motion mode MUST still show the floating toast on source pill click!
    var ui_rm = kui_ui::Ui { .. };
    var dl_rm = kui_ui::DrawList { .. };
    kui::init(ui_rm);
    ui_rm.reduced_motion = true;

    var rm_panel = kui_thinking_state::new("toast-rm");
    let rm_base = kui_thinking_state::root_eid("toast-rm");
    let rm_pill0 = kui_thinking_state::src_pill_eid(rm_base, 0, 0);
    let rm_toast = kui_thinking_state::toast_eid(rm_base);

    // Frame 0 in reduced-motion: immediately completes with all 4 steps and zero arrival offset.
    ts_frame(rm_panel, ui_rm, dl_rm);
    assert(rm_panel.is_done());
    assert(!has_node_eid(ui_rm, rm_toast));

    // Click pill 0 in reduced-motion -> floating toast MUST appear immediately at full opacity!
    assert(kui_ui::click_eid(ui_rm, rm_pill0));
    ts_frame(rm_panel, ui_rm, dl_rm);
    let rm_toast_idx = find_node_idx(ui_rm, rm_toast);
    assert(rm_toast_idx >= 0);
    assert(ui_rm.nodes[rm_toast_idx].style.position == kui_ui::Position.Absolute);
    assert(abs(ui_rm.nodes[rm_toast_idx].style.opacity - 1.0) < 0.01);
    assert(kui_ui::drawlist_has_text(dl_rm, "Notion · Q4 Launch Spec · https://notion.so/kense/q4-launch-spec"));

    // Advance 1.0s (still < 2.60s) -> toast stays visible in reduced-motion!
    kui_ui::advance_test_clock(1.0);
    ts_frame(rm_panel, ui_rm, dl_rm);
    assert(has_node_eid(ui_rm, rm_toast));

    // Advance +2.0s (total 3.0s >= 2.60s) -> toast dismisses cleanly!
    kui_ui::advance_test_clock(2.0);
    ts_frame(rm_panel, ui_rm, dl_rm);
    assert(!has_node_eid(ui_rm, rm_toast));

    kui_ui::set_test_clock(false);
}

// 7. Collapse/expand `pro_fold` motion (normal spring & reduced-motion snap) with zero stale frames.
fn test_collapse_expand_pro_fold() {
    kui_ui::set_test_clock(true, 50.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var panel = kui_thinking_state::new("fold-panel").with_completed(true);
    let base = kui_thinking_state::root_eid("fold-panel");
    let card_id = kui_thinking_state::card_eid(base);
    let head_id = kui_thinking_state::head_btn_eid(base);
    let fold_id = kui_thinking_state::body_fold_eid(base);

    // Initially expanded: full card height.
    ts_frame(panel, ui, dl);
    let full_card_h = ui.bounds_of(card_id).size.height;
    let full_body_h = ui.bounds_of(fold_id).size.height;
    assert(panel.is_expanded());
    assert(full_body_h > 100.0);
    assert(full_card_h > full_body_h + 40.0);

    // Click header to collapse -> immediate state flip + ExpandedChanged(false) on same frame!
    assert(kui_ui::click_eid(ui, head_id));
    ts_frame(panel, ui, dl);
    assert(!panel.is_expanded());
    assert(panel.events().len == 1);
    var saw_collapsed = false;
    match panel.events()[0] {
        ExpandedChanged ev => { saw_collapsed = !ev.expanded; },
        _ => {},
    }
    assert(saw_collapsed);
    let head_idx = find_node_idx(ui, head_id);
    assert(head_idx >= 0 && !ui.nodes[head_idx].style.expanded);

    // Mid-fold (+0.10s): spring is smoothly folding height strictly between collapsed and full!
    kui_ui::advance_test_clock(0.10);
    ts_frame(panel, ui, dl);
    let mid_card_h = ui.bounds_of(card_id).size.height;
    assert(mid_card_h < full_card_h - 5.0);
    assert(mid_card_h > 80.0);
    assert(ui.needs_redraw);

    // Settled collapsed (+1.0s): body unmounted, card height shrinks to header + padding only!
    kui_ui::advance_test_clock(1.0);
    ts_frame(panel, ui, dl);
    let collapsed_h = ui.bounds_of(card_id).size.height;
    assert(!has_node_eid(ui, fold_id));
    assert(collapsed_h < full_card_h - 100.0);
    assert(collapsed_h >= 60.0 && collapsed_h <= 80.0);

    // Click header to expand again -> springs back open!
    panel.clear_events();
    assert(kui_ui::click_eid(ui, head_id));
    ts_frame(panel, ui, dl);
    assert(panel.is_expanded());
    kui_ui::advance_test_clock(1.0);
    ts_frame(panel, ui, dl);
    assert(has_node_eid(ui, fold_id));
    assert(abs(ui.bounds_of(card_id).size.height - full_card_h) < 1.5);

    // Reduced-motion snap: with_expanded(false) starts collapsed, toggle expands immediately in 1 frame.
    ui.reduced_motion = true;
    var rm_panel = kui_thinking_state::new("fold-rm").with_completed(true).with_expanded(false);
    let rm_base = kui_thinking_state::root_eid("fold-rm");
    ts_frame(rm_panel, ui, dl);
    assert(!has_node_eid(ui, kui_thinking_state::body_fold_eid(rm_base)));
    assert(kui_ui::click_eid(ui, kui_thinking_state::head_btn_eid(rm_base)));
    ts_frame(rm_panel, ui, dl);
    assert(rm_panel.is_expanded());
    assert(has_node_eid(ui, kui_thinking_state::body_fold_eid(rm_base)));

    kui_ui::set_test_clock(false);
}

// 8. Loading skeleton & empty state + "Start thinking trace" CTA zero-stale-frame transition.
fn test_loading_and_empty_states() {
    kui_ui::set_test_clock(true, 60.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    // Loading state: busy region, 480px loading-card, 3 skeleton bars, no trace text.
    var ld = kui_thinking_state::new("ld-panel").with_loading(true);
    let ld_base = kui_thinking_state::root_eid("ld-panel");
    ts_frame(ld, ui, dl);
    let ld_root_idx = find_node_idx(ui, ld_base);
    assert(ld_root_idx >= 0 && ui.nodes[ld_root_idx].style.busy);
    let ld_card_b = ui.bounds_of(kui_ui::eid_child(ld_base, "loading-card"));
    assert(abs(ld_card_b.size.width - 480.0) < 1.0);
    assert(!kui_ui::drawlist_has_text(dl, "Searched workspace & web"));

    // Empty state: "No active reasoning trace" + "Start thinking trace" CTA button.
    var emp = kui_thinking_state::new("emp-panel").with_empty(true);
    let emp_base = kui_thinking_state::root_eid("emp-panel");
    let cta_eid = kui_thinking_state::start_empty_btn_eid("emp-panel");
    ts_frame(emp, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No active reasoning trace"));
    assert(kui_ui::drawlist_has_text(dl, "Start thinking trace"));
    assert(has_node_eid(ui, cta_eid));
    let emp_card_b = ui.bounds_of(kui_ui::eid_child(emp_base, "empty-card"));
    assert(abs(emp_card_b.size.width - 480.0) < 1.0);

    // Click CTA -> zero 1-frame stale state: transitions immediately to live thinking trace at 0:00!
    assert(kui_ui::click_eid(ui, cta_eid));
    ts_frame(emp, ui, dl);
    assert(!emp.empty);
    assert(!emp.is_done());
    assert(emp.elapsed_seconds() == 0);
    assert(kui_ui::drawlist_has_text(dl, "0:00"));
    assert(kui_ui::drawlist_has_text(dl, "Done"));
    assert(!kui_ui::drawlist_has_text(dl, "No active reasoning trace"));
    assert(emp.events().len == 1);

    kui_ui::set_test_clock(false);
}

// 9. Desktop 1280 & Mobile 390 layout parity (p(20), flush pixel-mark-to-rail alignment, continuous rail, small Done btn) + Dark/ZH.
fn test_desktop_mobile_layout_alignment_dark_and_zh() {
    kui_ui::set_test_clock(true, 70.0);
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var panel = kui_thinking_state::new("layout-panel");
    let base = kui_thinking_state::root_eid("layout-panel");
    let card_id = kui_thinking_state::card_eid(base);
    let lead_id = kui_thinking_state::head_lead_eid(base);
    let node0_id = kui_thinking_state::step_node_eid(base, 0);
    let rail0_id = kui_thinking_state::step_rail_eid(base, 0);
    let row0_id = kui_thinking_state::step_row_eid(base, 0);
    let done_btn_id = kui_thinking_state::finish_btn_eid("layout-panel");

    // Desktop 1280x800: outer p(20), centered 480px card.
    ts_frame(panel, ui, dl, 1280.0, 800.0);
    let card_b = ui.bounds_of(card_id);
    assert(abs(card_b.size.width - 480.0) < 0.5);
    assert(abs(card_b.origin.x - 400.0) < 0.5);
    assert(abs(card_b.origin.y - 20.0) < 0.5);

    // Flush alignment: 16px header pixel mark aligns FLUSH with 16px timeline node below (via ml(-10) + px(10))!
    let lead_b = ui.bounds_of(lead_id);
    let node0_b = ui.bounds_of(node0_id);
    assert(abs(lead_b.size.width - 16.0) < 0.5);
    assert(abs(node0_b.size.width - 16.0) < 0.5);
    assert(abs(lead_b.origin.x - node0_b.origin.x) < 0.5);

    // Continuous timeline rail: 1px wide centered at node0_x + 7.5, spanning row0 from +21.0 down to height - 2.0!
    let row0_b = ui.bounds_of(row0_id);
    let rail0_b = ui.bounds_of(rail0_id);
    assert(abs(rail0_b.size.width - 1.0) < 0.2);
    assert(abs(rail0_b.origin.x - (node0_b.origin.x + 7.5)) < 0.5);
    assert(abs(rail0_b.origin.y - (row0_b.origin.y + 21.0)) < 0.5);
    assert(abs((rail0_b.origin.y + rail0_b.size.height) - (row0_b.origin.y + row0_b.size.height - 2.0)) < 0.5);
    assert(rail0_b.size.height > 60.0);

    // Done button uses pro_btn_icon(..., small=true -> 28px height).
    let done_b = ui.bounds_of(done_btn_id);
    assert(abs(done_b.size.height - 28.0) < 0.5);

    // Mobile 390x844: card fits cleanly at 350px (390 - 40), flush alignment holds, zero horizontal overflow!
    ts_frame(panel, ui, dl, 390.0, 844.0);
    let mob_card = ui.bounds_of(card_id);
    assert(abs(mob_card.size.width - 350.0) < 0.5);
    assert(abs(mob_card.origin.x - 20.0) < 0.5);
    assert(abs(ui.bounds_of(lead_id).origin.x - ui.bounds_of(node0_id).origin.x) < 0.5);
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        let nb = ui.nodes[ni].layout_bounds;
        if nb.size.width > 0.0 && nb.size.height > 0.0 {
            assert(nb.origin.x >= -0.5);
            assert(nb.origin.x + nb.size.width <= 390.5);
        }
        ni += 1;
    }

    // Dark mode + Chinese i18n render cleanly.
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui);
    ui.chinese = true;
    panel.complete_now();
    ts_frame(panel, ui, dl, 1280.0, 800.0);
    assert(kui_ui::drawlist_has_text(dl, "思考耗时"));
    assert(kui_ui::drawlist_has_text(dl, "已检索工作区与网页来源"));
    assert(kui_ui::drawlist_has_text(dl, "正在研读 7 份 Q4 发布就绪度相关资料"));
    assert(kui_ui::drawlist_has_text(dl, "思考完成"));
    assert(kui_ui::drawlist_has_text(dl, "重播"));
    assert(kui_ui::drawlist_has_text(dl, "+3 更多"));

    kui::reset_theme();
    kui_ui::set_test_clock(false);
}

// 10. `demo(ui)` `preview_slot` session isolation and fresh session reset via `begin_demo`.
fn test_demo_session_isolation() {
    kui_ui::set_test_clock(true, 90.0);
    var ui_a = kui_ui::Ui { .. };
    var ui_b = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.preview_slot = 6;
    ui_b.preview_slot = 7;
    ui_a.chinese = false;
    ui_b.chinese = true;

    let base = kui_thinking_state::root_eid("thinking-state");
    let done_id = kui_thinking_state::finish_btn_eid("thinking-state");
    let head_id = kui_thinking_state::head_btn_eid(base);
    let more_id = kui_thinking_state::more_srcs_eid(base, 0);

    // Both sessions start live independently.
    demo_frame(ui_a, dl_a);
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_a, "Done"));
    assert(kui_ui::drawlist_has_text(dl_a, "Searched workspace & web"));
    assert(kui_ui::drawlist_has_text(dl_b, "完成"));
    assert(kui_ui::drawlist_has_text(dl_b, "已检索工作区与网页来源"));

    // Mutate session A (expand "+3 more", click Done, collapse) -> session B must remain completely isolated!
    assert(kui_ui::click_eid(ui_a, more_id));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Figma · Chat chrome v4"));

    assert(kui_ui::click_eid(ui_a, done_id));
    demo_frame(ui_a, dl_a);
    assert(kui_ui::drawlist_has_text(dl_a, "Worked for"));
    assert(kui_ui::drawlist_has_text(dl_a, "Replay"));

    assert(kui_ui::click_eid(ui_a, head_id));
    demo_frame(ui_a, dl_a);
    kui_ui::advance_test_clock(0.8);
    demo_frame(ui_a, dl_a);
    assert(!has_node_eid(ui_a, kui_thinking_state::body_fold_eid(base)));

    // Session B is still live, expanded, and un-expanded-more!
    demo_frame(ui_b, dl_b);
    assert(kui_ui::drawlist_has_text(dl_b, "完成"));
    assert(kui_ui::drawlist_has_text(dl_b, "+3 更多"));
    assert(!kui_ui::drawlist_has_text(dl_b, "Figma · Chat chrome v4"));
    assert(has_node_eid(ui_b, kui_thinking_state::body_fold_eid(base)));

    // Brand-new UI session reusing slot 6 cleanly resets via begin_demo (zero sticky completion).
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 6;
    demo_frame(ui_fresh, dl_fresh);
    assert(kui_ui::drawlist_has_text(dl_fresh, "Done"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "+3 more"));
    assert(!kui_ui::drawlist_has_text(dl_fresh, "Worked for"));

    kui_ui::set_test_clock(false);
}
