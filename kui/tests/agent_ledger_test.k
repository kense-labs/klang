// Comprehensive parity tests for KUI `agent-ledger` (AgentLedger):
//   - Direct port of Rust `undo_blast_separates_reversible_dependents_from_irreversible_ones`
//   - Regression tests: `compute_undo_blast` skipping already-undone intermediates, irreversible
//     intermediates propagating to downstream dependents, cycle safety, and multi-path diamonds
//   - Newest-first sorting by `(age_secs, idx)` including stable tie-breaking & rendered Y-order
//   - Full public API & builders (`LedgerEntry`, `AgentLedger`, `AgentLedgerEvent`, `undo_entry`, `redo_entry`, `is_undone`)
//   - Same-frame Undo/Redo clicks (zero 1-frame stale row lag), animated strikethrough spring,
//     `before` strikethrough bar, inset row dividers, and floating `pro_timed_toast` RAF auto-dismiss
//   - Hover & focus-triggered blast preview, `point_at`, ARIA (`Group`/`ListBox`/`ListBoxOption`/blast `aria_label`),
//     and keyboard activation (`Return` / `Space` / `Escape`)
//   - Compact `< 480px` mobile `390x844` layout (no 500px overflow, icon-only collapse, hidden `time_str`, wrapped stats)
//   - Loading skeleton (4 shimmer rows + RAF gating), Empty state (EN/ZH), Reduced motion, Desktop 1280 layout,
//     and `demo()` session isolation (`previews[16]` + `begin_demo`).

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_ledger;

fn ledger_frame(
    al: kui_agent_ledger::AgentLedger&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 720.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = al.render(ui);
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
    let el = kui_agent_ledger::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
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

// 1. Direct port of Rust `undo_blast_separates_reversible_dependents_from_irreversible_ones`
fn test_undo_blast_separates_reversible_dependents_from_irreversible_ones() {
    let dep_price: (const u8[:])[1] = ["price"];
    let dep_deals: (const u8[:])[1] = ["deals"];

    var items: kui_agent_ledger::LedgerEntry[..48] = [];
    items.push(kui_agent_ledger::new("price", "Changed price", "Stripe"));
    items.push(kui_agent_ledger::new("deals", "Updated deals", "HubSpot").with_depends_on(dep_price));
    items.push(kui_agent_ledger::new("quotes", "Synced quotes", "HubSpot").with_depends_on(dep_deals));
    items.push(
        kui_agent_ledger::new("email", "Sent email", "Gmail")
            .with_reversible(false)
            .with_depends_on(dep_price),
    );

    let empty_undone: kui_agent_ledger::LedgerId[..48] = [];
    let blast = kui_agent_ledger::compute_undo_blast(items, empty_undone, "price");
    assert(blast.also_undone.len == 2);
    assert(kui_agent_ledger::id_list_contains(blast.also_undone, "deals"));
    assert(kui_agent_ledger::id_list_contains(blast.also_undone, "quotes"));
    assert(blast.kept_irreversible.len == 1);
    assert(blast.kept_irreversible[0].buf == "email");

    var after_undo: kui_agent_ledger::LedgerId[..48] = [];
    after_undo.push(kui_agent_ledger::ledger_id("price"));
    after_undo.push(kui_agent_ledger::ledger_id("deals"));
    after_undo.push(kui_agent_ledger::ledger_id("quotes"));

    // Redoing `quotes` must also bring back its undone prerequisites `deals` and `price`.
    let redo = kui_agent_ledger::compute_redo_chain(items, after_undo, "quotes");
    assert(redo.len == 3);
    assert(kui_agent_ledger::id_list_contains(redo, "quotes"));
    assert(kui_agent_ledger::id_list_contains(redo, "deals"));
    assert(kui_agent_ledger::id_list_contains(redo, "price"));
}

// 2. Critical regression test: blast radius skips already-undone intermediates (matches Rust agent_ledger.rs:174)
//    AND still inspects downstream nodes built atop irreversible intermediates (agent_ledger.rs:182).
fn test_blast_skips_undone_intermediates_and_handles_irreversible_chains() {
    let dep_a: (const u8[:])[1] = ["a"];
    let dep_b: (const u8[:])[1] = ["b"];
    let dep_irrev: (const u8[:])[1] = ["irrev"];
    let dep_bd: (const u8[:])[2] = ["b", "d"];

    // Linear chain a -> b -> c where b is ALREADY undone: undoing a must NOT reach c through undone b.
    var chain: kui_agent_ledger::LedgerEntry[..48] = [];
    chain.push(kui_agent_ledger::new("a", "Step A", "Stripe"));
    chain.push(kui_agent_ledger::new("b", "Step B", "HubSpot").with_depends_on(dep_a));
    chain.push(kui_agent_ledger::new("c", "Step C", "GitHub").with_depends_on(dep_b));

    var undone_b: kui_agent_ledger::LedgerId[..48] = [];
    undone_b.push(kui_agent_ledger::ledger_id("b"));

    let blast_blocked = kui_agent_ledger::compute_undo_blast(chain, undone_b, "a");
    assert(blast_blocked.also_undone.len == 0);
    assert(blast_blocked.kept_irreversible.len == 0);

    // Diamond: a -> b (undone) -> c, AND a -> d (active) -> c => c IS reached via active d, b is skipped.
    var diamond: kui_agent_ledger::LedgerEntry[..48] = [];
    diamond.push(kui_agent_ledger::new("a", "Root", "Stripe"));
    diamond.push(kui_agent_ledger::new("b", "Undone branch", "HubSpot").with_depends_on(dep_a));
    diamond.push(kui_agent_ledger::new("d", "Active branch", "Vercel").with_depends_on(dep_a));
    diamond.push(kui_agent_ledger::new("c", "Join", "GitHub").with_depends_on(dep_bd));

    let blast_diamond = kui_agent_ledger::compute_undo_blast(diamond, undone_b, "a");
    assert(blast_diamond.also_undone.len == 2);
    assert(kui_agent_ledger::id_list_contains(blast_diamond.also_undone, "d"));
    assert(kui_agent_ledger::id_list_contains(blast_diamond.also_undone, "c"));
    assert(!kui_agent_ledger::id_list_contains(blast_diamond.also_undone, "b"));

    // Irreversible intermediate: a -> irrev(irreversible, active) -> after_irrev(reversible, active)
    var irrev_chain: kui_agent_ledger::LedgerEntry[..48] = [];
    irrev_chain.push(kui_agent_ledger::new("a", "Root", "Stripe"));
    irrev_chain.push(
        kui_agent_ledger::new("irrev", "Sent webhook", "Gmail")
            .with_reversible(false)
            .with_depends_on(dep_a),
    );
    irrev_chain.push(kui_agent_ledger::new("after", "Logged receipt", "Notion").with_depends_on(dep_irrev));

    let no_undone: kui_agent_ledger::LedgerId[..48] = [];
    let blast_irrev = kui_agent_ledger::compute_undo_blast(irrev_chain, no_undone, "a");
    assert(blast_irrev.kept_irreversible.len == 1);
    assert(blast_irrev.kept_irreversible[0].buf == "irrev");
    assert(blast_irrev.also_undone.len == 1);
    assert(blast_irrev.also_undone[0].buf == "after");

    // Cycle safety: x <-> y terminates cleanly.
    let dep_x: (const u8[:])[1] = ["x"];
    let dep_y: (const u8[:])[1] = ["y"];
    var cyc: kui_agent_ledger::LedgerEntry[..48] = [];
    cyc.push(kui_agent_ledger::new("x", "X", "Stripe").with_depends_on(dep_y));
    cyc.push(kui_agent_ledger::new("y", "Y", "Stripe").with_depends_on(dep_x));
    let blast_cyc = kui_agent_ledger::compute_undo_blast(cyc, no_undone, "x");
    assert(blast_cyc.also_undone.len == 1 && blast_cyc.also_undone[0].buf == "y");
}

// 3. Newest-first sorting by `(age_secs, idx)` and rendered vertical order
fn test_newest_first_sorting_and_tie_break() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);

    var custom: kui_agent_ledger::LedgerEntry[..48] = [];
    custom.push(kui_agent_ledger::new("oldest", "Merged PR", "GitHub").with_age_secs(300));
    custom.push(kui_agent_ledger::new("tie_a", "First tie", "Stripe").with_age_secs(60));
    custom.push(kui_agent_ledger::new("newest", "Sent mail", "Gmail").with_age_secs(2).with_icon("gmail"));
    custom.push(kui_agent_ledger::new("tie_b", "Second tie", "Vercel").with_age_secs(60));

    let order = kui_agent_ledger::sort_entry_indices(custom);
    assert(order.len == 4);
    assert(order[0] == 2); // newest (age 2)
    assert(order[1] == 1); // tie_a (age 60, idx 1)
    assert(order[2] == 3); // tie_b (age 60, idx 3)
    assert(order[3] == 0); // oldest (age 300)

    var al = kui_agent_ledger::new("sort-ledger")
        .with_title("Custom Audit")
        .with_agent("Deploy bot")
        .with_entries(custom);
    ledger_frame(al, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("sort-ledger");
    let b_newest = ui.bounds_of(kui_agent_ledger::row_eid(base, "newest"));
    let b_tie_a = ui.bounds_of(kui_agent_ledger::row_eid(base, "tie_a"));
    let b_tie_b = ui.bounds_of(kui_agent_ledger::row_eid(base, "tie_b"));
    let b_oldest = ui.bounds_of(kui_agent_ledger::row_eid(base, "oldest"));
    assert(b_newest.origin.y < b_tie_a.origin.y);
    assert(b_tie_a.origin.y < b_tie_b.origin.y);
    assert(b_tie_b.origin.y < b_oldest.origin.y);
    assert(kui_ui::drawlist_has_text(dl, "Custom Audit"));
    assert(kui_ui::drawlist_has_text(dl, "Deploy bot"));
}

// 4. Same-frame Undo/Redo clicks, animated strikethrough spring, before strikethrough, inset divider, & timed toast RAF
fn test_same_frame_undo_redo_animated_strikethrough_and_toast_raf() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var al = kui_agent_ledger::new("interact-ledger");
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    // Settle initial measurement frame
    kui_ui::advance_test_clock(0.05);
    ledger_frame(al, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("interact-ledger");
    assert(!al.is_undone("price"));
    assert(!al.is_undone("deals"));
    assert(al.undone_count() == 0);
    assert(kui_ui::drawlist_has_text(dl, "5"));
    assert(kui_ui::drawlist_has_text(dl, "changes"));
    assert(!kui_ui::drawlist_has_text(dl, "undone"));

    // Verify `before` strikethrough bar exists on diff rows, and inset hairline divider is at left=50 on rows 1..4 (none on row 0).
    assert(find_node_by_eid(ui, kui_agent_ledger::before_strike_eid(base, "price")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::before_strike_eid(base, "deals")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::divider_eid(base, "email")) < 0);
    let div_deals_b = ui.bounds_of(kui_agent_ledger::divider_eid(base, "deals"));
    let row_deals_b = ui.bounds_of(kui_agent_ledger::row_eid(base, "deals"));
    assert(abs((div_deals_b.origin.x - row_deals_b.origin.x) - 50.0) < 1.0);
    assert(row_deals_b.size.height >= 55.5);

    // Click Undo on `price` -> SAME-FRAME updates for `price`, `deals`, top bar undone count, and toast!
    let price_undo_b = ui.bounds_of(kui_agent_ledger::undo_btn_eid(base, "price"));
    assert(price_undo_b.size.width > 20.0 && price_undo_b.size.height >= 23.0);
    click_at(ui, price_undo_b.origin.x + price_undo_b.size.width * 0.5, price_undo_b.origin.y + price_undo_b.size.height * 0.5);
    ledger_frame(al, ui, dl, 1280.0, 720.0);

    // Zero 1-frame stale row state: both `price` and `deals` are undone immediately on the click frame!
    assert(al.is_undone("price"));
    assert(al.is_undone("deals"));
    assert(!al.is_undone("email"));
    assert(al.undone_count() == 2);
    assert(find_node_by_eid(ui, kui_agent_ledger::redo_btn_eid(base, "price")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::redo_btn_eid(base, "deals")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::undo_btn_eid(base, "price")) < 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::undo_btn_eid(base, "deals")) < 0);
    assert(ui.needs_redraw); // active springs + toast RAF!

    // Check emitted Undo event payload
    let evs = al.events();
    var saw_undo = false;
    var ei: i64 = 0;
    while ei < evs.len {
        let ok = match evs[ei] {
            Undo u => u.ids.len == 2
                && kui_agent_ledger::id_list_contains(u.ids, "price")
                && kui_agent_ledger::id_list_contains(u.ids, "deals"),
            _ => false,
        };
        if ok { saw_undo = true; }
        ei += 1;
    }
    assert(saw_undo);

    // Mid-spring (0.10s): animated strikethrough bar is partially grown across `what_line` and floating toast faded in
    kui_ui::advance_test_clock(0.10);
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Rolled back mutation chain (2)"));
    let what_b = ui.bounds_of(kui_agent_ledger::what_line_eid(base, "price"));
    let strike_mid_b = ui.bounds_of(kui_agent_ledger::strike_bar_eid(base, "price"));
    assert(what_b.size.width > 40.0);
    assert(strike_mid_b.size.width > 1.0 && strike_mid_b.size.width < what_b.size.width - 1.0);
    assert(kui_ui::drawlist_has_text(dl, "undone"));

    // Settled spring (0.45s): animated strikethrough bar reaches full width of `what_line`
    kui_ui::advance_test_clock(0.45);
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    let strike_full_b = ui.bounds_of(kui_agent_ledger::strike_bar_eid(base, "price"));
    assert(abs(strike_full_b.size.width - what_b.size.width) < 1.5);

    // Advance past 2.60s toast window -> toast auto-dismisses & idle RAF stops!
    kui_ui::advance_test_clock(2.50);
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.20);
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(!al.has_toast);
    assert(!kui_ui::drawlist_has_text(dl, "Rolled back mutation chain (2)"));
    assert(!ui.needs_redraw);

    // Click Redo on `deals` -> reapplies BOTH `deals` and prerequisite `price` on the same frame!
    al.clear_events();
    let deals_redo_b = ui.bounds_of(kui_agent_ledger::redo_btn_eid(base, "deals"));
    click_at(ui, deals_redo_b.origin.x + deals_redo_b.size.width * 0.5, deals_redo_b.origin.y + deals_redo_b.size.height * 0.5);
    ledger_frame(al, ui, dl, 1280.0, 720.0);

    assert(!al.is_undone("deals"));
    assert(!al.is_undone("price"));
    assert(al.undone_count() == 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::undo_btn_eid(base, "deals")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::undo_btn_eid(base, "price")) >= 0);
    kui_ui::advance_test_clock(0.08);
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "Reapplied mutation"));

    let redo_evs = al.events();
    var saw_redo = false;
    var ri: i64 = 0;
    while ri < redo_evs.len {
        let ok = match redo_evs[ri] {
            Redo r => r.ids.len == 2
                && kui_agent_ledger::id_list_contains(r.ids, "deals")
                && kui_agent_ledger::id_list_contains(r.ids, "price"),
            _ => false,
        };
        if ok { saw_redo = true; }
        ri += 1;
    }
    assert(saw_redo);
}

// 5. Hover & Focus-triggered blast preview, `point_at`, ARIA roles/labels, and keyboard activation (`Return`/`Space`)
fn test_hover_focus_blast_preview_aria_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var al = kui_agent_ledger::new("kb-ledger");
    ledger_frame(al, ui, dl, 1280.0, 720.0);

    let base = kui_ui::eid_hash("kb-ledger");

    // Check ARIA roles, focusable tab_index, focus rings, and blast-count aria_label
    let root_idx = find_node_by_eid(ui, base);
    let list_idx = find_node_by_eid(ui, kui_agent_ledger::list_eid(base));
    let row_pr_idx = find_node_by_eid(ui, kui_agent_ledger::row_eid(base, "pr"));
    let undo_pr_idx = find_node_by_eid(ui, kui_agent_ledger::undo_btn_eid(base, "pr"));
    assert(root_idx >= 0 && ui.nodes[root_idx].style.role == kgpui::Role.Group);
    assert(node_aria(ui, root_idx) == "Ledger");
    assert(list_idx >= 0 && ui.nodes[list_idx].style.role == kgpui::Role.ListBox);
    assert(row_pr_idx >= 0 && ui.nodes[row_pr_idx].style.role == kgpui::Role.ListBoxOption);
    assert(undo_pr_idx >= 0 && ui.nodes[undo_pr_idx].style.role == kgpui::Role.Button);
    assert(ui.nodes[undo_pr_idx].style.tab_index == 0);
    assert(ui.nodes[undo_pr_idx].style.has_focus_ring);
    assert(node_aria(ui, undo_pr_idx) == "Undo: Merged PR #482 Pricing page v2 – and 1 dependent changes");

    // Hover `price` Undo button -> live blast preview highlights `deals` (`Also undone`) and `email` (`Can't undo`)
    let price_undo_b = ui.bounds_of(kui_agent_ledger::undo_btn_eid(base, "price"));
    ui.push_event_key(
        kui_ui::UiEvent {
            kind: kui_ui::UiEventKind.MouseMove,
            x: price_undo_b.origin.x + price_undo_b.size.width * 0.5,
            y: price_undo_b.origin.y + price_undo_b.size.height * 0.5,
            ..
        },
        "",
    );
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_ledger::also_badge_eid(base, "deals")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::kept_badge_eid(base, "email")) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "Also undone"));
    assert(kui_ui::drawlist_has_text(dl, "Can't undo"));

    // Verify PreviewChanged(Some("price")) event
    let h_evs = al.events();
    assert(h_evs.len == 1);
    let saw_prev_price = match h_evs[0] {
        PreviewChanged pc => pc.has_id && pc.id == "price",
        _ => false,
    };
    assert(saw_prev_price);

    // Move mouse away -> PreviewChanged(None) and badges disappear
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 4.0, y: 4.0, .. }, "");
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_ledger::also_badge_eid(base, "deals")) < 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::kept_badge_eid(base, "email")) < 0);

    // Focus-triggered blast preview on `pr` Undo button via keyboard focus!
    al.clear_events();
    let pr_undo_eid = kui_agent_ledger::undo_btn_eid(base, "pr");
    ui.set_focus(pr_undo_eid, true);
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(find_node_by_eid(ui, kui_agent_ledger::also_badge_eid(base, "deploy")) >= 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::kept_badge_eid(base, "email")) >= 0);

    // Activate focused `pr` Undo button with `Return` -> undoes `pr` + `deploy` and moves focus to `pr` Redo
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Return");
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(al.is_undone("pr"));
    assert(al.is_undone("deploy"));
    assert(!al.is_undone("email"));
    assert(ui.is_focused(kui_agent_ledger::redo_btn_eid(base, "pr")));

    // Activate focused `pr` Redo button with `Space` -> reapplies `pr`!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.KeyDown, .. }, "Space");
    ledger_frame(al, ui, dl, 1280.0, 720.0);
    assert(!al.is_undone("pr"));

    // Programmatic `with_point_at("price")` + `with_undone(["deals"])`: only `email` is in blast (`deals` already undone).
    let pre_undone: (const u8[:])[1] = ["deals"];
    var guided = kui_agent_ledger::new("guided-ledger")
        .with_undone(pre_undone)
        .with_point_at("price");
    ledger_frame(guided, ui, dl, 1280.0, 720.0);
    let gbase = kui_ui::eid_hash("guided-ledger");
    assert(find_node_by_eid(ui, kui_agent_ledger::also_badge_eid(gbase, "deals")) < 0);
    assert(find_node_by_eid(ui, kui_agent_ledger::kept_badge_eid(gbase, "email")) >= 0);
}

// 6. Compact `< 480px` mobile `390x844` layout: no 500px overflow, icon-only collapse, hidden `time_str`, compact divider
fn test_compact_mobile_390_collapse() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var al = kui_agent_ledger::new("mob-ledger");
    ledger_frame(al, ui, dl, 390.0, 844.0);
    ledger_frame(al, ui, dl, 390.0, 844.0);

    let base = kui_ui::eid_hash("mob-ledger");
    let root_b = ui.bounds_of(base);
    let list_b = ui.bounds_of(kui_agent_ledger::list_eid(base));
    assert(root_b.size.width > 300.0 && root_b.size.width <= 390.0);
    assert(list_b.size.width <= 390.0);

    // Compact mode hides `time_str` and collapses Undo / Irreversible buttons to icon-only `px(6.0)`.
    assert(!kui_ui::drawlist_has_text(dl, "just now · Gmail"));
    assert(!kui_ui::drawlist_has_text(dl, "1m ago · Stripe"));
    assert(!kui_ui::drawlist_has_text(dl, "Undo"));
    assert(!kui_ui::drawlist_has_text(dl, "Irreversible"));

    let undo_b = ui.bounds_of(kui_agent_ledger::undo_btn_eid(base, "price"));
    let irrev_b = ui.bounds_of(kui_agent_ledger::irrev_badge_eid(base, "email"));
    assert(undo_b.size.width > 18.0 && undo_b.size.width <= 32.0);
    assert(irrev_b.size.width > 18.0 && irrev_b.size.width <= 32.0);

    // Inset divider uses compact left=46.0
    let div_b = ui.bounds_of(kui_agent_ledger::divider_eid(base, "deals"));
    let row_b = ui.bounds_of(kui_agent_ledger::row_eid(base, "deals"));
    assert(abs((div_b.origin.x - row_b.origin.x) - 46.0) < 1.0);

    // Clicking icon-only Undo button works on mobile and collapses Redo button to icon-only too!
    click_at(ui, undo_b.origin.x + undo_b.size.width * 0.5, undo_b.origin.y + undo_b.size.height * 0.5);
    ledger_frame(al, ui, dl, 390.0, 844.0);
    assert(al.is_undone("price"));
    assert(al.is_undone("deals"));
    assert(!kui_ui::drawlist_has_text(dl, "Redo"));
    let redo_b = ui.bounds_of(kui_agent_ledger::redo_btn_eid(base, "price"));
    assert(redo_b.size.width > 18.0 && redo_b.size.width <= 32.0);
}

// 7. Loading skeleton (4 shimmer rows), Empty state (EN + ZH), and Reduced motion
fn test_loading_empty_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    // Loading state: renders 4 shimmer rows & requests RAF when motion enabled
    var loading_al = kui_agent_ledger::new("load-ledger").with_loading(true);
    ledger_frame(loading_al, ui, dl, 1280.0, 720.0);
    let lbase = kui_ui::eid_hash("load-ledger");
    let lcard_b = ui.bounds_of(kui_agent_ledger::loading_card_eid(lbase));
    assert(lcard_b.size.height >= 4.0 * 54.0);
    assert(ui.needs_redraw);

    // Reduced motion halts loading shimmer RAF
    ui.reduced_motion = true;
    ledger_frame(loading_al, ui, dl, 1280.0, 720.0);
    assert(!ui.needs_redraw);

    // Empty state in EN & ZH
    ui.reduced_motion = false;
    var empty_al = kui_agent_ledger::new("empty-ledger").with_empty(true);
    ledger_frame(empty_al, ui, dl, 1280.0, 720.0);
    let ebase = kui_ui::eid_hash("empty-ledger");
    assert(find_node_by_eid(ui, kui_agent_ledger::empty_card_eid(ebase)) >= 0);
    assert(kui_ui::drawlist_has_text(dl, "No system changes yet"));

    ui.chinese = true;
    ledger_frame(empty_al, ui, dl, 1280.0, 720.0);
    assert(kui_ui::drawlist_has_text(dl, "尚无外部系统变更"));
    assert(kui_ui::drawlist_has_text(dl, "系统变更账本"));
    ui.chinese = false;

    // Reduced motion snaps animated strikethrough immediately on the undo frame
    ui.reduced_motion = true;
    var rm_al = kui_agent_ledger::new("rm-ledger");
    ledger_frame(rm_al, ui, dl, 1280.0, 720.0);
    let rm_base = kui_ui::eid_hash("rm-ledger");
    assert(rm_al.undo_entry("pr"));
    ledger_frame(rm_al, ui, dl, 1280.0, 720.0);
    let rm_what_b = ui.bounds_of(kui_agent_ledger::what_line_eid(rm_base, "pr"));
    let rm_strike_b = ui.bounds_of(kui_agent_ledger::strike_bar_eid(rm_base, "pr"));
    assert(rm_what_b.size.width > 40.0);
    assert(abs(rm_strike_b.size.width - rm_what_b.size.width) < 1.5);
}

// 8. Desktop 1280x720 dark layout & `demo()` session isolation across `preview_slot`
fn test_desktop_layout_and_demo_session_isolation() {
    kui::reset_theme();
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui_ui::set_test_clock(true, 50.0);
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
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);

    let base_a = kui_ui::eid_hash("agent-ledger");
    let root_a_b = ui_a.bounds_of(base_a);
    assert(abs(root_a_b.size.width - 680.0) < 1.0);
    assert(abs(root_a_b.origin.x - 300.0) < 1.0);
    assert(kui_ui::drawlist_has_text(dl_a, "Ledger"));
    assert(kui_ui::drawlist_has_text(dl_a, "Launch agent"));
    assert(kui_ui::drawlist_has_text(dl_a, "Sent launch email"));
    assert(kui_ui::drawlist_has_text(dl_a, "Updated 212 deals"));
    assert(kui_ui::drawlist_has_text(dl_a, "Changed price"));
    assert(kui_ui::drawlist_has_text(dl_a, "Deployed"));
    assert(kui_ui::drawlist_has_text(dl_a, "Merged PR #482"));
    assert(dl_a.shadows.len > 0);
    assert(!ui_a.needs_redraw); // zero idle RAF!

    // Undo `price` in session A (`preview_slot = 0`) -> session B (`preview_slot = 1`) must remain untouched!
    let undo_a_b = ui_a.bounds_of(kui_agent_ledger::undo_btn_eid(base_a, "price"));
    click_at(ui_a, undo_a_b.origin.x + undo_a_b.size.width * 0.5, undo_a_b.origin.y + undo_a_b.size.height * 0.5);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    kui_ui::advance_test_clock(0.25);
    demo_frame(ui_a, dl_a, 1280.0, 720.0);
    demo_frame(ui_b, dl_b, 1280.0, 720.0);

    assert(kui_ui::drawlist_has_text(dl_a, "undone"));
    assert(!kui_ui::drawlist_has_text(dl_b, "undone"));

    // Fresh Ui on slot 0 cleanly re-initializes via `begin_demo` (0 undone).
    var ui_fresh = kui_ui::Ui { .. };
    var dl_fresh = kui_ui::DrawList { .. };
    kui::init(ui_fresh);
    ui_fresh.preview_slot = 0;
    demo_frame(ui_fresh, dl_fresh, 1280.0, 720.0);
    assert(!kui_ui::drawlist_has_text(dl_fresh, "undone"));
}

fn main() {
    test_undo_blast_separates_reversible_dependents_from_irreversible_ones();
    test_blast_skips_undone_intermediates_and_handles_irreversible_chains();
    test_newest_first_sorting_and_tie_break();
    test_same_frame_undo_redo_animated_strikethrough_and_toast_raf();
    test_hover_focus_blast_preview_aria_and_keyboard();
    test_compact_mobile_390_collapse();
    test_loading_empty_and_reduced_motion();
    test_desktop_layout_and_demo_session_isolation();
    print("agent_ledger_test: ALL 8 TESTS PASSED\n");
}
