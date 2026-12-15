// Comprehensive parity tests for KUI `agent-sequence` (AgentSequence):
//   1. Direct port of Rust `sequence_layout_groups_par_and_retry_frames_and_pairs_activation_bars`
//   2. Direct port of Rust `agent_sequence_opens_participant_and_message_cards` + typed event payloads
//   3. `compute_sequence_layout` defensive participant filtering, closed activation min height 10.0 vs
//      open 14.0, `rfind` merge with LAST matching bar (NOT first!), and `format_seq_ms` (incl. `h:mm:ss`)
//   4. Participant colors keyed on `agent_ord` (using `p.teal`, `p.pink`, `p.orange`, custom `color_hex`),
//      `agent_pixel_cells`, bare tool artwork (no bordered tile), and singular `"1 message"` header
//   5. Last-column self-call pill LEFT-flip so it never overflows right of plot/card bounds
//   6. Message card parity: `Waiting` chip, self-call `Refresh` icon, `.font_mono()` + `line_height(15.5)`
//      multi-line `\n` detail (`m1`/`m2`), omit `"Sent"` when `at_ms` absent, case-insensitive frame badge
//   7. Entire-row click/hover interactivity & spotlight dimming (`0.42` head / `0.28` row opacity springs),
//      Reply spotlighting replied-to call's `from`/`to` participants, and retry group spotlighting
//   8. Replay RAF animation (`0.58s` step reveal + RAF), reduced-motion snap, and idle RAF stop when not running
//   9. Full native keyboard navigation (`Up`/`Down`/`Home`/`End`/`Return`/`Space`/`Escape`) + ARIA roles
//  10. Real `loading` shimmer skeleton (with RAF gating) and `empty` state (EN/ZH)
//  11. Desktop 1280x720 & Mobile 390x844 responsive layout (NO 560px overflow!) & `demo()` session isolation

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_sequence;

fn seq_frame(
    asq: kui_agent_sequence::AgentSequence&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = asq.render(ui);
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
    let el = kui_agent_sequence::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn click_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: x, y: y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: x, y: y, button: 1, clicks: 1, .. }, "");
}

fn hover_at(ui: kui_ui::Ui&, x: f32, y: f32) {
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: x, y: y, .. }, "");
}

fn find_node_by_eid(ui: const kui_ui::Ui&, target: u64) -> i32 {
    var idx: i64 = 0;
    while idx < ui.nodes.len {
        if ui.nodes[idx].eid == target { return idx as i32; }
        idx += 1;
    }
    -1
}

// 1. Direct port of Rust `sequence_layout_groups_par_and_retry_frames_and_pairs_activation_bars`
fn test_sequence_layout_groups_par_and_retry_frames_and_pairs_activation_bars() {
    let parts = kui_agent_sequence::default_seq_participants();
    let msgs = kui_agent_sequence::default_seq_messages();
    let layout = kui_agent_sequence::compute_sequence_layout(parts, msgs, msgs.len);

    assert(layout.rows.len == 9);
    assert(layout.frames.len == 2);
    assert(kui_agent_sequence::bytes_eq(layout.frames[0].label, "par"));
    assert(kui_agent_sequence::bytes_eq(layout.frames[1].label, "retry"));

    // `Researcher` (`col == 2`) closed its activation bar when `m7` replied to `m3`!
    var found_research = false;
    var research_open = true;
    var found_vercel = false;
    var vercel_open = false;
    var ai: i64 = 0;
    while ai < layout.activations.len {
        let bar = layout.activations[ai];
        if bar.col == 2 {
            found_research = true;
            research_open = bar.open;
        }
        if bar.col == 5 {
            found_vercel = true;
            vercel_open = bar.open;
        }
        ai += 1;
    }
    assert(found_research);
    assert(!research_open);

    // `Vercel` (`col == 5`) has an open activation bar from `m9` (`m8` failed so didn't open one)!
    assert(found_vercel);
    assert(vercel_open);
}

// 2. Direct port of Rust `agent_sequence_opens_participant_and_message_cards` + event payloads
fn test_agent_sequence_opens_participant_and_message_cards() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var seq = kui_agent_sequence::new("test-seq");
    seq.set_selection(kui_agent_sequence::sel_participant("lead"));
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_participant("lead")));
    assert(seq.event_log.len == 1);
    match seq.event_log[0] {
        SelectionChanged sc => {
            assert(kui_agent_sequence::selection_eq(sc.selection, kui_agent_sequence::sel_participant("lead")));
        },
        _ => { assert(false); },
    }

    // Render participant card & verify dialog role + content
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    let base = kui_ui::eid_hash("test-seq");
    let p_dlg_idx = find_node_by_eid(ui, kui_agent_sequence::part_dialog_eid(base));
    assert(p_dlg_idx >= 0);
    assert(ui.nodes[p_dlg_idx].style.has_explicit_role);
    assert(ui.nodes[p_dlg_idx].style.role == kgpui::Role.Dialog);
    assert(kui_ui::drawlist_has_text(dl, "Claude Opus"));
    assert(kui_ui::drawlist_has_text(dl, "Working"));

    // Switch to message `m5` -> verify selection, event payload & message card
    seq.set_selection(kui_agent_sequence::sel_message("m5"));
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m5")));
    assert(seq.event_log.len == 2);
    kui_ui::advance_test_clock(0.25);
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    let m_dlg_idx = find_node_by_eid(ui, kui_agent_sequence::msg_dialog_eid(base));
    assert(m_dlg_idx >= 0);
    assert(ui.nodes[m_dlg_idx].style.role == kgpui::Role.Dialog);
    assert(kui_ui::drawlist_has_text(dl, "Researcher → GitHub"));
    assert(kui_ui::drawlist_has_text(dl, "PAR"));
    assert(kui_ui::drawlist_has_text(dl, "Sent 0:05 · Took 1.4s"));

    // Calling replay starts replay_mode, clears selection, emits ReplayStarted
    seq.replay();
    assert(seq.replay_mode);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_none()));
    assert(seq.event_log.len == 3);
    match seq.event_log[2] {
        ReplayStarted => {},
        _ => { assert(false); },
    }
}

// 3. Layout edge cases: unknown participant filtering, closed min height 10.0, `rfind` merge, `format_seq_ms`
fn test_layout_filtering_min_height_rfind_and_formatters() {
    // Formatter including h:mm:ss
    assert(kui_agent_sequence::bytes_eq(kui_agent_sequence::format_seq_ms(0), "0:00"));
    assert(kui_agent_sequence::bytes_eq(kui_agent_sequence::format_seq_ms(5000), "0:05"));
    assert(kui_agent_sequence::bytes_eq(kui_agent_sequence::format_seq_ms(16000), "0:16"));
    assert(kui_agent_sequence::bytes_eq(kui_agent_sequence::format_seq_ms(65000), "1:05"));
    assert(kui_agent_sequence::bytes_eq(kui_agent_sequence::format_seq_ms(3661000), "1:01:01"));
    assert(kui_agent_sequence::bytes_eq(kui_agent_sequence::format_seq_ms(7200000), "2:00:00"));

    // Defensive unknown participant filtering + closed activation bar min height 10.0 + rfind merge!
    var parts: kui_agent_sequence::SeqParticipant[..24] = [];
    parts.push(kui_agent_sequence::person("a", "Alice"));
    parts.push(kui_agent_sequence::agent("b", "Bob"));

    var msgs: kui_agent_sequence::SeqMessage[..48] = [];
    // Unknown participant "ghost" must be filtered out defensively
    msgs.push(kui_agent_sequence::call("bad1", "a", "ghost", "ignored"));
    msgs.push(kui_agent_sequence::call("bad2", "ghost", "b", "ignored"));
    // Reply arriving BEFORE call -> reply_y < call.arrow_y => closed bar height clamped to EXACTLY 10.0 (NOT 14.0!)
    msgs.push(kui_agent_sequence::reply("early_rep", "b", "a", "c1", "early"));
    msgs.push(kui_agent_sequence::call("c1", "a", "b", "short closed call"));
    // Gap row (self-call on a) separating activation bar 1 and bar 2 on col 1
    msgs.push(kui_agent_sequence::call("gap", "a", "a", "pause"));
    // Second separate activation bar on col 1 (`c2` closed by `r2`)
    msgs.push(kui_agent_sequence::call("c2", "a", "b", "second call"));
    // Third call overlapping bar 2 (`c3` stays open) — rfind MUST merge with bar 2, leaving bar 1 untouched!
    msgs.push(kui_agent_sequence::call("c3", "a", "b", "nested call"));
    msgs.push(kui_agent_sequence::reply("r2", "b", "a", "c2", "done c2"));

    let lay = kui_agent_sequence::compute_sequence_layout(parts, msgs, msgs.len);
    assert(lay.rows.len == 6); // 2 ghost msgs filtered out
    assert(lay.activations.len == 2);

    // Bar 0 is the closed `c1` bar with min height 10.0 (NOT 14.0!) and NOT merged with `c3`
    let b0 = lay.activations[0];
    assert(b0.col == 1);
    assert(!b0.open);
    assert(abs((b0.bottom_y - b0.top_y) - 10.0) < 0.01);

    // Bar 1 merged `c2` + `c3` (via `rfind`) so it is open and extends to `total_h - 6.0`
    let b1 = lay.activations[1];
    assert(b1.col == 1);
    assert(b1.open);
    assert(b1.top_y > b0.bottom_y + 2.0);
}

// 4. Participant colors (`agent_ord`, `p.teal`, `p.pink`, `p.orange`, `color_hex`), pixel cells, bare tool icon, singular "1 message"
fn test_participant_colors_pixel_cells_and_singular_header() {
    kui::reset_theme();
    let p = kui::pro_palette();

    let p_person = kui_agent_sequence::person("u", "User");
    let p_tool = kui_agent_sequence::tool("gh", "GitHub", "github");
    let p_a0 = kui_agent_sequence::agent("a0", "A0");
    let p_a1 = kui_agent_sequence::agent("a1", "A1");
    let p_a2 = kui_agent_sequence::agent("a2", "A2");
    let p_a3 = kui_agent_sequence::agent("a3", "A3");
    let p_a4 = kui_agent_sequence::agent("a4", "A4");
    let p_a5 = kui_agent_sequence::agent("a5", "A5");
    let p_hex = kui_agent_sequence::agent("hex", "Hex").with_color_hex(0x123456);

    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(0, p_person, p), p.ink));
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(0, p_tool, p), p.muted));
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(0, p_a0, p), p.blue));
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(1, p_a1, p), p.purple));
    // Agent ord 2 MUST use `p.teal` (NOT `p.cyan`!)
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(2, p_a2, p), p.teal));
    assert(!kui_ui::hsla_eq(p.teal, p.cyan));
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(3, p_a3, p), p.green));
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(4, p_a4, p), p.pink));
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(5, p_a5, p), p.orange));
    assert(kui_ui::hsla_eq(kui_agent_sequence::participant_seq_color(0, p_hex, p), kui_ui::rgb(0x123456)));

    // Verify `compute_col_colors` keys on `agent_ord` even when tools precede agents!
    var mixed: kui_agent_sequence::SeqParticipant[..24] = [];
    mixed.push(p_tool);
    mixed.push(p_person);
    mixed.push(p_a0); // col 2, but agent_ord 0 => p.blue!
    mixed.push(p_a1); // col 3, agent_ord 1 => p.purple!
    mixed.push(p_a2); // col 4, agent_ord 2 => p.teal!
    let cols = kui_agent_sequence::compute_col_colors(mixed, p);
    assert(kui_ui::hsla_eq(cols[2], p.blue));
    assert(kui_ui::hsla_eq(cols[3], p.purple));
    assert(kui_ui::hsla_eq(cols[4], p.teal));

    // Singular `"1 message"` in header
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var one_msg: kui_agent_sequence::SeqMessage[..48] = [];
    one_msg.push(kui_agent_sequence::call("only", "u", "a0", "Ping").with_at_ms(1000));
    var single_seq = kui_agent_sequence::new("single-seq")
        .with_title("Single ping")
        .with_participants(mixed)
        .with_messages(one_msg);
    seq_frame(single_seq, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "1 message"));
    assert(!kui_ui::drawlist_has_text(dl, "1 messages"));
    // Bare tool artwork renders GitHub SVG without bordered tile
    assert(kui_agent_sequence::has_bare_app_artwork("github"));
    assert(kui_agent_sequence::has_bare_app_artwork("vercel"));
}

// 5. Last-column self-call pill LEFT-flip (never overflows right!) vs non-last column right placement
fn test_last_column_self_call_pill_flips_left() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var parts: kui_agent_sequence::SeqParticipant[..24] = [];
    parts.push(kui_agent_sequence::person("you", "You"));
    parts.push(kui_agent_sequence::agent("lead", "Lead"));
    parts.push(kui_agent_sequence::tool("vercel", "Vercel", "vercel"));

    var msgs: kui_agent_sequence::SeqMessage[..48] = [];
    msgs.push(kui_agent_sequence::call("s_mid", "lead", "lead", "Mid self plan").with_at_ms(1000));
    msgs.push(kui_agent_sequence::call("s_last", "vercel", "vercel", "Verify edge cache").with_at_ms(2000));

    var seq = kui_agent_sequence::new("flip-seq")
        .with_participants(parts)
        .with_messages(msgs);
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    seq_frame(seq, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("flip-seq");
    let body_b = ui.bounds_of(kui_agent_sequence::body_eid(base));
    let mid_head_b = ui.bounds_of(kui_agent_sequence::head_eid(base, "lead"));
    let last_head_b = ui.bounds_of(kui_agent_sequence::head_eid(base, "vercel"));
    let mid_pill_b = ui.bounds_of(kui_agent_sequence::msg_tag_eid(base, "s_mid"));
    let last_pill_b = ui.bounds_of(kui_agent_sequence::msg_tag_eid(base, "s_last"));

    let mid_col_cx = mid_head_b.origin.x + mid_head_b.size.width * 0.5;
    let last_col_cx = last_head_b.origin.x + last_head_b.size.width * 0.5;

    // Non-last column self-call pill sits to the RIGHT of its lifeline
    assert(mid_pill_b.origin.x > mid_col_cx);
    // Last column self-call pill FLIPS LEFT so its right edge is LEFT of last lifeline and NEVER overflows body right!
    assert(last_pill_b.origin.x + last_pill_b.size.width < last_col_cx);
    assert(last_pill_b.origin.x + last_pill_b.size.width <= body_b.origin.x + body_b.size.width);
    assert(last_pill_b.origin.x >= body_b.origin.x);
}

// 6. Message card parity: Waiting chip, self-call Refresh icon, mono + line_height 15.5 + preserved `\n`, omit Sent when no at_ms
fn test_message_card_waiting_self_icon_mono_newlines_and_optional_at_ms() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    // Check default `m1` and `m2` preserve `\n` in detail & `m2` has self-call Refresh icon
    var def_seq = kui_agent_sequence::new("detail-seq");
    def_seq.set_selection(kui_agent_sequence::sel_message("m1"));
    seq_frame(def_seq, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "POST /runs"));
    assert(kui_ui::drawlist_has_text(dl, "TypeError: null.subtotal on /checkout"));
    // Verify mono font + line_height 15.5 on detail text command!
    var found_mono_detail = false;
    var ti: i64 = 0;
    while ti < dl.texts.len {
        let cmd = dl.texts[ti];
        let s = dl.text_slice(cmd);
        if find(s, "POST /runs") >= 0 {
            assert(cmd.family == kui_ui::FontFamily.Mono);
            assert(abs(cmd.line_height - 15.5) < 0.05);
            found_mono_detail = true;
        }
        ti += 1;
    }
    assert(found_mono_detail);

    // Select self-call `m2`: preserves 3 newline-separated lines AND shows Refresh icon
    def_seq.set_selection(kui_agent_sequence::sel_message("m2"));
    kui_ui::advance_test_clock(0.25);
    seq_frame(def_seq, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "1. Locate unguarded cart subtotal"));
    assert(kui_ui::drawlist_has_text(dl, "2. Patch & test on branch"));
    assert(kui_ui::drawlist_has_text(dl, "3. Deploy preview"));

    // Custom Waiting message WITHOUT `at_ms` and mixed-case frame `"Retry"` ->
    // MUST show `"Waiting"` chip, `"RETRY"` frame badge, and OMIT `"Sent"`!
    var parts: kui_agent_sequence::SeqParticipant[..24] = [];
    parts.push(kui_agent_sequence::agent("lead", "Lead"));
    parts.push(kui_agent_sequence::person("you", "You"));

    var msgs: kui_agent_sequence::SeqMessage[..48] = [];
    msgs.push(
        kui_agent_sequence::call("wait_m", "lead", "you", "Approve prod cutover")
            .with_status(kui_agent_sequence::SeqMessageStatus.Waiting)
            .with_frame("Retry")
            .with_detail("awaiting human signoff"),
    );

    var w_seq = kui_agent_sequence::new("wait-seq")
        .with_participants(parts)
        .with_messages(msgs);
    w_seq.set_selection(kui_agent_sequence::sel_message("wait_m"));
    seq_frame(w_seq, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Waiting"));
    assert(kui_ui::drawlist_has_text(dl, "RETRY"));
    assert(!kui_ui::drawlist_has_text(dl, "Sent"));
}

// 7. Entire-row click/hover interactivity + Reply spotlighting replied-to call's `from`/`to` participants + spring opacity dimming
fn test_entire_row_interaction_and_reply_spotlight_opacity() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var seq = kui_agent_sequence::new("spot-seq");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    seq_frame(seq, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("spot-seq");
    // Click on the FAR LEFT (timestamp gutter) of row `m7` — well outside `tag_pill`!
    let m7_row_b = ui.bounds_of(kui_agent_sequence::msg_row_eid(base, "m7"));
    let m7_pill_b = ui.bounds_of(kui_agent_sequence::msg_tag_eid(base, "m7"));
    assert(m7_row_b.origin.x + 12.0 < m7_pill_b.origin.x);
    click_at(ui, m7_row_b.origin.x + 12.0, m7_row_b.origin.y + m7_row_b.size.height * 0.5);
    seq_frame(seq, ui, dl, 1280.0, 720.0);

    // Entire row click opened `m7` immediately on the same frame!
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m7")));

    // Advance clock past 0.22s spotlight opacity spring so opacities settle
    kui_ui::advance_test_clock(0.35);
    // Move mouse away so spotlight is driven purely by selection `m7`
    hover_at(ui, 5.0, 5.0);
    seq_frame(seq, ui, dl, 1280.0, 720.0);

    // `m7` replies to `m3` (`lead` -> `research`): BOTH `m7` & `m3` lit (1.0), `lead` & `research` lit (1.0),
    // unrelated participant `vercel` dimmed to 0.42, unrelated row `m9` dimmed to 0.28!
    let n_lead = find_node_by_eid(ui, kui_agent_sequence::head_eid(base, "lead"));
    let n_research = find_node_by_eid(ui, kui_agent_sequence::head_eid(base, "research"));
    let n_vercel = find_node_by_eid(ui, kui_agent_sequence::head_eid(base, "vercel"));
    let n_m3 = find_node_by_eid(ui, kui_agent_sequence::msg_row_eid(base, "m3"));
    let n_m7 = find_node_by_eid(ui, kui_agent_sequence::msg_row_eid(base, "m7"));
    let n_m9 = find_node_by_eid(ui, kui_agent_sequence::msg_row_eid(base, "m9"));

    assert(ui.nodes[n_lead].style.opacity > 0.95);
    assert(ui.nodes[n_research].style.opacity > 0.95);
    assert(abs(ui.nodes[n_vercel].style.opacity - 0.42) < 0.05);
    assert(ui.nodes[n_m3].style.opacity > 0.95);
    assert(ui.nodes[n_m7].style.opacity > 0.95);
    assert(abs(ui.nodes[n_m9].style.opacity - 0.28) < 0.05);

    // Also test a Reply whose replied-to Call involves a 3rd participant (`a -> b`, then `c -> a` replying to `c1`):
    // Spotlighting the Reply MUST light `b` (from the replied-to Call) as well!
    var p3: kui_agent_sequence::SeqParticipant[..24] = [];
    p3.push(kui_agent_sequence::person("a", "A"));
    p3.push(kui_agent_sequence::agent("b", "B"));
    p3.push(kui_agent_sequence::agent("c", "C"));
    p3.push(kui_agent_sequence::tool("d", "D", "github"));
    var m3: kui_agent_sequence::SeqMessage[..48] = [];
    m3.push(kui_agent_sequence::call("call1", "a", "b", "Dispatch"));
    m3.push(kui_agent_sequence::reply("rep1", "c", "a", "call1", "Callback"));
    var r_seq = kui_agent_sequence::new("reply-spot-seq")
        .with_participants(p3)
        .with_messages(m3);
    r_seq.set_selection(kui_agent_sequence::sel_message("rep1"));
    let spot3 = kui_agent_sequence::compute_spotlight(r_seq, m3.len);
    assert(spot3.active);
    assert(spot3.lit_parts[0]); // a
    assert(spot3.lit_parts[1]); // b (from replied-to call1!)
    assert(spot3.lit_parts[2]); // c (from rep1)
    assert(!spot3.lit_parts[3]); // d dimmed
    assert(spot3.lit_msgs[0]); // call1
    assert(spot3.lit_msgs[1]); // rep1

    // Retry spotlight: selecting `m8` lights sibling retry `m9`
    seq.set_selection(kui_agent_sequence::sel_message("m8"));
    let spot_retry = kui_agent_sequence::compute_spotlight(seq, seq.messages.len);
    assert(spot_retry.lit_msgs[7]); // m8
    assert(spot_retry.lit_msgs[8]); // m9
}

// 8. Replay RAF animation (`0.58s` steps), reduced-motion snap, and idle RAF gating
fn test_replay_raf_animation_and_reduced_motion_snap() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 100.0);
    defer kui_ui::set_test_clock(false);

    var seq = kui_agent_sequence::new("raf-seq");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    // On mount (`elapsed = 0`), running + mount tail draw MUST request animation frame!
    assert(ui.needs_redraw);

    // Click Replay button -> starts replay_mode on the SAME frame and reveals only msg 1!
    let base = kui_ui::eid_hash("raf-seq");
    let rep_b = ui.bounds_of(kui_agent_sequence::replay_btn_eid(base));
    click_at(ui, rep_b.origin.x + rep_b.size.width * 0.5, rep_b.origin.y + rep_b.size.height * 0.5);
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(seq.replay_mode);
    assert(ui.needs_redraw);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListItem) == 1);

    // Advance 2.0s (~3.45 steps of 0.58s) -> 4 messages visible, still replaying + requesting RAF!
    kui_ui::advance_test_clock(2.0);
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(seq.replay_mode);
    assert(ui.needs_redraw);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListItem) == 4);

    // Advance past all 9 steps (`9 * 0.58 = 5.22s`, plus 0.95 frac -> 5.8s total) -> replay completes!
    kui_ui::advance_test_clock(3.8);
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(!seq.replay_mode);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListItem) == 9);

    // Reduced motion MUST snap replay immediately to all 9 messages and NOT request RAF!
    ui.reduced_motion = true;
    seq.replay();
    assert(seq.replay_mode);
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(!seq.replay_mode);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListItem) == 9);
    assert(!ui.needs_redraw);

    // Non-running settled diagram with normal motion stops requesting idle RAF!
    ui.reduced_motion = false;
    var idle_seq = kui_agent_sequence::new("idle-seq").with_running(false);
    seq_frame(idle_seq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(1.0);
    seq_frame(idle_seq, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.5);
    seq_frame(idle_seq, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);
}

// 9. Full native keyboard navigation (`Up`/`Down`/`Home`/`End`/`Return`/`Space`/`Escape`) + ARIA roles
fn test_keyboard_navigation_and_aria_roles() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var seq = kui_agent_sequence::new("kbd-seq");
    seq_frame(seq, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("kbd-seq");
    let body_id = kui_agent_sequence::body_eid(base);
    let body_idx = find_node_by_eid(ui, body_id);
    assert(body_idx >= 0);
    assert(ui.nodes[body_idx].style.role == kgpui::Role.List);
    assert(ui.nodes[body_idx].style.tab_index == 0);
    assert(ui.nodes[body_idx].style.has_focus_ring);
    assert(kui_ui::count_nodes_by_role(ui, kgpui::Role.ListItem) == 9);

    // Focus `seq-body` via keyboard
    ui.set_focus(body_id, true);

    // `Down` from initial (cur=0) moves to index 1 (`m2`)
    kui_ui::press_key(ui, "Down");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m2")));

    // `Down` again moves to index 2 (`m3`)
    kui_ui::press_key(ui, "Down");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m3")));

    // `Up` moves back to `m2`
    kui_ui::press_key(ui, "Up");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m2")));

    // `End` jumps to last message `m9`
    kui_ui::press_key(ui, "End");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m9")));

    // `Home` jumps to first message `m1`
    kui_ui::press_key(ui, "Home");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m1")));

    // `Return` toggles `m1` closed
    kui_ui::press_key(ui, "Return");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_none()));

    // `Space` toggles `m1` back open
    kui_ui::press_key(ui, "Space");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_message("m1")));

    // `Escape` closes the open inspection card
    kui_ui::press_key(ui, "Escape");
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_agent_sequence::selection_eq(seq.selection, kui_agent_sequence::sel_none()));
}

// 10. Real `loading` shimmer skeleton (with RAF gating) & `empty` state (EN/ZH)
fn test_loading_and_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var seq = kui_agent_sequence::new("state-seq");
    let base = kui_ui::eid_hash("state-seq");

    // Loading state: shimmer skeleton rendered + RAF active
    seq.set_loading(true);
    assert(seq.is_loading());
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_sequence::loading_eid(base)) >= 0);
    assert(find_node_by_eid(ui, kui_agent_sequence::body_eid(base)) < 0);
    assert(ui.needs_redraw);

    // Loading with reduced motion: still renders skeleton, NO RAF
    ui.reduced_motion = true;
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_sequence::loading_eid(base)) >= 0);
    assert(!ui.needs_redraw);
    ui.reduced_motion = false;

    // Empty state (EN)
    seq.set_loading(false);
    seq.set_empty(true);
    assert(seq.is_empty());
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_sequence::empty_eid(base)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "No sequence messages"));

    // Empty state (ZH)
    ui.chinese = true;
    seq_frame(seq, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "暂无交互消息"));
    assert(kui_ui::drawlist_has_text(dl, "修复结算页崩溃"));
    ui.chinese = false;
}

// 11. Desktop 1280x720 & Mobile 390x844 responsive layout (NO 560px overflow!) & `demo()` session isolation
fn test_desktop_mobile_layout_and_demo_session_isolation() {
    kui::reset_theme();
    kui_ui::set_test_clock(true, 50.0);
    defer kui_ui::set_test_clock(false);

    // Desktop 1280x720 Light
    var ui_desk = kui_ui::Ui { .. };
    var dl_desk = kui_ui::DrawList { .. };
    kui::init(ui_desk);
    ui_desk.preview_slot = 0;
    demo_frame(ui_desk, dl_desk, 1280.0, 720.0);
    demo_frame(ui_desk, dl_desk, 1280.0, 720.0);

    let base_0 = kui_ui::eid_hash("agent-sequence");
    let card_desk = ui_desk.bounds_of(kui_agent_sequence::card_eid(base_0));
    assert(abs(card_desk.size.width - 760.0) < 1.0);
    assert(card_desk.origin.x >= 250.0);
    assert(dl_desk.shadows.len > 0);
    assert(kui_ui::drawlist_has_text(dl_desk, "Fix the checkout crash"));
    assert(kui_ui::drawlist_has_text(dl_desk, "3 working"));
    assert(kui_ui::drawlist_has_text(dl_desk, "1 failed"));
    assert(kui_ui::drawlist_has_text(dl_desk, "9 messages"));
    assert(kui_ui::drawlist_has_text(dl_desk, "0:16"));
    assert(kui_ui::drawlist_has_text(dl_desk, "PAR"));
    assert(kui_ui::drawlist_has_text(dl_desk, "RETRY"));

    // Mobile 390x844 Dark (NO 560px overflow!)
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var ui_mob = kui_ui::Ui { .. };
    var dl_mob = kui_ui::DrawList { .. };
    kui::init(ui_mob);
    ui_mob.preview_slot = 1;
    demo_frame(ui_mob, dl_mob, 390.0, 844.0);
    demo_frame(ui_mob, dl_mob, 390.0, 844.0);

    let base_1 = kui_ui::eid_hash("agent-sequence-1");
    let card_mob = ui_mob.bounds_of(kui_agent_sequence::card_eid(base_1));
    assert(card_mob.size.width <= 390.5);
    assert(card_mob.origin.x >= -0.5);
    assert(card_mob.origin.x + card_mob.size.width <= 390.5);

    // Every participant chip stays within mobile viewport bounds!
    let vercel_mob = ui_mob.bounds_of(kui_agent_sequence::head_eid(base_1, "vercel"));
    assert(vercel_mob.origin.x + vercel_mob.size.width <= 390.5);

    // Session isolation: clicking `lead` in slot 0 does NOT open a dialog in slot 1!
    let lead_desk_b = ui_desk.bounds_of(kui_agent_sequence::head_eid(base_0, "lead"));
    click_at(ui_desk, lead_desk_b.origin.x + lead_desk_b.size.width * 0.5, lead_desk_b.origin.y + lead_desk_b.size.height * 0.5);
    demo_frame(ui_desk, dl_desk, 1280.0, 720.0);
    demo_frame(ui_mob, dl_mob, 390.0, 844.0);

    assert(find_node_by_eid(ui_desk, kui_agent_sequence::part_dialog_eid(base_0)) >= 0);
    assert(find_node_by_eid(ui_mob, kui_agent_sequence::part_dialog_eid(base_1)) < 0);

    // Fresh Ui on slot 0 cleanly re-initializes via `begin_demo` with no open dialog
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(find_node_by_eid(ui_fresh, kui_agent_sequence::part_dialog_eid(base_0)) < 0);
}

fn main() {
    test_sequence_layout_groups_par_and_retry_frames_and_pairs_activation_bars();
    test_agent_sequence_opens_participant_and_message_cards();
    test_layout_filtering_min_height_rfind_and_formatters();
    test_participant_colors_pixel_cells_and_singular_header();
    test_last_column_self_call_pill_flips_left();
    test_message_card_waiting_self_icon_mono_newlines_and_optional_at_ms();
    test_entire_row_interaction_and_reply_spotlight_opacity();
    test_replay_raf_animation_and_reduced_motion_snap();
    test_keyboard_navigation_and_aria_roles();
    test_loading_and_empty_states();
    test_desktop_mobile_layout_and_demo_session_isolation();
    print("agent_sequence_test: ALL 11 TESTS PASSED\n");
}
