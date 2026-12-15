// Comprehensive parity tests for KUI Pro `folder` (FolderScreen):
//   1. Port of Rust unit test 1: `preset_folders_match_spec_counts_and_formats` + Image artwork & sidebar preset switching
//   2. Port of Rust unit test 2: `scoped_folder_thread_appends_grounded_turn` + multi-turn chat_ed & dynamic `+` threads
//   3. Persistent `instructions_ed` (LongEditor Edit/Save + More -> Project instructions + pro_fold)
//   4. Persistent inline `rename_ed` (folder rename via More, file rename via Preview, Return/Escape/click-outside)
//   5. Dynamic upload (>4 files) & deletion of BOTH uploaded and preset files
//   6. Floating More & Share popovers (zero layout push, click-outside scrim, zero duplicate switch labels, Copy link & timed toast)
//   7. Clickable `"Files"` breadcrumb & `"← Files"` Back button emitting `BackToFiles` + `Navigate("Files")`
//   8. Keyboard shortcuts (`j`/`k`/arrows, `Return`, `Space`, `Backspace`, `c`, `u`, `r`, `Escape`, editor-focus guard)
//   9. Desktop 4-col grid with trailing spacers (5th card col-1 width), 2-col medium, 1-col mobile `<680px` drawer & breadcrumb clearance
//  10. Builders, Loading skeleton grid, Empty folder state, reduced motion, Chinese i18n, and `preview_slot` session isolation.

import std;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.folder;

fn folder_frame(
    s: kui_folder::FolderScreen&,
    ui: kui_ui::Ui&,
    dl: kui_ui::DrawList&,
    w: f32 = 1280.0,
    h: f32 = 820.0,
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
    h: f32 = 820.0,
) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_folder::demo(ui);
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

fn count_drawlist_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var cnt: i64 = 0;
    for t in dl.texts {
        let lo = t.text_offset as i64;
        let hi = (t.text_offset + t.text_len) as i64;
        if lo >= 0 && hi <= dl.text_buf.len && dl.text_buf[lo..hi] == exact {
            cnt += 1;
        }
    }
    cnt
}

fn has_nav_event(evs: const kui_folder::FolderEvent[:], expected: const u8[:]) -> bool {
    for ev in evs {
        let ok = match ev {
            Navigate nv => nv.label == expected,
            _ => false,
        };
        if ok { return true; }
    }
    false
}

fn has_back_event(evs: const kui_folder::FolderEvent[:]) -> bool {
    for ev in evs {
        let ok = match ev {
            BackToFiles => true,
            _ => false,
        };
        if ok { return true; }
    }
    false
}

// 1. Direct port of Rust `preset_folders_match_spec_counts_and_formats` + sidebar preset switching
fn test_preset_folders_match_spec_counts_and_formats() {
    let q3 = kui_folder::preset_files_for_folder("Q3 Campaign");
    assert(q3.len == 5);
    assert(q3[0].name == "Campaign-Brief");
    assert(q3[0].kind == kui_folder::FolderFileKind.Document);
    assert(q3[1].name == "Launch-Plan");
    assert(q3[1].kind == kui_folder::FolderFileKind.Pdf);
    assert(q3[2].name == "Media-Budget");
    assert(q3[2].kind == kui_folder::FolderFileKind.Spreadsheet);

    assert(kui_folder::preset_files_for_folder("Brand assets").len == 3);
    assert(kui_folder::preset_files_for_folder("Hiring").len == 4);
    assert(kui_folder::preset_files_for_folder("Research").len == 2);

    // Format badges and size formatting
    assert(kui_folder::badge(kui_folder::FolderFileKind.Document) == "DOC");
    assert(kui_folder::badge(kui_folder::FolderFileKind.Pdf) == "PDF");
    assert(kui_folder::badge(kui_folder::FolderFileKind.Spreadsheet) == "XLS");
    assert(kui_folder::badge(kui_folder::FolderFileKind.Image) == "IMG");
    assert(kui_folder::badge(kui_folder::FolderFileKind.Code) == "CODE");
    assert(kui_folder::format_size_kb(680) == "680 KB");
    assert(kui_folder::format_size_kb(1840) == "1.8 MB");
    assert(kui_folder::format_size_kb(3240) == "3.2 MB");

    // AppShell sidebar starts with Q3 Campaign active (index 3), panel CLOSED, and never clobbers active_nav to -1
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-preset");
    let base = kui_ui::eid_hash("folder-preset");
    let shell_base = kui_folder::key(base, "shell");

    folder_frame(s, ui, dl);
    assert(s.folder() == "Q3 Campaign");
    assert(s.shell.active_nav == 3);
    assert(!s.shell.panel_open);
    assert(kui_folder::is_panel_none(s.panel_mode));
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Shared folders"));
    assert(kui_ui::drawlist_has_text(dl, "Getting started"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));

    // Idle frame keeps active_nav == 3 (regression check for old active_nav = -1 bug)
    folder_frame(s, ui, dl);
    assert(s.shell.active_nav == 3);

    // Upload a file, then switch to Brand assets via sidebar -> cleanly resets uploaded files & updates active_nav
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "upload-files-btn")));
    folder_frame(s, ui, dl);
    assert(s.files.len == 6 && s.upload_seq == 1);

    // Click "Brand assets" (index 4 in Chat preset -> eid_index(shell_base, 104))
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 104)));
    folder_frame(s, ui, dl);
    assert(s.folder() == "Brand assets");
    assert(s.shell.active_nav == 4);
    assert(s.files.len == 3 && s.upload_seq == 0);
    assert(s.files[0].name == "Logo-System");
    assert(has_nav_event(s.events(), "Brand assets"));
    assert(kui_ui::drawlist_has_text(dl, "Logo-System"));
}

// 2. Direct port of Rust `scoped_folder_thread_appends_grounded_turn` + multi-turn chat_ed & `+` threads
fn test_scoped_folder_thread_appends_grounded_turn() {
    var threads = kui_folder::default_threads("Q3 Campaign");
    let initial_len = threads[0].messages.len;
    assert(initial_len == 2);

    let _, blank_ok = kui_folder::append_prompt_to_thread(threads, 0, "Q3 Campaign", 5, "   ");
    assert(!blank_ok);

    let sent, sent_ok = kui_folder::append_prompt_to_thread(
        threads,
        0,
        "Q3 Campaign",
        5,
        "Check partner budget delta",
    );
    assert(sent_ok && sent == "Check partner budget delta");
    assert(threads[0].messages.len == initial_len + 2);
    let last_msg = threads[0].messages[threads[0].messages.len - 1];
    assert(!last_msg.is_user);
    assert(kui::contains_ci(last_msg.text, "5 files in Q3 Campaign"));

    // Live UI test: open workspace chat, submit MULTIPLE arbitrary prompts via Send & Return, and add new threads via `+`
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 2.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-chat");
    let base = kui_ui::eid_hash("folder-chat");
    folder_frame(s, ui, dl);

    // Open folder assistant via keyboard `c` (focuses chat_ed automatically!)
    kui_ui::press_key(ui, "c");
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_workspace(s.panel_mode));
    assert(s.shell.panel_open);
    assert(ui.is_focused(s.chat_ed.id));

    // Turn 1: type & press Return (InlineMulti submits on plain Return!)
    kui_ui::type_text(ui, "Audit Q3 launch dates");
    folder_frame(s, ui, dl);
    assert(s.chat_ed.value == "Audit Q3 launch dates");
    kui_ui::press_key(ui, "Return");
    folder_frame(s, ui, dl);
    assert(s.threads[0].messages.len == 4);
    assert(s.chat_ed.value.len == 0);
    assert(s.threads[0].messages[2].is_user && s.threads[0].messages[2].text == "Audit Q3 launch dates");
    assert(kui::contains_ci(s.threads[0].messages[3].text, "5 files in Q3 Campaign"));

    // Turn 2: type multiline (Shift+Return inserts newline) & click Send button -> appends 2nd turn (not 1-shot!)
    ui.set_focus(s.chat_ed.id, false);
    kui_ui::type_text(ui, "Line one");
    kui_ui::press_key(ui, "Return", true, false, false);
    kui_ui::type_text(ui, "Line two");
    folder_frame(s, ui, dl);
    assert(kui::contains_ci(s.chat_ed.value, "\n"));
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "send-folder-prompt")));
    folder_frame(s, ui, dl);
    assert(s.threads[0].messages.len == 6);
    assert(s.chat_ed.value.len == 0);

    // Add new folder thread via `+` (`new-fthread`) button
    assert(s.threads.len == 2);
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "new-fthread")));
    folder_frame(s, ui, dl);
    assert(s.threads.len == 3);
    assert(s.active_thread == 2);
    assert(s.threads[2].title == "Q3 Campaign #3");
    assert(kui::contains_ci(s.threads[2].messages[0].text, "5 files in Q3 Campaign"));

    // Switch back to thread 1 and back to thread 2
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "fthread-1")));
    folder_frame(s, ui, dl);
    assert(s.active_thread == 1);
    assert(kui_ui::drawlist_has_text(dl, "Headline variants check"));
}

// 3. Persistent `instructions_ed` (LongEditor Edit/Save + More -> Project instructions)
fn test_project_instructions_editor_and_more_menu_entry() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 4.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-instr");
    let base = kui_ui::eid_hash("folder-instr");
    folder_frame(s, ui, dl);

    // Open More popover and click "Project instructions" -> opens Workspace with instructions editor active & focused!
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "folder-more-btn")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    folder_frame(s, ui, dl);
    assert(s.more_menu_open);

    assert(kui_ui::click_eid(ui, kui_folder::key(base, "menu-instructions")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    folder_frame(s, ui, dl);
    assert(!s.more_menu_open);
    assert(kui_folder::is_panel_workspace(s.panel_mode));
    assert(s.editing_instructions);
    assert(ui.is_focused(s.instructions_ed.id));
    assert(kui_ui::drawlist_has_text(dl, "Save"));

    // Replace instructions via Select All + typing + click Save -> persists & emits UpdateInstructions!
    kui_ui::press_key(ui, "a", false, false, true);
    kui_ui::type_text(ui, "Always cite Q3 budget cap and legal sign-off.");
    folder_frame(s, ui, dl);
    assert(s.instructions_ed.value == "Always cite Q3 budget cap and legal sign-off.");

    assert(kui_ui::click_eid(ui, kui_folder::key(base, "toggle-instr-edit")));
    folder_frame(s, ui, dl);
    assert(!s.editing_instructions);
    assert(s.instructions == "Always cite Q3 budget cap and legal sign-off.");
    var saw_upd = false;
    for ev in s.events() {
        let ok = match ev {
            UpdateInstructions u => u.text == "Always cite Q3 budget cap and legal sign-off.",
            _ => false,
        };
        if ok { saw_upd = true; }
    }
    assert(saw_upd);
    assert(kui_ui::drawlist_has_text(dl, "Edit"));
    assert(kui_ui::drawlist_has_text(dl, "Always cite Q3 budget cap and legal sign-off."));
}

// 4. Persistent inline `rename_ed` on folder title AND file cards / File Preview
fn test_inline_rename_folder_and_file() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 6.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-rename");
    let base = kui_ui::eid_hash("folder-rename");
    folder_frame(s, ui, dl);

    // Rename folder via More -> "Rename folder"
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "folder-more-btn")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    folder_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "menu-rename-folder")));
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_folder(s.renaming));
    assert(ui.is_focused(s.rename_ed.id));
    assert(s.rename_ed.select_all);

    // Type replacement (replaces selected text) & press Escape -> cancels without changing name
    kui_ui::type_text(ui, "Abandoned-Name");
    folder_frame(s, ui, dl);
    kui_ui::press_key(ui, "Escape");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_none(s.renaming));
    assert(s.folder() == "Q3 Campaign");

    // Rename folder via keyboard `r` (no file selected) and commit with Return
    kui_ui::press_key(ui, "r");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_folder(s.renaming));
    kui_ui::type_text(ui, "Q4 Launch");
    folder_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_none(s.renaming));
    assert(s.folder() == "Q4 Launch");
    var saw_rn_folder = false;
    for ev in s.events() {
        let ok = match ev {
            RenameFolder rf => rf.name == "Q4 Launch",
            _ => false,
        };
        if ok { saw_rn_folder = true; }
    }
    assert(saw_rn_folder);
    assert(kui_ui::drawlist_has_text(dl, "Q4 Launch"));

    // Click Campaign-Brief card to open File Preview, click "Rename" button, type "Exec-Brief", press Return
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "file-card-campaign-brief")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_preview_of(s.panel_mode, "campaign-brief"));

    assert(kui_ui::click_eid(ui, kui_folder::key(base, "ql-rn-file")));
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_file(s.renaming, "campaign-brief"));
    assert(ui.is_focused(s.rename_ed.id));

    kui_ui::type_text(ui, "Exec-Brief");
    folder_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_none(s.renaming));
    assert(s.files[0].name == "Exec-Brief");
    var saw_rn_file = false;
    for ev in s.events() {
        let ok = match ev {
            RenameFile rf => rf.id == "campaign-brief" && rf.name == "Exec-Brief",
            _ => false,
        };
        if ok { saw_rn_file = true; }
    }
    // Also test clicking outside active rename_ed commits the rename!
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "ql-rn-file")));
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_file(s.renaming, "campaign-brief"));
    kui_ui::type_text(ui, "Brief-Final");
    folder_frame(s, ui, dl);
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 500.0, y: 700.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 500.0, y: 700.0, button: 1, clicks: 1, .. }, "");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_none(s.renaming));
    assert(s.files[0].name == "Brief-Final");

    // Closing inspector via AppShell's fold-panel button resets panel_mode to None
    let shell_base = kui_folder::key(base, "shell");
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "fold-panel")));
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_none(s.panel_mode) && !s.shell.panel_open);
}

// 5. Dynamic upload (>4 files) & deletion of BOTH uploaded and preset files
fn test_upload_many_and_delete_uploaded_and_preset_files() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-up");
    let base = kui_ui::eid_hash("folder-up");
    folder_frame(s, ui, dl);
    assert(s.files.len == 5);

    // Upload 5 files (exceeding old 4-file cap!)
    for _ in 0..5 {
        assert(kui_ui::click_eid(ui, kui_folder::key(base, "upload-files-btn")));
        folder_frame(s, ui, dl);
    }
    assert(s.files.len == 10);
    assert(s.files[0].id == "upload-5" && s.files[0].name == "Creative-Assets-5");
    assert(s.files[4].id == "upload-1" && s.files[4].name == "Creative-Assets");

    // Open preview on uploaded file `upload-5` and DELETE it (regression check for old f_idx < 100 bug!)
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "file-card-upload-5")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_preview_of(s.panel_mode, "upload-5"));

    assert(kui_ui::click_eid(ui, kui_folder::key(base, "ql-del-file")));
    folder_frame(s, ui, dl);
    assert(s.files.len == 9);
    assert(s.find_file_idx("upload-5") < 0);
    assert(kui_folder::is_panel_none(s.panel_mode));
    var saw_del_up = false;
    for ev in s.events() {
        let ok = match ev {
            DeleteFile df => df.id == "upload-5",
            _ => false,
        };
        if ok { saw_del_up = true; }
    }
    assert(saw_del_up);

    // Also delete a preset file (`launch-plan`)
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "file-card-launch-plan")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    folder_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "ql-del-file")));
    folder_frame(s, ui, dl);
    assert(s.files.len == 8);
    assert(s.find_file_idx("launch-plan") < 0);
}

// 6. Floating More & Share popovers (zero layout push, scrim dismiss, ZERO duplicate switch labels, Copy link & timed toast)
fn test_floating_more_and_share_popovers_zero_duplicate_labels() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 15.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-pop");
    let base = kui_ui::eid_hash("folder-pop");
    folder_frame(s, ui, dl);

    // Record baseline Y position of first file card before opening popovers
    let card0_id = kui_folder::key(base, "file-card-campaign-brief");
    let base_y = ui.bounds_of(card0_id).origin.y;
    assert(base_y > 80.0);

    // Open More popover -> floating overlay MUST NOT shift file card down!
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "folder-more-btn")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    folder_frame(s, ui, dl);
    assert(s.more_menu_open);
    assert(abs(ui.bounds_of(card0_id).origin.y - base_y) < 0.5);
    assert(kui_ui::drawlist_has_text(dl, "Project instructions"));
    assert(kui_ui::drawlist_has_text(dl, "Rename folder"));

    // Click outside on the page scrim -> closes More popover!
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 400.0, y: 600.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 400.0, y: 600.0, button: 1, clicks: 1, .. }, "");
    folder_frame(s, ui, dl);
    assert(!s.more_menu_open);

    // Open Share popover -> floating overlay MUST NOT shift file card down!
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "share-folder-btn")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    folder_frame(s, ui, dl);
    assert(s.share_menu_open);
    assert(abs(ui.bounds_of(card0_id).origin.y - base_y) < 0.5);

    // ZERO duplicate switch labels inside Share popover (`pro_switch_aria` renders no visible label text!)
    assert(count_drawlist_text(dl, "Share with workspace") == 0);
    assert(count_drawlist_text(dl, "Share with Acme") == 1);
    assert(count_drawlist_text(dl, "Notion · Launch wiki") == 1);
    assert(count_drawlist_text(dl, "Notion") == 0);
    assert(count_drawlist_text(dl, "Google Drive · Creative assets") == 1);
    assert(count_drawlist_text(dl, "Google Drive") == 0);

    // Toggle workspace share switch & Notion source switch -> stays open and updates state
    assert(s.shared && s.sources[0].connected);
    assert(kui_ui::click_eid(ui, kui_folder::share_ws_switch_eid("folder-pop")));
    folder_frame(s, ui, dl);
    assert(!s.shared && s.share_menu_open);

    assert(kui_ui::click_eid(ui, kui_folder::share_src_switch_eid("folder-pop", 0)));
    folder_frame(s, ui, dl);
    assert(!s.sources[0].connected && s.share_menu_open);

    // Click "Copy folder link" -> closes Share popover, emits ShareFolder, writes clipboard, shows timed toast!
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "copy-folder-link")));
    folder_frame(s, ui, dl);
    assert(!s.share_menu_open);
    var saw_share = false;
    for ev in s.events() {
        let ok = match ev {
            ShareFolder sf => sf.name == "Q3 Campaign",
            _ => false,
        };
        if ok { saw_share = true; }
    }
    assert(saw_share);
    assert(kui::contains_ci(kui::clipboard_read(ui), "Q3 Campaign"));
    // Advance clock into visible phase -> toast animates in and displays text!
    kui_ui::advance_test_clock(0.25);
    folder_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Folder link copied"));

    // Timed toast auto-dismisses after 2.60s!
    kui_ui::advance_test_clock(2.60);
    folder_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Folder link copied"));

    // Open More, then click Share trigger directly -> cleanly switches from More to Share!
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "folder-more-btn")));
    folder_frame(s, ui, dl);
    assert(s.more_menu_open && !s.share_menu_open);
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "share-folder-btn")));
    folder_frame(s, ui, dl);
    assert(!s.more_menu_open && s.share_menu_open);
}

// 7. Clickable `"Files"` breadcrumb & `"← Files"` Back button + Keyboard shortcuts
fn test_breadcrumbs_and_keyboard_shortcuts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-kb");
    let base = kui_ui::eid_hash("folder-kb");
    folder_frame(s, ui, dl);

    // Click "Files" breadcrumb -> BackToFiles + Navigate("Files")
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "crumb-files")));
    folder_frame(s, ui, dl);
    assert(has_back_event(s.events()) && has_nav_event(s.events(), "Files"));

    // Click "← Files" Back button -> BackToFiles + Navigate("Files")
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "back-files")));
    folder_frame(s, ui, dl);
    assert(has_back_event(s.events()) && has_nav_event(s.events(), "Files"));

    // Backspace shortcut -> BackToFiles + Navigate("Files")
    ui.clear_focus();
    kui_ui::press_key(ui, "Backspace");
    folder_frame(s, ui, dl);
    assert(has_back_event(s.events()) && has_nav_event(s.events(), "Files"));

    // `j` selects first file (`campaign-brief`), second `j` moves to `launch-plan`, `k` moves back
    kui_ui::press_key(ui, "j");
    folder_frame(s, ui, dl);
    assert(s.selected_file == "campaign-brief");
    kui_ui::press_key(ui, "j");
    folder_frame(s, ui, dl);
    assert(s.selected_file == "launch-plan");
    kui_ui::press_key(ui, "k");
    folder_frame(s, ui, dl);
    assert(s.selected_file == "campaign-brief");

    // `Space` toggles FilePreview OPEN, second `Space` toggles it CLOSED!
    kui_ui::press_key(ui, "Space");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_preview_of(s.panel_mode, "campaign-brief"));
    kui_ui::press_key(ui, "Space");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_none(s.panel_mode));

    // `Return` opens FilePreview + emits OpenFile
    kui_ui::press_key(ui, "Return");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_preview_of(s.panel_mode, "campaign-brief"));
    var saw_open = false;
    for ev in s.events() {
        let ok = match ev {
            OpenFile of => of.name == "Campaign-Brief",
            _ => false,
        };
        if ok { saw_open = true; }
    }
    assert(saw_open);

    // `Escape` closes inspector panel
    kui_ui::press_key(ui, "Escape");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_panel_none(s.panel_mode));

    // `u` uploads a new file and selects it
    let before_n = s.files.len;
    kui_ui::press_key(ui, "u");
    folder_frame(s, ui, dl);
    assert(s.files.len == before_n + 1);
    assert(s.selected_file == "upload-1");

    // `r` starts renaming the selected file (`upload-1`); typing `u` while focused in rename_ed does NOT upload!
    kui_ui::press_key(ui, "r");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_file(s.renaming, "upload-1"));
    kui_ui::press_key(ui, "u");
    folder_frame(s, ui, dl);
    assert(s.files.len == before_n + 1);

    // Escape cancels rename
    kui_ui::press_key(ui, "Escape");
    folder_frame(s, ui, dl);
    assert(kui_folder::is_renaming_none(s.renaming));
}

// 8. Responsive desktop 4-col (with trailing filler spacers), medium 2-col, mobile 1-col + breadcrumb clearance + Image kind
fn test_responsive_grid_layout_and_image_kind() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-grid");
    let base = kui_ui::eid_hash("folder-grid");

    // Desktop 1280x820 -> 4 columns; 5th card (`results-q2`) MUST sit in column 1 of row 2 with SAME width as card 0!
    folder_frame(s, ui, dl, 1280.0, 820.0);
    let b0 = ui.bounds_of(kui_folder::key(base, "file-card-campaign-brief"));
    let b1 = ui.bounds_of(kui_folder::key(base, "file-card-launch-plan"));
    let b3 = ui.bounds_of(kui_folder::key(base, "file-card-ad-copy"));
    let b4 = ui.bounds_of(kui_folder::key(base, "file-card-results-q2"));
    assert(b0.size.width > 120.0);
    assert(abs(b0.origin.y - b1.origin.y) < 1.0 && abs(b0.origin.y - b3.origin.y) < 1.0);
    assert(b4.origin.y > b0.origin.y + 100.0);
    assert(abs(b4.origin.x - b0.origin.x) < 1.5);
    assert(abs(b4.size.width - b0.size.width) < 1.5);

    // Mobile 390x844 -> 1 column, breadcrumb pl(50) clears mobile drawer button, <680px mobile drawer opens
    folder_frame(s, ui, dl, 390.0, 844.0);
    folder_frame(s, ui, dl, 390.0, 844.0);
    let m0 = ui.bounds_of(kui_folder::key(base, "file-card-campaign-brief"));
    let m1 = ui.bounds_of(kui_folder::key(base, "file-card-launch-plan"));
    assert(m0.size.width > 280.0);
    assert(abs(m0.origin.x - m1.origin.x) < 1.5);
    assert(m1.origin.y > m0.origin.y + 100.0);
    // Desktop preview card is taller (148px frame + text) than mobile (128px frame + text)
    assert(b0.size.height - m0.size.height > 15.0);
    // Mobile header action buttons stay aligned on the same row as the More button
    let mob_more_b = ui.bounds_of(kui_folder::key(base, "folder-more-btn"));
    let mob_up_b = ui.bounds_of(kui_folder::key(base, "upload-files-btn"));
    assert(abs(mob_more_b.origin.y - mob_up_b.origin.y) < 2.0);
    let crumb_files_b = ui.bounds_of(kui_folder::key(base, "crumb-files"));
    assert(crumb_files_b.origin.x >= 50.0);
    // Open <680px mobile sidebar drawer via AppShell mobile-open button
    let shell_base = kui_folder::key(base, "shell");
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "mobile-open")));
    folder_frame(s, ui, dl, 390.0, 844.0);
    kui_ui::advance_test_clock(0.30);
    folder_frame(s, ui, dl, 390.0, 844.0);
    assert(s.shell.mobile_side_open);
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    kui_ui::press_key(ui, "Escape");
    folder_frame(s, ui, dl, 390.0, 844.0);
    assert(!s.shell.mobile_side_open);

    // Standalone 500px -> 2 columns
    var s2 = kui_folder::new("folder-mid").with_standalone(true);
    let base2 = kui_ui::eid_hash("folder-mid");
    folder_frame(s2, ui, dl, 500.0, 800.0);
    let c0 = ui.bounds_of(kui_folder::key(base2, "file-card-campaign-brief"));
    let c1 = ui.bounds_of(kui_folder::key(base2, "file-card-launch-plan"));
    let c2 = ui.bounds_of(kui_folder::key(base2, "file-card-media-budget"));
    assert(abs(c0.origin.y - c1.origin.y) < 1.0);
    assert(c2.origin.y > c0.origin.y + 100.0);

    // Custom Image & Code files via with_files render IMG & CODE badges cleanly
    let custom_files: kui_folder::FolderFileItem[2] = [
        kui_folder::folder_file_new("hero-shot", "Hero-Shot", kui_folder::FolderFileKind.Image, "Just now")
            .with_details(2450, "Maya Lin")
            .with_excerpt("High-res landing hero banner."),
        kui_folder::folder_file_new("sdk-example", "SDK-Example", kui_folder::FolderFileKind.Code, "Today")
            .with_details(120, "Alex Morgan"),
    ];
    var s_img = kui_folder::new("folder-img")
        .with_standalone(true)
        .with_workspace("Northwind")
        .with_user("Maya Lin", "maya@northwind.io")
        .with_instructions("Focus on visual asset QA.")
        .with_files(custom_files);
    folder_frame(s_img, ui, dl, 900.0, 700.0);
    assert(s_img.workspace() == "Northwind");
    assert(kui_ui::drawlist_has_text(dl, "IMG"));
    assert(kui_ui::drawlist_has_text(dl, "CODE"));
    assert(kui_ui::drawlist_has_text(dl, "Hero-Shot"));
}

// 9. Loading skeleton grid, Empty folder state, More clear/restore, Chinese i18n, and `preview_slot` session isolation
fn test_loading_empty_i18n_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 40.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_folder::new("folder-states").with_loading(true);
    let base = kui_ui::eid_hash("folder-states");
    assert(s.is_loading());

    // Loading state renders skeleton grid without file cards and requests animation frames (until reduced_motion)
    folder_frame(s, ui, dl);
    assert(!has_node_eid(ui, kui_folder::key(base, "file-card-campaign-brief")));
    assert(kui_ui::drawlist_has_text(dl, "Q3 Campaign"));

    ui.reduced_motion = true;
    folder_frame(s, ui, dl);
    ui.reduced_motion = false;

    // Switch to Empty state -> renders "No files yet" + working "Work in folder" CTA
    s.set_loading(false);
    s.set_empty(true);
    assert(!s.is_loading() && s.is_empty());
    folder_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No files yet"));
    assert(has_node_eid(ui, kui_folder::key(base, "empty-work-in-folder")));

    // Click More -> "Restore sample files" restores Q3 Campaign's 5 files!
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "folder-more-btn")));
    folder_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    folder_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Restore sample files"));
    assert(kui_ui::click_eid(ui, kui_folder::key(base, "menu-toggle-empty")));
    folder_frame(s, ui, dl);
    assert(!s.is_empty() && s.files.len == 5);
    assert(kui_ui::drawlist_has_text(dl, "Campaign-Brief"));

    // Chinese i18n check
    ui.chinese = true;
    folder_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "上传文件"));
    assert(kui_ui::drawlist_has_text(dl, "共享"));
    ui.chinese = false;

    // Session isolation across preview_slot 0 and preview_slot 1 via demo(ui)
    var ui0 = kui_ui::Ui { .. };
    var ui1 = kui_ui::Ui { .. };
    var dl0 = kui_ui::DrawList { .. };
    var dl1 = kui_ui::DrawList { .. };
    kui::init(ui0);
    kui::init(ui1);
    ui0.preview_slot = 0;
    ui1.preview_slot = 1;

    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    let demo_base = kui_ui::eid_hash("folder");

    // Mutate slot 0 by uploading a file; slot 1 MUST remain untouched with 5 files!
    assert(kui_ui::click_eid(ui0, kui_folder::key(demo_base, "upload-files-btn")));
    demo_frame(ui0, dl0);
    demo_frame(ui1, dl1);
    assert(kui_ui::drawlist_has_text(dl0, "Creative-Assets"));
    assert(!kui_ui::drawlist_has_text(dl1, "Creative-Assets"));
}
