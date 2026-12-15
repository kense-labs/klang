// Comprehensive unit, layout, motion, timer, drag-to-swipe, and keyboard parity tests for KUI Pro `toaster`:
//   1. Direct port of Rust gpui test `push_undo_action_and_dismiss_stack_lifecycle`
//      + full public API coverage (`ToastKind`, `ToastPosition`/`ToasterPosition`, `ToastItem`,
//        `ToasterEvent`, `Toaster` builders, dynamic 8-toast queue capacity)
//   2. Real per-toast auto-dismiss countdown timers, hover/fan-out pause, inset 12px hairline
//      with paused blue tint, and expiration into `ExitingToast` (0.22s slide-out)
//   3. Per-toast independent promise timers (1450ms triggered vs 1700ms seeded), stable-ID
//      spinner-to-check icon morph (`ring_sweep` + `mark_draw`), `pro_view_transition` copy swap,
//      and clean promise resolution under reduced motion (`ui.reduced_motion` & `kui::disabled_motion()`)
//   4. Real horizontal drag-to-swipe dismissal (`ActiveDrag`, `SWIPE_THRESHOLD = 72px`,
//      `OpenHand`/`ClosedHand` cursor, >=72px right/left dismiss, <72px spring snap-back,
//      and action/close buttons stopping drag)
//   5. Native keyboard (`F8` fan-out toggle, `Escape` collapse then dismiss newest, `Return`/`Space`
//      activating focused trigger/action/close buttons), hover-only 20x20 rounded close button,
//      and non-interactive normal-font `F8` key hint
//   6. Enter slide (`-16 -> 0`, `0.96 -> 1`), all 5 trigger deck presets, Warning/Info kinds,
//      2x2 info dot quad, Light/Dark palettes & ZH i18n
//   7. `loading` shimmer skeleton (with reduced-motion zero RAF) & `empty` state (both explicit
//      `with_empty(true)` and natural `n == 0` inside full card chrome)
//   8. Responsive layout on Desktop (1280x800), Mobile (390x844), and Narrow (320x640) with zero overflow
//   9. Session-isolated `demo(ui)` across `previews[16]` slots + `begin_demo` reset.

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.toaster;

fn toaster_frame(
    t: kui_toaster::Toaster&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 800.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = t.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().justify_center().child(el);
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
    let el = kui_toaster::demo(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().justify_center().child(el);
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

fn move_mouse(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn click_eid_now(ui: kui_ui::Ui&, id: u64) {
    let b = ui.bounds_of(id);
    assert(b.size.width > 0.5 && b.size.height > 0.5);
    let cx = b.origin.x + b.size.width * 0.5;
    let cy = b.origin.y + b.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: cx, y: cy, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: cx, y: cy, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: cx, y: cy, button: 1, .. }, "");
}

fn has_pushed_event(evs: const kui_toaster::ToasterEvent[:], target_id: u64) -> bool {
    var idx: i64 = 0;
    while idx < evs.len {
        match evs[idx] {
            Pushed pv => { if pv.id == target_id { return true; } },
            _ => {},
        }
        idx += 1;
    }
    false
}

fn has_resolved_event(evs: const kui_toaster::ToasterEvent[:], target_id: u64) -> bool {
    var idx: i64 = 0;
    while idx < evs.len {
        match evs[idx] {
            PromiseResolved pr => { if pr.id == target_id { return true; } },
            _ => {},
        }
        idx += 1;
    }
    false
}

fn has_dismissed_event(evs: const kui_toaster::ToasterEvent[:], target_id: u64) -> bool {
    var idx: i64 = 0;
    while idx < evs.len {
        match evs[idx] {
            Dismissed dm => { if dm.id == target_id { return true; } },
            _ => {},
        }
        idx += 1;
    }
    false
}

fn has_action_event(evs: const kui_toaster::ToasterEvent[:], target_id: u64, expected_lbl: const u8[:]) -> bool {
    var idx: i64 = 0;
    while idx < evs.len {
        match evs[idx] {
            ActionClicked ac => {
                if ac.id == target_id && kui_toaster::bytes_eq(ac.label, expected_lbl) { return true; }
            },
            _ => {},
        }
        idx += 1;
    }
    false
}

fn has_expanded_event(evs: const kui_toaster::ToasterEvent[:], expected: bool) -> bool {
    var idx: i64 = 0;
    while idx < evs.len {
        match evs[idx] {
            ExpandedChanged ex => { if ex.expanded == expected { return true; } },
            _ => {},
        }
        idx += 1;
    }
    false
}

// 1. Direct port of Rust test `push_undo_action_and_dismiss_stack_lifecycle` + full public API & 8-toast cap
fn test_push_undo_action_and_dismiss_stack_lifecycle() {
    kui::reset_theme();
    kui::set_ui_language(kui::UiLanguage.English);
    kui_ui::set_test_clock(true, 10.0);

    var t = kui_toaster::new("toaster-test");
    assert(t.toast_count() == 3);
    assert(!t.is_fanned_out());

    let id = t.allocate_id();
    assert(id == 4);
    let pushed_id = t.push_toast(
        kui_toaster::new(id, "Saving…").with_promise_resolution(1200, "Saved", "Done")
    );
    assert(pushed_id == 4);
    assert(t.toast_count() == 4);
    assert(kui_toaster::is_promise_pending(t.toasts[0].spec.kind));

    assert(t.dismiss(id));
    assert(t.toast_count() == 3);
    assert(!t.dismiss(999));

    // Triggering Undo action dismisses target toast (id=2) and pushes restoration confirmation
    t.handle_toast_action(2, "Undo");
    assert(t.toast_count() == 3);
    assert(kui_toaster::kind_eq(t.toasts[0].spec.kind, kui_toaster::ToastKind.Success));

    let evs = t.take_events();
    assert(has_pushed_event(evs, 4));
    assert(has_dismissed_event(evs, 4));
    assert(has_action_event(evs, 2, "Undo"));
    assert(has_dismissed_event(evs, 2));
    assert(has_pushed_event(evs, 5));
    assert(t.event_count() == 0);

    // Verify all builders, ToastPosition / ToasterPosition alias, set_expanded, and 8-toast dynamic queue cap
    let custom_items: kui_toaster::ToastItem[2] = [
        kui_toaster::item_new(20, "Warn notice")
            .with_description("Disk almost full")
            .with_kind(kui_toaster::ToastKind.Warning)
            .with_duration_ms(3000),
        kui_toaster::item_new(10, "Info notice")
            .with_description("Sync healthy")
            .with_kind(kui_toaster::ToastKind.Info)
            .with_duration_ms(-1),
    ];
    var t2 = kui_toaster::new("custom-toaster")
        .with_position(kui_toaster::ToastPosition.TopRight)
        .with_visible_toasts(4)
        .with_duration(3200)
        .with_expand(false)
        .with_hairline(true)
        .with_triggers(false)
        .with_toasts(custom_items);
    assert(t2.position == kui_toaster::ToastPosition.TopRight);
    assert(t2.visible_toasts == 4);
    assert(t2.default_duration_ms == 3200);
    assert(!t2.show_triggers);
    assert(t2.toast_count() == 2);
    assert(t2.next_id == 21);
    assert(t2.toasts[0].spec.has_duration_ms && t2.toasts[0].spec.duration_ms == 3000);
    assert(!t2.toasts[1].spec.has_duration_ms);

    // Dynamic queue capacity up to 8 toasts
    var extra: i64 = 0;
    while extra < 10 {
        let nid = t2.allocate_id();
        let _ = t2.push_toast(kui_toaster::item_new(nid, "Queued toast"));
        extra += 1;
    }
    assert(t2.toast_count() == 8);
    assert(t2.toasts[0].spec.id == 30);

    // set_expanded + dismiss_newest
    t2.clear_events();
    t2.set_expanded(true);
    assert(t2.is_fanned_out());
    assert(has_expanded_event(t2.take_events(), true));
    assert(t2.dismiss_newest());
    assert(t2.toast_count() == 7);
    assert(t2.toasts[0].spec.id == 29);

    kui_ui::set_test_clock(false);
}

// 2. Real per-toast auto-dismiss countdown timers, hover pause, inset 12px hairline, and ExitingToast slide-out
fn test_per_toast_countdown_hover_pause_and_exit_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 20.0);

    let seed: kui_toaster::ToastItem[1] = [
        kui_toaster::item_new(11, "Link copied")
            .with_description("Auto-dismiss in 4s")
            .with_kind(kui_toaster::ToastKind.Default)
            .with_duration_ms(4000),
    ];
    var t = kui_toaster::new("timer-toaster").with_toasts(seed).with_triggers(false);
    let base = kui_toaster::root_eid("timer-toaster");
    let card_id = kui_toaster::toast_card_eid(base, 11);
    let hl_id = kui_toaster::toast_hairline_eid(card_id);
    let hl_fill_id = kui_toaster::toast_hairline_fill_eid(card_id);
    let exit_id = kui_toaster::toast_exit_eid(base, 11);

    // Frame 0 at t=20.0: full hairline width (inset 12px left & 12px right)
    toaster_frame(t, ui, dl);
    let card_b = ui.bounds_of(card_id);
    let hl_b = ui.bounds_of(hl_id);
    let fill0 = ui.bounds_of(hl_fill_id);
    assert(abs(hl_b.origin.x - (card_b.origin.x + 12.0)) < 0.6);
    assert(abs(hl_b.size.width - (card_b.size.width - 24.0)) < 0.6);
    assert(abs(fill0.size.width - hl_b.size.width) < 0.6);
    assert(ui.needs_redraw);

    // Advance 1.0s unpaused -> 75% remaining (NOT hardcoded 68%!)
    kui_ui::advance_test_clock(1.0);
    toaster_frame(t, ui, dl);
    let fill1 = ui.bounds_of(hl_fill_id);
    let expected_75 = hl_b.size.width * 0.75;
    assert(abs(fill1.size.width - expected_75) < 1.0);
    assert(abs(t.toasts[0].active_elapsed_ms - 1000.0) < 5.0);

    // Hover card -> pauses countdown, fans out stack, and tints hairline blue (`p.blue.opacity(0.45)`)
    let cx = card_b.origin.x + card_b.size.width * 0.5;
    let cy = card_b.origin.y + card_b.size.height * 0.5;
    move_mouse(ui, cx, cy);
    toaster_frame(t, ui, dl);
    assert(t.is_fanned_out());
    assert(has_expanded_event(t.take_events(), true));
    let paused_node = find_node_idx(ui, hl_fill_id);
    assert(paused_node >= 0);
    let paused_col = ui.nodes[paused_node].style.bg;
    let pal = kui::pro_palette();
    assert(abs(paused_col.h - pal.blue.h) < 0.02 && abs(paused_col.a - 0.45) < 0.02);

    // Advance 3.5s WHILE hovered -> toast must NOT expire or advance elapsed time!
    kui_ui::advance_test_clock(3.5);
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 1);
    assert(abs(t.toasts[0].active_elapsed_ms - 1000.0) < 5.0);
    let fill_paused = ui.bounds_of(hl_fill_id);
    assert(abs(fill_paused.size.width - expected_75) < 1.0);

    // Unhover stack -> countdown resumes from 1000ms
    move_mouse(ui, 10.0, 10.0);
    toaster_frame(t, ui, dl);
    assert(!t.is_fanned_out());
    assert(has_expanded_event(t.take_events(), false));

    // Advance 3.1s -> total active_elapsed_ms = 4100 >= 4000 -> expires cleanly into ExitingToast!
    kui_ui::advance_test_clock(3.1);
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 0);
    assert(has_dismissed_event(t.take_events(), 11));
    assert(t.exiting_toasts.len == 1);
    assert(find_node_idx(ui, exit_id) >= 0);

    // Mid-exit at +0.10s: exiting toast slides right and fades out
    kui_ui::advance_test_clock(0.10);
    toaster_frame(t, ui, dl);
    let ex_idx = find_node_idx(ui, exit_id);
    assert(ex_idx >= 0);
    assert(ui.nodes[ex_idx].style.opacity < 0.95 && ui.nodes[ex_idx].style.opacity > 0.05);
    assert(ui.nodes[ex_idx].style.inset_left > 5.0);
    assert(ui.needs_redraw);

    // After 0.25s: exiting toast clears and empty state card renders cleanly
    kui_ui::advance_test_clock(0.20);
    toaster_frame(t, ui, dl);
    assert(t.exiting_toasts.len == 0);
    assert(find_node_idx(ui, kui_toaster::empty_card_eid(base)) >= 0);

    kui_ui::set_test_clock(false);
}

// 3. Independent per-toast promise timers, stable-ID icon morph, copy view transition, and reduced-motion promise
fn test_independent_promise_morph_normal_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 40.0);

    // Seeded toast 3 has promise_resolve_ms = 1700. Trigger another promise toast 4 (resolve_ms = 1450).
    var t = kui_toaster::new("promise-toaster");
    let base = kui_toaster::root_eid("promise-toaster");
    toaster_frame(t, ui, dl);

    click_eid_now(ui, kui_toaster::trigger_btn_eid(base, "promise"));
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 4);
    assert(t.toasts[0].spec.id == 4);
    assert(t.toasts[0].spec.promise_resolve_ms == 1450);
    assert(kui_toaster::is_promise_pending(t.toasts[0].spec.kind));
    assert(t.toasts[1].spec.id == 3);
    assert(t.toasts[1].spec.promise_resolve_ms == 1700);
    assert(kui_toaster::is_promise_pending(t.toasts[1].spec.kind));
    t.clear_events();

    let card4 = kui_toaster::toast_card_eid(base, 4);
    let icon4 = kui_toaster::toast_icon_eid(card4);
    let ring4_eid = kui_toaster::toast_ring_eid(icon4);
    let mark4_eid = kui_toaster::toast_mark_eid(icon4);
    let copy4_eid = kui_toaster::toast_copy_eid(card4);

    // Verify initial pending ring_sweep == 0.28 and mark_draw == 0.0
    let r_init, _ = ui.state_of(ring4_eid).primary_slide.value(false);
    let m_init, _ = ui.state_of(mark4_eid).primary_slide.value(false);
    assert(abs(r_init - 0.28) < 0.02);
    assert(abs(m_init - 0.0) < 0.02);

    // Advance 1.50s -> toast 4 (1450ms) resolves while toast 3 (1700ms) is STILL pending!
    kui_ui::advance_test_clock(1.50);
    toaster_frame(t, ui, dl);
    assert(kui_toaster::is_promise_resolved(t.toasts[0].spec.kind));
    assert(kui_toaster::bytes_eq(t.toasts[0].spec.title, "Saved"));
    assert(kui_toaster::is_promise_pending(t.toasts[1].spec.kind));
    let evs1 = t.take_events();
    assert(has_resolved_event(evs1, 4));
    assert(!has_resolved_event(evs1, 3));

    // Mid-morph check (+0.08s after resolution): stable ID preserves spring state so ring & check morph smoothly!
    kui_ui::advance_test_clock(0.08);
    toaster_frame(t, ui, dl);
    let r_mid, r_moving = ui.state_of(ring4_eid).primary_slide.value(false);
    let m_mid, m_moving = ui.state_of(mark4_eid).primary_slide.value(false);
    assert(r_moving && r_mid > 0.30 && r_mid < 0.98);
    assert(m_moving && m_mid > 0.02 && m_mid < 0.98);
    let copy_age = ui.state_of(copy4_eid).clock.age(false);
    assert(copy_age >= 0.0 && copy_age < 0.20);

    // Advance 0.25s -> toast 3 (1700ms) now resolves independently!
    kui_ui::advance_test_clock(0.25);
    toaster_frame(t, ui, dl);
    assert(kui_toaster::is_promise_resolved(t.toasts[1].spec.kind));
    assert(kui_toaster::bytes_eq(t.toasts[1].spec.title, "Saved & synced"));
    assert(has_resolved_event(t.take_events(), 3));

    // Reduced motion (`ui.reduced_motion = true`): promise STILL resolves cleanly without freezing!
    var ui_rm = kui_ui::Ui { .. };
    var dl_rm = kui_ui::DrawList { .. };
    kui::init(ui_rm);
    ui_rm.reduced_motion = true;
    kui_ui::set_test_clock(true, 60.0);

    let rm_seed: kui_toaster::ToastItem[1] = [
        kui_toaster::item_new(7, "Uploading…")
            .with_description("report.pdf")
            .with_promise_resolution(1450, "Uploaded", "Ready to share")
            .with_duration_ms(false, 0),
    ];
    var t_rm = kui_toaster::new("rm-promise").with_toasts(rm_seed).with_triggers(false);
    let rm_base = kui_toaster::root_eid("rm-promise");
    let rm_card7 = kui_toaster::toast_card_eid(rm_base, 7);
    let rm_ring7 = kui_toaster::toast_ring_eid(kui_toaster::toast_icon_eid(rm_card7));
    let rm_mark7 = kui_toaster::toast_mark_eid(kui_toaster::toast_icon_eid(rm_card7));

    toaster_frame(t_rm, ui_rm, dl_rm);
    assert(kui_toaster::is_promise_pending(t_rm.toasts[0].spec.kind));
    assert(ui_rm.needs_redraw); // Functional timer requests next tick so promise never freezes!

    kui_ui::advance_test_clock(1.50);
    toaster_frame(t_rm, ui_rm, dl_rm);
    assert(kui_toaster::is_promise_resolved(t_rm.toasts[0].spec.kind));
    assert(kui_toaster::bytes_eq(t_rm.toasts[0].spec.title, "Uploaded"));
    assert(has_resolved_event(t_rm.take_events(), 7));
    let r_snapped, r_mv = ui_rm.state_of(rm_ring7).primary_slide.value(true);
    let m_snapped, m_mv = ui_rm.state_of(rm_mark7).primary_slide.value(true);
    assert(!r_mv && abs(r_snapped - 1.0) < 0.01);
    assert(!m_mv && abs(m_snapped - 1.0) < 0.01);
    assert(!ui_rm.needs_redraw); // Once pinned promise settles under rm, zero RAF!

    // Also verify global `kui::disabled_motion()` resolves cleanly without freezing!
    var ui_dm = kui_ui::Ui { .. };
    var dl_dm = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_dm);
    ui_dm.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    assert(kui::disabled_motion());
    kui_ui::set_test_clock(true, 80.0);
    var t_dm = kui_toaster::new("dm-promise").with_toasts(rm_seed).with_triggers(false);
    toaster_frame(t_dm, ui_dm, dl_dm);
    assert(kui_toaster::is_promise_pending(t_dm.toasts[0].spec.kind));
    kui_ui::advance_test_clock(1.50);
    toaster_frame(t_dm, ui_dm, dl_dm);
    assert(kui_toaster::is_promise_resolved(t_dm.toasts[0].spec.kind));
    assert(!ui_dm.needs_redraw);

    kui::reset_theme();
    kui_ui::set_test_clock(false);
}

// 4. Drag-to-swipe dismissal (>72px right & left dismiss, <72px spring snap-back, OpenHand/ClosedHand, buttons stop drag)
fn test_drag_to_swipe_dismiss_and_snap_back() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 100.0);

    let items: kui_toaster::ToastItem[3] = [
        kui_toaster::item_new(30, "Card A").with_description("Swipe right").with_duration_ms(false, 0),
        kui_toaster::item_new(20, "Card B").with_description("Swipe left").with_kind(kui_toaster::ToastKind.Action).with_action("Undo").with_duration_ms(false, 0),
        kui_toaster::item_new(10, "Card C").with_description("Keep").with_kind(kui_toaster::ToastKind.Success).with_duration_ms(false, 0),
    ];
    var t = kui_toaster::new("drag-toaster").with_toasts(items).with_triggers(false);
    let base = kui_toaster::root_eid("drag-toaster");
    let card_a = kui_toaster::toast_card_eid(base, 30);
    let card_b = kui_toaster::toast_card_eid(base, 20);

    toaster_frame(t, ui, dl);
    let idx_a0 = find_node_idx(ui, card_a);
    assert(idx_a0 >= 0);
    assert(ui.nodes[idx_a0].style.cursor == kgpui::CursorStyle.OpenHand);

    let b_a = ui.bounds_of(card_a);
    let start_x = b_a.origin.x + 80.0;
    let start_y = b_a.origin.y + b_a.size.height * 0.5;

    // A) Sub-threshold drag (+40px < 72px): moves card, ClosedHand cursor, then springs back on release!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: start_x, y: start_y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: start_x, y: start_y, button: 1, .. }, "");
    toaster_frame(t, ui, dl);
    assert(t.active_drag.active && t.active_drag.toast_id == 30);
    assert(t.is_fanned_out());

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: start_x + 40.0, y: start_y, .. }, "");
    toaster_frame(t, ui, dl);
    assert(abs(t.active_drag.current_dx - 40.0) < 0.1);
    let idx_drag = find_node_idx(ui, card_a);
    assert(idx_drag >= 0);
    assert(ui.nodes[idx_drag].style.cursor == kgpui::CursorStyle.ClosedHand);
    assert(ui.nodes[idx_drag].style.inset_left > 39.0);
    assert(ui.nodes[idx_drag].style.opacity < 0.85);

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: start_x + 40.0, y: start_y, button: 1, .. }, "");
    toaster_frame(t, ui, dl);
    assert(!t.active_drag.active);
    assert(t.toast_count() == 3); // NOT dismissed (< 72px)!

    // Mid snap-back spring at +0.06s
    kui_ui::advance_test_clock(0.06);
    toaster_frame(t, ui, dl);
    let snap_mid, snap_moving = t.toasts[0].swipe_release.value(false);
    assert(snap_moving && snap_mid > 1.0 && snap_mid < 39.0);

    // Settled at +0.40s
    kui_ui::advance_test_clock(0.40);
    toaster_frame(t, ui, dl);
    let snap_end, _ = t.toasts[0].swipe_release.value(false);
    assert(abs(snap_end) < 0.5);

    // B) Past-threshold right drag (+86px >= 72px): dismisses card A with exiting slide motion!
    t.clear_events();
    let b_a2 = ui.bounds_of(card_a);
    let sx2 = b_a2.origin.x + 80.0;
    let sy2 = b_a2.origin.y + b_a2.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: sx2, y: sy2, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: sx2 + 86.0, y: sy2, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: sx2 + 86.0, y: sy2, button: 1, .. }, "");
    toaster_frame(t, ui, dl);
    assert(!t.active_drag.active);
    assert(t.toast_count() == 2);
    assert(t.toasts[0].spec.id == 20);
    assert(has_dismissed_event(t.take_events(), 30));
    assert(t.exiting_toasts.len == 1);
    assert(t.exiting_toasts[0].travel_dx > 100.0);

    // C) Clicking Action button on card B does NOT start a card drag (executes Undo cleanly)
    kui_ui::advance_test_clock(0.35);
    toaster_frame(t, ui, dl);
    let act_b = kui_toaster::toast_action_eid(card_b);
    let ab = ui.bounds_of(act_b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: ab.origin.x + 10.0, y: ab.origin.y + 10.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: ab.origin.x + 10.0, y: ab.origin.y + 10.0, button: 1, .. }, "");
    toaster_frame(t, ui, dl);
    assert(!t.active_drag.active); // Action button prevented card drag!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: ab.origin.x + 10.0, y: ab.origin.y + 10.0, button: 1, .. }, "");
    toaster_frame(t, ui, dl);
    assert(has_action_event(t.take_events(), 20, "Undo"));
    assert(t.toasts[0].spec.id == 31); // Restored confirmation toast pushed!

    // D) Past-threshold left drag (-80px <= -72px): dismisses card 31 leftward!
    kui_ui::advance_test_clock(0.40);
    toaster_frame(t, ui, dl);
    let card_31 = kui_toaster::toast_card_eid(base, 31);
    let b31 = ui.bounds_of(card_31);
    let sx3 = b31.origin.x + 120.0;
    let sy3 = b31.origin.y + b31.size.height * 0.5;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: sx3, y: sy3, button: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: sx3 - 80.0, y: sy3, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: sx3 - 80.0, y: sy3, button: 1, .. }, "");
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 1);
    assert(has_dismissed_event(t.take_events(), 31));
    assert(t.exiting_toasts.len == 1 && t.exiting_toasts[0].travel_dx < -100.0);

    kui_ui::set_test_clock(false);
}

// 5. Keyboard (`F8`, `Escape`, `Return`/`Space`), hover-only 20x20 close button, zero layout jump, non-interactive F8 hint
fn test_keyboard_hover_close_and_zero_layout_jump() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    kui_ui::set_test_clock(true, 150.0);

    var t = kui_toaster::new("kb-toaster");
    let base = kui_toaster::root_eid("kb-toaster");
    let stack_id = kui_toaster::stack_region_eid(base);
    let card3 = kui_toaster::toast_card_eid(base, 3);
    let card2 = kui_toaster::toast_card_eid(base, 2);
    let card1 = kui_toaster::toast_card_eid(base, 1);
    let close3 = kui_toaster::toast_close_eid(card3);

    toaster_frame(t, ui, dl);
    let stack_collapsed_h = ui.bounds_of(stack_id).size.height;
    assert(stack_collapsed_h >= 228.0);

    // Close button is 20x20 rounded_full and hidden (`opacity == 0`) when card is NOT hovered!
    let c3_idx_rest = find_node_idx(ui, close3);
    assert(c3_idx_rest >= 0);
    assert(ui.nodes[c3_idx_rest].style.opacity == 0.0);
    assert(abs(ui.bounds_of(close3).size.width - 20.0) < 0.5);
    assert(abs(ui.bounds_of(close3).size.height - 20.0) < 0.5);
    assert(ui.nodes[c3_idx_rest].style.corners.top_left >= 999.0);

    // F8 key hint is non-interactive normal font (NO Role.Button on "F8", NO FontFamily.Mono)
    var f8_text_checked = false;
    var ni: i64 = 0;
    while ni < ui.nodes.len {
        if ui.nodes[ni].payload == kui_ui::NodePayloadKind.Text {
            let txt = ui.node_str(ui.nodes[ni].data_offset, ui.nodes[ni].data_len);
            if kui_toaster::bytes_eq(txt, "F8") {
                assert(ui.nodes[ni].style.font_family == kui_ui::FontFamily.Sans);
                let par = ui.nodes[ni].parent;
                assert(par >= 0 && !ui.nodes[par].style.has_explicit_role && ui.nodes[par].style.tab_index < 0);
                f8_text_checked = true;
            }
        }
        ni += 1;
    }
    assert(f8_text_checked);

    // Press F8 -> fans out stack! Cards spread vertically (`0`, `78`, `156`), minimal height delta (`228 -> 232`)!
    kui_ui::press_key(ui, "F8");
    toaster_frame(t, ui, dl);
    assert(t.is_fanned_out());
    assert(has_expanded_event(t.take_events(), true));
    let y3 = ui.bounds_of(card3).origin.y;
    let y2 = ui.bounds_of(card2).origin.y;
    let y1 = ui.bounds_of(card1).origin.y;
    assert(abs((y2 - y3) - 78.0) < 1.0);
    assert(abs((y1 - y2) - 78.0) < 1.0);
    let stack_fanned_h = ui.bounds_of(stack_id).size.height;
    assert(abs(stack_fanned_h - 232.0) < 1.0);
    assert(abs(stack_fanned_h - stack_collapsed_h) <= 4.5);

    // Press Escape while keyboard-expanded -> collapses fan-out WITHOUT dismissing any toast!
    kui_ui::press_key(ui, "Escape");
    toaster_frame(t, ui, dl);
    assert(!t.is_fanned_out());
    assert(t.toast_count() == 3);
    assert(has_expanded_event(t.take_events(), false));

    // Press Escape while collapsed -> dismisses newest toast (id=3)!
    kui_ui::press_key(ui, "Escape");
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 2);
    assert(t.toasts[0].spec.id == 2);
    assert(has_dismissed_event(t.take_events(), 3));

    // Focus trigger button "Success" -> press Return; focus "Error" -> press Space!
    let trig_ok = kui_toaster::trigger_btn_eid(base, "success");
    let trig_err = kui_toaster::trigger_btn_eid(base, "error");
    ui.set_focus(trig_ok, true);
    kui_ui::press_key(ui, "Return");
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 3);
    assert(kui_toaster::kind_eq(t.toasts[0].spec.kind, kui_toaster::ToastKind.Success));

    ui.set_focus(trig_err, true);
    kui_ui::press_key(ui, "Space");
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 4);
    assert(kui_toaster::kind_eq(t.toasts[0].spec.kind, kui_toaster::ToastKind.Error));

    // Hover newest card -> its close button becomes visible (`opacity == 1.0`), clicking dismisses it!
    let top_id = t.toasts[0].spec.id;
    let top_card = kui_toaster::toast_card_eid(base, top_id);
    let top_close = kui_toaster::toast_close_eid(top_card);
    let tb = ui.bounds_of(top_card);
    move_mouse(ui, tb.origin.x + 40.0, tb.origin.y + 30.0);
    toaster_frame(t, ui, dl);
    let cls_idx = find_node_idx(ui, top_close);
    assert(cls_idx >= 0 && ui.nodes[cls_idx].style.opacity == 1.0);

    click_eid_now(ui, top_close);
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 3);
    assert(has_dismissed_event(t.take_events(), top_id));

    kui_ui::set_test_clock(false);
}

// 6. Enter slide (`-16 -> 0`, `0.96 -> 1`), all 5 trigger presets, Warning/Info icons, Dark mode & ZH i18n
fn test_enter_motion_presets_dark_and_zh() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = false;
    kui_ui::set_test_clock(true, 200.0);

    var t = kui_toaster::new("motion-toaster");
    let base = kui_toaster::root_eid("motion-toaster");
    toaster_frame(t, ui, dl);

    // Click Default trigger -> pushes toast 4 with enter slide (`-16 -> 0`, `0.96 -> 1`)
    click_eid_now(ui, kui_toaster::trigger_btn_eid(base, "default"));
    toaster_frame(t, ui, dl);
    assert(t.toast_count() == 4 && t.toasts[0].spec.id == 4);
    assert(ui.needs_redraw);

    // Sample mid-enter at +0.05s: card 4 is sliding down from -16 toward 0 and scaling 0.96 -> 1.0!
    kui_ui::advance_test_clock(0.05);
    toaster_frame(t, ui, dl);
    let top_mid, top_moving = t.toasts[0].top_slide.value(false);
    let scl_mid, scl_moving = t.toasts[0].scale_slide.value(false);
    assert(top_moving && top_mid < -0.5 && top_mid > -16.0);
    assert(scl_moving && scl_mid > 0.96 && scl_mid < 1.0);

    // Click Action trigger -> verify trigger button height 32px and Undo action button height 27px
    let trig_act = kui_toaster::trigger_btn_eid(base, "action");
    assert(abs(ui.bounds_of(trig_act).size.height - 32.0) < 0.5);
    click_eid_now(ui, trig_act);
    toaster_frame(t, ui, dl);
    let act_card = kui_toaster::toast_card_eid(base, t.toasts[0].spec.id);
    let act_btn = kui_toaster::toast_action_eid(act_card);
    assert(abs(ui.bounds_of(act_btn).size.height - 27.0) < 0.5);

    // Verify `with_hairline(false)` hides hairline while timer still expires, and `with_visible_toasts(2)`
    // holds queued toast #3's countdown until visible, and `with_expand(true)` stays fanned out!
    let q_items: kui_toaster::ToastItem[3] = [
        kui_toaster::item_new(101, "First").with_duration_ms(1000),
        kui_toaster::item_new(102, "Second").with_duration_ms(4000),
        kui_toaster::item_new(103, "Queued").with_duration_ms(4000),
    ];
    var t_cfg = kui_toaster::new("cfg-toaster")
        .with_toasts(q_items)
        .with_visible_toasts(2)
        .with_hairline(false)
        .with_expand(true)
        .with_triggers(false);
    var ui_cfg = kui_ui::Ui { .. };
    var dl_cfg = kui_ui::DrawList { .. };
    kui::init(ui_cfg);
    ui_cfg.reduced_motion = true;
    let cbase = kui_toaster::root_eid("cfg-toaster");
    toaster_frame(t_cfg, ui_cfg, dl_cfg);
    assert(t_cfg.is_fanned_out());
    assert(find_node_idx(ui_cfg, kui_toaster::toast_hairline_eid(kui_toaster::toast_card_eid(cbase, 101))) < 0);
    assert(find_node_idx(ui_cfg, kui_toaster::toast_card_eid(cbase, 103)) < 0);
    kui_ui::advance_test_clock(0.6);
    toaster_frame(t_cfg, ui_cfg, dl_cfg);
    assert(t_cfg.toasts[0].active_elapsed_ms > 500.0);
    assert(t_cfg.toasts[2].active_elapsed_ms == 0.0); // Hidden queued toast does not tick until visible!
    kui_ui::advance_test_clock(0.5);
    toaster_frame(t_cfg, ui_cfg, dl_cfg);
    assert(t_cfg.toast_count() == 2 && t_cfg.toasts[0].spec.id == 102 && t_cfg.toasts[1].spec.id == 103);

    // Render Warning and Info toasts in Dark mode -> verify status icon canvases emit vertices
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    ui.dark_mode = true;
    let w_id = t.allocate_id();
    let _ = t.push_toast(
        kui_toaster::item_new(w_id, "Rate limit warning")
            .with_description("85% quota used")
            .with_kind(kui_toaster::ToastKind.Warning)
    );
    let i_id = t.allocate_id();
    let _ = t.push_toast(
        kui_toaster::item_new(i_id, "Deployment info")
            .with_description("Region us-east-1")
            .with_kind(kui_toaster::ToastKind.Info)
    );
    t.set_expanded(true);
    toaster_frame(t, ui, dl);
    let w_icon_idx = find_node_idx(ui, kui_toaster::toast_icon_eid(kui_toaster::toast_card_eid(base, w_id)));
    let i_icon_idx = find_node_idx(ui, kui_toaster::toast_icon_eid(kui_toaster::toast_card_eid(base, i_id)));
    assert(w_icon_idx >= 0 && ui.nodes[w_icon_idx].tri_count > 12);
    assert(i_icon_idx >= 0 && ui.nodes[i_icon_idx].tri_count > 12);

    // ZH i18n dynamic re-seeding on non-customized toaster
    var ui_zh = kui_ui::Ui { .. };
    var dl_zh = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui_zh);
    ui_zh.reduced_motion = true;
    ui_zh.chinese = true;
    var t_zh = kui_toaster::new("zh-toaster");
    toaster_frame(t_zh, ui_zh, dl_zh);
    assert(kui_ui::drawlist_has_text(dl_zh, "Q3 财务董事会报告"));
    assert(kui_ui::drawlist_has_text(dl_zh, "正在保存报告…"));
    assert(kui_ui::drawlist_has_text(dl_zh, "默认通知"));

    kui::reset_theme();
    kui_ui::set_test_clock(false);
}

// 7. Loading skeleton (shimmer + reduced motion zero RAF) & Empty state (explicit override + natural n==0)
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 300.0);

    // Loading state: requests RAF in normal motion, zero RAF under ui.reduced_motion & disabled_motion()
    var t_load = kui_toaster::new("load-toaster").with_loading(true);
    let lbase = kui_toaster::root_eid("load-toaster");
    ui.reduced_motion = false;
    toaster_frame(t_load, ui, dl);
    assert(find_node_idx(ui, kui_toaster::loading_card_eid(lbase)) >= 0);
    assert(ui.needs_redraw);

    ui.reduced_motion = true;
    toaster_frame(t_load, ui, dl);
    assert(!ui.needs_redraw);

    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    toaster_frame(t_load, ui, dl);
    assert(!ui.needs_redraw);
    kui::reset_theme();

    // Explicit `with_empty(true)`: full card chrome + shadow, hides trigger deck
    var t_empty = kui_toaster::new("empty-toaster").with_empty(true);
    let ebase = kui_toaster::root_eid("empty-toaster");
    ui.reduced_motion = true;
    toaster_frame(t_empty, ui, dl);
    let ec_idx = find_node_idx(ui, kui_toaster::empty_card_eid(ebase));
    assert(ec_idx >= 0);
    assert(ui.nodes[ec_idx].style.has_shadow);
    assert(kui_ui::drawlist_has_text(dl, "No notifications"));
    assert(!kui_ui::drawlist_has_text(dl, "Q3 Board Report"));
    assert(!ui.needs_redraw);

    // Natural `n == 0`: dismissing all 3 toasts shows empty card inside 228px+ stack region with triggers intact
    var t_zero = kui_toaster::new("zero-toaster");
    let zbase = kui_toaster::root_eid("zero-toaster");
    assert(t_zero.dismiss_newest(true));
    assert(t_zero.dismiss_newest(true));
    assert(t_zero.dismiss_newest(true));
    assert(t_zero.toast_count() == 0);
    toaster_frame(t_zero, ui, dl);
    let z_empty_idx = find_node_idx(ui, kui_toaster::empty_card_eid(zbase));
    assert(z_empty_idx >= 0 && ui.nodes[z_empty_idx].style.has_shadow);
    let z_eb = ui.bounds_of(kui_toaster::empty_card_eid(zbase));
    let z_sb = ui.bounds_of(kui_toaster::stack_region_eid(zbase));
    assert(z_sb.size.height >= 228.0);
    assert(z_eb.size.height <= z_sb.size.height + 1.0); // Zero clipping inside stack!
    assert(kui_ui::drawlist_has_text(dl, "Q3 Board Report"));
    assert(kui_ui::drawlist_has_text(dl, "No notifications"));

    kui_ui::set_test_clock(false);
}

// 8. Responsive layout on Desktop (1280x800), Mobile (390x844), and Narrow (320x640)
fn test_desktop_mobile_and_narrow_layout() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 400.0);

    // Desktop 1280x800
    var ui_d = kui_ui::Ui { .. };
    var dl_d = kui_ui::DrawList { .. };
    kui::init(ui_d);
    ui_d.reduced_motion = true;
    var t_d = kui_toaster::new("desk-toaster");
    let bd = kui_toaster::root_eid("desk-toaster");
    toaster_frame(t_d, ui_d, dl_d, 1280.0, 800.0);
    let sb_d = ui_d.bounds_of(kui_toaster::stack_region_eid(bd));
    let c3_d = ui_d.bounds_of(kui_toaster::toast_card_eid(bd, 3));
    assert(abs(sb_d.size.width - 356.0) < 1.0);
    assert(abs(c3_d.size.width - 356.0) < 1.0);
    assert(c3_d.origin.x >= 0.0 && c3_d.origin.x + c3_d.size.width <= 1280.0);
    assert(sb_d.size.height >= 228.0);

    // Mobile 390x844 (356px card fits with 17px margin on each side)
    var ui_m = kui_ui::Ui { .. };
    var dl_m = kui_ui::DrawList { .. };
    kui::init(ui_m);
    ui_m.reduced_motion = true;
    var t_m = kui_toaster::new("mob-toaster");
    let bm = kui_toaster::root_eid("mob-toaster");
    toaster_frame(t_m, ui_m, dl_m, 390.0, 844.0);
    let sb_m = ui_m.bounds_of(kui_toaster::stack_region_eid(bm));
    let c3_m = ui_m.bounds_of(kui_toaster::toast_card_eid(bm, 3));
    assert(abs(sb_m.size.width - 356.0) < 1.0);
    assert(c3_m.origin.x >= 0.0 && c3_m.origin.x + c3_m.size.width <= 390.0);

    // Ultra-narrow 320x640 -> shrinks gracefully with zero horizontal overflow
    var ui_n = kui_ui::Ui { .. };
    var dl_n = kui_ui::DrawList { .. };
    kui::init(ui_n);
    ui_n.reduced_motion = true;
    var t_n = kui_toaster::new("narrow-toaster");
    let bn = kui_toaster::root_eid("narrow-toaster");
    toaster_frame(t_n, ui_n, dl_n, 320.0, 640.0);
    toaster_frame(t_n, ui_n, dl_n, 320.0, 640.0);
    let c3_n = ui_n.bounds_of(kui_toaster::toast_card_eid(bn, 3));
    assert(c3_n.size.width > 200.0 && c3_n.size.width <= 320.5);
    assert(c3_n.origin.x >= -0.5 && c3_n.origin.x + c3_n.size.width <= 320.5);

    kui_ui::set_test_clock(false);
}

// 9. Session-isolated `demo(ui)` across `previews[16]` slots + `begin_demo` reset
fn test_demo_session_isolation() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 500.0);

    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    kui::init(ui0);
    ui0.preview_slot = 0;
    ui0.reduced_motion = true;

    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui1);
    ui1.preview_slot = 1;
    ui1.reduced_motion = true;

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Saving report…"));
    assert(kui_ui::drawlist_has_text(dl1, "Saving report…"));

    // Push Error toast & press F8 in slot 0 -> must NOT affect slot 1!
    let base0 = kui_toaster::root_eid("toaster");
    click_eid_now(ui0, kui_toaster::trigger_btn_eid(base0, "error"));
    kui_ui::press_key(ui0, "F8");
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Cloud sync failed"));
    assert(!kui_ui::drawlist_has_text(dl1, "Cloud sync failed"));

    // Brand-new Ui session on slot 0 resets cleanly via `begin_demo`!
    var ui0_fresh = kui_ui::Ui { .. };
    var dl0_fresh = kui_ui::DrawList { .. };
    kui::init(ui0_fresh);
    ui0_fresh.preview_slot = 0;
    ui0_fresh.reduced_motion = true;
    demo_frame(ui0_fresh, dl0_fresh);
    assert(!kui_ui::drawlist_has_text(dl0_fresh, "Cloud sync failed"));
    assert(kui_ui::drawlist_has_text(dl0_fresh, "Saving report…"));

    kui_ui::set_test_clock(false);
}

fn main() {
    test_push_undo_action_and_dismiss_stack_lifecycle();
    test_per_toast_countdown_hover_pause_and_exit_motion();
    test_independent_promise_morph_normal_and_reduced_motion();
    test_drag_to_swipe_dismiss_and_snap_back();
    test_keyboard_hover_close_and_zero_layout_jump();
    test_enter_motion_presets_dark_and_zh();
    test_loading_and_empty_states();
    test_desktop_mobile_and_narrow_layout();
    test_demo_session_isolation();
    print("toaster_test: ALL 9 PARITY TEST SUITES PASSED\n");
}
