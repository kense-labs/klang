import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_tasks;

fn tasks_frame(s: kui_agent_tasks::AgentTasksScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1280.0, h: f32 = 760.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w, h);
    let el = s.render(ui);
    let root = kui_ui::div(ui).size_full().child(el);
    kui_ui::finish_frame(ui, dl, root.idx);
    ui.clear_events();
}

fn test_sample_tasks_and_artifact_inference() {
    let tasks = kui_agent_tasks::sample_tasks();
    assert(tasks.len == 11);

    var active: i64 = 0;
    var nw: i64 = 0;
    var pf: i64 = 0;
    var ek: i64 = 0;
    var total_asks: i64 = 0;
    var waiting: i64 = 0;
    var running: i64 = 0;
    var done_n: i64 = 0;

    for t in tasks {
        if t.is_done() {
            done_n += 1;
        } else {
            active += 1;
            if t.project == "Northwind" { nw += 1; }
            else if t.project == "Platform" { pf += 1; }
            else if t.project == "Evalkit" { ek += 1; }
            let n = t.needs_count();
            total_asks += n;
            if n > 0 { waiting += 1; }
            else if t.status == kui_agent_tasks::TaskStatus.Running { running += 1; }
        }
    }
    assert(active == 9 && nw == 4 && pf == 3 && ek == 2);
    assert(total_asks == 5 && waiting == 5 && running == 4 && done_n == 2);

    let done_s, tot_s = tasks[0].step_counts();
    assert(done_s == 2 && tot_s == 4 && abs(tasks[0].progress() - 0.5) < 0.001);
    assert(kui_agent_tasks::artifact_kind_from_filename("load-test-results.csv") == kui_agent_tasks::TaskArtifactKind.Sheet);
    assert(kui_agent_tasks::artifact_kind_from_filename("event-schema.json") == kui_agent_tasks::TaskArtifactKind.Code);
    assert(kui_agent_tasks::artifact_kind_from_filename("staging") == kui_agent_tasks::TaskArtifactKind.Folder);
    assert(kui_agent_tasks::artifact_kind_from_filename("empty-states.png") == kui_agent_tasks::TaskArtifactKind.Image);
    assert(kui_agent_tasks::artifact_kind_from_filename("ingest-design.md") == kui_agent_tasks::TaskArtifactKind.Doc);
}

fn test_dynamic_consecutive_task_creation_and_selection() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_tasks::new("agent-tasks");
    let base = kui_ui::eid_hash("agent-tasks");

    tasks_frame(s, ui, dl);
    assert(s.tasks.len == 11 && s.active_task_count() == 9);

    // Open composer via "New task" button; verify blank/whitespace title is rejected.
    assert(kui_ui::click_eid(ui, kui_agent_tasks::key(base, "head-new-task")));
    tasks_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.35);
    tasks_frame(s, ui, dl);
    assert(s.new_open);

    kui_ui::type_text(ui, "   ");
    tasks_frame(s, ui, dl);
    assert(kui_ui::click_eid(ui, kui_agent_tasks::key(base, "new-create-btn")));
    tasks_frame(s, ui, dl);
    assert(s.tasks.len == 11);

    // Clear spaces, pick "Platform" project from dropdown, type custom task #1, click Create.
    s.new_editor.set_text("");
    assert(kui_ui::click_eid(ui, kui_agent_tasks::key(base, "new-project-btn")));
    tasks_frame(s, ui, dl);
    kui_ui::advance_test_clock(0.25);
    tasks_frame(s, ui, dl);
    assert(s.project_menu_open);
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_agent_tasks::key(base, "proj-opt"), 1)));
    tasks_frame(s, ui, dl);
    assert(!s.project_menu_open && s.new_project == "Platform");

    ui.set_focus(s.new_editor.id, false);
    kui_ui::type_text(ui, "Audit TLS certificates");
    tasks_frame(s, ui, dl);
    assert(s.new_editor.value == "Audit TLS certificates");
    assert(kui_ui::click_eid(ui, kui_agent_tasks::key(base, "new-create-btn")));
    tasks_frame(s, ui, dl);
    assert(s.tasks.len == 12);
    assert(s.tasks[0].title == "Audit TLS certificates" && s.tasks[0].project == "Platform");
    let first_id = s.tasks[0].id;
    assert(s.selected_id == first_id);
    assert(s.new_editor.value.len == 0);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_tasks::AgentTasksEventKind.CreateTask);

    // Mid-entrance animation check on fresh row (420ms pro_ease): height grows between 60ms and 500ms.
    kui_ui::advance_test_clock(0.06);
    tasks_frame(s, ui, dl);
    let mid_h = ui.bounds_of(kui_ui::eid_child(kui_agent_tasks::key(base, "row"), first_id)).size.height;
    kui_ui::advance_test_clock(0.5);
    tasks_frame(s, ui, dl);
    let full_h = ui.bounds_of(kui_ui::eid_child(kui_agent_tasks::key(base, "row"), first_id)).size.height;
    assert(mid_h < full_h && abs(full_h - 40.0) < 0.5);

    // Create a SECOND arbitrary task consecutively via Return key — both must coexist independently!
    ui.set_focus(s.new_editor.id, false);
    kui_ui::type_text(ui, "Backfill EU invoice metrics");
    tasks_frame(s, ui, dl);
    kui_ui::press_key(ui, "Return");
    tasks_frame(s, ui, dl);
    assert(s.tasks.len == 13);
    assert(s.tasks[0].title == "Backfill EU invoice metrics");
    assert(s.tasks[1].title == "Audit TLS certificates");
    let second_id = s.tasks[0].id;
    assert(second_id != first_id && s.selected_id == second_id);

    // Select first created task independently, then second created task independently.
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tasks::key(base, "row"), first_id)));
    tasks_frame(s, ui, dl);
    assert(s.selected_id == first_id);
    assert(kui_ui::drawlist_has_text(dl, "Audit TLS certificates"));

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tasks::key(base, "row"), second_id)));
    tasks_frame(s, ui, dl);
    assert(s.selected_id == second_id);
    assert(kui_ui::drawlist_has_text(dl, "Backfill EU invoice metrics"));

    kui_ui::set_test_clock(false);
}

fn test_inspector_steps_approve_artifacts_and_keyboard() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_tasks::new("agent-tasks");
    let base = kui_ui::eid_hash("agent-tasks");

    tasks_frame(s, ui, dl);
    assert(s.selected_id == "ingest");

    // Clicking "Needs you" badge on "dashboard" emits OpenInbox + Navigate("Inbox") WITHOUT selecting "dashboard".
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tasks::key(base, "needs"), "dashboard")));
    tasks_frame(s, ui, dl);
    assert(s.selected_id == "ingest");
    assert(s.events.len == 2);
    assert(s.events[0].kind == kui_agent_tasks::AgentTasksEventKind.OpenInbox && s.events[0].task_id == "dashboard");
    assert(s.events[1].kind == kui_agent_tasks::AgentTasksEventKind.Navigate && s.events[1].text == "Inbox");

    // Toggle step 2 on "ingest" -> done_n changes from 2 to 3.
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(kui_agent_tasks::key(base, "step"), "ingest"), 2)));
    tasks_frame(s, ui, dl);
    let d_n, _ = s.tasks[0].step_counts();
    assert(d_n == 3 && s.events.len == 1 && s.events[0].kind == kui_agent_tasks::AgentTasksEventKind.StepToggled);

    // Open two artifact tabs ("load-test-results.csv" & "event-schema.json"), then close via Backspace.
    assert(kui_ui::click_eid(ui, kui_ui::eid_index(kui_ui::eid_child(kui_agent_tasks::key(base, "art"), "ingest"), 1)));
    tasks_frame(s, ui, dl);
    assert(s.inspector_tabs.len == 2 && s.active_inspector_tab == 1);
    assert(kui_ui::drawlist_has_text(dl, "Rate / min"));

    kui_ui::press_key(ui, "Backspace");
    tasks_frame(s, ui, dl);
    assert(s.inspector_tabs.len == 1 && s.active_inspector_tab == 0);

    // Select "weekly" (Approval ask) and click Approve -> completes task & moves to Done!
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tasks::key(base, "row"), "weekly")));
    tasks_frame(s, ui, dl);
    assert(s.selected_id == "weekly");
    assert(kui_ui::click_eid(ui, kui_agent_tasks::key(base, "panel-approve-btn")));
    tasks_frame(s, ui, dl);
    let widx = s.find_task_idx("weekly");
    assert(s.tasks[widx].is_done() && s.tasks[widx].decided.len == 1);
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_tasks::AgentTasksEventKind.Approved);

    // Keyboard j / k navigation & group fold/unfold
    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tasks::key(base, "row"), "ingest")));
    tasks_frame(s, ui, dl);
    kui_ui::press_key(ui, "j");
    tasks_frame(s, ui, dl);
    assert(s.selected_id == "dashboard");
    kui_ui::press_key(ui, "k");
    tasks_frame(s, ui, dl);
    assert(s.selected_id == "ingest");

    // ArrowLeft from task jumps cursor to parent group; second ArrowLeft folds group!
    kui_ui::press_key(ui, "Left");
    tasks_frame(s, ui, dl);
    assert(s.tree_cursor.is_group && s.tree_cursor.key == "Northwind");
    kui_ui::press_key(ui, "Left");
    tasks_frame(s, ui, dl);
    assert(s.is_group_folded("Northwind"));

    // Mid-fold animation check on Northwind group
    kui_ui::advance_test_clock(0.06);
    tasks_frame(s, ui, dl);
    let fold_mid = ui.bounds_of(kui_ui::eid_child(kui_agent_tasks::key(base, "gfold-body"), "Northwind")).size.height;
    assert(fold_mid > 0.0);

    // ArrowRight unfolds Northwind
    kui_ui::press_key(ui, "Right");
    tasks_frame(s, ui, dl);
    assert(!s.is_group_folded("Northwind"));

    kui_ui::set_test_clock(false);
}

fn test_mobile_sheet_loading_empty_and_status_grouping() {
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true, 1.0);

    var s = kui_agent_tasks::new("agent-tasks");
    let base = kui_ui::eid_hash("agent-tasks");

    // Mobile width 390x760: rows are 52px tall; clicking a row opens the slide-over mobile sheet!
    tasks_frame(s, ui, dl, 390.0, 760.0);
    let row_b = ui.bounds_of(kui_ui::eid_child(kui_agent_tasks::key(base, "row"), "ingest"));
    assert(abs(row_b.size.height - 52.0) < 0.5 && row_b.size.width <= 390.0);
    assert(!s.mobile_sheet_open);

    assert(kui_ui::click_eid(ui, kui_ui::eid_child(kui_agent_tasks::key(base, "row"), "dashboard")));
    tasks_frame(s, ui, dl, 390.0, 760.0);
    kui_ui::advance_test_clock(0.35);
    tasks_frame(s, ui, dl, 390.0, 760.0);
    assert(s.mobile_sheet_open);
    assert(ui.bounds_of(kui_agent_tasks::key(base, "mobile-sheet-card")).size.width > 280.0);

    // Escape closes mobile sheet
    kui_ui::press_key(ui, "Escape");
    tasks_frame(s, ui, dl, 390.0, 760.0);
    assert(!s.mobile_sheet_open);

    // Group by Status & Done tab
    s.set_group_by(kui_agent_tasks::TaskGroupBy.Status);
    tasks_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Waiting on you"));
    assert(kui_ui::drawlist_has_text(dl, "Running"));

    // Loading & Empty states under reduced motion
    ui.reduced_motion = true;
    s.set_loading(true);
    tasks_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "Loading…"));

    s.set_loading(false);
    s.set_empty(true);
    tasks_frame(s, ui, dl, 1280.0, 760.0);
    assert(kui_ui::drawlist_has_text(dl, "No active tasks"));
    assert(kui_ui::drawlist_has_text(dl, "Nothing open"));

    kui_ui::set_test_clock(false);
}
