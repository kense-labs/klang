// Comprehensive 1:1 parity tests for KUI Pro `files` (FilesScreen):
//   1. Port of Rust unit test 1: `folder_filtering_and_column_sorting_work`
//   2. Port of Rust unit test 2: `template_ownership_and_type_filters_match_spec`
//   3. Real folder & template search editors, clear `×` buttons, empty-filter reset CTAs
//   4. Real column sorting (Name / Modified / Size / Owner, Asc & Desc) in BOTH List and Grid views
//   5. Dynamic multi-create (folders respecting active tab access scope + 0-file Quick Look empty state;
//      templates respecting kind filter / cycling kinds + opening Quick Look)
//   6. Inline rename (folder cards, list rows, template cards, Quick Look Rename button; Return/Escape/outside click)
//   7. Floating Type filter popover (overlay z_index, checkmarks, scrim click-outside, Escape)
//   8. Quick Look inspector in AppShell (`inspector_panel` 348px, `<860px` collapse, fold-panel sync,
//      Folder & Template actions: Open folder / Rename / Toggle access / Delete)
//   9. Keyboard shortcuts (`j`/`k`/arrows, `/`, `v`, `Space`, `Return`, `r`, `Backspace`, `Escape`)
//  10. Loading skeletons (`with_loading`/`set_loading`), zero-data empty states (`with_empty`/`set_empty`),
//      Learn more `pro_fold`, timed toast auto-dismiss
//  11. AppShell Chat preset (`Folders` active_nav=1 without -1 bug, Projects group, side_cards, user footer),
//      `standalone`/`with_standalone`, `with_workspace`/`with_user`/`with_folders`/`with_templates`/`with_view_mode`,
//      responsive grid columns (4/2/1 + trailing filler spacers) & hidden secondary List columns (`main_w < 620`),
//      and `preview_slot` session isolation in `demo(ui)`.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.files;

fn files_frame(
    s: kui_files::FilesScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 760.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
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
    let el = kui_files::demo(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn has_node_eid(ui: const kui_ui::Ui&, id: u64) -> bool {
    for n in ui.nodes {
        if n.eid == id { return true; }
    }
    false
}

// 1. Direct 1:1 port of Rust `folder_filtering_and_column_sorting_work`
fn test_folder_filtering_and_column_sorting_work() {
    let folders = kui_files::default_folders();
    assert(folders.len == 4);

    let shared = kui_files::filter_and_sort_folders(
        folders,
        kui_files::FolderTab.Shared,
        "",
        kui_files::FileSortField.Name,
        true,
    );
    assert(shared.len == 2);
    assert(shared[0].name == "Brand assets");
    assert(shared[1].name == "Q3 Campaign");

    let by_size_desc = kui_files::filter_and_sort_folders(
        folders,
        kui_files::FolderTab.All,
        "",
        kui_files::FileSortField.Size,
        false,
    );
    assert(by_size_desc.len == 4);
    assert(by_size_desc[0].name == "Brand assets");
    assert(by_size_desc[1].name == "Q3 Campaign");
    assert(by_size_desc[2].name == "Hiring");
    assert(by_size_desc[3].name == "Research");

    let by_mod_asc = kui_files::filter_and_sort_folders(
        folders,
        kui_files::FolderTab.All,
        "",
        kui_files::FileSortField.Modified,
        true,
    );
    assert(by_mod_asc[0].name == "Q3 Campaign");
    assert(by_mod_asc[1].name == "Brand assets");
    assert(by_mod_asc[2].name == "Hiring");
    assert(by_mod_asc[3].name == "Research");

    let by_owner_desc = kui_files::filter_and_sort_folders(
        folders,
        kui_files::FolderTab.All,
        "",
        kui_files::FileSortField.Owner,
        false,
    );
    assert(by_owner_desc[0].owner == "Jonas Weber");

    let searched = kui_files::filter_and_sort_folders(
        folders,
        kui_files::FolderTab.Private,
        "hir",
        kui_files::FileSortField.Name,
        true,
    );
    assert(searched.len == 1);
    assert(searched[0].access == kui_files::FileAccess.Private);
    assert(searched[0].file_count == 4);

    // Verify type aliases (`FilesAccess`, `FilesSortField`, `FilesTemplateKind`) work cleanly
    let acc_alias: kui_files::FilesAccess = kui_files::FileAccess.Shared;
    let sort_alias: kui_files::FilesSortField = kui_files::FileSortField.Size;
    let kind_alias: kui_files::FilesTemplateKind = kui_files::FileDocKind.Pdf;
    assert(acc_alias == kui_files::FileAccess.Shared);
    assert(sort_alias == kui_files::FileSortField.Size);
    assert(kind_alias == kui_files::FileDocKind.Pdf);
}

// 2. Direct 1:1 port of Rust `template_ownership_and_type_filters_match_spec`
fn test_template_ownership_and_type_filters_match_spec() {
    let templates = kui_files::default_templates();
    assert(templates.len == 4);

    let mine = kui_files::filter_and_sort_templates(
        templates,
        kui_files::TemplateOwnerTab.Mine,
        "Alex Morgan",
        false,
        kui_files::FileDocKind.Document,
        "",
        true,
    );
    assert(mine.len == 2);
    assert(mine[0].name == "Design-Book");
    assert(mine[1].name == "Weekly-Report");

    let shared_sheets = kui_files::filter_and_sort_templates(
        templates,
        kui_files::TemplateOwnerTab.SharedWithMe,
        "Alex Morgan",
        true,
        kui_files::FileDocKind.Spreadsheet,
        "",
        true,
    );
    assert(shared_sheets.len == 1);
    assert(shared_sheets[0].name == "Campaign-Budget");

    // Search matches badge text ("PDF") and owner ("Jonas")
    let pdf_q = kui_files::filter_and_sort_templates(
        templates,
        kui_files::TemplateOwnerTab.All,
        "Alex Morgan",
        false,
        kui_files::FileDocKind.Document,
        "pdf",
        true,
    );
    assert(pdf_q.len == 1 && pdf_q[0].name == "Brand-Guidelines");

    // Descending name sort
    let desc = kui_files::filter_and_sort_templates(
        templates,
        kui_files::TemplateOwnerTab.All,
        "Alex Morgan",
        false,
        kui_files::FileDocKind.Document,
        "",
        false,
    );
    assert(desc[0].name == "Weekly-Report" && desc[3].name == "Brand-Guidelines");
}

// 3. Real search editors + clear `×` buttons + empty-filter reset CTA buttons
fn test_search_editors_clear_and_reset_filters() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_files::new("files");
    let base = kui_ui::eid_hash("files");

    files_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Brand assets"));
    assert(kui_ui::drawlist_has_text(dl, "Hiring"));
    assert(kui_ui::drawlist_has_text(dl, "15.0 MB / 25.0 MB"));

    // Focus folder search via box click & type "hir"
    assert(kui_ui::click_eid(ui, kui_files::key(base, "folder-search-box")));
    files_frame(s, ui, dl);
    assert(ui.is_focused(s.folder_search_ed.id));

    kui_ui::type_text(ui, "hir");
    files_frame(s, ui, dl);
    assert(s.folder_search_ed.value == "hir");
    assert(s.visible_folders().len == 1 && s.visible_folders()[0].name == "Hiring");
    assert(has_node_eid(ui, kui_files::key(base, "folder-search-clear")));

    // Type something non-matching -> empty-filter card with "Show all folders" CTA
    kui_ui::type_text(ui, "zzzz");
    files_frame(s, ui, dl);
    assert(s.visible_folders().len == 0);
    assert(kui_ui::drawlist_has_text(dl, "No matching folders"));
    assert(kui_ui::click_eid(ui, kui_files::key(base, "reset-folder-filter")));
    files_frame(s, ui, dl);
    assert(s.folder_search_ed.value.len == 0 && s.visible_folders().len == 4);

    // Search folders then click clear `×` button directly
    ui.set_focus(s.folder_search_ed.id, false);
    kui_ui::type_text(ui, "jonas");
    files_frame(s, ui, dl);
    assert(s.visible_folders().len == 1 && s.visible_folders()[0].name == "Brand assets");
    assert(kui_ui::click_eid(ui, kui_files::key(base, "folder-search-clear")));
    files_frame(s, ui, dl);
    assert(s.folder_search_ed.value.len == 0 && s.visible_folders().len == 4);

    // Template search editor + clear `×` + empty-filter reset CTA
    assert(kui_ui::click_eid(ui, kui_files::key(base, "tpl-search-box")));
    files_frame(s, ui, dl);
    assert(ui.is_focused(s.template_search_ed.id));
    kui_ui::type_text(ui, "budget");
    files_frame(s, ui, dl);
    assert(s.visible_templates().len == 1 && s.visible_templates()[0].name == "Campaign-Budget");
    assert(has_node_eid(ui, kui_files::key(base, "tpl-search-clear")));
    assert(kui_ui::click_eid(ui, kui_files::key(base, "tpl-search-clear")));
    files_frame(s, ui, dl);
    assert(s.template_search_ed.value.len == 0 && s.visible_templates().len == 4);

    // Template non-matching search + reset filters CTA
    ui.set_focus(s.template_search_ed.id, false);
    kui_ui::type_text(ui, "nonexistent");
    files_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No matching templates"));
    assert(kui_ui::click_eid(ui, kui_files::key(base, "reset-tpl-filter")));
    files_frame(s, ui, dl);
    assert(s.template_search_ed.value.len == 0 && s.visible_templates().len == 4);

    kui_ui::set_test_clock(false);
}

// 4. Real column sorting in BOTH List view and Grid view (verifying actual visual layout order!)
fn test_real_column_sorting_in_list_and_grid() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_files::new("files");
    let base = kui_ui::eid_hash("files");

    files_frame(s, ui, dl);
    // Switch to List view
    assert(kui_ui::click_eid(ui, kui_files::key(base, "view-list")));
    files_frame(s, ui, dl);
    assert(s.folder_view == kui_files::FolderViewMode.List);

    // Click Size header -> Asc (Research 960 KB first, Brand assets 4820 KB last)
    assert(kui_ui::click_eid(ui, kui_files::key(base, "col-size")));
    files_frame(s, ui, dl);
    assert(s.folder_sort_field == kui_files::FileSortField.Size && s.folder_sort_asc);
    let y_res_asc = ui.bounds_of(kui_files::key(base, "frow-research")).origin.y;
    let y_brand_asc = ui.bounds_of(kui_files::key(base, "frow-brand-assets")).origin.y;
    assert(y_res_asc < y_brand_asc);

    // Click Size header again -> Desc (Brand assets first, Research last)
    assert(kui_ui::click_eid(ui, kui_files::key(base, "col-size")));
    files_frame(s, ui, dl);
    assert(!s.folder_sort_asc);
    let y_brand_desc = ui.bounds_of(kui_files::key(base, "frow-brand-assets")).origin.y;
    let y_res_desc = ui.bounds_of(kui_files::key(base, "frow-research")).origin.y;
    assert(y_brand_desc < y_res_desc);

    // Click Modified header -> Asc (Q3 Campaign rank 1 first, Research rank 4 last)
    assert(kui_ui::click_eid(ui, kui_files::key(base, "col-mod")));
    files_frame(s, ui, dl);
    assert(s.folder_sort_field == kui_files::FileSortField.Modified && s.folder_sort_asc);
    let y_q3 = ui.bounds_of(kui_files::key(base, "frow-q3-campaign")).origin.y;
    let y_hiring = ui.bounds_of(kui_files::key(base, "frow-hiring")).origin.y;
    assert(y_q3 < y_hiring);

    // Switch back to Grid view -> Grid MUST ALSO reflect Modified Asc sort (Q3 Campaign leftmost!)
    assert(kui_ui::click_eid(ui, kui_files::key(base, "view-grid")));
    files_frame(s, ui, dl);
    assert(s.folder_view == kui_files::FolderViewMode.Grid);
    let x_q3 = ui.bounds_of(kui_files::key(base, "fcard-q3-campaign")).origin.x;
    let x_brand = ui.bounds_of(kui_files::key(base, "fcard-brand-assets")).origin.x;
    let x_res = ui.bounds_of(kui_files::key(base, "fcard-research")).origin.x;
    assert(x_q3 < x_brand && x_brand < x_res);

    // Click sort button in Grid -> flips to Modified Desc (Research leftmost!)
    assert(kui_ui::click_eid(ui, kui_files::key(base, "folder-sort")));
    files_frame(s, ui, dl);
    assert(!s.folder_sort_asc);
    let x_res_desc = ui.bounds_of(kui_files::key(base, "fcard-research")).origin.x;
    let x_q3_desc = ui.bounds_of(kui_files::key(base, "fcard-q3-campaign")).origin.x;
    assert(x_res_desc < x_q3_desc);

    kui_ui::set_test_clock(false);
}

// 5. Dynamic multi-create (folders & templates > 2!) + 0-file Quick Look empty state + inline rename
fn test_dynamic_multi_create_and_inline_rename() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_files::new("files");
    let base = kui_ui::eid_hash("files");

    files_frame(s, ui, dl);
    assert(s.folders.len == 4 && s.templates.len == 4);

    // Switch to Private tab, click "+ Create folder" -> creates Private 0-file folder & opens inline rename
    assert(kui_ui::click_eid(ui, kui_files::key(base, "ftab-private")));
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "create-folder")));
    files_frame(s, ui, dl);
    assert(s.folders.len == 5);
    let f1_id = s.folders[4].id;
    assert(s.folders[4].access == kui_files::FileAccess.Private && s.folders[4].file_count == 0);
    assert(s.renaming_id == f1_id && ui.is_focused(s.rename_ed.id));
    assert(s.rename_ed.select_all);
    assert(s.events.len == 1);
    assert(match s.events()[0] {
        CreateFolder cf => cf.name == "Untitled folder",
        _ => false,
    });

    // Type new name replacing selected text & commit via Return
    kui_ui::type_text(ui, "Legal Ops");
    files_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    files_frame(s, ui, dl);
    assert(s.renaming_id.len == 0);
    assert(s.folders[4].name == "Legal Ops");
    assert(s.events.len == 2);
    assert(match s.events()[1] {
        RenameItem rn => rn.id == f1_id && rn.name == "Legal Ops",
        _ => false,
    });

    // Open Quick Look on the 0-file created folder via Space -> MUST show empty file state, NOT 2 sample files!
    kui_ui::press_key(ui, "Space");
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    files_frame(s, ui, dl);
    assert(s.ql_kind == 1 && s.ql_id == f1_id && s.shell.panel_open);
    assert(kui_ui::drawlist_has_text(dl, "No files in this folder yet"));
    assert(!kui_ui::drawlist_has_text(dl, "User-Interviews"));

    // Rename from Quick Look "Rename" button -> Escape cancels without changing name
    assert(kui_ui::click_eid(ui, kui_files::key(base, str("ql-rn-folder-", f1_id))));
    files_frame(s, ui, dl);
    assert(s.renaming_id == f1_id && ui.is_focused(s.rename_ed.id));
    kui_ui::type_text(ui, "Aborted Name");
    files_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    files_frame(s, ui, dl);
    assert(s.renaming_id.len == 0 && s.folders[4].name == "Legal Ops");

    // Create 2 more folders on Shared tab (total 7 folders -> proves no 6-slot cap!)
    assert(kui_ui::click_eid(ui, kui_files::key(base, "ftab-shared")));
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "create-folder")));
    files_frame(s, ui, dl);
    assert(s.folders.len == 6 && s.folders[5].access == kui_files::FileAccess.Shared);
    kui_ui::press_key(ui, "Return");
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "create-folder")));
    files_frame(s, ui, dl);
    assert(s.folders.len == 7 && s.folders[6].access == kui_files::FileAccess.Shared);
    kui_ui::press_key(ui, "Return");
    files_frame(s, ui, dl);

    // Inline rename in List view via row Rename button + click outside commits rename
    assert(kui_ui::click_eid(ui, kui_files::key(base, "view-list")));
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "frow-rn-brand-assets")));
    files_frame(s, ui, dl);
    assert(s.renaming_id == "brand-assets" && ui.is_focused(s.rename_ed.id));
    kui_ui::type_text(ui, "Brand System");
    files_frame(s, ui, dl);
    // Click outside on folder-sort button -> commits rename!
    assert(kui_ui::click_eid(ui, kui_files::key(base, "folder-sort")));
    files_frame(s, ui, dl);
    assert(s.renaming_id.len == 0 && s.folders[0].name == "Brand System");

    // Multi-create 3 templates (total 7 templates -> proves no 6-slot cap!)
    // First set active tab to SharedWithMe and kind filter to Code -> Add template switches tab to All and creates Code template!
    assert(kui_ui::click_eid(ui, kui_files::key(base, "ttab-shared")));
    files_frame(s, ui, dl);
    s.has_template_kind_filter = true;
    s.template_kind_filter = kui_files::FileDocKind.Code;
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "add-template")));
    files_frame(s, ui, dl);
    assert(s.templates.len == 5);
    assert(s.templates[4].kind == kui_files::FileDocKind.Code);
    assert(s.template_tab == kui_files::TemplateOwnerTab.All);
    assert(s.ql_kind == 2 && s.ql_id == s.templates[4].id);
    // Rename template inline
    kui_ui::type_text(ui, "Deploy-Hook");
    files_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    files_frame(s, ui, dl);
    assert(s.templates[4].name == "Deploy-Hook");

    // Clear kind filter and add 2 more templates -> cycles default kinds
    s.has_template_kind_filter = false;
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "add-template")));
    files_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "add-template")));
    files_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    files_frame(s, ui, dl);
    assert(s.templates.len == 7);

    kui_ui::set_test_clock(false);
}

// 6. Floating Type filter popover (overlay, scrim click-outside, Escape, selection) + Quick Look actions
fn test_floating_type_popover_and_quick_look_inspector() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_files::new("files");
    let base = kui_ui::eid_hash("files");
    let shell_base = kui_files::key(base, "shell");

    files_frame(s, ui, dl);
    let tcard_y_before = ui.bounds_of(kui_files::key(base, "tcard-brand-guidelines")).origin.y;

    // Open floating Type popover
    assert(kui_ui::click_eid(ui, kui_files::key(base, "type-filter-btn")));
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    files_frame(s, ui, dl);
    assert(s.type_menu_open);
    assert(has_node_eid(ui, kui_files::key(base, "type-menu")));
    assert(has_node_eid(ui, kui_files::key(base, "type-menu-scrim")));
    // Verify floating popover did NOT push template cards down!
    let tcard_y_after = ui.bounds_of(kui_files::key(base, "tcard-brand-guidelines")).origin.y;
    assert(abs(tcard_y_after - tcard_y_before) < 0.5);

    // Click outside scrim closes popover
    assert(kui_ui::click_eid(ui, kui_files::key(base, "type-menu-scrim")));
    files_frame(s, ui, dl);
    assert(!s.type_menu_open);

    // Re-open and pick PDF -> filters to Brand-Guidelines & updates button label "Type: PDF"
    assert(kui_ui::click_eid(ui, kui_files::key(base, "type-filter-btn")));
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "topt-pdf")));
    files_frame(s, ui, dl);
    assert(!s.type_menu_open && s.has_template_kind_filter && s.template_kind_filter == kui_files::FileDocKind.Pdf);
    assert(s.visible_templates().len == 1 && s.visible_templates()[0].id == "brand-guidelines");
    assert(kui_ui::drawlist_has_text(dl, "Type: PDF"));

    // Reset back to All types via popover
    assert(kui_ui::click_eid(ui, kui_files::key(base, "type-filter-btn")));
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "topt-all")));
    files_frame(s, ui, dl);
    assert(!s.has_template_kind_filter && s.visible_templates().len == 4);

    // Click Spreadsheet template card -> opens Quick Look with budget table
    assert(kui_ui::click_eid(ui, kui_files::key(base, "tcard-campaign-budget")));
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    files_frame(s, ui, dl);
    assert(s.ql_kind == 2 && s.ql_id == "campaign-budget" && s.shell.panel_open);
    assert(kui_ui::drawlist_has_text(dl, "Paid acquisition"));
    assert(kui_ui::drawlist_has_text(dl, "$18,000"));

    // Toggle access on template -> Shared becomes Private
    let cb_idx = kui_files::find_template_idx(s, "campaign-budget");
    assert(s.templates[cb_idx].access == kui_files::FileAccess.Shared);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "ql-toggle-tpl-acc")));
    files_frame(s, ui, dl);
    assert(s.templates[cb_idx].access == kui_files::FileAccess.Private);

    // Delete template from Quick Look -> removes item, closes inspector, shows toast
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_files::key(base, "ql-del-tpl")));
    files_frame(s, ui, dl);
    assert(s.templates.len == 3 && s.ql_kind == 0 && !s.shell.panel_open);
    assert(s.events.len == 1);
    assert(match s.events()[0] {
        DeleteItem di => di.id == "campaign-budget",
        _ => false,
    });
    // Advance 0.25s so pro_timed_toast finishes its 0.22s fade-in, then verify visible text
    kui_ui::advance_test_clock(0.25);
    files_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Item removed"));

    // Toast auto-dismisses after 2.60s
    kui_ui::advance_test_clock(2.6);
    files_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Item removed"));

    // Open Folder Quick Look from List row Eye button, verify sample files & Open folder / Toggle access / fold-panel sync
    assert(kui_ui::click_eid(ui, kui_files::key(base, "view-list")));
    files_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "frow-ql-q3-campaign")));
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    files_frame(s, ui, dl);
    assert(s.ql_kind == 1 && s.ql_id == "q3-campaign" && s.shell.panel_open);
    assert(kui_ui::drawlist_has_text(dl, "Campaign-Brief"));
    assert(kui_ui::drawlist_has_text(dl, "Results-Q2"));

    // Click Open folder in Quick Look -> emits OpenFolder + Navigate
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_files::key(base, "ql-open-folder-q3-campaign")));
    files_frame(s, ui, dl);
    assert(s.events.len == 2);
    assert(match s.events()[0] { OpenFolder of => of.name == "Q3 Campaign", _ => false });
    assert(match s.events()[1] { Navigate nv => nv.label == "Q3 Campaign", _ => false });

    // Click AppShell fold-panel button -> closes panel AND syncs quick_look = None
    assert(kui_ui::click_eid(ui, kui_files::key(shell_base, "fold-panel")));
    files_frame(s, ui, dl);
    assert(!s.shell.panel_open && s.ql_kind == 0);

    // Narrow viewport (<860px) auto-collapses inspector panel even when open
    s.open_quick_look(1, "brand-assets");
    files_frame(s, ui, dl, 800.0, 760.0);
    assert(!has_node_eid(ui, kui_files::key(base, "ql-del-folder")));

    kui_ui::set_test_clock(false);
}

// 7. Full keyboard shortcuts (`j`/`k`/arrows, `/`, `v`, `Space`, `Return`, `r`, `Backspace`, `Escape`)
fn test_keyboard_shortcuts_complete() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_files::new("files");
    let base = kui_ui::eid_hash("files");
    files_frame(s, ui, dl);

    // `j` selects first folder ("brand-assets"), `k` wraps to last template ("weekly-report")
    kui_ui::press_key(ui, "j");
    files_frame(s, ui, dl);
    assert(s.sel_kind == 1 && s.sel_id == "brand-assets");

    kui_ui::press_key(ui, "k");
    files_frame(s, ui, dl);
    assert(s.sel_kind == 2 && s.sel_id == "weekly-report");

    kui_ui::press_key(ui, "Down");
    files_frame(s, ui, dl);
    assert(s.sel_kind == 1 && s.sel_id == "brand-assets");

    // `v` toggles Grid -> List -> Grid
    kui_ui::press_key(ui, "v");
    files_frame(s, ui, dl);
    assert(s.folder_view == kui_files::FolderViewMode.List);
    kui_ui::press_key(ui, "v");
    files_frame(s, ui, dl);
    assert(s.folder_view == kui_files::FolderViewMode.Grid);

    // `Space` toggles Quick Look open & closed on selected folder (without emitting OpenFolder)
    s.clear_events();
    kui_ui::press_key(ui, "Space");
    files_frame(s, ui, dl);
    assert(s.ql_kind == 1 && s.ql_id == "brand-assets" && s.shell.panel_open);
    assert(s.events.len == 0);

    // `j` while Quick Look is open moves BOTH selection AND Quick Look to next folder ("hiring")
    kui_ui::press_key(ui, "j");
    files_frame(s, ui, dl);
    assert(s.sel_kind == 1 && s.sel_id == "hiring");
    assert(s.ql_kind == 1 && s.ql_id == "hiring");

    // `Space` again toggles Quick Look off
    kui_ui::press_key(ui, "Space");
    files_frame(s, ui, dl);
    assert(s.ql_kind == 0 && !s.shell.panel_open);

    // `Return` on selected folder emits OpenFolder + Navigate
    s.clear_events();
    kui_ui::press_key(ui, "Return");
    files_frame(s, ui, dl);
    assert(s.events.len == 2);
    assert(match s.events()[0] { OpenFolder of => of.name == "Hiring", _ => false });

    // `r` starts inline rename on selected folder; `Escape` cancels rename
    kui_ui::press_key(ui, "r");
    files_frame(s, ui, dl);
    assert(s.renaming_id == "hiring" && ui.is_focused(s.rename_ed.id));
    kui_ui::press_key(ui, "Escape");
    files_frame(s, ui, dl);
    assert(s.renaming_id.len == 0);

    // `/` focuses folder search; `Escape` blurs it
    kui_ui::press_key(ui, "/");
    files_frame(s, ui, dl);
    assert(ui.is_focused(s.folder_search_ed.id));
    kui_ui::press_key(ui, "Escape");
    files_frame(s, ui, dl);
    assert(!ui.is_focused(s.folder_search_ed.id));

    // `Escape` cascade: type_menu closes before Quick Look
    s.open_quick_look(1, "hiring");
    s.type_menu_open = true;
    files_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    files_frame(s, ui, dl);
    assert(!s.type_menu_open && s.ql_kind == 1);
    kui_ui::press_key(ui, "Escape");
    files_frame(s, ui, dl);
    assert(s.ql_kind == 0 && !s.shell.panel_open);

    // `Backspace` closes Quick Look first, then resets active filters when Quick Look is closed
    s.folder_tab = kui_files::FolderTab.Shared;
    s.has_template_kind_filter = true;
    s.template_kind_filter = kui_files::FileDocKind.Pdf;
    s.open_quick_look(1, "brand-assets");
    files_frame(s, ui, dl);
    kui_ui::press_key(ui, "Backspace");
    files_frame(s, ui, dl);
    assert(s.ql_kind == 0 && s.folder_tab == kui_files::FolderTab.Shared);
    kui_ui::press_key(ui, "Backspace");
    files_frame(s, ui, dl);
    assert(s.folder_tab == kui_files::FolderTab.All && !s.has_template_kind_filter);

    kui_ui::set_test_clock(false);
}

// 8. Loading skeletons, zero-data empty states, Learn more pro_fold, AppShell preset & builders
fn test_loading_empty_learn_more_and_shell_builders() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_files::new("files")
        .with_workspace("Northwind")
        .with_user("Maya Lin", "maya@northwind.io")
        .with_view_mode(kui_files::FolderViewMode.Grid)
        .with_loading(true);
    let base = kui_ui::eid_hash("files");
    let shell_base = kui_files::key(base, "shell");

    assert(s.workspace() == "Northwind");
    assert(s.is_loading() && !s.is_empty());

    // Loading state renders skeleton placeholders instead of folder/template cards
    files_frame(s, ui, dl);
    assert(s.shell().active_nav == 1); // Folders active, NEVER clobbered to -1!
    assert(!has_node_eid(ui, kui_files::key(base, "fcard-brand-assets")));
    assert(!has_node_eid(ui, kui_files::key(base, "tcard-brand-guidelines")));
    // Verify AppShellPreset.Chat chrome: workspace name, Projects group, side_cards, user footer
    assert(kui_ui::drawlist_has_text(dl, "Northwind"));
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "Maya Lin"));

    // Idle second frame keeps active_nav == 1 (regression test for old -1 bug!)
    files_frame(s, ui, dl);
    assert(s.shell().active_nav == 1);

    // Dynamic set_loading(false) + set_empty(true) -> zero-data empty states & 0 KB storage
    s.set_loading(false);
    s.set_empty(true);
    assert(!s.is_loading() && s.is_empty());
    files_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No folders yet"));
    assert(kui_ui::drawlist_has_text(dl, "No templates yet"));
    assert(kui_ui::drawlist_has_text(dl, "0 KB / 25.0 MB"));

    // Clicking empty-state "New folder" CTA clears empty state & creates a folder
    assert(kui_ui::click_eid(ui, kui_files::key(base, "empty-new-folder")));
    files_frame(s, ui, dl);
    assert(!s.is_empty() && s.folders.len == 1);
    kui_ui::press_key(ui, "Escape");
    files_frame(s, ui, dl);

    // Learn more animated fold opens and closes via Dismiss button
    assert(!s.learn_more_open);
    assert(kui_ui::click_eid(ui, kui_files::key(base, "learn-more")));
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    files_frame(s, ui, dl);
    assert(s.learn_more_open);
    assert(kui_ui::drawlist_has_text(dl, "Shared folders sync automatically"));
    assert(kui_ui::click_eid(ui, kui_files::key(base, "close-learn-more")));
    files_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    files_frame(s, ui, dl);
    assert(!s.learn_more_open);

    // Sidebar project click emits Navigate event
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 103))); // Q3 Campaign in Projects group
    files_frame(s, ui, dl);
    assert(s.events.len == 1);
    assert(match s.events()[0] {
        Navigate nv => nv.label == "Q3 Campaign",
        _ => false,
    });

    // Standalone builder + with_folders / with_templates custom datasets
    var custom_f: kui_files::FilesFolderItem[..32] = [];
    custom_f.push(kui_files::folder_item("alpha", "Alpha", kui_files::FileAccess.Shared, 1));
    var custom_t: kui_files::FilesTemplateItem[..32] = [];
    custom_t.push(kui_files::template_item("spec", "Spec", kui_files::FileDocKind.Document, "Maya Lin", kui_files::FileAccess.Private));
    var st_only = kui_files::new("files-solo")
        .with_standalone(true)
        .with_folders(custom_f)
        .with_templates(custom_t);
    assert(st_only.standalone && st_only.folders.len == 1 && st_only.templates.len == 1);
    files_frame(st_only, ui, dl, 1000.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "Alpha"));
    assert(kui_ui::drawlist_has_text(dl, "Spec"));

    kui_ui::set_test_clock(false);
}

// 9. Desktop / Medium / Mobile responsive grid (trailing fillers prevent orphan stretch!) & hidden List cols (<620)
fn test_responsive_grid_fillers_and_list_columns() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    // Create 5 folders and 5 templates so on 4-col desktop row 2 has 1 orphan card -> MUST match width of row 1 cards!
    var s = kui_files::new("files").standalone(true);
    let base = kui_ui::eid_hash("files");
    s.folders.push(kui_files::folder_item("z-orphan", "Z-Orphan", kui_files::FileAccess.Shared, 1));
    s.templates.push(kui_files::template_item("z-tpl", "Z-Template", kui_files::FileDocKind.Code, "Alex Morgan", kui_files::FileAccess.Private));

    // Desktop 1000px -> 4 columns
    files_frame(s, ui, dl, 1000.0, 760.0);
    let b0 = ui.bounds_of(kui_files::key(base, "fcard-brand-assets"));
    let b3 = ui.bounds_of(kui_files::key(base, "fcard-research"));
    let b4 = ui.bounds_of(kui_files::key(base, "fcard-z-orphan"));
    // Row 1 has 4 cards side-by-side at same Y; Row 2 orphan card has SAME width as Row 1 card (not stretched!)
    assert(abs(b0.origin.y - b3.origin.y) < 1.0);
    assert(b4.origin.y > b0.origin.y + 40.0);
    assert(abs(b4.size.width - b0.size.width) < 2.0);
    // Template row 2 orphan card also matches row 1 template card width
    let tb0 = ui.bounds_of(kui_files::key(base, "tcard-brand-guidelines"));
    let tb4 = ui.bounds_of(kui_files::key(base, "tcard-z-tpl"));
    assert(tb4.origin.y > tb0.origin.y + 100.0);
    assert(abs(tb4.size.width - tb0.size.width) < 2.0);

    // Medium 520px -> 2 columns (brand-assets & hiring on row 1, q3-campaign on row 2)
    files_frame(s, ui, dl, 520.0, 760.0);
    let m0 = ui.bounds_of(kui_files::key(base, "fcard-brand-assets"));
    let m1 = ui.bounds_of(kui_files::key(base, "fcard-hiring"));
    let m2 = ui.bounds_of(kui_files::key(base, "fcard-q3-campaign"));
    assert(abs(m0.origin.y - m1.origin.y) < 1.0);
    assert(m2.origin.y > m0.origin.y + 40.0);

    // Mobile 390px -> 1 column (stacked vertically)
    files_frame(s, ui, dl, 390.0, 760.0);
    let mb0 = ui.bounds_of(kui_files::key(base, "fcard-brand-assets"));
    let mb1 = ui.bounds_of(kui_files::key(base, "fcard-hiring"));
    assert(mb1.origin.y > mb0.origin.y + 40.0);
    // Template preview height shrinks to 128px (<600) vs 148px (>=600)
    let mob_tcard = ui.bounds_of(kui_files::key(base, "tcard-brand-guidelines"));
    files_frame(s, ui, dl, 1000.0, 760.0);
    let desk_tcard = ui.bounds_of(kui_files::key(base, "tcard-brand-guidelines"));
    assert(desk_tcard.size.height > mob_tcard.size.height + 15.0);

    // List view hides secondary columns (Modified / Size / Owner) when main_w < 620, shows when >= 620
    s.folder_view = kui_files::FolderViewMode.List;
    files_frame(s, ui, dl, 700.0, 760.0);
    assert(has_node_eid(ui, kui_files::key(base, "col-name")));
    assert(has_node_eid(ui, kui_files::key(base, "col-mod")));
    assert(has_node_eid(ui, kui_files::key(base, "col-size")));
    assert(has_node_eid(ui, kui_files::key(base, "col-owner")));

    files_frame(s, ui, dl, 560.0, 760.0);
    assert(has_node_eid(ui, kui_files::key(base, "col-name")));
    assert(!has_node_eid(ui, kui_files::key(base, "col-mod")));
    assert(!has_node_eid(ui, kui_files::key(base, "col-size")));
    assert(!has_node_eid(ui, kui_files::key(base, "col-owner")));

    // Non-standalone mobile (<680px) renders AppShell mobile sidebar drawer trigger
    var mob_shell = kui_files::new("files-mob");
    let mob_shell_base = kui_files::key(kui_ui::eid_hash("files-mob"), "shell");
    files_frame(mob_shell, ui, dl, 390.0, 760.0);
    assert(has_node_eid(ui, kui_files::key(mob_shell_base, "mobile-open")));

    kui_ui::set_test_clock(false);
}

// 10. Session isolation across `demo(ui)` preview slots
fn test_demo_preview_slot_session_isolation() {
    var ui0 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;
    kui_ui::set_test_clock(true, 1.0);

    let demo_base = kui_ui::eid_hash("files-demo");
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);

    // Mutate slot 0: switch to List view and click Private tab
    assert(kui_ui::click_eid(ui0, kui_files::key(demo_base, "view-list")));
    demo_frame(ui0, dl0);
    assert(kui_ui::click_eid(ui0, kui_files::key(demo_base, "ftab-private")));
    demo_frame(ui0, dl0);
    assert(has_node_eid(ui0, kui_files::key(demo_base, "col-name")));
    assert(!has_node_eid(ui0, kui_files::key(demo_base, "frow-brand-assets")));

    // Slot 1 must remain completely unaffected (Grid view, All tab with Brand assets visible)
    demo_frame(ui1, dl1);
    assert(!has_node_eid(ui1, kui_files::key(demo_base, "col-name")));
    assert(has_node_eid(ui1, kui_files::key(demo_base, "fcard-brand-assets")));

    // Dark mode + Chinese i18n + reduced_motion loading freeze
    kui::set_mode(kui::theme_global_mut(), kui::ThemeMode.Dark);
    ui1.chinese = true;
    ui1.reduced_motion = true;
    var s_zh = kui_files::new("files-zh").with_loading(true);
    files_frame(s_zh, ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl1, "文件"));
    assert(kui_ui::drawlist_has_text(dl1, "工作区存储配额"));
    // Second frame with reduced_motion settled does not spin endlessly on loading shimmer
    files_frame(s_zh, ui1, dl1);
    assert(!ui1.needs_redraw);

    kui::reset_theme();
    kui_ui::set_test_clock(false);
}
