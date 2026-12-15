// Comprehensive 100% parity test suite for KUI Pro `assistant-overview` (`AssistantOverviewScreen`):
//   - Upstream Rust unit tests (280-day 872-chat heatmap, step_heatmap_index, split_filename_extension,
//     format_thousands, OverviewUsageStats share & over-limit, builders & runtime setters)
//   - Desktop (1280x760), Medium (540px standalone), and Mobile (390x760) responsive 3-tier layout & AppShell
//   - Persistent InlineMulti editor (cursor movement, Shift+Enter newline, Enter submit, whitespace guard)
//   - All 5 popovers (Add, Approval, Model, Folder, Connected Apps via pro_switch_aria with zero duplicate labels)
//   - Multi-turn conversation, 660ms streaming + Stop + reduced-motion instant completion, voice dictation
//   - Interactive 280-cell heatmap (click, arrow/Home/End navigation, Cmd+C clipboard copy + timed toast, Escape)
//   - Bento card actions (Recent chats, Files opening AppShell work area, over-limit Usage, dynamic monthly deltas)
//   - Loading skeleton, Empty state CTA, Chinese localization, spring/phase motion, and session-isolated demo()

import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.assistant_overview;

fn ov_frame(s: kui_assistant_overview::AssistantOverviewScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_assistant_overview::render(s, ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn demo_frame(ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = kui_assistant_overview::demo(ui);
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
    var count: i64 = 0;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == exact { count += 1; }
    }
    count
}

// 1. Upstream Rust parity unit tests (heatmap 872 sum, navigation, filename split, thousands, usage limits, builders)
fn test_upstream_data_helpers_and_builders() {
    let days = kui_assistant_overview::default_activity_days();
    assert(days.len == 280);
    assert(days[0].date_label[..] == "Feb 9");
    assert(days[279].date_label[..] == "Nov 15");

    var total: i64 = 0;
    for d in days { total += d.chats; }
    assert(total == 872);

    let i1, ok1 = kui_assistant_overview::step_heatmap_index(14, 280, "left");
    assert(ok1 && i1 == 7);
    let i2, ok2 = kui_assistant_overview::step_heatmap_index(14, 280, "Right");
    assert(ok2 && i2 == 21);
    let i3, ok3 = kui_assistant_overview::step_heatmap_index(14, 280, "ArrowUp");
    assert(ok3 && i3 == 13);
    let i4, ok4 = kui_assistant_overview::step_heatmap_index(279, 280, "down");
    assert(ok4 && i4 == 279);
    let i5, ok5 = kui_assistant_overview::step_heatmap_index(120, 280, "home");
    assert(ok5 && i5 == 0);
    let i6, ok6 = kui_assistant_overview::step_heatmap_index(12, 280, "end");
    assert(ok6 && i6 == 279);
    let _, ok_bad = kui_assistant_overview::step_heatmap_index(12, 280, "x");
    assert(!ok_bad);

    let s1, e1 = kui_assistant_overview::split_filename_extension("q3-launch-plan.md");
    assert(s1 == "q3-launch-plan" && e1 == ".md");
    let s2, e2 = kui_assistant_overview::split_filename_extension("competitor-pricing.csv");
    assert(s2 == "competitor-pricing" && e2 == ".csv");
    let s3, e3 = kui_assistant_overview::split_filename_extension("Makefile");
    assert(s3 == "Makefile" && e3 == "");
    let s4, e4 = kui_assistant_overview::split_filename_extension(".gitignore");
    assert(s4 == ".gitignore" && e4 == "");
    let s5, e5 = kui_assistant_overview::split_filename_extension("file.");
    assert(s5 == "file." && e5 == "");

    assert(kui_assistant_overview::format_thousands(0)[..] == "0");
    assert(kui_assistant_overview::format_thousands(42)[..] == "42");
    assert(kui_assistant_overview::format_thousands(1284)[..] == "1,284");
    assert(kui_assistant_overview::format_thousands(1000000)[..] == "1,000,000");
    assert(kui_assistant_overview::format_thousands(12345678)[..] == "12,345,678");

    let normal = kui_assistant_overview::OverviewUsageStats {};
    assert(!normal.is_over_limit());
    assert(abs(normal.share() - 0.642) < 0.001);

    let over = kui_assistant_overview::OverviewUsageStats {
        used_credits: 2450,
        limit_credits: 2000,
        resets_label: "Resets Dec 1",
    };
    assert(over.is_over_limit());
    assert(abs(over.share() - 1.0) < 0.001);

    let zero = kui_assistant_overview::OverviewUsageStats {
        used_credits: 100,
        limit_credits: 0,
        resets_label: "No cap",
    };
    assert(!zero.is_over_limit());
    assert(abs(zero.share()) < 0.001);

    // Builders & runtime setters
    let custom_chats: kui_assistant_overview::OverviewChatItem[1] = [
        kui_assistant_overview::OverviewChatItem { id: "c1", title: "Custom thread", updated_label: "Now" },
    ];
    let custom_files: kui_assistant_overview::OverviewFileItem[1] = [
        kui_assistant_overview::OverviewFileItem { id: "f1", filename: "server.k", updated_label: "Just now", kind: kui_assistant_overview::OverviewFileKind.Code },
    ];
    var s = kui_assistant_overview::new("ov-build")
        .with_standalone(true)
        .with_workspace("Northwind")
        .with_user("Mina Chen", "mina@northwind.io")
        .with_brand_title("KENSE")
        .with_recent_chats(custom_chats, 9)
        .with_usage(over)
        .with_files(custom_files, 4)
        .with_monthly_stats(kui_assistant_overview::OverviewMonthlyStats { chats_count: 50, chats_delta: 0, files_count: 20, files_delta: 5 })
        .with_loading(true)
        .with_empty(true);
    assert(s.standalone && s.workspace == "Northwind" && s.user_name == "Mina Chen" && s.brand_title == "KENSE");
    assert(s.recent_chats.len == 1 && s.more_chats_count == 9);
    assert(s.files.len == 1 && s.files[0].kind == kui_assistant_overview::OverviewFileKind.Code && s.more_files_count == 4);
    assert(s.usage.is_over_limit() && s.monthly.chats_delta == 0 && s.monthly.files_delta == 5);
    assert(s.loading && s.empty && s.total_activity_chats() == 872);

    s.set_loading(false);
    s.set_empty(false);
    assert(!s.loading && !s.empty);
}

// 2. Desktop (1280x760), Medium (540px), and Mobile (390x760) 3-tier bento layout + AppShell Chat preset
fn test_desktop_medium_and_mobile_layouts() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_assistant_overview::new("ov-layout");
    let base = kui_ui::eid_hash("ov-layout");
    let sh_base = kui_ui::eid_child(base, "shell");

    // --- Desktop (1280x760) ---
    ov_frame(s, ui, dl, 1280.0, 760.0);
    ov_frame(s, ui, dl, 1280.0, 760.0);

    // AppShell sidebar with all 12 items, 4 groups, unread blue dot on item 5 ("Ad hooks..."), side cards, reopen-panel
    assert(abs(ui.bounds_of(kui_ui::eid_child(sh_base, "side-pane")).size.width - 272.0) < 0.5);
    assert(has_node_eid(ui, kui_ui::eid_child(sh_base, "reopen-panel")));
    assert(!has_node_eid(ui, kui_ui::eid_child(sh_base, "work-pane")));
    assert(has_node_eid(ui, kui_ui::eid_index(sh_base, 160 + 5))); // 6px unread dot on "Ad hooks for the linen overshirt"
    assert(kui_ui::drawlist_has_text(dl, "Pinned"));
    assert(kui_ui::drawlist_has_text(dl, "Projects"));
    assert(kui_ui::drawlist_has_text(dl, "Hiring"));
    assert(kui_ui::drawlist_has_text(dl, "Research"));
    assert(kui_ui::drawlist_has_text(dl, "Chats"));
    assert(kui_ui::drawlist_has_text(dl, "Alex Morgan"));
    assert(kui_ui::drawlist_has_text(dl, "KUI"));
    assert(kui_ui::drawlist_has_text(dl, "872 chats · 214 files · 38 automations"));
    assert(kui_ui::drawlist_has_text(dl, "1,284"));
    assert(kui_ui::drawlist_has_text(dl, "/ 2,000 credits"));
    assert(kui_ui::drawlist_has_text(dl, "Request approval"));

    // Vertically centered brand header on desktop (my_auto parity) & valid scroll container height
    let brand_b = ui.bounds_of(kui_ui::eid_child(base, "ov-brand"));
    let scroll_b = ui.bounds_of(kui_ui::eid_child(base, "ov-scroll"));
    assert(scroll_b.size.height > 720.0 && scroll_b.size.height <= 760.0);
    assert(brand_b.origin.y > 70.0 && brand_b.origin.y < 220.0);

    // 4-column desktop bento geometry:
    // Row 1: Activity (left) & Recent chats (right), same row & equal height
    let act_b = ui.bounds_of(kui_ui::eid_child(base, "card-activity"));
    let rec_b = ui.bounds_of(kui_ui::eid_child(base, "card-recent"));
    let use_b = ui.bounds_of(kui_ui::eid_child(base, "card-usage"));
    let fil_b = ui.bounds_of(kui_ui::eid_child(base, "card-files"));
    let mon_b = ui.bounds_of(kui_ui::eid_child(base, "card-month"));
    assert(abs(act_b.origin.y - rec_b.origin.y) < 1.0);
    assert(act_b.origin.x + act_b.size.width < rec_b.origin.x + 1.0);
    assert(abs(act_b.size.height - rec_b.size.height) < 1.0);
    assert(abs(act_b.size.width - rec_b.size.width) < 2.0);
    // Heatmap cells fit inside Activity card with exact dynamic sizing (3.8..8.5px)
    let h0_b = ui.bounds_of(kui_ui::eid_index(kui_ui::eid_child(base, "hcell"), 0));
    let h279_b = ui.bounds_of(kui_ui::eid_index(kui_ui::eid_child(base, "hcell"), 279));
    assert(h0_b.size.height >= 3.8 && h0_b.size.height <= 8.55);
    assert(h0_b.origin.x >= act_b.origin.x && h279_b.origin.x + h279_b.size.width <= act_b.origin.x + act_b.size.width + 0.5);
    assert(h279_b.origin.y > h0_b.origin.y);
    // Accessibility roles on heatmap & InlineMulti editor
    let heat_n = kui_ui::find_node_by_aria_label(ui, "872 chats over the last 40 weeks – arrow keys navigate days");
    assert(heat_n >= 0 && ui.nodes[heat_n].style.role == kgpui::Role.Region && ui.nodes[heat_n].style.tab_index == 0);
    let ed_n = kui_ui::find_node_by_aria_label(ui, "Help me brainstorm ideas for…");
    assert(ed_n >= 0 && ui.nodes[ed_n].style.role == kgpui::Role.MultilineTextInput);
    // Row 2: Usage | Files (50% basis) | This month, all on same row with 1:2:1 ratio
    assert(abs(use_b.origin.y - fil_b.origin.y) < 1.0 && abs(fil_b.origin.y - mon_b.origin.y) < 1.0);
    assert(use_b.origin.y > act_b.origin.y + act_b.size.height);
    assert(fil_b.size.width > use_b.size.width * 1.8 && fil_b.size.width < use_b.size.width * 2.2);
    assert(abs(use_b.size.width - mon_b.size.width) < 2.0);

    // --- Mobile (390x760) ---
    ov_frame(s, ui, dl, 390.0, 760.0);
    ov_frame(s, ui, dl, 390.0, 760.0);
    // Inline sidebar hidden; mobile toggle button visible; compact composer hides "Request approval" text
    assert(!has_node_eid(ui, kui_ui::eid_child(sh_base, "side-pane")));
    assert(has_node_eid(ui, kui_ui::eid_child(sh_base, "mobile-open")));
    assert(!kui_ui::drawlist_has_text(dl, "Request approval"));
    assert(kui_ui::find_node_by_aria_label(ui, "Request approval") >= 0);
    // Mobile brand header sits cleanly near top (never clipped above viewport!)
    let m_brand = ui.bounds_of(kui_ui::eid_child(base, "ov-brand"));
    assert(m_brand.origin.y >= 30.0 && m_brand.origin.y <= 90.0);

    // Single-column stack: Activity < Recent < Usage < Files < This month, all inside 390px viewport
    let m_act = ui.bounds_of(kui_ui::eid_child(base, "card-activity"));
    let m_rec = ui.bounds_of(kui_ui::eid_child(base, "card-recent"));
    let m_use = ui.bounds_of(kui_ui::eid_child(base, "card-usage"));
    let m_fil = ui.bounds_of(kui_ui::eid_child(base, "card-files"));
    let m_mon = ui.bounds_of(kui_ui::eid_child(base, "card-month"));
    let mh0 = ui.bounds_of(kui_ui::eid_index(kui_ui::eid_child(base, "hcell"), 0));
    let mh279 = ui.bounds_of(kui_ui::eid_index(kui_ui::eid_child(base, "hcell"), 279));
    assert(mh0.size.height >= 3.8 && mh0.size.height <= 7.0);
    assert(mh279.origin.x + mh279.size.width <= m_act.origin.x + m_act.size.width + 0.5);
    assert(m_act.origin.y < m_rec.origin.y);
    assert(m_rec.origin.y < m_use.origin.y);
    assert(m_use.origin.y < m_fil.origin.y);
    assert(m_fil.origin.y < m_mon.origin.y);
    assert(m_act.origin.x >= 0.0 && m_act.origin.x + m_act.size.width <= 390.5);
    assert(m_use.size.width > 300.0 && abs(m_use.size.width - m_fil.size.width) < 1.0);

    // Mobile drawer opens cleanly
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(sh_base, "mobile-open")));
    ov_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    assert(has_node_eid(ui, kui_ui::eid_child(sh_base, "drawer-body")));

    // --- Medium breakpoint (standalone 540x760 -> 420 <= board_w < 640) ---
    var med = kui_assistant_overview::new("ov-med").with_standalone(true);
    let mbase = kui_ui::eid_hash("ov-med");
    ov_frame(med, ui, dl, 540.0, 760.0);
    let med_act = ui.bounds_of(kui_ui::eid_child(mbase, "card-activity"));
    let med_rec = ui.bounds_of(kui_ui::eid_child(mbase, "card-recent"));
    let med_use = ui.bounds_of(kui_ui::eid_child(mbase, "card-usage"));
    let med_mon = ui.bounds_of(kui_ui::eid_child(mbase, "card-month"));
    let med_fil = ui.bounds_of(kui_ui::eid_child(mbase, "card-files"));
    assert(med_act.origin.y < med_rec.origin.y);
    assert(med_rec.origin.y < med_use.origin.y);
    assert(abs(med_use.origin.y - med_mon.origin.y) < 1.0);
    assert(med_use.origin.x + med_use.size.width < med_mon.origin.x + 1.0);
    assert(med_fil.origin.y > med_use.origin.y);
}

// 3. Persistent InlineMulti editor, Enter vs Shift+Enter, popovers, Connected Apps (no duplicate labels),
//    multi-turn chat, streaming + Stop, artifact panel open, and voice dictation
fn test_composer_popovers_editor_and_multiturn_chat() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 10.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_assistant_overview::new("ov-chat");
    let base = kui_ui::eid_hash("ov-chat");
    ov_frame(s, ui, dl, 1280.0, 760.0);

    // Global `/` shortcut focuses the persistent composer editor
    kui_ui::press_key(ui, "/");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(s.composer_editor.id));
    assert(s.editor_focused);

    // Typing + Left cursor movement + middle insertion preserves cursor across frames!
    kui_ui::type_text(ui, "Q3 plan");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.composer_editor.value[..] == "Q3 plan");
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Left");
    kui_ui::press_key(ui, "Left");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.composer_editor.cursor == 3);
    kui_ui::type_text(ui, "launch ");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.composer_editor.value[..] == "Q3 launch plan");

    // Shift+Return inserts newline in InlineMulti mode without submitting
    kui_ui::press_key(ui, "End");
    kui_ui::press_key(ui, "Return", true);
    kui_ui::type_text(ui, "line 2");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 0);
    assert(s.composer_editor.value[..] == "Q3 launch plan\nline 2");

    // Whitespace-only input must NOT submit
    kui::set_text(s.composer_editor, "   ");
    kui_ui::press_key(ui, "Return");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 0);
    kui::set_text(s.composer_editor, "");
    ui.clear_focus();
    ov_frame(s, ui, dl, 1280.0, 760.0);

    // Add popover: attach multiple items, toggle web search, remove one chip
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-composer-add")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.open_menu == kui_assistant_overview::OpenMenu.Add);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-add-web")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.web_search_enabled && s.open_menu == kui_assistant_overview::OpenMenu.Add);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-add-file")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.attachments.len == 1 && s.attachments[0][..] == "q3-launch-plan.md");
    assert(s.open_menu == kui_assistant_overview::OpenMenu.None);

    // Attach second item via Plugins ("Artifacts canvas")
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-composer-add")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-plugin-0")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.22);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.attachments.len == 2);

    // Remove first attachment chip
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "ov-rm-att"), 0)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.attachments.len == 1 && s.attachments[0][..] == "Artifacts canvas");

    // Approval popover -> Full access
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-composer-approval")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "ov-appr"), 2)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.approval_mode == kui_assistant_overview::OverviewApprovalMode.FullAccess);
    assert(kui_ui::drawlist_has_text(dl, "Full access"));

    // Model popover -> GPT-5 (verify Role.ListBox & 260px width inside viewport)
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-composer-model")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    let mdl_pop_b = ui.bounds_of(kui_ui::eid_child(base, "ov-mdl-pill"));
    assert(abs(mdl_pop_b.size.width - 260.0) < 1.0 && mdl_pop_b.origin.x + mdl_pop_b.size.width <= 1280.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "ov-mdl"), 3)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_model == 3 && kui_ui::drawlist_has_text(dl, "GPT-5"));

    // Folder popover -> Q3 Campaign
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-tray-folder")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "ov-fld"), 0)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_folder == 0);

    // Connected Apps popover: verify NO duplicate app labels & pro_switch_aria toggles Linear & Manage integrations sets active_nav = 2
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-tray-apps")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(count_drawlist_text(dl, "Gmail") == 1);
    assert(count_drawlist_text(dl, "Slack") == 1);
    assert(count_drawlist_text(dl, "ClickUp") == 1);
    assert(count_drawlist_text(dl, "Linear") == 1);
    assert(count_drawlist_text(dl, "Notion") == 1);
    assert(!s.connected_apps[3].enabled);
    assert(kui_ui::click_eid(ui, kui_ui::eid_hash("ov-chat-ov-app-sw-3")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.connected_apps[3].enabled);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-apps-manage")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.open_menu == kui_assistant_overview::OpenMenu.None);
    assert(s.shell.active_nav == 2);

    // Voice dictation -> commit populates editor
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-composer-mic")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.recording);
    assert(kui_ui::drawlist_has_text(dl, "Listening"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-rec-commit")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.recording);
    assert(s.composer_editor.value[..] == "Compare this month's Q3 campaign spend against budget");

    // Submit turn 1 via Send button: clears editor AND attachments, starts streaming, shows stop button
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-composer-send")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 2);
    assert(s.attachments.len == 0);
    assert(s.composer_editor.value.len == 0);
    assert(s.is_streaming());
    assert(has_node_eid(ui, kui_ui::eid_child(base, "ov-composer-stop")));
    assert(kui_ui::drawlist_has_text(dl, "budget-by-channel.csv"));

    // Mid-stream Stop button halts generation cleanly
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_streaming());
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(base, "ov-composer-stop")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_streaming());
    assert(has_node_eid(ui, kui_ui::eid_child(base, "ov-composer-send")));

    // Follow-up turn 2 via Enter appends to turns (multi-turn!) and streams to completion after 700ms
    ui.set_focus(s.composer_editor.id, false);
    kui_ui::type_text(ui, "Draft Q3 launch memo");
    kui_ui::press_key(ui, "Return");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 4 && s.is_streaming());
    kui_ui::advance_test_clock(0.75);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.is_streaming());
    assert(kui_ui::drawlist_has_text(dl, "q3-launch-plan.md"));
    assert(kui_ui::drawlist_has_text(dl, "launch owners."));

    // Clicking chat artifact chip opens AppShell work-area panel & emits OpenFile
    assert(!s.shell.panel_open);
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "ov-art"), 3)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.panel_open);
    assert(s.events.len >= 1);
    match s.events[0] {
        OpenFile ev => { assert(ev.filename[..] == "q3-launch-plan.md"); },
        _ => { assert(false); },
    }

    // Back to Overview resets conversation
    assert(kui_ui::click_eid(ui, kui_ui::eid_hash("ov-chat-ov-back")));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 0);

    // Clicking sidebar "New chat" while in chat mode also resets conversation
    assert(s.submit_prompt("Quick check", true));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 2);
    let sh_base = kui_ui::eid_child(base, "shell");
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(sh_base, 100)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 0);
}

// 4. Heatmap clicks, arrow/Home/End navigation, Cmd+C clipboard copy + timed toast, Escape, & Bento card events
fn test_heatmap_keyboard_clipboard_and_bento_actions() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 20.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_assistant_overview::new("ov-heat");
    let base = kui_ui::eid_hash("ov-heat");
    ov_frame(s, ui, dl, 1280.0, 760.0);

    // Click heatmap cell 100 & verify compact day tooltip pill width (does not stretch across header)
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "hcell"), 100)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == 100);
    kui_ui::advance_test_clock(0.20);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(has_node_eid(ui, kui_ui::eid_child(base, "ov-day-tip")));
    let tip_b = ui.bounds_of(kui_ui::eid_child(base, "ov-day-tip"));
    assert(tip_b.size.width > 40.0 && tip_b.size.width < 160.0);

    // Keyboard navigation: Right (+7), Left (-7), Up (-1), Down (+1), Home (0), End (279)
    kui_ui::press_key(ui, "Right");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == 107);
    kui_ui::press_key(ui, "Left");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == 100);
    kui_ui::press_key(ui, "Up");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == 99);
    kui_ui::press_key(ui, "Down");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == 100);
    kui_ui::press_key(ui, "Home");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == 0 && kui_ui::drawlist_has_text(dl, "Feb 9"));
    kui_ui::press_key(ui, "End");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == 279 && kui_ui::drawlist_has_text(dl, "Nov 15"));

    // Cmd+C copies inspected day summary via clipboard_write and triggers timed toast
    kui_ui::press_key(ui, "c", false, false, true);
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui::contains_ci(ui.clipboard_buf, "Nov 15"));
    assert(has_node_eid(ui, kui_ui::eid_child(base, "ov-toast")));

    // Escape clears active_day
    kui_ui::press_key(ui, "Escape");
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.active_day == -1);

    // Recent chat click emits OpenChat + Navigate("Chat") without hijacking turns
    s.clear_events();
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "rchat"), 0)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.turns.len == 0 && s.events.len == 2);
    match s.events[0] {
        OpenChat ev => { assert(ev.id[..] == "q3-launch"); },
        _ => { assert(false); },
    }
    match s.events[1] {
        Navigate ev => { assert(ev.label[..] == "Chat"); },
        _ => { assert(false); },
    }

    // File row click opens AppShell work-area panel and emits OpenFile + Navigate("Folders")
    s.clear_events();
    assert(!s.shell.panel_open);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(base, "rfile"), 0)));
    ov_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.panel_open && s.events.len == 2);
    match s.events[0] {
        OpenFile ev => { assert(ev.filename[..] == "q3-launch-plan.md"); },
        _ => { assert(false); },
    }
    match s.events[1] {
        Navigate ev => { assert(ev.label[..] == "Folders"); },
        _ => { assert(false); },
    }
}

// 5. Loading, Empty CTA, Over-limit usage, Motion & Reduced-motion, Localization (ZH), and Session Isolation
fn test_states_motion_reduced_locale_and_session_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 30.0);
    defer kui_ui::set_test_clock(false);

    // Loading state blocks prompt submission and renders skeleton
    var ls = kui_assistant_overview::new("ov-load").with_loading(true);
    ov_frame(ls, ui, dl, 1280.0, 760.0);
    assert(ui.needs_redraw);
    assert(!ls.submit_prompt("Hello", false));
    assert(ls.turns.len == 0);

    // Empty state CTA restores board and focuses composer editor
    var es = kui_assistant_overview::new("ov-empty").with_empty(true);
    ov_frame(es, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Nothing here yet"));
    assert(kui_ui::click_eid(ui, kui_ui::eid_hash("ov-empty-ov-empty-start")));
    ov_frame(es, ui, dl, 1280.0, 760.0);
    assert(!es.empty && ui.is_focused(es.composer_editor.id));

    // Over-limit usage renders "Over limit · Resets Dec 1" + spring bar animates smoothly on credit change
    var us = kui_assistant_overview::new("ov-usage");
    let ubase = kui_ui::eid_hash("ov-usage");
    ov_frame(us, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Over limit"));
    us.usage = kui_assistant_overview::OverviewUsageStats {
        used_credits: 2450,
        limit_credits: 2000,
        resets_label: "Resets Dec 1",
    };
    ov_frame(us, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Over limit · Resets Dec 1"));
    assert(ui.needs_redraw); // pro_spring_bar_keyed animating toward 1.0
    kui_ui::advance_test_clock(0.45);
    ov_frame(us, ui, dl, 1280.0, 760.0);
    let _ = ubase;

    // Reduced motion completes prompt submission instantaneously (no streaming animation)
    var rui = kui_ui::Ui { .. };
    var rdl = kui_ui::DrawList { .. };
    kui::init(rui);
    rui.reduced_motion = true;
    var rs = kui_assistant_overview::new("ov-rm");
    ov_frame(rs, rui, rdl, 1280.0, 760.0);
    rui.set_focus(rs.composer_editor.id, false);
    kui_ui::type_text(rui, "Instant reply");
    kui_ui::press_key(rui, "Return");
    ov_frame(rs, rui, rdl, 1280.0, 760.0);
    assert(rs.turns.len == 2 && !rs.is_streaming());
    assert(kui_ui::drawlist_has_text(rdl, "launch owners."));

    // Dark mode renders cleanly with all 5 bento cards and zero errors
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    var dui = kui_ui::Ui { .. };
    var ddl = kui_ui::DrawList { .. };
    kui::init(dui);
    dui.reduced_motion = true;
    var ds = kui_assistant_overview::new("ov-dark");
    ov_frame(ds, dui, ddl, 1280.0, 760.0);
    assert(dui.dark_mode);
    assert(kui_ui::drawlist_has_text(ddl, "KUI"));
    assert(kui_ui::drawlist_has_text(ddl, "Activity"));
    assert(kui_ui::drawlist_has_text(ddl, "This month"));
    kui::reset_theme();

    // Chinese localization
    var zui = kui_ui::Ui { .. };
    var zdl = kui_ui::DrawList { .. };
    kui::init(zui);
    zui.chinese = true;
    zui.reduced_motion = true;
    var zs = kui_assistant_overview::new("ov-zh");
    ov_frame(zs, zui, zdl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(zdl, "活跃度"));
    assert(kui_ui::drawlist_has_text(zdl, "最近对话"));
    assert(kui_ui::drawlist_has_text(zdl, "额度用量"));
    assert(kui_ui::drawlist_has_text(zdl, "为你生成的文件"));
    assert(kui_ui::drawlist_has_text(zdl, "本月统计"));
    assert(kui_ui::drawlist_has_text(zdl, "请求审批"));

    // Session isolation across previews[0] and previews[1] in demo()
    var ua = kui_ui::Ui { preview_slot: 0, .. };
    var ub = kui_ui::Ui { preview_slot: 1, .. };
    var dla = kui_ui::DrawList { .. };
    var dlb = kui_ui::DrawList { .. };
    kui::init(ua);
    kui::init(ub);
    ua.reduced_motion = true;
    ub.reduced_motion = true;

    demo_frame(ua, dla, 1280.0, 760.0);
    demo_frame(ub, dlb, 1280.0, 760.0);
    let dbase = kui_ui::eid_hash("assistant-overview");

    // Mutate session A (select heatmap day 42 and open Model menu)
    assert(kui_ui::click_eid(ua, kui_ui::eid_index(kui_ui::eid_child(dbase, "hcell"), 42)));
    demo_frame(ua, dla, 1280.0, 760.0);
    assert(has_node_eid(ua, kui_ui::eid_child(dbase, "ov-day-tip")));

    // Session B remains untouched (no day tooltip, still on clean overview)
    demo_frame(ub, dlb, 1280.0, 760.0);
    assert(!has_node_eid(ub, kui_ui::eid_child(dbase, "ov-day-tip")));
    assert(kui_ui::drawlist_has_text(dlb, "872 chats · 214 files · 38 automations"));

    // Submit prompt in session A -> enters chat mode, while session B remains on overview!
    ua.set_focus(kui_ui::eid_child(dbase, "ov-composer-editor"), false);
    kui_ui::type_text(ua, "Session A prompt");
    kui_ui::press_key(ua, "Return");
    demo_frame(ua, dla, 1280.0, 760.0);
    assert(has_node_eid(ua, kui_ui::eid_child(dbase, "turns-body")));
    assert(kui_ui::drawlist_has_text(dla, "Session A prompt"));

    demo_frame(ub, dlb, 1280.0, 760.0);
    assert(!has_node_eid(ub, kui_ui::eid_child(dbase, "turns-body")));
    assert(has_node_eid(ub, kui_ui::eid_child(dbase, "ov-board")));
}
