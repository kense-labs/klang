import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.crm;

fn crm_frame(s: kui_crm::CrmScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_crm::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn dbl_click_eid(ui: kui_ui::Ui&, id: u64) -> bool {
    let b = ui.bounds_of(id);
    if b.size.width <= 0.0 && b.size.height <= 0.0 { return false; }
    let c = kui_ui::center(b);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: c.x, y: c.y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: c.x, y: c.y, button: 1, clicks: 2, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: c.x, y: c.y, button: 1, clicks: 2, .. }, "");
    true
}

fn cell_eid_for(base: u64, cid: const u8[:], col: i64) -> u64 {
    kui_ui::eid_index(kui_ui::eid_child(kui_crm::key(base, "cell"), cid), col)
}

// 1. Direct 1:1 port of Rust test `stage_filtering_search_and_pipeline_metrics` (crm.rs:4255-4284)
fn test_stage_filtering_search_and_pipeline_metrics() {
    let companies = kui_crm::default_companies();
    assert(companies.len == 10);

    let summary = kui_crm::pipeline_summary(companies);
    assert(summary.total_pipeline == 426100);
    assert(summary.closed_won == 86000);
    assert(summary.active_count == 8);
    // Weighted: 48000*80% + 12500*60% + 86000*100% + 124000*35% + 9800*15% + 62000*60% + 37500*35% + 21000*15% + 6400*0% + 18900*80%
    // = 38400 + 7500 + 86000 + 43400 + 1470 + 37200 + 13125 + 3150 + 0 + 15120 = 245365
    assert(summary.weighted_forecast == 245365);

    let negotiation = kui_crm::filter_and_sort_companies(
        companies,
        kui_crm::stage_filter(kui_crm::CrmStage.Negotiation),
        "",
        false,
        0,
        kui_crm::SortDir.Asc,
    );
    assert(negotiation.len == 2);
    assert(companies[negotiation[0]].name == "Notion");
    assert(companies[negotiation[1]].name == "Webflow");

    let by_owner = kui_crm::filter_and_sort_companies(
        companies,
        kui_crm::CrmStageFilter.All,
        "mara",
        true,
        4,
        kui_crm::SortDir.Desc,
    );
    assert(by_owner.len == 3);
    assert(companies[by_owner[0]].name == "Figma");
    assert(companies[by_owner[1]].name == "Notion");
    assert(companies[by_owner[2]].name == "Airtable");

    // Stage search matching (crm.rs:621)
    let by_stage_text = kui_crm::filter_and_sort_companies(
        companies,
        kui_crm::CrmStageFilter.All,
        "proposal",
        false,
        0,
        kui_crm::SortDir.Asc,
    );
    assert(by_stage_text.len == 2);
    assert(companies[by_stage_text[0]].name == "Linear");
    assert(companies[by_stage_text[1]].name == "Vercel");
}

// 2. Direct 1:1 port of Rust test `currency_parsing_and_stage_probabilities` (crm.rs:4287-4294)
fn test_currency_parsing_and_stage_probabilities() {
    let v1, ok1 = kui_crm::parse_currency_u64("$124,500");
    assert(ok1 && v1 == 124500);
    let _, ok2 = kui_crm::parse_currency_u64("   ");
    assert(!ok2);
    assert(kui_crm::format_thousands(124500) == "124,500");
    assert(kui_crm::format_thousands(9800) == "9,800");
    assert(kui_crm::format_thousands(1250000) == "1,250,000");

    let st_won, ok_won = kui_crm::stage_parse("Closed Won");
    assert(ok_won && st_won == kui_crm::CrmStage.Won);
    let st_lead, ok_lead = kui_crm::stage_parse("  Lead ");
    assert(ok_lead && st_lead == kui_crm::CrmStage.New);
    let st_lost, ok_lost = kui_crm::stage_parse("closed lost");
    assert(ok_lost && st_lost == kui_crm::CrmStage.Lost);
    let _, ok_bad = kui_crm::stage_parse("unknown");
    assert(!ok_bad);

    assert(kui_crm::probability(kui_crm::CrmStage.New) == 15);
    assert(kui_crm::probability(kui_crm::CrmStage.Qualified) == 35);
    assert(kui_crm::probability(kui_crm::CrmStage.Proposal) == 60);
    assert(kui_crm::probability(kui_crm::CrmStage.Negotiation) == 80);
    assert(kui_crm::probability(kui_crm::CrmStage.Won) == 100);
    assert(kui_crm::probability(kui_crm::CrmStage.Lost) == 0);
}

// 3. Builders, accessors, standalone framing, workspace/user overrides
fn test_builders_accessors_and_standalone() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    let custom_notes: kui_crm::CrmActivityNote[1] = [
        kui_crm::note_new("Sam Lee", "Initial discovery complete.", "Today"),
    ];
    let custom_list: kui_crm::CrmCompany[1] = [
        kui_crm::company_new("acme-1", "Acme Labs", "Security", "acme.io", "Mara Klein", 55000, kui_crm::CrmStage.Qualified)
            .with_contact("Jane Doe", "jane@acme.io", "CISO")
            .with_last_contact("1h ago")
            .with_next_step("SOC2 review")
            .with_renewal_date("Dec 31")
            .with_notes(custom_notes),
    ];

    var s = kui_crm::new("crm-custom")
        .with_standalone(true)
        .with_workspace("Northwind")
        .with_user("Sam Lee", "sam@northwind.io")
        .with_view(kui_crm::CrmView.Deals)
        .with_display_mode(kui_crm::CrmDisplayMode.Board)
        .with_companies(custom_list)
        .with_loading(false)
        .with_empty(false);

    assert(s.standalone);
    assert(s.workspace == "Northwind");
    assert(s.user_name == "Sam Lee" && s.user_email == "sam@northwind.io");
    assert(s.active_view() == kui_crm::CrmView.Deals);
    assert(s.display_mode() == kui_crm::CrmDisplayMode.Board);
    assert(!s.is_loading() && !s.is_empty());
    assert(s.companies().len == 1);
    assert(s.companies()[0].contact == "Jane Doe" && s.companies()[0].notes.len == 1);

    crm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Acme Labs"));
    assert(kui_ui::drawlist_has_text(dl, "$55,000"));
    // Standalone omits AppShell sidebar chrome ("Pipelines")
    assert(!kui_ui::drawlist_has_text(dl, "Pipelines"));

    // Non-standalone renders full AppShell with Pipelines group, side_cards & custom user
    var s2 = kui_crm::new("crm-shell-test")
        .with_workspace("Northwind")
        .with_user("Sam Lee", "sam@northwind.io");
    crm_frame(s2, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Pipelines"));
    assert(kui_ui::drawlist_has_text(dl, "Sam Lee"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    // Companies default view has NO fake "Live" badge in top bar!
    assert(!kui_ui::drawlist_has_text(dl, "Live"));

    kui_ui::set_test_clock(false);
}

// 4. Inline spreadsheet cell editing across Companies, Contacts & Renewals views
fn test_inline_cell_editing_across_views() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm");
    let base = kui_ui::eid_hash("crm");
    crm_frame(s, ui, dl);

    // Double-click Notion's Value cell (col 4) -> opens inline cell_ed
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 4)));
    crm_frame(s, ui, dl);
    assert(s.has_editing_cell && s.editing_row == 0 && s.editing_col == 4);
    assert(ui.is_focused(s.cell_ed.id));
    assert(s.cell_ed.value == "48,000");

    // Select all, type "$92,500", press Return -> commits value 92500 & emits CellEdited
    kui_ui::press_key(ui, "a", false, true, false);
    kui_ui::type_text(ui, "$92,500");
    kui_ui::press_key(ui, "Return");
    crm_frame(s, ui, dl);
    assert(!s.has_editing_cell);
    assert(s.companies[0].value == 92500);
    assert(s.events.len == 1 && s.events[0].kind == kui_crm::CrmEventKind.CellEdited);
    assert(s.events[0].company_id == "notion" && s.events[0].column == "value");

    // Double-click Notion's Domain cell (col 2), type change, then Escape -> cancels edit!
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 2)));
    crm_frame(s, ui, dl);
    assert(s.has_editing_cell && s.editing_col == 2);
    kui_ui::press_key(ui, "a", false, true, false);
    kui_ui::type_text(ui, "broken.invalid");
    kui_ui::press_key(ui, "Escape");
    crm_frame(s, ui, dl);
    assert(!s.has_editing_cell);
    assert(s.companies[0].domain == "notion.so");

    // Switch to Contacts tab -> edit Elena Rostova's email (col 2) via double-click + Return
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "tab"), "contacts")));
    crm_frame(s, ui, dl);
    assert(s.active_view == kui_crm::CrmView.Contacts);
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 2)));
    crm_frame(s, ui, dl);
    assert(s.has_editing_cell && s.cell_ed.value == "elena@notion.so");
    kui_ui::press_key(ui, "a", false, true, false);
    kui_ui::type_text(ui, "erostova@notion.so");
    kui_ui::press_key(ui, "Return");
    crm_frame(s, ui, dl);
    assert(s.companies[0].contact_email == "erostova@notion.so");

    // Switch to Renewals tab -> edit Notion's next_step (col 5) via Return
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "tab"), "renewals")));
    crm_frame(s, ui, dl);
    assert(s.active_view == kui_crm::CrmView.Renewals);
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 5)));
    crm_frame(s, ui, dl);
    assert(s.has_editing_cell && s.cell_ed.value == "Redline MSA clause 4");
    kui_ui::press_key(ui, "a", false, true, false);
    kui_ui::type_text(ui, "Signed MSA");
    kui_ui::press_key(ui, "Return");
    crm_frame(s, ui, dl);
    assert(s.companies[0].next_step == "Signed MSA");

    kui_ui::set_test_clock(false);
}

// 5. Category, Owner, and Stage pickers + Close button
fn test_category_owner_and_stage_pickers() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm");
    let base = kui_ui::eid_hash("crm");
    crm_frame(s, ui, dl);

    // Category picker (col 1 on Notion) -> pick "Design"
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 1)));
    crm_frame(s, ui, dl);
    assert(s.has_picker_cell && s.picker_kind == kui_crm::CellPickerKind.Category);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "pick-cat"), "Design")));
    crm_frame(s, ui, dl);
    assert(!s.has_picker_cell && s.companies[0].category == "Design");
    assert(s.events.len == 1 && s.events[0].kind == kui_crm::CrmEventKind.CellEdited && s.events[0].column == "category");

    // Owner picker (col 3 on Notion) -> pick "Lea Braun"
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 3)));
    crm_frame(s, ui, dl);
    assert(s.has_picker_cell && s.picker_kind == kui_crm::CellPickerKind.Owner);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "pick-own"), "Lea Braun")));
    crm_frame(s, ui, dl);
    assert(!s.has_picker_cell && s.companies[0].owner == "Lea Braun");
    assert(s.events.len == 1 && s.events[0].kind == kui_crm::CrmEventKind.CellEdited && s.events[0].column == "owner");

    // Stage picker (col 5 on Notion) -> pick "Won"
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 5)));
    crm_frame(s, ui, dl);
    assert(s.has_picker_cell && s.picker_kind == kui_crm::CellPickerKind.Stage);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "pick-st"), "Won")));
    crm_frame(s, ui, dl);
    assert(!s.has_picker_cell && s.companies[0].stage == kui_crm::CrmStage.Won);
    assert(s.events.len == 1 && s.events[0].kind == kui_crm::CrmEventKind.StageChanged && s.events[0].stage == kui_crm::CrmStage.Won);

    // Open picker again and click Close button -> closes without mutating
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 5)));
    crm_frame(s, ui, dl);
    assert(s.has_picker_cell);
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "close-picker")));
    crm_frame(s, ui, dl);
    assert(!s.has_picker_cell && s.companies[0].stage == kui_crm::CrmStage.Won);

    kui_ui::set_test_clock(false);
}

// 6. Dynamic `+ Add row` & 5-field composer creating >10 companies dynamically
fn test_add_row_and_five_field_composer() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm");
    let base = kui_ui::eid_hash("crm");
    crm_frame(s, ui, dl);
    assert(s.companies.len == 10);

    // Click `+ Add row` in footer -> adds 11th company and opens inline editor on col 0
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "add-row")));
    crm_frame(s, ui, dl);
    assert(s.companies.len == 11);
    assert(s.companies[10].name == "New Company 11");
    assert(s.has_editing_cell && s.editing_row == 10 && s.editing_col == 0);
    assert(s.events.len == 1 && s.events[0].kind == kui_crm::CrmEventKind.RowAdded);

    // Rename new row inline to "Supabase" and submit
    kui_ui::press_key(ui, "a", false, true, false);
    kui_ui::type_text(ui, "Supabase");
    kui_ui::press_key(ui, "Return");
    crm_frame(s, ui, dl);
    assert(s.companies[10].name == "Supabase");

    // Open 5-field composer via `new-view-btn`
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "new-view-btn")));
    crm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    crm_frame(s, ui, dl);
    assert(s.composer_open);
    assert(ui.is_focused(s.new_name_ed.id));

    // Type company name, domain, value; cycle stage & owner; save!
    kui_ui::type_text(ui, "Raycast");
    crm_frame(s, ui, dl);
    ui.set_focus(s.new_domain_ed.id, false);
    kui_ui::type_text(ui, "raycast.com");
    crm_frame(s, ui, dl);
    ui.set_focus(s.new_value_ed.id, false);
    kui_ui::type_text(ui, "42,000");
    crm_frame(s, ui, dl);

    // Cycle stage Qualified -> Proposal, owner Mara Klein -> Jonas Weber
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "cmp-stage")));
    crm_frame(s, ui, dl);
    assert(s.composer_stage == kui_crm::CrmStage.Proposal);
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "cmp-owner")));
    crm_frame(s, ui, dl);
    assert(s.composer_owner_idx == 1);

    assert(kui_ui::click_eid(ui, kui_crm::key(base, "cmp-save")));
    crm_frame(s, ui, dl);
    assert(!s.composer_open);
    assert(s.companies.len == 12);
    assert(s.companies[0].name == "Raycast");
    assert(s.companies[0].domain == "raycast.com");
    assert(s.companies[0].value == 42000);
    assert(s.companies[0].stage == kui_crm::CrmStage.Proposal);
    assert(s.companies[0].owner == "Jonas Weber");
    assert(s.new_name_ed.value.len == 0 && s.new_domain_ed.value.len == 0 && s.new_value_ed.value.len == 0);
    // Advance clock for timed toast fade-in & verify auto-dismiss after 2.6s
    kui_ui::advance_test_clock(0.18);
    crm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Added Raycast"));
    kui_ui::advance_test_clock(2.6);
    crm_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Added Raycast"));

    kui_ui::set_test_clock(false);
}

// 7. Column sorting (Asc/Desc/None), indeterminate select-all checkbox & bulk delete
fn test_sorting_select_all_and_bulk_delete() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm");
    let base = kui_ui::eid_hash("crm");
    crm_frame(s, ui, dl);

    // Click Value column header (th-4): None -> Asc -> Desc -> None
    let th4 = kui_ui::eid_index(kui_crm::key(base, "th"), 4);
    assert(kui_ui::click_eid(ui, th4));
    crm_frame(s, ui, dl);
    assert(s.has_sort && s.sort_col == 4 && s.sort_dir == kui_crm::SortDir.Asc);
    let vis_asc = kui_crm::filter_and_sort_companies(s.companies, s.stage_filter, "", s.has_sort, s.sort_col, s.sort_dir);
    assert(s.companies[vis_asc[0]].name == "ClickUp"); // lowest $6,400

    assert(kui_ui::click_eid(ui, th4));
    crm_frame(s, ui, dl);
    assert(s.has_sort && s.sort_col == 4 && s.sort_dir == kui_crm::SortDir.Desc);
    let vis_desc = kui_crm::filter_and_sort_companies(s.companies, s.stage_filter, "", s.has_sort, s.sort_col, s.sort_dir);
    assert(s.companies[vis_desc[0]].name == "Stripe"); // highest $124,000

    assert(kui_ui::click_eid(ui, th4));
    crm_frame(s, ui, dl);
    assert(!s.has_sort);

    // Check Notion only -> partial selection (indeterminate Minus on chk-all)
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "chk"), "notion")));
    crm_frame(s, ui, dl);
    assert(s.selected_rows.len == 1);
    assert(kui_ui::drawlist_has_text(dl, "1 selected"));
    assert(kui_ui::drawlist_has_text(dl, "$48,000 total"));

    // Click chk-all -> selects all 10 visible rows
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "chk-all")));
    crm_frame(s, ui, dl);
    assert(s.selected_rows.len == 10);
    assert(kui_ui::drawlist_has_text(dl, "10 selected"));

    // Click chk-all again -> clears all
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "chk-all")));
    crm_frame(s, ui, dl);
    assert(s.selected_rows.len == 0);

    // Select Notion + Linear and click Bulk Delete -> removes both & emits RowsDeleted
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "chk"), "notion")));
    crm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "chk"), "linear")));
    crm_frame(s, ui, dl);
    assert(s.selected_rows.len == 2);

    assert(kui_ui::click_eid(ui, kui_crm::key(base, "bulk-delete")));
    crm_frame(s, ui, dl);
    assert(s.companies.len == 8);
    assert(s.selected_rows.len == 0);
    assert(s.events.len == 1 && s.events[0].kind == kui_crm::CrmEventKind.RowsDeleted && s.events[0].deleted_count == 2);

    kui_ui::set_test_clock(false);
}

// 8. Multi-step Undo/Redo (top-bar buttons, Cmd/Ctrl+Z, Cmd/Ctrl+Shift+Z, 32-snapshot cap)
fn test_multi_step_undo_redo_and_cap() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm");
    let base = kui_ui::eid_hash("crm");
    crm_frame(s, ui, dl);
    assert(s.undo_len == 0 && s.redo_len == 0);
    // Undo/Redo buttons hidden before any edit
    assert(ui.bounds_of(kui_crm::key(base, "undo-btn")).size.width == 0.0);

    // Step 1: Change Notion stage to Won
    assert(dbl_click_eid(ui, cell_eid_for(base, "notion", 5)));
    crm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "pick-st"), "Won")));
    crm_frame(s, ui, dl);
    assert(s.companies[0].stage == kui_crm::CrmStage.Won && s.undo_len == 1);
    // Undo/Redo buttons now visible in top bar
    assert(ui.bounds_of(kui_crm::key(base, "undo-btn")).size.width > 0.0);
    assert(ui.bounds_of(kui_crm::key(base, "redo-btn")).size.width > 0.0);

    // Step 2: Add quick row (11 companies)
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "add-row")));
    crm_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    crm_frame(s, ui, dl);
    assert(s.companies.len == 11 && s.undo_len == 2);

    // Step 3: Delete Notion (10 companies)
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "chk"), "notion")));
    crm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "bulk-delete")));
    crm_frame(s, ui, dl);
    assert(s.companies.len == 10 && s.companies[0].id == "linear" && s.undo_len == 3);

    // Undo via Cmd+Z -> restores Notion (11 companies, Notion is Won)
    kui_ui::press_key(ui, "z", false, false, true);
    crm_frame(s, ui, dl);
    assert(s.companies.len == 11 && s.companies[0].id == "notion" && s.companies[0].stage == kui_crm::CrmStage.Won);
    assert(s.undo_len == 2 && s.redo_len == 1);

    // Undo via Undo button -> removes added row (10 companies, Notion is Won)
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "undo-btn")));
    crm_frame(s, ui, dl);
    assert(s.companies.len == 10 && s.companies[0].stage == kui_crm::CrmStage.Won);
    assert(s.undo_len == 1 && s.redo_len == 2);

    // Undo via Ctrl+Z -> restores Notion to Negotiation
    kui_ui::press_key(ui, "z", false, true, false);
    crm_frame(s, ui, dl);
    assert(s.companies[0].stage == kui_crm::CrmStage.Negotiation);
    assert(s.undo_len == 0 && s.redo_len == 3);

    // Redo via Cmd+Shift+Z -> Notion back to Won
    kui_ui::press_key(ui, "z", true, false, true);
    crm_frame(s, ui, dl);
    assert(s.companies[0].stage == kui_crm::CrmStage.Won);
    assert(s.undo_len == 1 && s.redo_len == 2);

    // Redo via Redo button -> 11 companies restored
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "redo-btn")));
    crm_frame(s, ui, dl);
    assert(s.companies.len == 11 && s.undo_len == 2 && s.redo_len == 1);

    // Verify 32-snapshot cap when pushing 35 snapshots
    for step in 0..35 {
        kui_crm::push_undo(s);
        s.companies[0].value = 50000 + step;
    }
    assert(s.undo_len == 32 && s.redo_len == 0);

    kui_ui::set_test_clock(false);
}

// 9. Per-company activity notes log & resizable AppShell inspector
fn test_per_company_notes_and_inspector() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm");
    let base = kui_ui::eid_hash("crm");
    let shell_base = kui_crm::key(base, "shell");
    crm_frame(s, ui, dl);

    // Notion initially has 2 default notes (Mara Klein + Elena Rostova)
    assert(s.companies[0].notes.len == 2);

    // Single-click Notion cell 0 to activate row -> reveals insp-notion button
    assert(kui_ui::click_eid(ui, cell_eid_for(base, "notion", 0)));
    crm_frame(s, ui, dl);
    assert(s.has_active_cell && s.active_row == 0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "insp"), "notion")));
    crm_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    crm_frame(s, ui, dl);

    assert(s.has_inspector && s.inspector_id == "notion" && s.shell.panel_open);
    assert(kui_ui::drawlist_has_text(dl, "Legal reviewed redlines"));
    assert(kui_ui::drawlist_has_text(dl, "Confirmed 320 seats"));

    // Log note #1 on Notion via button click
    ui.set_focus(s.note_ed.id, false);
    kui_ui::type_text(ui, "Sent revised MSA to procurement");
    crm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "log-note-btn")));
    crm_frame(s, ui, dl);
    assert(s.companies[0].notes.len == 3);
    assert(s.companies[0].notes[0].summary == "Sent revised MSA to procurement");
    assert(s.note_ed.value.len == 0);
    assert(s.events.len == 1 && s.events[0].kind == kui_crm::CrmEventKind.NoteAdded);

    // Log note #2 on Notion via Return key
    ui.set_focus(s.note_ed.id, false);
    kui_ui::type_text(ui, "CFO approved annual billing");
    kui_ui::press_key(ui, "Return");
    crm_frame(s, ui, dl);
    assert(s.companies[0].notes.len == 4);
    assert(s.companies[0].notes[0].summary == "CFO approved annual billing");

    // Switch inspector to Linear and log a separate note -> Notion's 4 notes stay untouched!
    assert(kui_ui::click_eid(ui, cell_eid_for(base, "linear", 0)));
    crm_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "insp"), "linear")));
    crm_frame(s, ui, dl);
    assert(s.inspector_id == "linear" && s.companies[1].notes.len == 1);

    ui.set_focus(s.note_ed.id, false);
    kui_ui::type_text(ui, "Linear triage sync booked");
    kui_ui::press_key(ui, "Return");
    crm_frame(s, ui, dl);
    assert(s.companies[1].notes.len == 2);
    assert(s.companies[0].notes.len == 4);
    assert(s.companies[0].notes[0].summary == "CFO approved annual billing");

    // Change Linear stage inside inspector to Negotiation -> updates probability to 80%
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "insp-st"), "Negotiation")));
    crm_frame(s, ui, dl);
    assert(s.companies[1].stage == kui_crm::CrmStage.Negotiation);
    assert(kui_ui::drawlist_has_text(dl, "80%"));

    // Close inspector via AppShell fold-panel button -> syncs has_inspector = false
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "fold-panel")));
    crm_frame(s, ui, dl);
    assert(!s.shell.panel_open && !s.has_inspector);

    kui_ui::set_test_clock(false);
}

// 10. Loading skeleton & all 4 per-view empty states + filter reset & clear search
fn test_loading_and_four_empty_states() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm").with_loading(true);
    let base = kui_ui::eid_hash("crm");
    ui.reduced_motion = true;
    crm_frame(s, ui, dl);
    assert(s.is_loading());
    assert(!kui_ui::drawlist_has_text(dl, "Notion"));

    // 4 per-view empty states
    s.set_loading(false);
    s.set_empty(true);
    crm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No companies yet"));
    assert(kui_ui::drawlist_has_text(dl, "Add company"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "tab"), "deals")));
    crm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No deals yet"));
    assert(kui_ui::drawlist_has_text(dl, "Add deal"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "tab"), "contacts")));
    crm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No contacts yet"));
    assert(kui_ui::drawlist_has_text(dl, "Add contact"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "tab"), "renewals")));
    crm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No renewals yet"));
    assert(kui_ui::drawlist_has_text(dl, "Add renewal"));

    // Clicking empty-state CTA emits AddRequested("renewals") + RowAdded and exits empty state
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "empty-add")));
    crm_frame(s, ui, dl);
    assert(!s.is_empty() && s.companies.len == 11);
    assert(s.events.len >= 2 && s.events[0].kind == kui_crm::CrmEventKind.AddRequested && s.events[0].value == "renewals");

    // No-match search empty state + clear-search & Reset filters
    kui_ui::press_key(ui, "Escape");
    crm_frame(s, ui, dl);
    s.toolbar_open = true;
    crm_frame(s, ui, dl);
    ui.set_focus(s.search_ed.id, false);
    kui_ui::type_text(ui, "zzzz_nonexistent");
    crm_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No matching records"));
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "clear-search")));
    crm_frame(s, ui, dl);
    assert(s.search_ed.value.len == 0 && kui_ui::drawlist_has_text(dl, "Notion"));

    kui_ui::set_test_clock(false);
}

// 11. Keyboard shortcuts, click-outside popover scrims, Board mode, and desktop/mobile responsive layout
fn test_keyboard_popovers_board_and_responsive() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_crm::new("crm");
    let base = kui_ui::eid_hash("crm");
    let shell_base = kui_crm::key(base, "shell");
    crm_frame(s, ui, dl, 1280.0, 760.0);

    // `/` opens toolbar & focuses search_ed; Escape blurs search_ed
    kui_ui::press_key(ui, "/");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.toolbar_open && ui.is_focused(s.search_ed.id));
    kui_ui::press_key(ui, "Escape");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(!ui.is_focused(s.search_ed.id));

    // Cell keyboard navigation: j -> row 1, Right -> col 1, Return -> Category picker, Escape -> close
    kui_ui::press_key(ui, "j");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.has_active_cell && s.active_row == 1 && s.active_col == 0);
    kui_ui::press_key(ui, "Right");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_col == 1);
    kui_ui::press_key(ui, "Return");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.has_picker_cell && s.picker_kind == kui_crm::CellPickerKind.Category);
    kui_ui::press_key(ui, "Escape");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.has_picker_cell);

    // `i` toggles inspector open and closed
    kui_ui::press_key(ui, "i");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.has_inspector && s.inspector_id == "linear" && s.shell.panel_open);
    kui_ui::press_key(ui, "i");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.has_inspector && !s.shell.panel_open);

    // Saved-view popover opens and dismisses via click-outside scrim
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "saved-view-btn")));
    crm_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.saved_view_menu_open);
    // Click far bottom-right inside scrim to dismiss
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 1200.0, y: 700.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 1200.0, y: 700.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 1200.0, y: 700.0, button: 1, clicks: 1, .. }, "");
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.saved_view_menu_open);

    // All-views menu switches to Board mode; clicking a board card opens inspector
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "all-views-btn")));
    crm_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.25);
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_crm::key(base, "av-mode-board")));
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.display_mode == kui_crm::CrmDisplayMode.Board);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_crm::key(base, "bd-card"), "stripe")));
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.has_inspector && s.inspector_id == "stripe" && s.shell.panel_open);

    // Responsive mobile viewport (390x760): compact < 640, mobile drawer button present, inspector collapsed (< 860)
    crm_frame(s, ui, dl, 390.0, 760.0);
    crm_frame(s, ui, dl, 390.0, 760.0);
    assert(s.measured_width < 640.0);
    assert(ui.bounds_of(kui_ui::eid_child(shell_base, "mobile-open")).size.width > 0.0);
    // Saved-view button clears mobile toggle button (x >= 46px)
    let sv_b = ui.bounds_of(kui_crm::key(base, "saved-view-btn"));
    assert(sv_b.origin.x >= 46.0);

    // Sidebar navigation sync (clicking Deals nav item switches view to Deals & unfolds KPI row)
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 103)));
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_view == kui_crm::CrmView.Deals);
    kui_ui::advance_test_clock(0.30);
    crm_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Total pipeline"));

    kui_ui::set_test_clock(false);
}

// 12. Session isolation across preview slots (demo(ui) with preview_slot 0 vs 1)
fn test_session_isolation_preview_slots() {
    var ui0 = kui_ui::Ui { preview_slot: 0, .. };
    var ui1 = kui_ui::Ui { preview_slot: 1, .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    kui_ui::set_test_clock(true, 1.0);

    let base = kui_ui::eid_hash("crm");
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    // Mutate slot 0: switch to Deals & add a quick row
    assert(kui_ui::click_eid(ui0, kui_ui::eid_child(kui_crm::key(base, "tab"), "deals")));
    demo_frame(ui0, dl0);
    kui_ui::advance_test_clock(0.30);
    demo_frame(ui0, dl0);
    assert(kui_ui::click_eid(ui0, kui_crm::key(base, "add-row")));
    demo_frame(ui0, dl0);

    // Re-render slot 1: must remain on Company CRM with original 10 companies!
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Total pipeline"));
    assert(kui_ui::drawlist_has_text(dl0, "New Company 11"));
    assert(!kui_ui::drawlist_has_text(dl1, "Total pipeline"));
    assert(!kui_ui::drawlist_has_text(dl1, "New Company 11"));

    kui_ui::set_test_clock(false);
}
