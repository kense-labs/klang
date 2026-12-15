import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agents;

fn agents_frame(s: kui_agents::AgentsScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

// Mirror of Rust `agents.rs::tests::default_roster_counts_and_weekly_runs_match_spec`
fn test_default_roster_counts_and_weekly_runs_match_spec() {
    let agents = kui_agents::default_agents();
    assert(agents.len == 6);
    assert(kui_agents::count_by_filter(agents, kui_agents::AgentStatusFilter.All) == 6);
    assert(kui_agents::count_by_filter(agents, kui_agents::AgentStatusFilter.Working) == 3);
    assert(kui_agents::count_by_filter(agents, kui_agents::AgentStatusFilter.Idle) == 2);
    assert(kui_agents::count_by_filter(agents, kui_agents::AgentStatusFilter.Paused) == 1);

    // Builder's last-7-day bars equal its 38 runs this week.
    let builder = agents[0];
    var this_week_sum: i32 = 0;
    for i in 7..14 {
        this_week_sum += builder.daily[i];
    }
    assert(this_week_sum == builder.runs);
    assert(builder.runs == 38);

    // Verify filter next/prev cycling.
    let f0 = kui_agents::AgentStatusFilter.All;
    assert(f0.next() == kui_agents::AgentStatusFilter.Working);
    assert(f0.next().next() == kui_agents::AgentStatusFilter.Idle);
    assert(f0.next().next().next() == kui_agents::AgentStatusFilter.Paused);
    assert(f0.next().next().next().next() == kui_agents::AgentStatusFilter.All);
    assert(f0.prev() == kui_agents::AgentStatusFilter.Paused);
    assert(f0.prev().prev() == kui_agents::AgentStatusFilter.Idle);
}

// Mirror of Rust `agents.rs::tests::search_and_model_brand_mapping_cover_all_families`
fn test_search_and_model_brand_mapping_cover_all_families() {
    let agents = kui_agents::default_agents();

    var stripe_count: i64 = 0;
    var stripe_id: u8[..32] = [];
    for a in agents {
        if a.matches_query("stripe") {
            stripe_count += 1;
            kui_agents::set32(stripe_id, a.id);
        }
    }
    assert(stripe_count == 1 && stripe_id == "ops");

    var claude_working: i64 = 0;
    for a in agents {
        if a.matches_filter(kui_agents::AgentStatusFilter.Working) && kui_agents::model_brand_key(a.model) == "claude" {
            claude_working += 1;
        }
    }
    assert(claude_working == 3);
    assert(agents[0].id == "builder" && agents[1].id == "reviewer" && agents[2].id == "writer");

    assert(kui_agents::model_brand_key(kui_agents::model_name(kui_agents::AgentModelPreset.Claude)) == "claude");
    assert(kui_agents::model_brand_key(kui_agents::model_name(kui_agents::AgentModelPreset.Gpt)) == "openai");
    assert(kui_agents::model_brand_key(kui_agents::model_name(kui_agents::AgentModelPreset.Gemini)) == "gemini");
    assert(kui_agents::model_brand_key(kui_agents::model_name(kui_agents::AgentModelPreset.Grok)) == "grok");
    assert(kui_agents::model_brand_key("o3-mini") == "openai");
    assert(agents[5].status == kui_agents::AgentRunStatus.Paused);
    assert(agents[5].color == kui_agents::AgentColor.Teal);
}

fn test_dynamic_consecutive_agent_creation_and_modal_lifecycle() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agents::new("agents");
    let base = kui_ui::eid_hash("agents");

    agents_frame(s, ui, dl);
    assert(s.agents.len == 6);
    assert(s.selected_id == "builder");
    assert(kui_ui::drawlist_has_text(dl, "€46.20"));
    assert(kui_ui::drawlist_has_text(dl, "€46"));

    // Switch filter to Working so we verify smart filter preservation resets Working -> All on create.
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "scope-working")));
    agents_frame(s, ui, dl);
    assert(s.filter == kui_agents::AgentStatusFilter.Working);

    // Open New agent modal via toolbar button.
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "new-agent-btn")));
    agents_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    agents_frame(s, ui, dl);
    assert(s.modal_open);
    assert(ui.is_focused(s.name_editor.id));

    // Whitespace-only name keeps Create agent disabled and cannot create.
    kui_ui::type_text(ui, "   ");
    agents_frame(s, ui, dl);
    let _ = kui_ui::click_eid(ui, kui_agents::key(base, "modal-submit"));
    agents_frame(s, ui, dl);
    assert(s.modal_open && s.agents.len == 6);

    // Type real agent name #1, press Return to jump to role editor, type role, pick GPT + Pink.
    s.name_editor.set_text("");
    ui.set_focus(s.name_editor.id, false);
    kui_ui::type_text(ui, "Analyst");
    agents_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Analyst"));

    kui_ui::press_key(ui, "Return");
    agents_frame(s, ui, dl);
    assert(ui.is_focused(s.role_editor.id));
    kui_ui::type_text(ui, "Audits weekly churn cohorts");
    agents_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Audits weekly churn cohorts"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "pick-model"), "GPT")));
    agents_frame(s, ui, dl);
    assert(s.draft_model == kui_agents::AgentModelPreset.Gpt);

    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agents::key(base, "swatch"), 2)));
    agents_frame(s, ui, dl);
    assert(s.draft_color == kui_agents::AgentColor.Pink);

    // Submit via Create agent button.
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "modal-submit")));
    agents_frame(s, ui, dl);
    assert(!s.modal_open);
    assert(s.agents.len == 7);
    assert(s.filter == kui_agents::AgentStatusFilter.All);
    assert(s.agents[0].id == "1-analyst");
    assert(s.agents[0].name == "Analyst");
    assert(s.agents[0].model == "GPT-6 mini");
    assert(s.agents[0].color == kui_agents::AgentColor.Pink);
    assert(s.agents[0].status == kui_agents::AgentRunStatus.Idle);
    assert(s.agents[0].last_run == "Idle · created just now");
    assert(s.agents[0].recent.len == 0);
    assert(s.selected_id == "1-analyst");
    assert(s.fresh_agent_id == "1-analyst");
    assert(s.events.len == 1 && s.events[0].kind == kui_agents::AgentsEventKind.Create);
    // Inspector omits "Recent tasks" when empty!
    assert(!kui_ui::drawlist_has_text(dl, "Recent tasks"));

    // Mid-close fade-out (40ms after close): scrim/dialog are non-interactive (no scrim eid registered).
    kui_ui::advance_test_clock(0.04);
    agents_frame(s, ui, dl);
    assert(kui_ui::find_node_by_aria_label(ui, "New agent") >= 0); // toolbar button still exists
    var scrim_found = false;
    let scrim_h = kui_agents::key(base, "modal-scrim");
    for nd in ui.nodes {
        if nd.eid == scrim_h { scrim_found = true; break; }
    }
    assert(!scrim_found);

    // Finish modal close and switch filter to Idle — creating agent #2 must PRESERVE Idle filter!
    kui_ui::advance_test_clock(0.30);
    agents_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "scope-idle")));
    agents_frame(s, ui, dl);
    assert(s.filter == kui_agents::AgentStatusFilter.Idle);

    // Open modal via `n` shortcut, pick swatch (moves focus off editor), then create agent #2 via Cmd+Return.
    kui_ui::press_key(ui, "n");
    agents_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    agents_frame(s, ui, dl);
    assert(s.modal_open && ui.is_focused(s.name_editor.id));
    kui_ui::type_text(ui, "Triage Bot");
    agents_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agents::key(base, "swatch"), 4)));
    agents_frame(s, ui, dl);
    assert(s.draft_color == kui_agents::AgentColor.Amber);
    kui_ui::press_key(ui, "Return", false, false, true);
    agents_frame(s, ui, dl);

    assert(!s.modal_open);
    assert(s.agents.len == 8);
    assert(s.filter == kui_agents::AgentStatusFilter.Idle);
    assert(s.agents[0].id == "2-triage-bot" && s.agents[0].name == "Triage Bot");
    assert(s.agents[0].color == kui_agents::AgentColor.Amber);
    assert(s.agents[1].id == "1-analyst" && s.agents[1].name == "Analyst");
    assert(s.selected_id == "2-triage-bot");

    // Both created agents can be selected independently!
    kui_ui::advance_test_clock(0.30);
    agents_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "card"), "1-analyst")));
    agents_frame(s, ui, dl);
    assert(s.selected_id == "1-analyst");
    assert(kui_ui::drawlist_has_text(dl, "Audits weekly churn cohorts"));

    // Verify clicking inside modal dialog does NOT dismiss, while clicking outside scrim DOES dismiss!
    kui_ui::press_key(ui, "n");
    agents_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    agents_frame(s, ui, dl);
    assert(s.modal_open);
    let dlg_rect = ui.bounds_of(kui_agents::key(base, "modal-dialog"));
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: dlg_rect.origin.x + 12.0, y: dlg_rect.origin.y + 12.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: dlg_rect.origin.x + 12.0, y: dlg_rect.origin.y + 12.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: dlg_rect.origin.x + 12.0, y: dlg_rect.origin.y + 12.0, button: 1, clicks: 1, .. }, "");
    agents_frame(s, ui, dl);
    assert(s.modal_open);
    // Click near top-left corner of scrim (outside centered 452px dialog).
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseMove, x: 400.0, y: 12.0, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseDown, x: 400.0, y: 12.0, button: 1, clicks: 1, .. }, "");
    ui.push_event_key(kui_ui::UiEvent { kind: kui_ui::UiEventKind.MouseUp, x: 400.0, y: 12.0, button: 1, clicks: 1, .. }, "");
    agents_frame(s, ui, dl);
    assert(!s.modal_open);

    kui_ui::set_test_clock(false);
}

fn test_search_pause_resume_inspector_links_and_bilingual_fold() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agents::new("agents");
    let base = kui_ui::eid_hash("agents");

    agents_frame(s, ui, dl);

    // 1. Search button -> search pill -> filter by app/skill/doing -> Escape clears then closes.
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "search-btn")));
    agents_frame(s, ui, dl);
    assert(s.search_open && ui.is_focused(s.search_editor.id));

    kui_ui::type_text(ui, "stripe");
    agents_frame(s, ui, dl);
    let vis1 = s.filtered_indices(s.current_query());
    assert(vis1.len == 1 && s.agents[vis1[0]].id == "ops");

    // Non-matching search shows empty state + "Show all agents" CTA.
    s.search_editor.set_text("zzzz-no-match");
    agents_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No matching agents"));
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "clear-agent-filters")));
    agents_frame(s, ui, dl);
    assert(!s.search_open && s.current_query().len == 0);

    // "/" opens search without inserting "/" into the query; Escape x2 closes cleanly.
    kui_ui::press_key(ui, "/");
    agents_frame(s, ui, dl);
    assert(s.search_open && s.current_query().len == 0 && ui.is_focused(s.search_editor.id));
    kui_ui::type_text(ui, "security audit");
    agents_frame(s, ui, dl);
    let vis2 = s.filtered_indices(s.current_query());
    assert(vis2.len == 1 && s.agents[vis2[0]].id == "reviewer");

    kui_ui::press_key(ui, "Escape");
    agents_frame(s, ui, dl);
    assert(s.search_open && s.current_query().len == 0);
    kui_ui::press_key(ui, "Escape");
    agents_frame(s, ui, dl);
    assert(!s.search_open);

    // 2. Pause/Resume exact copy preservation on Support ("Paused · yesterday") and Builder.
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "card"), "support")));
    agents_frame(s, ui, dl);
    assert(s.selected_id == "support");
    assert(kui_ui::drawlist_has_text(dl, "Paused · yesterday"));

    // Resume Support -> Idle + "Idle · resumed just now" + Pause { paused: false }
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-pause-btn")));
    agents_frame(s, ui, dl);
    let sup_i = s.find_agent_idx("support");
    assert(s.agents[sup_i].status == kui_agents::AgentRunStatus.Idle);
    assert(s.agents[sup_i].last_run == "Idle · resumed just now");
    assert(kui_ui::drawlist_has_text(dl, "Idle · resumed just now"));
    assert(s.events.len == 1 && s.events[0].kind == kui_agents::AgentsEventKind.Pause && !s.events[0].paused);

    // Pause Support again -> Paused + "Paused · just now" + Pause { paused: true }
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-pause-btn")));
    agents_frame(s, ui, dl);
    assert(s.agents[sup_i].status == kui_agents::AgentRunStatus.Paused);
    assert(s.agents[sup_i].last_run == "Paused · just now");
    assert(kui_ui::drawlist_has_text(dl, "Paused · just now"));
    assert(s.events.len == 1 && s.events[0].kind == kui_agents::AgentsEventKind.Pause && s.events[0].paused);

    // 3. Message, Skills >, and Permissions > inspector actions emit exact events.
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-message-btn")));
    agents_frame(s, ui, dl);
    assert(s.events.len == 1 && s.events[0].kind == kui_agents::AgentsEventKind.Message && s.events[0].agent_id == "support");

    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-skills-link")));
    agents_frame(s, ui, dl);
    assert(s.events.len == 1 && s.events[0].kind == kui_agents::AgentsEventKind.Navigate && s.events[0].text == "Skills");

    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-perms-link")));
    agents_frame(s, ui, dl);
    assert(s.events.len == 1 && s.events[0].kind == kui_agents::AgentsEventKind.Navigate && s.events[0].text == "Permissions");

    // 4. Pause & resume Builder (Working with doing) restores Working + doing text.
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "card"), "builder")));
    agents_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-pause-btn")));
    agents_frame(s, ui, dl);
    assert(s.agents[0].status == kui_agents::AgentRunStatus.Paused && s.agents[0].last_run == "Paused · just now");
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-pause-btn")));
    agents_frame(s, ui, dl);
    assert(s.agents[0].status == kui_agents::AgentRunStatus.Working);
    assert(kui_ui::drawlist_has_text(dl, "Running the migration on staging"));

    // Writer has <= 164 chars of instructions -> NO "Show all" button.
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "card"), "writer")));
    agents_frame(s, ui, dl);
    assert(!kui_ui::drawlist_has_text(dl, "Show all"));

    // Dynamic >164-char instructions fold works in BOTH EN and ZH on Builder!
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "card"), "builder")));
    agents_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "Show all"));
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-inst-more")));
    agents_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.30);
    agents_frame(s, ui, dl);
    assert(s.expanded_instructions_id == "builder");
    assert(kui_ui::drawlist_has_text(dl, "Show less"));
    assert(kui_ui::drawlist_has_text(dl, "dry run on staging"));

    // Switch to Chinese: dynamic fold button STILL appears ("收起" / "展开全部") and works!
    ui.chinese = true;
    agents_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "收起"));
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "panel-inst-more")));
    agents_frame(s, ui, dl);
    assert(s.expanded_instructions_id.len == 0);
    assert(kui_ui::drawlist_has_text(dl, "展开全部"));

    // Also verify a >164-codepoint pure Chinese instruction string splits cleanly without UTF-8 corruption.
    let zh_long = "你负责管理整个研发工作区的自动化发布流程与质量门禁规则，必须在每次合并前核验单元测试覆盖率、接口契约兼容性以及数据库迁移演练结果。凡涉及生产环境部署或外部客户通知，必须先在审批队列中提交摘要并等待负责人明确确认；同时持续记录异常重试次数、接口延迟波动与每日预算消耗，并在周报中给出可执行的优化建议与风险排查清单，确保所有关键指标长期保持稳定可靠。";
    let is_long, split_b = kui_agents::split_instructions_utf8(zh_long);
    assert(is_long && split_b > 0 && split_b < zh_long.len);
    assert(kgpui::valid_utf8(zh_long[0..split_b]));
    assert(kgpui::valid_utf8(zh_long[split_b..zh_long.len]));

    ui.chinese = false;

    // 5. Apps cluster 0 / 1 / >4 (+N) labels.
    var custom = kui_agents::default_agents();
    custom[0] = custom[0].with_apps([]);
    custom[1] = custom[1].with_apps(["GitHub"]);
    custom[2] = custom[2].with_apps(["GitHub", "Linear", "Slack", "Stripe", "Gmail", "Google Drive"]);
    s.set_agents(custom);
    agents_frame(s, ui, dl);
    assert(kui_ui::drawlist_has_text(dl, "No app access"));
    assert(kui_ui::drawlist_has_text(dl, "Access to 1 app"));
    assert(kui_ui::drawlist_has_text(dl, "Access to 6 apps"));
    assert(kui_ui::drawlist_has_text(dl, "+2"));

    kui_ui::set_test_clock(false);
}

fn test_keyboard_navigation_list_columns_loading_empty() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agents::new("agents");
    let base = kui_ui::eid_hash("agents");

    // Wide viewport (1360x760): page_w > 680 so 2-col Grid and full List Model/Role columns are active.
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.measured_width >= 680.0);
    assert(s.focused_id == "builder" && s.selected_id == "builder");

    // Grid 2-column Down jumps by 2 (builder [0] -> writer [2]); Up jumps back to builder [0].
    kui_ui::press_key(ui, "Down");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.focused_id == "writer");
    kui_ui::press_key(ui, "Up");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.focused_id == "builder");

    // `j` moves by 1 to reviewer, `Return` opens reviewer in inspector, `p` pauses reviewer!
    kui_ui::press_key(ui, "j");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.focused_id == "reviewer" && s.selected_id == "builder");

    kui_ui::press_key(ui, "Return");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.selected_id == "reviewer");

    kui_ui::press_key(ui, "p");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.agents[1].status == kui_agents::AgentRunStatus.Paused);

    // `[` and `]` cycle filter scope.
    kui_ui::press_key(ui, "]");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.filter == kui_agents::AgentStatusFilter.Working);
    kui_ui::press_key(ui, "[");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.filter == kui_agents::AgentStatusFilter.All);

    // `v` toggles Grid -> List; wide List shows Model column ("GPT-6 mini", "Grok 5").
    kui_ui::press_key(ui, "v");
    agents_frame(s, ui, dl, 1360.0, 760.0);
    assert(s.view == kui_agents::AgentsViewMode.List);
    assert(kui_ui::drawlist_has_text(dl, "GPT-6 mini"));
    assert(kui_ui::drawlist_has_text(dl, "Keeps data and tools tidy"));

    // Narrow List (< 540px standalone): hides Model column & hides runs/cost numbers!
    var s_narrow = kui_agents::new("agents-narrow").with_standalone(true).with_view(kui_agents::AgentsViewMode.List);
    agents_frame(s_narrow, ui, dl, 480.0, 760.0);
    assert(!kui_ui::drawlist_has_text(dl, "GPT-6 mini"));
    assert(!kui_ui::drawlist_has_text(dl, "€46"));

    // Loading & Empty states.
    s.set_loading(true);
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_loading());
    assert(!kui_ui::drawlist_has_text(dl, "Builder"));

    s.set_loading(false);
    s.set_empty(true);
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.is_empty());
    assert(kui_ui::drawlist_has_text(dl, "No agents yet"));
    assert(kui_ui::drawlist_has_text(dl, "No agent selected"));
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "empty-new-agent")));
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.modal_open);

    kui_ui::set_test_clock(false);
}

fn test_mobile_390_layout_and_chart_motion_and_reduced_motion() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agents::new("agents");
    let base = kui_ui::eid_hash("agents");

    // 1. Mobile 390x760: right inspector hidden, cards fit within 390px, toolbar fits within 390px,
    //    mobile drawer opens/closes, and New agent modal never overflows 390px!
    let shell_base = kui_agents::key(base, "shell");
    agents_frame(s, ui, dl, 390.0, 760.0);
    let card_b = ui.bounds_of(kui_ui::eid_child(kui_agents::key(base, "card"), "builder"));
    assert(card_b.size.width > 200.0 && card_b.size.height >= 100.0 && card_b.origin.x + card_b.size.width <= 390.0);
    let new_btn_b = ui.bounds_of(kui_agents::key(base, "new-agent-btn"));
    assert(new_btn_b.origin.x + new_btn_b.size.width <= 390.0);
    // Desktop inspector panel is hidden below 860px.
    assert(!kui_ui::drawlist_has_text(dl, "Reports to"));
    // Header has mobile drawer burger clearance (first scope tab starts >= 44px from page left).
    let scope0_b = ui.bounds_of(kui_agents::key(base, "scope-all"));
    assert(scope0_b.origin.x >= 44.0);
    // Open & close mobile sidebar drawer via AppShell burger button.
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "mobile-open")));
    agents_frame(s, ui, dl, 390.0, 760.0);
    assert(s.shell.mobile_side_open);
    kui_ui::press_key(ui, "Escape");
    agents_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.shell.mobile_side_open);

    // Verify AppShell sidebar nav click emits Navigate and fold/reopen panel works at desktop width.
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(shell_base, 100 + 3))); // Tasks
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.events.len == 1 && s.events[0].kind == kui_agents::AgentsEventKind.Navigate && s.events[0].text == "Tasks");
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "fold-panel")));
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(!s.shell.panel_open);
    kui_ui::advance_test_clock(0.35);
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(shell_base, "reopen-panel")));
    agents_frame(s, ui, dl, 1280.0, 760.0);
    assert(s.shell.panel_open);
    agents_frame(s, ui, dl, 390.0, 760.0);

    // Open New agent modal on 390px mobile: dialog width must never exceed 390px!
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "new-agent-btn")));
    agents_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.30);
    agents_frame(s, ui, dl, 390.0, 760.0);
    let dlg_b = ui.bounds_of(kui_agents::key(base, "modal-dialog"));
    assert(dlg_b.size.width > 240.0 && dlg_b.size.width <= 390.0);
    assert(dlg_b.origin.x >= 0.0 && dlg_b.origin.x + dlg_b.size.width <= 390.0);
    assert(kui_ui::click_eid(ui, kui_agents::key(base, "modal-cancel")));
    agents_frame(s, ui, dl, 390.0, 760.0);

    // 2. Staggered 14-day chart bar animation (18ms/bar, 420ms pro_ease).
    kui_ui::advance_test_clock(0.50);
    agents_frame(s, ui, dl, 1280.0, 760.0);
    // Select Ops (daily = [12, 15, ..., 14]) so chart restarts cleanly at current test clock.
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "card"), "ops")));
    agents_frame(s, ui, dl, 1280.0, 760.0);
    // At t = 40ms: bar 0 (delay 0ms) is partially grown; bar 13 (delay 234ms) is still at floor 2.0px!
    kui_ui::advance_test_clock(0.04);
    agents_frame(s, ui, dl, 1280.0, 760.0);
    let bar0_early = ui.bounds_of(kui_ui::eid_index(kui_agents::key(base, "chart-bar"), 0)).size.height;
    let bar13_early = ui.bounds_of(kui_ui::eid_index(kui_agents::key(base, "chart-bar"), 13)).size.height;
    assert(bar0_early > bar13_early && bar13_early <= 2.5);
    assert(ui.needs_redraw);

    // At t = 750ms: all 14 bars are fully revealed!
    kui_ui::advance_test_clock(0.75);
    agents_frame(s, ui, dl, 1280.0, 760.0);
    let bar13_full = ui.bounds_of(kui_ui::eid_index(kui_agents::key(base, "chart-bar"), 13)).size.height;
    assert(bar13_full > 40.0);

    // 3. Reduced motion: bars settle immediately on frame 1 and no ambient redraw loop runs.
    ui.reduced_motion = true;
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agents::key(base, "card"), "reviewer")));
    agents_frame(s, ui, dl, 1280.0, 760.0);
    // Advance one settle frame for pro_pill_indicator / layout bounds.
    agents_frame(s, ui, dl, 1280.0, 760.0);
    let rev_bar13 = ui.bounds_of(kui_ui::eid_index(kui_agents::key(base, "chart-bar"), 13)).size.height;
    assert(rev_bar13 > 25.0);
    assert(!ui.needs_redraw);

    // 4. Demo preview slot isolation.
    var ui_a = kui_ui::Ui { preview_slot: 1, .. };
    var ui_b = kui_ui::Ui { preview_slot: 2, .. };
    kui::init(ui_a);
    kui::init(ui_b);
    ui_a.begin_frame(1280.0, 760.0);
    let ra = kui_agents::demo(ui_a);
    kui_ui::finish_frame(ui_a, dl, ra.idx);
    ui_a.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "Builder"));

    ui_b.begin_frame(1280.0, 760.0);
    let rb = kui_agents::demo(ui_b);
    kui_ui::finish_frame(ui_b, dl, rb.idx);
    ui_b.clear_events();
    assert(kui_ui::drawlist_has_text(dl, "Builder"));

    kui_ui::set_test_clock(false);
}
