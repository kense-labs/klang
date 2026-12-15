import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_skills;

fn skills_frame(
    s: kui_agent_skills::AgentSkillsScreen&,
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

fn count_exact_text(dl: const kui_ui::DrawList&, exact: const u8[:]) -> i64 {
    var n: i64 = 0;
    for cmd in dl.texts {
        if dl.text_slice(cmd) == exact { n += 1; }
    }
    n
}

fn test_default_catalog_partitions_installed_and_discover_by_category_and_query() {
    let skills = kui_agent_skills::default_skills();
    assert(skills.len == 15);

    let inst_all, disc_all = kui_agent_skills::filter_skills_catalog(skills, kui_agent_skills::SkillFilterTab.All, "");
    assert(inst_all.len == 9);
    assert(disc_all.len == 6);

    let inst_writing, disc_writing = kui_agent_skills::filter_skills_catalog(
        skills,
        kui_agent_skills::filter_category(kui_agent_skills::SkillCategory.Writing),
        "",
    );
    assert(inst_writing.len == 2);
    assert(disc_writing.len == 1);

    let inst_q, disc_q = kui_agent_skills::filter_skills_catalog(skills, kui_agent_skills::SkillFilterTab.All, "invoice");
    assert(inst_q.len == 0);
    assert(disc_q.len == 1);
    assert(skills[disc_q[0]].id == "invoice-extraction");

    // Case-insensitive search across trigger phrases
    let inst_trig, disc_trig = kui_agent_skills::filter_skills_catalog(skills, kui_agent_skills::SkillFilterTab.All, "W-8BEN");
    assert(inst_trig.len == 0 && disc_trig.len == 1 && skills[disc_trig[0]].id == "pdf-forms");

    assert(skills[0].source.is_removable());
    assert(!kui_agent_skills::SkillSource.Builtin.is_removable());

    // Dynamic glyph -> tab_icon mapping
    assert(kui_agent_skills::SkillGlyph.Mic.tab_icon() == kui::ProIcon.Mic);
    assert(kui_agent_skills::SkillGlyph.PullRequest.tab_icon() == kui::ProIcon.GitBranch);
    assert(kui_agent_skills::SkillGlyph.Chart.tab_icon() == kui::ProIcon.UsageChart);
    assert(kui_agent_skills::SkillGlyph.Pdf.tab_icon() == kui::ProIcon.PageDoc);
    assert(kui_agent_skills::SkillGlyph.Notes.tab_icon() == kui::ProIcon.Note);
    assert(kui_agent_skills::SkillGlyph.Feather.tab_icon() == kui::ProIcon.Sparkles);

    // Full SKILL.md export includes frontmatter + Triggers + all 4 Steps
    let md = skills[0].to_skill_markdown();
    assert(find(md, "name: Brand voice") >= 0);
    assert(find(md, "version: v1.4") >= 0);
    assert(find(md, "## Triggers") >= 0);
    assert(find(md, "- Write this in our voice") >= 0);
    assert(find(md, "## Steps") >= 0);
    assert(find(md, "4. Checks British spelling") >= 0);

    // Verify all screen builders
    var custom_list: kui_agent_skills::AgentSkill[..24] = [];
    custom_list.push(skills[0]);
    custom_list.push(skills[5]);
    let built = kui_agent_skills::new("custom-screen")
        .with_skills(custom_list)
        .with_selected("code-review")
        .with_tab(kui_agent_skills::filter_category(kui_agent_skills::SkillCategory.Engineering))
        .with_loading(true)
        .with_empty(true)
        .with_standalone(true);
    assert(built.skills.len == 2 && built.selected_id == "code-review");
    assert(kui_agent_skills::tab_eq(built.active_tab, kui_agent_skills::filter_category(kui_agent_skills::SkillCategory.Engineering)));
    assert(built.loading && built.empty && built.standalone);
}

fn test_skill_markdown_roundtrip_parses_frontmatter_triggers_and_steps() {
    let skill, ok = kui_agent_skills::parse_skill_markdown(kui_agent_skills::SAMPLE_UPLOADED_SKILL_MD);
    assert(ok);
    assert(skill.id == "customer-changelog");
    assert(skill.name == "Customer changelog");
    assert(skill.category == kui_agent_skills::SkillCategory.Writing);
    assert(skill.triggers.len == 2);
    assert(skill.steps.len == 3);
    assert(skill.steps[2] == "Leaves drafts in Inbox for review");

    let exported = skill.to_skill_markdown();
    assert(find(exported, "name: Customer changelog") >= 0);
    assert(find(exported, "## Triggers") >= 0);
    assert(find(exported, "## Steps") >= 0);
    assert(find(exported, "3. Leaves drafts in Inbox for review") >= 0);

    // Body fallback without frontmatter & empty input rejection
    let fallback, ok2 = kui_agent_skills::parse_skill_markdown("# Triage bot\nRoutes alerts\n\n## When\n* On pager\n## What\n1. Check logs\n");
    assert(ok2 && fallback.id == "triage-bot" && fallback.description == "Routes alerts");
    assert(fallback.triggers.len == 1 && fallback.steps.len == 1);

    let _, bad_ok = kui_agent_skills::parse_skill_markdown("   \n\n");
    assert(!bad_ok);
}

fn test_switch_aria_stop_propagation_chart_and_inspector() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_skills::new("agent-skills");
    s.skills[0] = s.skills[0].with_apps(["Slack", "GitHub", "Linear"]);
    let base = kui_ui::eid_hash("agent-skills");

    skills_frame(s, ui, dl);
    assert(s.selected_id == "voice");

    // Verify NO duplicate text printed by switch on unselected card ("Weekly report" appears ONCE!)
    assert(count_exact_text(dl, "Weekly report") == 1);
    assert(kui_ui::drawlist_has_text(dl, "Brand voice"));

    // Verify 26x16 switch geometry
    let sw_wr = kui_agent_skills::switch_eid("agent-skills", "weekly-report");
    let sw_b = ui.bounds_of(sw_wr);
    assert(abs(sw_b.size.width - 26.0) < 0.5 && abs(sw_b.size.height - 16.0) < 0.5);

    // Clicking corner switch on "weekly-report" toggles it WITHOUT selecting it (stop-propagation)
    assert(s.skills[1].enabled);
    assert(kui_ui::click_eid(ui, sw_wr));
    skills_frame(s, ui, dl);
    assert(!s.skills[1].enabled);
    assert(s.selected_id == "voice");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_skills::AgentSkillsEventKind.Toggle && s.events[0].id == "weekly-report" && !s.events[0].enabled);

    // Verify 40px inspector icon tile and 14-day run chart gridlines (top, mid, base)
    let tile_b = ui.bounds_of(kui_agent_skills::key(base, "insp-icon-tile"));
    assert(abs(tile_b.size.width - 40.0) < 0.5 && abs(tile_b.size.height - 40.0) < 0.5);
    assert(ui.bounds_of(kui_agent_skills::key(base, "chart-grid-top")).size.width > 100.0);
    assert(ui.bounds_of(kui_agent_skills::key(base, "chart-grid-mid")).size.width > 100.0);
    assert(ui.bounds_of(kui_agent_skills::key(base, "chart-grid-base")).size.width > 100.0);

    // Toggle "voice" off via inspector -> spring animates run bar height down toward 2px
    let bar0_eid = kui_ui::eid_index(kui_agent_skills::key(base, "run-bar-el"), 0);
    let h_on = ui.bounds_of(bar0_eid).size.height;
    assert(h_on > 30.0);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "panel-toggle-skill")));
    skills_frame(s, ui, dl);
    assert(!s.skills[0].enabled);
    kui_ui::advance_test_clock(0.08);
    skills_frame(s, ui, dl);
    let h_mid = ui.bounds_of(bar0_eid).size.height;
    kui_ui::advance_test_clock(0.5);
    skills_frame(s, ui, dl);
    let h_off = ui.bounds_of(bar0_eid).size.height;
    assert(h_on > h_mid && h_mid > h_off && abs(h_off - 2.0) < 0.6);

    // Toggle SKILL.md preview in inspector -> shows full frontmatter + Triggers + all 4 Steps
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "toggle-skill-md")));
    skills_frame(s, ui, dl);
    assert(s.show_skill_md);
    assert(kui_ui::drawlist_has_text(dl, "## Triggers"));
    // Scroll inspector down so bottom of SKILL.md and Permissions link are in viewport
    kui_ui::wheel_at(ui, 1100.0, 500.0, -10.0);
    skills_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "4. Checks British spelling"));

    // Interactive "Permissions >" button in inspector updates shell nav & emits Navigate("Permissions")
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "panel-permissions-link")));
    skills_frame(s, ui, dl);
    assert(s.shell.active_nav == 8);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_skills::AgentSkillsEventKind.Navigate && s.events[0].id == "Permissions");
}

fn test_live_search_filters_and_no_match_reset() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_skills::new("agent-skills").with_standalone(true);
    let base = kui_ui::eid_hash("agent-skills");

    // Compact width (480px): search box is 128px unfocused, expands to 220px on focus!
    skills_frame(s, ui, dl, 480.0, 760.0);
    let sb_eid = kui_agent_skills::key(base, "search-box");
    assert(abs(ui.bounds_of(sb_eid).size.width - 128.0) < 0.6);

    kui_ui::type_text(ui, "/");
    skills_frame(s, ui, dl, 480.0, 760.0);
    assert(ui.is_focused(s.search_editor.id));
    assert(abs(ui.bounds_of(sb_eid).size.width - 220.0) < 0.6);

    // Live search across description/name
    kui_ui::type_text(ui, "invoice");
    skills_frame(s, ui, dl, 480.0, 760.0);
    assert(s.search_editor.value == "invoice");
    assert(kui_ui::drawlist_has_text(dl, "Invoice extraction"));
    assert(!kui_ui::drawlist_has_text(dl, "Brand voice"));

    // Clear via Escape while focused
    kui_ui::press_key(ui, "Escape");
    skills_frame(s, ui, dl, 480.0, 760.0);
    assert(s.search_editor.value.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Brand voice"));

    // Type non-matching query -> shows "No matching skills" + "Show all skills" CTA
    kui_ui::type_text(ui, "nonexistent-xyz");
    skills_frame(s, ui, dl, 480.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No matching skills"));
    assert(kui_ui::drawlist_has_text(dl, "Show all skills"));

    // Click "Show all skills" resets search & category/scope
    ui.clear_focus();
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "reset-filters")));
    skills_frame(s, ui, dl, 480.0, 760.0);
    assert(s.search_editor.value.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "Brand voice"));

    // Scope tab "Discover" shows only Discover section
    assert(kui_ui::click_eid(ui, kui_agent_skills::scope_tab_eid(base, kui_agent_skills::SkillScopeTab.Discover)));
    skills_frame(s, ui, dl, 960.0, 760.0);
    assert(s.scope_tab == kui_agent_skills::SkillScopeTab.Discover);
    assert(kui_ui::drawlist_has_text(dl, "PDF forms"));
    assert(!kui_ui::drawlist_has_text(dl, "Brand voice"));
}

fn test_modal_describe_drafting_upload_and_consecutive_creation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_skills::new("agent-skills");
    let base = kui_ui::eid_hash("agent-skills");
    skills_frame(s, ui, dl);

    // Open New skill modal -> ChooseWay
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "new-skill")));
    skills_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.ChooseWay);
    assert(kui_ui::drawlist_has_text(dl, "Describe it"));

    // Clicking non-button title area inside modal card does NOT close modal (stop-propagation)
    let mc_b = ui.bounds_of(kui_agent_skills::key(base, "modal-card"));
    assert(mc_b.size.width > 300.0 && mc_b.size.width <= 460.5);
    let inside_x = mc_b.origin.x + 28.0;
    let inside_y = mc_b.origin.y + 20.0;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: inside_x, y: inside_y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: inside_x, y: inside_y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: inside_x, y: inside_y, button: 1, clicks: 1, .. }, "");
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.ChooseWay);

    // Clicking backdrop scrim outside modal card closes modal
    let sc_b = ui.bounds_of(kui_agent_skills::key(base, "modal-scrim"));
    let out_x = sc_b.origin.x + 12.0;
    let out_y = sc_b.origin.y + 12.0;
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: out_x, y: out_y, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: out_x, y: out_y, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: out_x, y: out_y, button: 1, clicks: 1, .. }, "");
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Closed);

    // Reopen and verify Escape closes modal too
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "new-skill")));
    skills_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.ChooseWay);
    kui_ui::press_key(ui, "Escape");
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Closed);

    // Reopen -> ChooseWay -> Describe -> type "contract" prompt -> Drafting (650ms) -> Form
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "new-skill")));
    skills_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    skills_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "way-describe")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Describe);

    kui_ui::type_text(ui, "Audit vendor contract clauses");
    skills_frame(s, ui, dl);
    assert(s.describe_editor.value == "Audit vendor contract clauses");

    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "desc-draft")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Drafting);
    assert(kui_ui::drawlist_has_text(dl, "Drafting triggers and steps…"));

    // Still Drafting at 300ms (< 650ms)
    kui_ui::advance_test_clock(0.30);
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Drafting);

    // Transitions to Form at >= 650ms populated with Contract clause check / Documents
    kui_ui::advance_test_clock(0.40);
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Form);
    assert(s.name_editor.value == "Contract clause check");
    assert(s.form_category == kui_agent_skills::SkillCategory.Documents);

    // Empty name blocks creation
    s.name_editor.set_text("   ");
    skills_frame(s, ui, dl);
    let _ = kui_ui::click_eid(ui, kui_agent_skills::key(base, "form-create"));
    skills_frame(s, ui, dl);
    assert(s.skills.len == 15 && s.modal_step == kui_agent_skills::NewSkillStep.Form);

    // Set valid name and create Skill #1 ("custom-16")
    s.name_editor.set_text("Contract clause check");
    skills_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "form-create")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Closed);
    assert(s.skills.len == 16);
    assert(s.skills[0].id == "custom-16" && s.skills[0].name == "Contract clause check");
    assert(s.skills[0].weekly_uses == 0 && s.skills[0].daily_runs[13] == 0);
    assert(s.selected_id == "custom-16");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_skills::AgentSkillsEventKind.Create);

    // Create Skill #2 via Upload -> Form (SAMPLE_UPLOADED_SKILL_MD) -> category chip -> Cmd+Enter!
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "new-skill")));
    skills_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    skills_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "way-upload")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Upload);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "upload-dropzone")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Form);
    assert(s.name_editor.value == "Customer changelog");
    assert(s.form_steps.len == 3);

    // Change category chip to Engineering and commit via Cmd+Return
    assert(kui_ui::click_eid(ui, kui_agent_skills::form_cat_eid(base, kui_agent_skills::SkillCategory.Engineering)));
    skills_frame(s, ui, dl);
    assert(s.form_category == kui_agent_skills::SkillCategory.Engineering);

    kui_ui::press_key(ui, "Return", false, false, true);
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Closed);
    assert(s.skills.len == 17);
    assert(s.skills[0].id == "custom-17" && s.skills[0].name == "Customer changelog" && s.skills[0].category == kui_agent_skills::SkillCategory.Engineering);
    assert(s.skills[1].id == "custom-16");

    // Verify reduced_motion skips 650ms Drafting pause + idea chip click + stripe/fallback keywords
    ui.reduced_motion = true;
    s.modal_step = kui_agent_skills::NewSkillStep.Describe;
    skills_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "idea-2")));
    skills_frame(s, ui, dl);
    assert(s.describe_editor.value == "Reconcile daily Stripe payouts into the ledger");
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "desc-draft")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Form);
    assert(s.name_editor.value == "Payout reconciliation" && s.form_category == kui_agent_skills::SkillCategory.Data);

    // Fallback keyword draft -> Support FAQ builder (Writing)
    s.modal_step = kui_agent_skills::NewSkillStep.Describe;
    s.describe_editor.set_text("Help summarize general team questions");
    skills_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "desc-draft")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Form);
    assert(s.name_editor.value == "Support FAQ builder" && s.form_category == kui_agent_skills::SkillCategory.Writing);

    // Back -> ChooseWay -> Browse skills switches scope to Discover and closes modal
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "modal-back")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.ChooseWay);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "way-browse")));
    skills_frame(s, ui, dl);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.Closed && s.scope_tab == kui_agent_skills::SkillScopeTab.Discover);
}

fn test_remove_semantics_and_animated_install_flow() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);
    defer kui_ui::set_test_clock(false);

    var s = kui_agent_skills::new("agent-skills");
    let base = kui_ui::eid_hash("agent-skills");
    skills_frame(s, ui, dl);

    // 1. Remove `Yours` skill ("voice") -> permanently deleted, re-selects skills[0] ("weekly-report")
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "panel-remove-skill")));
    skills_frame(s, ui, dl);
    assert(s.skills.len == 14);
    assert(s.find_skill_idx("voice") < 0);
    assert(s.selected_id == "weekly-report");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_skills::AgentSkillsEventKind.Remove && s.events[0].id == "voice");

    // 2. Builtin skill ("weekly-report") cannot be removed
    s.remove_skill("weekly-report");
    assert(s.skills.len == 14 && s.skills[0].installed);

    // 3. Remove `Community` skill ("competitor-watch") -> uninstalled back to Discover, NOT deleted
    s.select_skill("competitor-watch");
    skills_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "panel-remove-skill")));
    skills_frame(s, ui, dl);
    assert(s.skills.len == 14);
    let cw_i = s.find_skill_idx("competitor-watch");
    assert(cw_i >= 0 && !s.skills[cw_i].installed && !s.skills[cw_i].enabled);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_skills::AgentSkillsEventKind.Remove && s.events[0].id == "competitor-watch");

    // 4. Animated Install flow on Discover skill ("pdf-forms"): 1400ms ring -> 420ms Check -> fresh_landed 1400ms
    s.select_skill("pdf-forms");
    skills_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "panel-install-skill")));
    skills_frame(s, ui, dl);
    assert(s.installing_id == "pdf-forms");
    assert(kui_ui::drawlist_has_text(dl, "Installing…"));

    kui_ui::advance_test_clock(0.70);
    skills_frame(s, ui, dl);
    assert(s.installing_id == "pdf-forms");
    assert(kui_ui::drawlist_has_text(dl, "Installing…"));

    kui_ui::advance_test_clock(0.85); // 1550ms >= 1400ms, < 1820ms -> Check hold state
    skills_frame(s, ui, dl);
    assert(s.installing_id == "pdf-forms");
    assert(kui_ui::drawlist_has_text(dl, "Installed"));

    kui_ui::advance_test_clock(0.40); // 1950ms >= 1820ms -> finalized!
    skills_frame(s, ui, dl);
    let pdf_i = s.find_skill_idx("pdf-forms");
    assert(s.installing_id.len == 0 && s.skills[pdf_i].installed && s.skills[pdf_i].enabled);
    assert(s.fresh_landed_id == "pdf-forms");
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_skills::AgentSkillsEventKind.Install && s.events[0].id == "pdf-forms");

    kui_ui::advance_test_clock(1.50); // fresh_landed expires after 1400ms
    skills_frame(s, ui, dl);
    assert(s.fresh_landed_id.len == 0);

    // 5. Reduced motion install completes immediately on the same frame via card corner `+` button
    // without changing the currently selected skill (stop-propagation)
    ui.reduced_motion = true;
    s.scope_tab = kui_agent_skills::SkillScopeTab.Discover;
    skills_frame(s, ui, dl);
    assert(s.selected_id == "pdf-forms");
    assert(kui_ui::click_eid(ui, kui_agent_skills::install_eid(base, "slide-deck")));
    skills_frame(s, ui, dl);
    let sd_i = s.find_skill_idx("slide-deck");
    assert(s.installing_id.len == 0 && s.skills[sd_i].installed && s.skills[sd_i].enabled);
    assert(s.selected_id == "pdf-forms");
}

fn test_keyboard_nav_desktop_mobile_loading_empty_and_demo_isolation() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;

    var s = kui_agent_skills::new("agent-skills");
    let base = kui_ui::eid_hash("agent-skills");
    let shell_base = kui_agent_skills::key(base, "shell");

    // Desktop 1280x760 keyboard shortcuts: j/Right/Down, k/Left/Up, Space, Enter, Escape
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_id == "voice" && s.shell.panel_open);

    kui_ui::press_key(ui, "j");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_id == "weekly-report");

    kui_ui::press_key(ui, "Right");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_id == "meeting-notes");

    kui_ui::press_key(ui, "k");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.selected_id == "weekly-report");

    // Space toggles currently selected installed skill
    assert(s.skills[1].enabled);
    kui_ui::press_key(ui, " ");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.skills[1].enabled);

    // Desktop 1280x760 with inspector open -> 2 columns; close inspector -> 3 columns + right clearance pr(52)
    skills_frame(s, ui, dl, 1280.0, 760.0);
    let c0_open = ui.bounds_of(kui_agent_skills::card_eid(base, "voice"));
    let c2_open = ui.bounds_of(kui_agent_skills::card_eid(base, "meeting-notes"));
    assert(c2_open.origin.y > c0_open.origin.y + 40.0); // 2 columns when inspector open

    // Escape closes right inspector when search is empty -> switches to 3 columns & header pr(52) clears reopen button
    kui_ui::press_key(ui, "Escape");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.shell.panel_open);
    let c0_closed = ui.bounds_of(kui_agent_skills::card_eid(base, "voice"));
    let c2_closed = ui.bounds_of(kui_agent_skills::card_eid(base, "meeting-notes"));
    assert(abs(c2_closed.origin.y - c0_closed.origin.y) < 1.0); // 3 columns on same row!
    let new_btn_b = ui.bounds_of(kui_agent_skills::key(base, "new-skill"));
    let reopen_b = ui.bounds_of(kui_ui::eid_child(shell_base, "reopen-panel"));
    assert(new_btn_b.origin.x + new_btn_b.size.width <= reopen_b.origin.x - 4.0); // clears reopen button!

    // Enter re-opens inspector for selected skill
    kui_ui::press_key(ui, "Return");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.panel_open);

    // `/` focuses search; `Down` leaves search back to skill grid
    kui_ui::type_text(ui, "/");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(ui.is_focused(s.search_editor.id));
    kui_ui::press_key(ui, "Down");
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(!ui.is_focused(s.search_editor.id));

    // Mobile 390x760: desktop inspector hidden (< 860px), mobile drawer button visible (< 680px), 1-col cards
    skills_frame(s, ui, dl, 390.0, 760.0);
    let voice_card_b = ui.bounds_of(kui_agent_skills::card_eid(base, "voice"));
    let wr_card_b = ui.bounds_of(kui_agent_skills::card_eid(base, "weekly-report"));
    assert(voice_card_b.size.width > 280.0 && voice_card_b.size.width <= 372.0);
    assert(wr_card_b.origin.y > voice_card_b.origin.y + 40.0); // stacked in 1 column
    assert(!kui_ui::drawlist_has_text(dl, "Steps in when you say")); // desktop inspector hidden
    let mob_btn = kui_ui::eid_child(shell_base, "mobile-open");
    assert(ui.bounds_of(mob_btn).size.width > 0.0);
    assert(kui_ui::click_eid(ui, mob_btn));
    skills_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    kui_ui::press_key(ui, "Escape");
    skills_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);

    // Loading state
    s.set_loading(true);
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "Brand voice"));

    // Empty state + "New skill" CTA opens modal
    s.set_loading(false);
    s.set_empty(true);
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No skills yet"));
    assert(kui_ui::drawlist_has_text(dl, "Nothing open"));
    assert(kui_ui::click_eid(ui, kui_agent_skills::key(base, "empty-new-skill")));
    skills_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.modal_step == kui_agent_skills::NewSkillStep.ChooseWay);

    // Session-isolated demo() slots + Chinese/Dark smoke check
    var ui_a = kui_ui::Ui { .. };
    var dl_a = kui_ui::DrawList { .. };
    ui_a.preview_slot = 0;
    kui::init(ui_a);
    ui_a.begin_frame(1280.0, 760.0);
    let el_a = kui_agent_skills::demo(ui_a);
    kui_ui::finish_frame(ui_a, dl_a, el_a.idx);
    assert(kui_ui::drawlist_has_text(dl_a, "Brand voice"));
    assert(kui_ui::drawlist_has_text(dl_a, "Fieldwork"));

    var ui_b = kui_ui::Ui { .. };
    var dl_b = kui_ui::DrawList { .. };
    ui_b.preview_slot = 1;
    ui_b.chinese = true;
    kui::theme_global_mut().set_mode(kui::ThemeMode.Dark);
    kui::sync_theme_to_ui(ui_b);
    ui_b.begin_frame(1280.0, 760.0);
    let el_b = kui_agent_skills::demo(ui_b);
    kui_ui::finish_frame(ui_b, dl_b, el_b.idx);
    assert(kui_ui::drawlist_has_text(dl_b, "技能"));
    assert(kui_ui::drawlist_has_text(dl_b, "新建技能"));
    kui::reset_theme();
}
