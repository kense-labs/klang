// Comprehensive parity tests for KUI `agent-steering` (AgentSteering):
//   1. Direct port of Rust `default_plan_starts_at_step_two_with_one_queued_note`
//   2. Direct port of Rust `elapsed_clock_and_step_notes_preserve_pickup_mode`
//   3. Full builders, getters, mutators, dynamic queue (>3 notes), & exact Rust `AgentSteeringEvent` payloads
//   4. Real `Editor` typing, `Return` (queue next step), `Cmd+Return` / `Ctrl+Return` (interrupt now),
//      and `Escape` (closes Policy popover first, else clears draft, else blurs editor)
//   5. Step notes preserved across step advances (never wiped or teleported), landing glide/glow + pickup modes
//   6. Real elapsed clock, Pause preserving elapsed time (never resetting to 0), `7.5s` `auto_tick`, & 0 idle RAF
//   7. `pro_fold` on queue tray (folds on empty or `Done`) & composer (folds on `Done` + disables actions) + Replay
//   8. Policy popover: floating `168px` vertical overlay ABOVE trigger with `shadow_lg`, outside-click & `Escape`
//      dismiss, dimmed `0.42` + disabled + auto-closed when switched to `Chat` mode, & `pro_pill_indicator`
//   9. Auto-dismissing `pro_timed_toast` (hover pause + 2.6s dismiss), `loading` skeleton, `empty` state (EN+ZH),
//      `reduced_motion`, Desktop `1280x760` & Mobile `390x760` layout (no overflow), ARIA, & `demo()` isolation.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_steering;

fn steer_frame(
    st: kui_agent_steering::AgentSteering&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = st.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_agent_steering::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn click_eid(ui: kui_ui::Ui&, target: u64) {
    let b = ui.bounds_of(target);
    assert(b.size.width > 0.0 && b.size.height > 0.0);
    click_at(ui, b.origin.x + b.size.width * 0.5, b.origin.y + b.size.height * 0.5);
}

fn type_ascii(ui: kui_ui::Ui&, text: const u8[:]) {
    var idx: i64 = 0;
    while idx < text.len {
        ui.push_event_key(
            kui_ui::UiEvent { kind: kui_ui::UiEventKind.TextInput, codepoint: text[idx], .. },
            "",
        );
        idx += 1;
    }
}

fn press_key(ui: kui_ui::Ui&, key_name: const u8[:], meta: bool = false, ctrl: bool = false) {
    ui.push_event_key(
        kui_ui::UiEvent {
            kind: kui_ui::UiEventKind.KeyDown,
            meta: meta,
            ctrl: ctrl,
            ..
        },
        key_name,
    );
}

fn find_node_by_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx as i32; }
        idx += 1;
    }
    -1
}

fn contains_sub(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    var i: i64 = 0;
    while i <= hay.len - needle.len {
        var ok = true;
        var j: i64 = 0;
        while j < needle.len {
            if hay[i + j] != needle[j] { ok = false; break; }
            j += 1;
        }
        if ok { return true; }
        i += 1;
    }
    false
}

// 1. Direct port of Rust `default_plan_starts_at_step_two_with_one_queued_note`
fn test_default_plan_starts_at_step_two_with_one_queued_note() {
    let steps = kui_agent_steering::default_steer_steps();
    let queue = kui_agent_steering::default_steer_queue();
    assert(steps.len == 5);
    assert(steps[0].status == kui_agent_steering::SteerStepStatus.Done);
    assert(steps[1].status == kui_agent_steering::SteerStepStatus.Active);
    assert(steps[2].status == kui_agent_steering::SteerStepStatus.Pending);
    assert(steps[3].status == kui_agent_steering::SteerStepStatus.Pending);
    assert(steps[4].status == kui_agent_steering::SteerStepStatus.Pending);
    assert(queue.len == 1);
    assert(contains_sub(queue[0].text, "Postgres 16"));
}

// 2. Direct port of Rust `elapsed_clock_and_step_notes_preserve_pickup_mode`
fn test_elapsed_clock_and_step_notes_preserve_pickup_mode() {
    assert(kui_agent_steering::format_elapsed_clock(128.4) == "2m 08s");
    assert(kui_agent_steering::format_elapsed_clock(9.0) == "9s");
    assert(kui_agent_steering::format_elapsed_clock(0.0) == "0s");
    assert(kui_agent_steering::format_elapsed_clock(-4.0) == "0s");
    assert(kui_agent_steering::format_elapsed_clock(65.9) == "1m 05s");
    assert(kui_agent_steering::format_step_duration(1.4) == "1.4s");
    assert(kui_agent_steering::format_step_duration(1.85) == "1.9s");

    let note = kui_agent_steering::step_note_new(
        "n1",
        "Skip index drop",
        kui_agent_steering::SteerPickedMode.InterruptNow,
    );
    assert(note.picked == kui_agent_steering::SteerPickedMode.InterruptNow);
    assert(note.pickup() == kui_agent_steering::SteerPickedMode.InterruptNow);
    assert(note.text() == "Skip index drop");
    let _, has_landed = note.landed_at();
    assert(!has_landed);

    let note_timed = note.with_landed_at(42.5);
    let lt, has_lt = note_timed.landed_at();
    assert(has_lt && abs(lt - 42.5) < 0.001);

    let st = kui_agent_steering::new("status-default-test");
    assert(st.status() == kui_agent_steering::SteerRunStatus.Running);
    assert(st.auto_tick());
    assert(abs(st.step_budget_secs() - 7.5) < 0.001);
}

// 3. Full builders, dynamic queue (>3 notes, no artificial cap), step note preservation, & exact Rust event payloads
fn test_builders_dynamic_queue_note_preservation_and_events() {
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var pre_notes: kui_agent_steering::SteerStepNote[..4] = [];
    pre_notes.push(kui_agent_steering::step_note_new(
        "pre-1",
        "Verify schema locks first",
        kui_agent_steering::SteerPickedMode.NextStep,
    ));

    var custom_steps: kui_agent_steering::SteerStep[..4] = [];
    custom_steps.push(
        kui_agent_steering::step_new("a", "Inspect schema", kui_agent_steering::SteerStepStatus.Done)
            .with_duration_secs(1.6)
            .with_notes(pre_notes),
    );
    custom_steps.push(
        kui_agent_steering::step_new("b", "Generate SQL", kui_agent_steering::SteerStepStatus.Active)
            .with_duration_secs(2.0),
    );
    custom_steps.push(
        kui_agent_steering::step_new("c", "Validate staging", kui_agent_steering::SteerStepStatus.Pending),
    );

    var init_q: kui_agent_steering::SteerQueuedNote[..2] = [];
    init_q.push(kui_agent_steering::queued_note_new("q-init", "Initial note"));

    var st = kui_agent_steering::new("api-steer")
        .with_title("Custom rollout")
        .with_agent("Sonnet 4.5")
        .with_steps(custom_steps)
        .with_queue(init_q)
        .with_auto_tick(false)
        .with_step_budget_secs(5.0)
        .with_placeholder("Custom steering prompt…");

    assert(st.title == "Custom rollout");
    assert(st.agent == "Sonnet 4.5");
    assert(!st.auto_tick());
    assert(abs(st.step_budget_secs() - 5.0) < 0.001);
    let ph, has_ph = st.placeholder();
    assert(has_ph && ph == "Custom steering prompt…");
    assert(st.steps().len == 3);
    assert(st.steps()[0].notes.len == 1);
    assert(st.steps()[0].notes[0].text == "Verify schema locks first");

    // Queue 5 more notes -> total 6 queued notes (MUST NOT cap at 3!)
    st.queue_note("Note two");
    st.queue_note("Note three");
    st.queue_note("Note four");
    st.queue_note("Note five");
    st.queue_note("Note six");
    assert(st.queue().len == 6);

    // Remove one queued note -> Removed event
    st.remove_queued("steer-3");
    assert(st.queue().len == 5);

    // Promote q-init from queue -> InterruptNow lands on Active step `b` (idx 1)
    st.interrupt_from_queue("q-init");
    assert(st.queue().len == 4);
    assert(st.steps()[1].notes.len == 1);
    assert(st.steps()[1].notes[0].text == "Initial note");
    assert(st.steps()[1].notes[0].picked == kui_agent_steering::SteerPickedMode.InterruptNow);
    let _, has_l = st.steps()[1].notes[0].landed_at();
    assert(has_l);

    // Interrupt directly with text -> also lands on Active step `b`
    st.interrupt_with_text("Add CONCURRENTLY to index");
    assert(st.steps()[1].notes.len == 2);
    assert(st.steps()[1].notes[1].picked == kui_agent_steering::SteerPickedMode.InterruptNow);

    // Advance step b -> c:
    //   - step `a` (Done) STILL keeps its 1 note!
    //   - step `b` (now Done) STILL keeps its 2 interrupt notes (NEVER wiped or teleported!)
    //   - step `c` (now Active) absorbs all 4 remaining queued notes with NextStep pickup!
    st.advance_step();
    assert(st.queue().len == 0);
    assert(st.steps()[0].status == kui_agent_steering::SteerStepStatus.Done);
    assert(st.steps()[0].notes.len == 1);
    assert(st.steps()[0].notes[0].text == "Verify schema locks first");
    assert(st.steps()[1].status == kui_agent_steering::SteerStepStatus.Done);
    assert(st.steps()[1].notes.len == 2);
    assert(st.steps()[1].notes[0].text == "Initial note");
    assert(st.steps()[1].notes[1].text == "Add CONCURRENTLY to index");
    assert(st.steps()[2].status == kui_agent_steering::SteerStepStatus.Active);
    assert(st.steps()[2].notes.len == 4);
    assert(st.steps()[2].notes[0].picked == kui_agent_steering::SteerPickedMode.NextStep);
    assert(st.steps()[2].notes[3].text == "Note six");

    // Verify emitted events & payloads
    let evs = st.events();
    assert(evs.len == 9);
    let ok0 = match evs[0] { Queued q => q.text == "Note two", _ => false };
    let ok5 = match evs[5] { Removed r => r.id == "steer-3", _ => false };
    let ok6 = match evs[6] { Interrupted ir => ir.id == "q-init" && ir.from_queue, _ => false };
    let ok7 = match evs[7] { Interrupted ir => ir.text == "Add CONCURRENTLY to index" && !ir.from_queue, _ => false };
    let ok8 = match evs[8] { StepAdvanced sa => sa.step_index == 2 && sa.picked_count == 4, _ => false };
    assert(ok0 && ok5 && ok6 && ok7 && ok8);

    st.clear_events();
    assert(st.events().len == 0);
}

// 4. Real Editor typing + Return (queue next step) + Cmd+Return / Ctrl+Return (interrupt now) + Escape
fn test_real_editor_typing_return_cmd_return_and_escape() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var st = kui_agent_steering::new("editor-steer").with_auto_tick(false);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let base = kui_ui::eid_hash("editor-steer");

    // Placeholder visible, NO fake "Switch prompt" cycler!
    assert(kui_ui::drawlist_has_text(dl, "Steer the agent…"));
    assert(!kui_ui::drawlist_has_text(dl, "Switch prompt"));
    // Boxed keycaps visible
    assert(kui_ui::drawlist_has_text(dl, "↵"));
    assert(kui_ui::drawlist_has_text(dl, "⌘"));
    assert(kui_ui::drawlist_has_text(dl, "next step"));
    assert(kui_ui::drawlist_has_text(dl, "interrupt now"));

    // Click composer input box -> focuses real Editor
    click_eid(ui, kui_agent_steering::editor_hit_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(kui_agent_steering::editor_eid(base)));

    // Type free-form text -> appears in Editor AND inline "Interrupt now" button appears!
    type_ascii(ui, "Keep legacy user_id views");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui::text_value(st.editor) == "Keep legacy user_id views");
    assert(kui_ui::drawlist_has_text(dl, "Keep legacy user_id views"));
    assert(find_node_by_eid(ui, kui_agent_steering::compose_now_eid(base)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "Interrupt now"));

    // Press plain Return -> queues note for next step & clears Editor!
    press_key(ui, "Return", false, false);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui::text_value(st.editor) == "");
    assert(st.queue().len == 2);
    assert(st.queue()[1].text == "Keep legacy user_id views");
    assert(kui_ui::drawlist_has_text(dl, "Keep legacy user_id views"));

    // Type another prompt and press Cmd+Return -> interrupts active step immediately & shows toast!
    type_ascii(ui, "Use NOT VALID foreign keys");
    press_key(ui, "Return", true, false);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui::text_value(st.editor) == "");
    assert(st.queue().len == 2); // did NOT queue
    assert(st.steps()[1].notes.len == 1);
    assert(st.steps()[1].notes[0].text == "Use NOT VALID foreign keys");
    assert(st.steps()[1].notes[0].picked == kui_agent_steering::SteerPickedMode.InterruptNow);
    assert(kui_ui::drawlist_has_text(dl, "Applied now"));
    assert(st.has_toast);
    assert(find_node_by_eid(ui, kui_agent_steering::toast_eid(base)) >= 0);
    kui_ui::advance_test_clock(0.15);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Interrupted current step and applied instruction"));

    // Also verify Ctrl+Return works identically
    type_ascii(ui, "Skip dropping old columns");
    press_key(ui, "Return", false, true);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.steps()[1].notes.len == 2);
    assert(st.steps()[1].notes[1].text == "Skip dropping old columns");
    assert(st.steps()[1].notes[1].picked == kui_agent_steering::SteerPickedMode.InterruptNow);

    // Escape order: (1) closes Policy popover first WITHOUT clearing draft, (2) clears draft, (3) blurs composer
    type_ascii(ui, "Draft to keep");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    st.policy_open = true;
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.policy_open);
    assert(ui.is_focused(kui_agent_steering::editor_eid(base)));

    press_key(ui, "Escape");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!st.policy_open);
    assert(kui::text_value(st.editor) == "Draft to keep"); // NOT cleared yet!

    press_key(ui, "Escape");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui::text_value(st.editor) == ""); // Draft cleared!
    assert(ui.is_focused(kui_agent_steering::editor_eid(base))); // Still focused!

    press_key(ui, "Escape");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!ui.is_focused(kui_agent_steering::editor_eid(base))); // Blurred to card root!
    assert(ui.is_focused(base));
}

// 5. Real clock, Pause preserving elapsed clock, 7.5s auto_tick, pro_fold on empty/Done, Replay, & 0 idle RAF
fn test_clock_pause_auto_tick_fold_and_idle_raf() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    var st = kui_agent_steering::new("clock-steer");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let base = kui_ui::eid_hash("clock-steer");
    assert(kui_ui::drawlist_has_text(dl, "Running · 2m 08s"));
    assert(ui.needs_redraw); // Running requests RAF

    // Advance 3.0s while Running -> 2m 11s, still step 2 (`3.0 < 7.5s`)
    kui_ui::advance_test_clock(3.0);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(abs(st.elapsed_run_secs() - 131.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "Running · 2m 11s"));
    assert(st.steps()[1].status == kui_agent_steering::SteerStepStatus.Active);

    // Click Pause -> elapsed clock MUST stay at 2m 11s (NEVER reset to 2m 08s!)
    click_eid(ui, kui_agent_steering::pause_resume_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.status() == kui_agent_steering::SteerRunStatus.Paused);
    assert(abs(st.elapsed_run_secs() - 131.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "Paused · 2m 11s"));

    // Advance 20.0s while Paused -> STILL 2m 11s, NOT auto-ticked, and once settled ZERO idle RAF!
    kui_ui::advance_test_clock(20.0);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(1.0);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.status() == kui_agent_steering::SteerRunStatus.Paused);
    assert(abs(st.elapsed_run_secs() - 131.0) < 0.05);
    assert(kui_ui::drawlist_has_text(dl, "Paused · 2m 11s"));
    assert(!ui.needs_redraw); // 0 idle RAF when Paused & settled!

    // Click Resume -> continues cleanly from 2m 11s
    click_eid(ui, kui_agent_steering::pause_resume_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.status() == kui_agent_steering::SteerRunStatus.Running);
    assert(abs(st.elapsed_run_secs() - 131.0) < 0.05);

    // Advance 4.6s -> active_step_accum = 3.0 + 4.6 = 7.6 >= 7.5s -> auto_tick advances step 2 -> step 3
    // and smoothly absorbs q1 ("Postgres 16") into step 3 (`Picked up`)!
    kui_ui::advance_test_clock(4.6);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.steps()[1].status == kui_agent_steering::SteerStepStatus.Done);
    assert(st.steps()[2].status == kui_agent_steering::SteerStepStatus.Active);
    assert(st.steps()[2].notes.len == 1);
    assert(st.steps()[2].notes[0].picked == kui_agent_steering::SteerPickedMode.NextStep);
    assert(st.queue().len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Picked up"));

    // Settle `queue-fold` (0.24s) -> queue tray folds completely closed!
    kui_ui::advance_test_clock(0.4);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.4);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(find_node_by_eid(ui, kui_agent_steering::queue_fold_eid(base)) < 0);

    // Queue a note on final step, then advance remaining steps to Done -> BOTH queue tray & composer fold closed!
    st.advance_step(); // s3 -> s4
    st.advance_step(); // s4 -> s5
    st.queue_note("Final check before merge");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(find_node_by_eid(ui, kui_agent_steering::queue_fold_eid(base)) >= 0);
    assert(find_node_by_eid(ui, kui_agent_steering::compose_fold_eid(base)) >= 0);

    st.advance_step(); // s5 -> Done
    assert(st.status() == kui_agent_steering::SteerRunStatus.Done);
    // Done disables new queueing/interrupting
    let q_before = st.queue().len;
    st.queue_note("Should be ignored while Done");
    st.interrupt_with_text("Should also be ignored while Done");
    assert(st.queue().len == q_before);

    // Settle fold & check-draw & note glow animations -> queue & composer folded closed AND 0 idle RAF!
    steer_frame(st, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(2.0);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(1.0);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(find_node_by_eid(ui, kui_agent_steering::queue_fold_eid(base)) < 0);
    assert(find_node_by_eid(ui, kui_agent_steering::compose_fold_eid(base)) < 0);
    assert(kui_ui::drawlist_has_text(dl, "Done · "));
    assert(!ui.needs_redraw); // 0 idle RAF when Done & settled!

    // Click Replay button -> restarts fresh Running state at Step 2 of 5 with q1 queued & composer unfolded!
    click_eid(ui, kui_agent_steering::pause_resume_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.status() == kui_agent_steering::SteerRunStatus.Running);
    assert(st.steps()[1].status == kui_agent_steering::SteerStepStatus.Active);
    assert(st.queue().len == 1);
    assert(find_node_by_eid(ui, kui_agent_steering::compose_fold_eid(base)) >= 0);
}

// 6. Policy popover: floating above trigger with overlay + shadow_lg, outside-click dismiss, Chat dims 0.42 & disables
fn test_policy_popover_chat_mode_dim_and_outside_click() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var st = kui_agent_steering::new("policy-steer").with_auto_tick(false);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let base = kui_ui::eid_hash("policy-steer");

    // Default Act mode: Policy trigger opacity == 1.0, enabled, popover closed
    let pol_idx_node = find_node_by_eid(ui, kui_agent_steering::policy_btn_eid(base));
    assert(pol_idx_node >= 0);
    assert(abs(ui.nodes[pol_idx_node].style.opacity - 1.0) < 0.01);
    assert(!ui.nodes[pol_idx_node].style.disabled);
    assert(find_node_by_eid(ui, kui_agent_steering::policy_pop_eid(base)) < 0);

    // Click Policy button -> opens floating 168px vertical overlay ABOVE trigger with shadow_lg!
    click_eid(ui, kui_agent_steering::policy_btn_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    steer_frame(st, ui, dl, 1280.0, 760.0);

    let pop_node = find_node_by_eid(ui, kui_agent_steering::policy_pop_eid(base));
    let menu_node = find_node_by_eid(ui, kui_agent_steering::policy_menu_eid(base));
    assert(pop_node >= 0 && menu_node >= 0);
    assert(ui.nodes[pop_node].style.overlay_layer);
    assert(ui.nodes[pop_node].style.position == kui_ui::Position.Absolute);
    assert(ui.nodes[menu_node].style.has_shadow);

    let trig_b = ui.bounds_of(kui_agent_steering::policy_btn_eid(base));
    let pop_b = ui.bounds_of(kui_agent_steering::policy_pop_eid(base));
    assert(abs(pop_b.size.width - 168.0) < 1.5);
    assert(pop_b.origin.y + pop_b.size.height <= trig_b.origin.y + 1.0); // Floating ABOVE trigger!
    assert(kui_ui::drawlist_has_text(dl, "Ask on risk"));
    assert(kui_ui::drawlist_has_text(dl, "Auto-edit"));
    assert(kui_ui::drawlist_has_text(dl, "Full auto"));

    // Click option 2 ("Full auto") -> selects Full auto & closes popover
    click_eid(ui, kui_agent_steering::policy_opt_eid(base, 2));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.policy_idx == 2);
    assert(!st.policy_open);
    kui_ui::advance_test_clock(0.25);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Full auto"));
    assert(find_node_by_eid(ui, kui_agent_steering::policy_pop_eid(base)) < 0);

    // Re-open Policy popover, then click OUTSIDE on empty canvas (10, 10) -> dismisses cleanly!
    click_eid(ui, kui_agent_steering::policy_btn_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.policy_open);
    click_at(ui, 10.0, 10.0);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!st.policy_open);

    // Re-open Policy popover, then switch to Chat mode -> auto-closes, dims to 0.42, & disables trigger!
    click_eid(ui, kui_agent_steering::policy_btn_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.policy_open);

    click_eid(ui, kui_agent_steering::mode_chat_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!st.act_mode);
    assert(!st.policy_open);

    let pol_chat_node = find_node_by_eid(ui, kui_agent_steering::policy_btn_eid(base));
    assert(pol_chat_node >= 0);
    assert(abs(ui.nodes[pol_chat_node].style.opacity - 0.42) < 0.01);
    assert(ui.nodes[pol_chat_node].style.disabled);

    // Clicking dimmed Policy button in Chat mode MUST NOT open popover!
    click_eid(ui, kui_agent_steering::policy_btn_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!st.policy_open);
}

// 7. Auto-dismissing toast, loading skeleton, empty state (EN+ZH), & reduced motion
fn test_toast_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Auto-dismissing toast on interrupt
    var st = kui_agent_steering::new("states-steer").with_auto_tick(false);
    st.toggle_pause_or_replay(); // Paused so only toast drives RAF
    st.interrupt_from_queue("q1");
    // Interrupt resumed run -> pause again so toast timer is isolated
    st.toggle_pause_or_replay();
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let base = kui_ui::eid_hash("states-steer");
    assert(find_node_by_eid(ui, kui_agent_steering::toast_eid(base)) >= 0);
    kui_ui::advance_test_clock(0.15);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Interrupted current step and applied instruction"));

    // After 2.7s -> toast auto-dismisses cleanly!
    kui_ui::advance_test_clock(2.7);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!st.has_toast);
    assert(find_node_by_eid(ui, kui_agent_steering::toast_eid(base)) < 0);

    // Loading skeleton state
    st.set_loading(true);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(find_node_by_eid(ui, kui_agent_steering::loading_card_eid(base)) >= 0);
    assert(ui.needs_redraw); // shimmer RAF active when motion enabled

    // Loading under reduced_motion -> NO idle RAF!
    ui.reduced_motion = true;
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;
    st.set_loading(false);

    // Empty state EN & ZH
    st.set_empty(true);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(find_node_by_eid(ui, kui_agent_steering::empty_card_eid(base)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "No active plan to steer"));
    assert(!ui.needs_redraw);

    ui.chinese = true;
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "当前无正在运行的计划"));
    ui.chinese = false;
    st.set_empty(false);

    // Running under reduced_motion with auto_tick=false -> 0 idle RAF after settle!
    st.toggle_pause_or_replay(); // Running
    ui.reduced_motion = true;
    steer_frame(st, ui, dl, 1280.0, 760.0);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;
}

// 8. Desktop 1280x760 & Mobile 390x760 layout (no overflow, narrow < 400 responsive) & demo() session isolation
fn test_responsive_layout_aria_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var st = kui_agent_steering::new("resp-steer").with_auto_tick(false);
    // Desktop 1280x760
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let base = kui_ui::eid_hash("resp-steer");
    let card_b = ui.bounds_of(kui_agent_steering::card_eid(base));
    assert(card_b.size.width > 400.0 && card_b.size.width <= 460.5);
    assert(kui_ui::drawlist_has_text(dl, "Ask on risk")); // wide shows policy label

    let card_node = find_node_by_eid(ui, kui_agent_steering::card_eid(base));
    let root_node = find_node_by_eid(ui, base);
    assert(card_node >= 0 && root_node >= 0);
    assert(ui.nodes[card_node].style.has_shadow);
    assert(abs(ui.nodes[card_node].style.corners.top_left - 10.0) < 0.1);
    assert(ui.nodes[root_node].style.role == kgpui::Role.Region);

    // Mobile 390x760 -> card fits strictly inside 390px with ZERO overflow, narrow hides policy label & uses "Now"
    kui::set_text(st.editor, "Add timeout");
    steer_frame(st, ui, dl, 390.0, 760.0);
    steer_frame(st, ui, dl, 390.0, 760.0);
    let mob_card_b = ui.bounds_of(kui_agent_steering::card_eid(base));
    assert(mob_card_b.size.width <= 390.0);
    assert(mob_card_b.origin.x >= 0.0 && mob_card_b.origin.x + mob_card_b.size.width <= 390.5);
    assert(!kui_ui::drawlist_has_text(dl, "Ask on risk")); // narrow hides policy label
    assert(!kui_ui::drawlist_has_text(dl, "Interrupt now")); // narrow shortens inline button to "Now"

    // Open Policy popover on mobile 390px -> stays strictly inside [0, 390] viewport!
    click_eid(ui, kui_agent_steering::policy_btn_eid(base));
    steer_frame(st, ui, dl, 390.0, 760.0);
    let mob_pop_b = ui.bounds_of(kui_agent_steering::policy_pop_eid(base));
    assert(mob_pop_b.origin.x >= 0.0 && mob_pop_b.origin.x + mob_pop_b.size.width <= 390.5);

    // demo() session isolation across preview_slot 0 and preview_slot 1
    var ui_a = kui_ui::Ui { .. };
    var ui_b = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    var dl_b = kui_ui::DrawList { .. };
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.preview_slot = 0;
    ui_b.preview_slot = 1;

    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);

    // Pause slot 0 only -> slot 1 must remain Running!
    let base0 = kui_ui::eid_hash("agent-steering");
    click_eid(ui_a, kui_agent_steering::pause_resume_eid(base0));
    demo_frame(ui_a, dl_a, 1280.0, 760.0);
    demo_frame(ui_b, dl_b, 1280.0, 760.0);

    assert(kui_ui::drawlist_has_text(dl_a, "Paused · "));
    assert(kui_ui::drawlist_has_text(dl_b, "Running · "));
}

// 9. UI button clicks (Send ArrowUp, inline Interrupt now, queued Now & Remove, Finish step),
//    empty-draft Cmd+Return queue promotion, landed note glide/glow + blue tint, & Chinese UI strings
fn test_ui_buttons_empty_cmd_return_glide_glow_and_zh() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var st = kui_agent_steering::new("ui-btns-steer").with_auto_tick(false);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let base = kui_ui::eid_hash("ui-btns-steer");

    // 1) Type draft & click ArrowUp Send button -> queues note and clears editor
    click_eid(ui, kui_agent_steering::editor_hit_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    type_ascii(ui, "Check rollback script");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_agent_steering::compose_send_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui::text_value(st.editor) == "");
    assert(st.queue().len == 2);
    assert(st.queue()[1].text == "Check rollback script");

    // 2) Type draft & click inline "Interrupt now" button -> interrupts active step s2 immediately
    click_eid(ui, kui_agent_steering::editor_hit_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    type_ascii(ui, "Add lock_timeout 2s");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_agent_steering::compose_now_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui::text_value(st.editor) == "");
    assert(st.steps()[1].notes.len == 1);
    assert(st.steps()[1].notes[0].text == "Add lock_timeout 2s");
    assert(st.steps()[1].notes[0].picked == kui_agent_steering::SteerPickedMode.InterruptNow);

    // Check 620ms glide + 1400ms blue glow on freshly landed note (`age == 0.0 -> glide_dy == 38.0`, blue tint!)
    let note_node = find_node_by_eid(
        ui,
        kui_agent_steering::step_note_eid(base, "s2", st.steps()[1].notes[0].id),
    );
    assert(note_node >= 0);
    assert(ui.nodes[note_node].style.inset_top > 30.0); // gliding upward from +38px
    assert(ui.nodes[note_node].style.bg.h > 0.50 && ui.nodes[note_node].style.bg.h < 0.65); // blue hue, NOT amber!

    // Advance 0.31s (mid-glide) -> glide_dy shrinks smoothly; after 1.5s -> settled at 0.0
    kui_ui::advance_test_clock(0.31);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let mid_node = find_node_by_eid(
        ui,
        kui_agent_steering::step_note_eid(base, "s2", st.steps()[1].notes[0].id),
    );
    assert(mid_node >= 0 && ui.nodes[mid_node].style.inset_top < 20.0);

    kui_ui::advance_test_clock(1.25);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let done_node = find_node_by_eid(
        ui,
        kui_agent_steering::step_note_eid(base, "s2", st.steps()[1].notes[0].id),
    );
    assert(done_node >= 0 && abs(ui.nodes[done_node].style.inset_top) < 0.01);

    // 3) Click Remove (X) on second queued note -> removes it & emits Removed
    let second_q_id = st.queue()[1].id;
    click_eid(ui, kui_agent_steering::q_rm_eid(base, second_q_id));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.queue().len == 1);
    assert(st.queue()[0].id == "q1");

    // 4) Empty-draft Cmd+Return promotes first queued chip (`q1`) into immediate interrupt!
    click_eid(ui, kui_agent_steering::editor_hit_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    press_key(ui, "Return", true, false);
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.queue().len == 0);
    assert(st.steps()[1].notes.len == 2);
    assert(st.steps()[1].notes[1].id == "q1");
    assert(st.steps()[1].notes[1].picked == kui_agent_steering::SteerPickedMode.InterruptNow);

    // 5) Queue a new note, click queued "Now" button -> promotes to InterruptNow; then queue another & click "Finish step"
    st.queue_note("Verify foreign keys");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    let q_now_target = st.queue()[0].id;
    click_eid(ui, kui_agent_steering::q_now_eid(base, q_now_target));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.queue().len == 0);
    assert(st.steps()[1].notes.len == 3);

    st.queue_note("Keep staging snapshot");
    steer_frame(st, ui, dl, 1280.0, 760.0);
    click_eid(ui, kui_agent_steering::adv_step_eid(base));
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(st.steps()[1].status == kui_agent_steering::SteerStepStatus.Done);
    assert(st.steps()[1].notes.len == 3); // Done step s2 STILL keeps all 3 notes!
    assert(st.steps()[2].status == kui_agent_steering::SteerStepStatus.Active);
    assert(st.steps()[2].notes.len == 1);
    assert(st.steps()[2].notes[0].text == "Keep staging snapshot");
    assert(st.steps()[2].notes[0].picked == kui_agent_steering::SteerPickedMode.NextStep);

    // 6) Chinese UI localization check (header, hints, mode toggle, policy label, landed tags, placeholder)
    ui.chinese = true;
    steer_frame(st, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25); // settle `pro_swap_label` (180ms)
    steer_frame(st, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "运行中 · "));
    assert(kui_ui::drawlist_has_text(dl, "第 3 / 5"));
    assert(kui_ui::drawlist_has_text(dl, "输入引导指令干预智能体…"));
    assert(kui_ui::drawlist_has_text(dl, "下一步采纳"));
    assert(kui_ui::drawlist_has_text(dl, "立即中断执行"));
    assert(kui_ui::drawlist_has_text(dl, "对话"));
    assert(kui_ui::drawlist_has_text(dl, "执行"));
    assert(kui_ui::drawlist_has_text(dl, "风险询问"));
    assert(kui_ui::drawlist_has_text(dl, "已采纳"));
    assert(kui_ui::drawlist_has_text(dl, "已立即执行"));
    ui.chinese = false;
}

fn main() {
    test_default_plan_starts_at_step_two_with_one_queued_note();
    test_elapsed_clock_and_step_notes_preserve_pickup_mode();
    test_builders_dynamic_queue_note_preservation_and_events();
    test_real_editor_typing_return_cmd_return_and_escape();
    test_clock_pause_auto_tick_fold_and_idle_raf();
    test_policy_popover_chat_mode_dim_and_outside_click();
    test_toast_loading_empty_and_reduced_motion();
    test_responsive_layout_aria_and_demo_isolation();
    test_ui_buttons_empty_cmd_return_glide_glow_and_zh();
    print("agent_steering_test: PASS\n");
}
