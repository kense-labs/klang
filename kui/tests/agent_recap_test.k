// Comprehensive parity tests for KUI `agent-recap` (AgentRecap):
//   - Direct port of Rust `recap_peak_curve_peaks_at_events_and_decays_away` + weight & clamp invariants
//   - Curve reveal sweep `0 -> 1` with RAF gating, unrevealed peak dot gating (`ev.position > reveal + 0.02`),
//     configurable `replay_ms`, `replay()`, and 140-sample vertical linear-gradient area triangles
//   - Two-way cross-highlighting (hovering chart peak dot highlights its card, hovering card highlights
//     peak dot + floating `pro_popover_presence` tooltip, hover leave clears spotlight, click toggles)
//   - Same-frame Approve / Merge / Review / Retry / Undo / Redo (zero 1-frame stale counts/dots/cards),
//     `Role.Status` live `announcement`, floating `pro_timed_toast` RAF auto-dismiss, and >8 events (no 8-event cap)
//   - Full keyboard activation (`Return` / `Space` / `Escape`) & ARIA roles/labels/focus restoration
//   - `loading` skeleton (RAF gated), `empty` state (`ProIcon.Clock`, EN + ZH), and `reduced_motion`
//   - Desktop 1280x720 (3 side-by-side lanes + `pro_card_shadow`/`shadow_xs`) & Mobile 390x844
//     (responsive `w_full().max_w(860.0)`, stacked lanes `< 640px`, zero 520px overflow)
//   - Session-isolated `demo()` across `preview_slot` (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_recap;

fn recap_frame(
    ar: kui_agent_recap::AgentRecap&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = ar.render(ui);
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
    let el = kui_agent_recap::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn move_to(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn find_node_by_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx as i32; }
        idx += 1;
    }
    -1
}

fn node_aria(ui: const kui_ui::Ui&, idx: i32) -> const u8[:] {
    if idx < 0 || idx >= ui.nodes.len { return ""; }
    let n = ui.nodes[idx];
    if n.aria_len <= 0 { return ""; }
    ui.node_str(n.aria_offset, n.aria_len)
}

// 1. Direct port of Rust `recap_peak_curve_peaks_at_events_and_decays_away` + peak weights & clamping
fn test_recap_peak_curve_peaks_at_events_and_decays_away() {
    let ev = kui_agent_recap::new("tickets", kui_agent_recap::RecapKind.Done, 0.35, "7:05 PM", "Support")
        .with_count(38);
    assert(abs(ev.position - 0.35) < 0.0001);
    assert(abs(kui_agent_recap::peak_weight(ev) - 0.88) < 0.0001);

    let peaks: kui_agent_recap::RecapPeak[1] = [
        kui_agent_recap::RecapPeak { position: ev.position, amp: kui_agent_recap::peak_weight(ev) },
    ];
    let at_peak = kui_agent_recap::eval_recap_curve_peaks(0.35, peaks);
    let far_away = kui_agent_recap::eval_recap_curve_peaks(0.85, peaks);
    assert(at_peak > 0.80);
    assert(far_away < 0.01);

    // Same curve math via `eval_recap_curve` over `RecapEvent` slice.
    let ev_arr: kui_agent_recap::RecapEvent[1] = [ev];
    assert(abs(kui_agent_recap::eval_recap_curve(0.35, ev_arr) - at_peak) < 0.0001);
    assert(abs(kui_agent_recap::eval_recap_curve(0.85, ev_arr) - far_away) < 0.0001);

    // Verify all peak_weight tiers and position clamping (`0.02..=0.98`) + sum clamp (`<= 0.94`).
    let low_pos = kui_agent_recap::new("lo", kui_agent_recap::RecapKind.Needs, -0.5, "6:40 PM", "Lo");
    let hi_pos = kui_agent_recap::new("hi", kui_agent_recap::RecapKind.Failed, 1.5, "8:10 AM", "Hi").with_count(15);
    let mid_cnt = kui_agent_recap::new("mid", kui_agent_recap::RecapKind.Done, 0.5, "1:00 AM", "Mid").with_count(6);
    assert(abs(low_pos.position - 0.02) < 0.0001);
    assert(abs(hi_pos.position - 0.98) < 0.0001);
    assert(abs(kui_agent_recap::peak_weight(low_pos) - 0.62) < 0.0001);
    assert(abs(kui_agent_recap::peak_weight(mid_cnt) - 0.66) < 0.0001);
    assert(abs(kui_agent_recap::peak_weight(hi_pos) - 0.78) < 0.0001);

    let stacked: kui_agent_recap::RecapPeak[2] = [
        kui_agent_recap::RecapPeak { position: 0.5, amp: 0.88 },
        kui_agent_recap::RecapPeak { position: 0.5, amp: 0.88 },
    ];
    assert(abs(kui_agent_recap::eval_recap_curve_peaks(0.5, stacked) - 0.94) < 0.0001);
}

// 2. Curve reveal `0 -> 1`, peak dot gating (`ev.position > reveal + 0.02`), vertical gradient, `replay_ms`, `replay()`
fn test_curve_reveal_dot_gating_gradient_and_replay() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var ar = kui_agent_recap::new("reveal-recap");
    let base = kui_ui::eid_hash("reveal-recap");

    // Frame 0 (elapsed = 0.0s): reveal = 0.0 -> ALL dots hidden (`0.035 > 0.02`), RAF requested!
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ui.needs_redraw);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "tickets")) < 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "refund")) < 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "merge")) < 0);

    // Mid-reveal (+0.12s of 1.2s -> r=0.10, pro_ease(0.10) ~ 0.45):
    // early dots (0.035, 0.115, 0.285) ARE revealed; late dots (`refund` 0.56, `sync` 0.62, `merge` 0.735) are STILL gated!
    kui_ui::advance_test_clock(0.12);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ui.needs_redraw);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "tickets")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "prs")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "issues")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "refund")) < 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "merge")) < 0);

    // Complete reveal (+1.20s -> total 1.32s >= 1.20s): ALL 6 dots visible and idle RAF stops!
    kui_ui::advance_test_clock(1.20);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    // One settle frame for measured_w / chart_w convergence
    kui_ui::advance_test_clock(0.05);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "tickets")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "prs")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "issues")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "refund")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "sync")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "merge")) >= 0);
    assert(!ui.needs_redraw);

    // Verify chart canvas emitted true vertical gradient triangles (both alpha > 0 and alpha == 0 vertices).
    var saw_zero_a = false;
    var saw_grad_a = false;
    var vi: i64 = 0;
    while vi < dl.vertices.len {
        let va = dl.vertices[vi].a;
        if va <= 0.0001 { saw_zero_a = true; }
        if va > 0.02 && va < 0.12 { saw_grad_a = true; }
        vi += 1;
    }
    assert(saw_zero_a && saw_grad_a);

    // Programmatic `replay()` restarts curve reveal back to 0.0, re-hiding dots & requesting RAF!
    ar.replay();
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ui.needs_redraw);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "merge")) < 0);

    // `with_replay_ms(0)` reveals all 6 dots immediately on Frame 0 with zero reveal RAF!
    var instant_ar = kui_agent_recap::new("instant-recap").with_replay_ms(0);
    let ibase = kui_ui::eid_hash("instant-recap");
    recap_frame(instant_ar, ui, dl, 1280.0, 720.0);
    recap_frame(instant_ar, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(ibase, "merge")) >= 0);
    assert(!ui.needs_redraw);
}

// 3. Two-way cross-highlighting: hovering chart peak dot highlights its card AND hovering card highlights dot + tooltip
fn test_two_way_chart_dot_and_card_cross_highlighting() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var ar = kui_agent_recap::new("xspot-recap").with_replay_ms(0);
    let base = kui_ui::eid_hash("xspot-recap");
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    recap_frame(ar, ui, dl, 1280.0, 720.0);

    // Initially nothing spotlighted; `refund` card has neutral border and `selected == false`.
    let card_idx_0 = find_node_by_eid(ui, kui_agent_recap::rcard_eid(base, "refund"));
    assert(card_idx_0 >= 0 && !ui.nodes[card_idx_0].style.selected);
    let rest_bdr_a = ui.nodes[card_idx_0].style.border_color.a;
    assert(rest_bdr_a < 0.20);

    // HOVER chart peak dot `"refund"` -> SAME FRAME highlights `"refund"` card, shows tooltip, emits SpotlightChanged!
    let dot_b = ui.bounds_of(kui_agent_recap::pdot_eid(base, "refund"));
    assert(dot_b.size.width >= 17.0 && dot_b.size.height >= 17.0);
    move_to(ui, dot_b.origin.x + dot_b.size.width * 0.5, dot_b.origin.y + dot_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);

    let spot_s, has_spot = ar.spotlight_id();
    assert(has_spot && spot_s == "refund");
    let card_idx_hot = find_node_by_eid(ui, kui_agent_recap::rcard_eid(base, "refund"));
    let other_idx = find_node_by_eid(ui, kui_agent_recap::rcard_eid(base, "merge"));
    assert(card_idx_hot >= 0 && ui.nodes[card_idx_hot].style.selected);
    assert(other_idx >= 0 && !ui.nodes[other_idx].style.selected);
    assert(ui.nodes[card_idx_hot].style.border_color.a >= 0.50);

    // Verify SpotlightChanged(Some("refund")) event
    let evs = ar.events();
    assert(evs.len == 1);
    let saw_spot_refund = match evs[0] {
        SpotlightChanged sc => sc.has_id && sc.id == "refund",
        _ => false,
    };
    assert(saw_spot_refund);

    // Advance 0.08s so popover tooltip fades in & dot springs up toward 9px
    kui_ui::advance_test_clock(0.08);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "2:14 AM · Refund $240 to Acme Corp"));

    // Move mouse away to empty space -> clears spotlight, emits SpotlightChanged(None), card unhighlights!
    ar.clear_events();
    move_to(ui, 4.0, 4.0);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    let _, has_spot_after = ar.spotlight_id();
    assert(!has_spot_after);
    let card_idx_off = find_node_by_eid(ui, kui_agent_recap::rcard_eid(base, "refund"));
    assert(card_idx_off >= 0 && !ui.nodes[card_idx_off].style.selected);
    let evs_off = ar.events();
    assert(evs_off.len == 1);
    let saw_spot_none = match evs_off[0] {
        SpotlightChanged sc => !sc.has_id,
        _ => false,
    };
    assert(saw_spot_none);

    // After exit fade (0.25s), tooltip unmounts completely.
    kui_ui::advance_test_clock(0.25);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(!kui_ui::drawlist_has_text(dl, "2:14 AM · Refund $240 to Acme Corp"));

    // Reverse direction: HOVER card `"sync"` -> spotlights `"sync"`, highlights peak dot `"sync"`, shows tooltip!
    let sync_card_b = ui.bounds_of(kui_agent_recap::rcard_eid(base, "sync"));
    move_to(ui, sync_card_b.origin.x + 24.0, sync_card_b.origin.y + 18.0);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    let spot_sync, has_sync = ar.spotlight_id();
    assert(has_sync && spot_sync == "sync");
    let sync_dot_idx = find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "sync"));
    assert(sync_dot_idx >= 0 && ui.nodes[sync_dot_idx].style.selected);
    kui_ui::advance_test_clock(0.10);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "3:02 AM · Contact sync to the CRM"));

    // Click dot `"merge"` while hovered -> toggles spotlight off on second click!
    let merge_dot_b = ui.bounds_of(kui_agent_recap::pdot_eid(base, "merge"));
    move_to(ui, merge_dot_b.origin.x + merge_dot_b.size.width * 0.5, merge_dot_b.origin.y + merge_dot_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    let s1, h1 = ar.spotlight_id();
    assert(h1 && s1 == "merge");
    click_at(ui, merge_dot_b.origin.x + merge_dot_b.size.width * 0.5, merge_dot_b.origin.y + merge_dot_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    let _, h2 = ar.spotlight_id();
    assert(!h2);
}

// 4. Same-frame Approve / Review / Retry / Undo / Redo, Role.Status announcement, timed toast RAF, & >8 events
fn test_same_frame_actions_status_toast_and_unlimited_events() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var ar = kui_agent_recap::new("act-recap").with_replay_ms(0);
    let base = kui_ui::eid_hash("act-recap");
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    recap_frame(ar, ui, dl, 1280.0, 720.0);

    let d0, n0, f0 = ar.live_counts();
    assert(d0 == 3 && n0 == 2 && f0 == 1);
    assert(find_node_by_eid(ui, kui_agent_recap::announce_eid(base)) < 0);

    // Click `Approve` on `"refund"` -> SAME-FRAME state, counts, card badge, Role.Status announcement, & toast!
    let act_b = ui.bounds_of(kui_agent_recap::act_btn_eid(base, "refund"));
    assert(act_b.size.width > 30.0 && act_b.size.height >= 23.0);
    click_at(ui, act_b.origin.x + act_b.size.width * 0.5, act_b.origin.y + act_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);

    assert(ar.card_state("refund") == kui_agent_recap::RecapCardState.Resolved);
    let d1, n1, f1 = ar.live_counts();
    assert(d1 == 4 && n1 == 1 && f1 == 1);
    assert(find_node_by_eid(ui, kui_agent_recap::undo_btn_eid(base, "refund")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::act_btn_eid(base, "refund")) < 0);
    assert(kui_ui::drawlist_has_text(dl, "Approved"));
    assert(ar.announcement_text() == "Approved: Refund $240 to Acme Corp");

    let ann_idx = find_node_by_eid(ui, kui_agent_recap::announce_eid(base));
    assert(ann_idx >= 0 && ui.nodes[ann_idx].style.role == kgpui::Role.Status);
    assert(node_aria(ui, ann_idx) == "Approved: Refund $240 to Acme Corp");
    assert(ui.needs_redraw);

    // Advance 0.08s -> floating toast visible with message
    kui_ui::advance_test_clock(0.08);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Approved: Refund $240 to Acme Corp"));

    // Move pointer off card/toast, then advance past 2.60s -> toast auto-dismisses & idle RAF stops!
    move_to(ui, 4.0, 4.0);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(2.65);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.25);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(!ar.has_toast);
    assert(!kui_ui::drawlist_has_text(dl, "Approved: Refund $240 to Acme Corp"));
    assert(!ui.needs_redraw);

    // Click `Review` on `"merge"` -> spotlights `"merge"` & emits Review event!
    ar.clear_events();
    let rev_b = ui.bounds_of(kui_agent_recap::rev_btn_eid(base, "merge"));
    click_at(ui, rev_b.origin.x + rev_b.size.width * 0.5, rev_b.origin.y + rev_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    let sp_m, has_m = ar.spotlight_id();
    assert(has_m && sp_m == "merge");
    var saw_rev = false;
    var ei: i64 = 0;
    let rev_evs = ar.events();
    while ei < rev_evs.len {
        let ok = match rev_evs[ei] {
            Review rv => rv.id == "merge",
            _ => false,
        };
        if ok { saw_rev = true; }
        ei += 1;
    }
    assert(saw_rev);

    // Click `Retry` on `"sync"` -> resolves Failed card to Done (`5 done, 1 need you, 0 failed`)!
    let ret_b = ui.bounds_of(kui_agent_recap::retry_btn_eid(base, "sync"));
    click_at(ui, ret_b.origin.x + ret_b.size.width * 0.5, ret_b.origin.y + ret_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ar.card_state("sync") == kui_agent_recap::RecapCardState.Resolved);
    let d2, n2, f2 = ar.live_counts();
    assert(d2 == 5 && n2 == 1 && f2 == 0);
    assert(kui_ui::drawlist_has_text(dl, "Fixed"));

    // Click `Undo` on `"tickets"` (Done card) -> Undone state on same frame + Redo button + 180ms pro_swap_label glide!
    let undo_t_b = ui.bounds_of(kui_agent_recap::undo_btn_eid(base, "tickets"));
    click_at(ui, undo_t_b.origin.x + undo_t_b.size.width * 0.5, undo_t_b.origin.y + undo_t_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ar.card_state("tickets") == kui_agent_recap::RecapCardState.Undone);
    let d3, _, _ = ar.live_counts();
    assert(d3 == 4);
    assert(find_node_by_eid(ui, kui_agent_recap::redo_btn_eid(base, "tickets")) >= 0);
    assert(ar.announcement_text() == "Undid: Answered support tickets");
    assert(ui.needs_redraw);
    kui_ui::advance_test_clock(0.06);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Undone"));

    // Click `Redo` on `"tickets"` -> Open (Done) state restored on same frame!
    let redo_t_b = ui.bounds_of(kui_agent_recap::redo_btn_eid(base, "tickets"));
    click_at(ui, redo_t_b.origin.x + redo_t_b.size.width * 0.5, redo_t_b.origin.y + redo_t_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ar.card_state("tickets") == kui_agent_recap::RecapCardState.Open);
    let d4, _, _ = ar.live_counts();
    assert(d4 == 5);
    assert(find_node_by_eid(ui, kui_agent_recap::undo_btn_eid(base, "tickets")) >= 0);
    assert(ar.announcement_text() == "Reapplied: Answered support tickets");

    // Click `Undo` on resolved `"refund"` (Needs card) -> reverts to Open with Approve/Review restored!
    let undo_r_b = ui.bounds_of(kui_agent_recap::undo_btn_eid(base, "refund"));
    click_at(ui, undo_r_b.origin.x + undo_r_b.size.width * 0.5, undo_r_b.origin.y + undo_r_b.size.height * 0.5);
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ar.card_state("refund") == kui_agent_recap::RecapCardState.Open);
    assert(find_node_by_eid(ui, kui_agent_recap::act_btn_eid(base, "refund")) >= 0);

    // Verify >8 events (12 custom events, no 8-event cap!) including no-logo Done/Needs cards!
    var many: kui_agent_recap::RecapEvent[..48] = [];
    var k: i64 = 0;
    while k < 12 {
        let kind = if k < 4 {
            kui_agent_recap::RecapKind.Needs
        } else if k < 8 {
            kui_agent_recap::RecapKind.Failed
        } else {
            kui_agent_recap::RecapKind.Done
        };
        let pos = 0.06 + (k as f32) * 0.08;
        many.push(kui_agent_recap::new(str("ev-", k), kind, pos, "1:00 AM", str("Task ", k)));
        k += 1;
    }
    var big = kui_agent_recap::new("big-recap")
        .with_title("Overnight Digest")
        .with_window("9:00 PM", "7:00 AM", "10h")
        .with_events(many)
        .with_limit(4)
        .with_replay_ms(0);
    let bbase = kui_ui::eid_hash("big-recap");
    recap_frame(big, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Overnight Digest"));
    assert(kui_ui::drawlist_has_text(dl, "10h"));
    assert(big.run_primary("ev-9"));
    assert(big.run_undo("ev-11"));
    assert(big.card_state("ev-9") == kui_agent_recap::RecapCardState.Resolved);
    assert(big.card_state("ev-11") == kui_agent_recap::RecapCardState.Undone);
    assert(big.card_state("ev-1") == kui_agent_recap::RecapCardState.Open);
    recap_frame(big, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(bbase, "ev-11")) >= 0);
}

// 5. ARIA roles, focus rings, keyboard activation (`Return` / `Space` / `Escape`) & focus restoration
fn test_keyboard_and_aria() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var ar = kui_agent_recap::new("kb-recap").with_replay_ms(0);
    let base = kui_ui::eid_hash("kb-recap");
    recap_frame(ar, ui, dl, 1280.0, 720.0);

    let root_idx = find_node_by_eid(ui, base);
    let dot_idx = find_node_by_eid(ui, kui_agent_recap::pdot_eid(base, "refund"));
    let card_idx = find_node_by_eid(ui, kui_agent_recap::rcard_eid(base, "refund"));
    let act_idx = find_node_by_eid(ui, kui_agent_recap::act_btn_eid(base, "refund"));
    assert(root_idx >= 0 && ui.nodes[root_idx].style.role == kgpui::Role.Group);
    assert(node_aria(ui, root_idx) == "While you were away");
    assert(dot_idx >= 0 && ui.nodes[dot_idx].style.role == kgpui::Role.Button && ui.nodes[dot_idx].style.tab_index == 0);
    assert(card_idx >= 0 && ui.nodes[card_idx].style.role == kgpui::Role.Button && ui.nodes[card_idx].style.tab_index == 0);
    assert(act_idx >= 0 && ui.nodes[act_idx].style.role == kgpui::Role.Button && ui.nodes[act_idx].style.has_focus_ring);
    assert(node_aria(ui, act_idx) == "Approve: Refund $240 to Acme Corp");

    // Focus Approve button -> Return approves and moves keyboard focus to Undo button!
    ui.set_focus(kui_agent_recap::act_btn_eid(base, "refund"), true);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Return");
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ar.card_state("refund") == kui_agent_recap::RecapCardState.Resolved);
    assert(ui.is_focused(kui_agent_recap::undo_btn_eid(base, "refund")));

    // Space on focused Undo button -> reverts back to Open and restores focus to Approve button!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Space");
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    assert(ar.card_state("refund") == kui_agent_recap::RecapCardState.Open);
    assert(ui.is_focused(kui_agent_recap::act_btn_eid(base, "refund")));

    // Focus peak dot `"issues"` -> Return spotlights it; Escape clears spotlight & focus!
    ui.set_focus(kui_agent_recap::pdot_eid(base, "issues"), true);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Return");
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    let sp_i, has_i = ar.spotlight_id();
    assert(has_i && sp_i == "issues");

    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Escape");
    recap_frame(ar, ui, dl, 1280.0, 720.0);
    let _, has_after_esc = ar.spotlight_id();
    assert(!has_after_esc);
    assert(!ui.is_focused(kui_agent_recap::pdot_eid(base, "issues")));
}

// 6. Loading skeleton, Empty state (EN + ZH), and Reduced Motion
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    // Loading state renders shimmer skeleton and requests RAF when motion is enabled.
    var load_ar = kui_agent_recap::new("load-recap").with_loading(true);
    let lbase = kui_ui::eid_hash("load-recap");
    recap_frame(load_ar, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::loading_eid(lbase)) >= 0);
    assert(ui.bounds_of(lbase).size.height > 250.0);
    assert(ui.needs_redraw);

    // Reduced motion halts loading shimmer RAF.
    ui.reduced_motion = true;
    recap_frame(load_ar, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);

    // Empty state (EN & ZH)
    ui.reduced_motion = false;
    var empty_ar = kui_agent_recap::new("empty-recap").with_empty(true);
    let ebase = kui_ui::eid_hash("empty-recap");
    recap_frame(empty_ar, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::empty_eid(ebase)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "Quiet night — zero agent events"));

    ui.chinese = true;
    recap_frame(empty_ar, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "离线期间无智能体事件"));
    assert(kui_ui::drawlist_has_text(dl, "在你离开期间"));
    ui.chinese = false;

    // Empty custom events list also enters empty state cleanly.
    let no_evs: kui_agent_recap::RecapEvent[..48] = [];
    var zero_ar = kui_agent_recap::new("zero-recap").with_events(no_evs);
    let zbase = kui_ui::eid_hash("zero-recap");
    recap_frame(zero_ar, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::empty_eid(zbase)) >= 0);

    // Reduced motion snaps default 1200ms curve reveal to 1.0 immediately on Frame 0 (all 6 dots visible, zero RAF!).
    ui.reduced_motion = true;
    var rm_ar = kui_agent_recap::new("rm-recap");
    let rbase = kui_ui::eid_hash("rm-recap");
    recap_frame(rm_ar, ui, dl, 1280.0, 720.0);
    recap_frame(rm_ar, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(rbase, "tickets")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(rbase, "merge")) >= 0);
    assert(!ui.needs_redraw);

    // Theme-level `kui::disabled_motion()` also snaps curve reveal immediately + empty lane renders placeholder.
    ui.reduced_motion = false;
    kui::theme_global_mut().reduced_motion = true;
    defer { kui::theme_global_mut().reduced_motion = false; }
    var one_ev: kui_agent_recap::RecapEvent[..48] = [];
    one_ev.push(kui_agent_recap::new("solo", kui_agent_recap::RecapKind.Done, 0.72, "6:15 AM", "Solo task"));
    var solo_ar = kui_agent_recap::new("solo-recap").with_events(one_ev);
    let sbase = kui_ui::eid_hash("solo-recap");
    recap_frame(solo_ar, ui, dl, 1280.0, 720.0);
    recap_frame(solo_ar, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_recap::pdot_eid(sbase, "solo")) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "Nothing in this lane"));
    assert(!ui.needs_redraw);
}

// 7. Desktop 1280x720 (side-by-side 3 lanes + shadows) & Mobile 390x844 (stacked lanes, zero 520px overflow)
fn test_desktop_1280_and_mobile_390_layout() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 60.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280x720 Light
    var desk_ar = kui_agent_recap::new("desk-recap").with_replay_ms(0);
    let dbase = kui_ui::eid_hash("desk-recap");
    recap_frame(desk_ar, ui, dl, 1280.0, 720.0);
    recap_frame(desk_ar, ui, dl, 1280.0, 720.0);

    let root_b = ui.bounds_of(dbase);
    assert(abs(root_b.size.width - 860.0) < 1.0);
    assert(abs(root_b.origin.x - 210.0) < 1.0);
    assert(dl.shadows.len >= 4); // pro_card_shadow + light card/button shadow_xs

    let ln_needs = ui.bounds_of(kui_agent_recap::lane_eid(dbase, kui_agent_recap::RecapKind.Needs));
    let ln_failed = ui.bounds_of(kui_agent_recap::lane_eid(dbase, kui_agent_recap::RecapKind.Failed));
    let ln_done = ui.bounds_of(kui_agent_recap::lane_eid(dbase, kui_agent_recap::RecapKind.Done));
    assert(ln_needs.origin.x < ln_failed.origin.x);
    assert(ln_failed.origin.x < ln_done.origin.x);
    assert(abs(ln_needs.origin.y - ln_failed.origin.y) < 1.0);
    assert(abs(ln_failed.origin.y - ln_done.origin.y) < 1.0);
    assert(abs(ln_needs.size.height - ln_done.size.height) < 1.0);

    // Mobile 390x844 Dark: ZERO horizontal overflow (`<= 390.0`), stacked vertical lanes (`< 640px`)!
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var mob_ar = kui_agent_recap::new("mob-recap").with_replay_ms(0);
    let mbase = kui_ui::eid_hash("mob-recap");
    recap_frame(mob_ar, ui, dl, 390.0, 844.0);
    recap_frame(mob_ar, ui, dl, 390.0, 844.0);

    let mob_root = ui.bounds_of(mbase);
    let mob_chart = ui.bounds_of(kui_agent_recap::chart_box_eid(mbase));
    let mn = ui.bounds_of(kui_agent_recap::lane_eid(mbase, kui_agent_recap::RecapKind.Needs));
    let mf = ui.bounds_of(kui_agent_recap::lane_eid(mbase, kui_agent_recap::RecapKind.Failed));
    let md = ui.bounds_of(kui_agent_recap::lane_eid(mbase, kui_agent_recap::RecapKind.Done));
    assert(mob_root.size.width > 300.0 && mob_root.size.width <= 390.0);
    assert(mob_chart.size.width > 240.0 && mob_chart.size.width <= 360.0);
    assert(mn.size.width <= 390.0 && mf.size.width <= 390.0 && md.size.width <= 390.0);
    assert(mn.origin.y < mf.origin.y);
    assert(mf.origin.y < md.origin.y);
    assert(abs(mn.origin.x - mf.origin.x) < 1.0);
}

// 8. Demo session isolation (`previews[16]` indexed by `ui.preview_slot` + `begin_demo`)
fn test_demo_session_isolation() {
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui_ui::set_test_clock(true, 70.0);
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
    kui_ui::advance_test_clock(1.30);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);

    let base_a = kui_ui::eid_hash("agent-recap");
    assert(kui_ui::drawlist_has_text(dl_a, "While you were away"));
    assert(kui_ui::drawlist_has_text(dl_a, "Refund $240 to Acme Corp"));
    assert(!ui_a.needs_redraw);

    // Approve `"refund"` in slot 0 -> slot 1 must remain completely untouched!
    let act_a_b = ui_a.bounds_of(kui_agent_recap::act_btn_eid(base_a, "refund"));
    click_at(ui_a, act_a_b.origin.x + act_a_b.size.width * 0.5, act_a_b.origin.y + act_a_b.size.height * 0.5);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);

    assert(kui_ui::drawlist_has_text(dl_a, "Approved"));
    assert(!kui_ui::drawlist_has_text(dl_b, "Approved"));

    // Fresh Ui on slot 0 cleanly re-initializes via `begin_demo`.
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(!kui_ui::drawlist_has_text(dl_fresh, "Approved"));
    assert(kui_ui::drawlist_has_text(dl_fresh, "Approve"));
}

fn main() {
    test_recap_peak_curve_peaks_at_events_and_decays_away();
    test_curve_reveal_dot_gating_gradient_and_replay();
    test_two_way_chart_dot_and_card_cross_highlighting();
    test_same_frame_actions_status_toast_and_unlimited_events();
    test_keyboard_and_aria();
    test_loading_empty_and_reduced_motion();
    test_desktop_1280_and_mobile_390_layout();
    test_demo_session_isolation();
    print("agent_recap_test: ALL 8 TESTS PASSED\n");
}
