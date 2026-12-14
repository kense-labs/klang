import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.inbox;
fn test_inbox_defaults() {
    let items = kui_inbox::default_inbox_items();
    let tasks = kui_inbox::default_inbox_tasks();
    let assets = kui_inbox::default_inbox_artifacts();
    assert(items.len == 7 && tasks.len == 5 && assets.len == 4);
    assert(items[0].default_option_id() == "kafka" && assets[1].rows[2].cells[1] == "8,500");
}

fn test_inbox_order() {
    var ui = kui_ui::Ui {..};
    kui::init(ui);
    var s = kui_inbox::new();
    assert(s.open_count() == 5 && s.done_count() == 2);
    s.choose(1);
    s.later(ui);
    assert(s.selected == "empty-state" && s.records[6].id == "queue");
    s.select_item(s.index_of("weekly-update"),false);
    assert(s.submit_current(ui,kui_inbox::InboxAnswer.Approve));
    assert(s.selected == "launch-tone" && s.open_count() == 4 && s.done_count() == 3);
    assert(!s.submit_current(ui));
    s.reopen("weekly-update",ui);
    assert(s.records[0].id == "weekly-update" && !s.records[0].completed);
    assert(s.records[s.index_of("queue")].chosen == "sqs");
}

fn test_inbox_artifact_model() {
    var s = kui_inbox::new();
    let count,total = s.artifacts[1].sheet_stats();
    assert(count == 6 && total == 53635.0);
    let order = s.artifacts[3].folder_order("TOML",true);
    assert(order.len == 1 && s.artifacts[3].entries[order[0]].name == "replay-worker.toml");
    let sorted = s.artifacts[3].folder_order("",false);
    assert(sorted.len == 4 && sorted[0] == 3 && sorted[3] == 1);
    s.open_artifact("load-test-results.csv");
    assert(s.active_panel == 2 && s.panels.len == 3);
    s.close_tab(2);
    assert(s.panels.len == 2 && s.active_panel == 1);
    s.close_tab(1);
    s.close_tab(0);
    assert(!s.shell.panel_open && s.panels.len == 1 && s.active_panel == 0);
    s.open_artifact("staging");
    assert(s.shell.panel_open && s.artifact_index() == 3);
}

fn ib_frame(s: kui_inbox::AgentInboxScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, w: f32 = 1440.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(w,760.0);
    let root = s.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}
fn test_inbox_option_and_reply() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    var s = kui_inbox::new();
    let base = kui_ui::eid_hash(s.id_str);
    let kafka = kui_inbox::opt_id(base,"queue","kafka");
    let sqs = kui_inbox::opt_id(base,"queue","sqs");
    kui_ui::set_test_clock(true,5.0);
    defer kui_ui::set_test_clock(false);
    ib_frame(s,ui,dl);
    assert(ui.bounds_of(kafka).size.height == 146.0 && ui.bounds_of(sqs).size.height == 60.0);
    assert(kui_ui::click_eid(ui,sqs));
    ib_frame(s,ui,dl);
    kui_ui::advance_test_clock(0.060);
    ib_frame(s,ui,dl);
    let middle = ui.bounds_of(sqs).size.height;
    assert(middle > 60.0 && middle < 146.0);
    kui_ui::advance_test_clock(0.80);
    ib_frame(s,ui,dl);
    assert(abs(ui.bounds_of(sqs).size.height-146.0)<0.1);
    kui_ui::type_text(ui,"r");
    ib_frame(s,ui,dl);
    assert(ui.is_focused(kui_inbox::editor_id(s.reply)));
    kui_ui::type_text(ui,"j 2 说明");
    ib_frame(s,ui,dl);
    assert(s.reply.value() == "j 2 说明" && s.selected == "queue");
    kui_ui::press_key(ui,"Return");
    ib_frame(s,ui,dl);
    assert(s.selected_id() == "empty-state" && s.records[0].done_label() == "SQS — j 2 说明");
    assert(s.events.len == 2 && s.events[0].kind == kui_inbox::AgentInboxEvent.Decide && s.events[1].kind == kui_inbox::AgentInboxEvent.Select);
    assert(s.events[0].target == "queue" && s.events[1].target == "empty-state");
    assert(s.status_announcement() == "Sent. 4 left.");
    kui_ui::type_text(ui,"u");
    ib_frame(s,ui,dl);
    assert(s.selected == "queue" && s.open_count() == 5);
}

fn test_inbox_narrow_question_approval_and_caught_up() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_inbox::new();
    let root = kui_ui::eid_hash(s.id_str);
    ib_frame(s,ui,dl,390.0);
    assert(!kui_ui::drawlist_has_text(dl,"Recommended"));
    assert(kui_ui::click_eid(ui,kui_inbox::row_id(root,"launch-tone")));
    ib_frame(s,ui,dl,390.0);
    assert(s.reading && s.selected == "launch-tone" && !s.submit_current(ui));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(root,200)));
    ib_frame(s,ui,dl,390.0);
    assert(s.answer.value() == "Technical & matter-of-fact");
    ui.set_focus(kui_inbox::editor_id(s.answer));
    kui_ui::press_key(ui,"Return",true);
    ib_frame(s,ui,dl,390.0);
    kui_ui::type_text(ui,"中文");
    ib_frame(s,ui,dl,390.0);
    kui_ui::press_key(ui,"Return");
    ib_frame(s,ui,dl,390.0);
    assert(s.records[3].done.text[..] == "Technical & matter-of-fact\n中文");
    assert(s.selected == "old-api");
    s.select_item(2,true);
    kui_ui::type_text(ui,"d");
    ib_frame(s,ui,dl,390.0);
    assert(s.records[2].done.answer == kui_inbox::InboxAnswer.Decline);
    s.reopen("weekly-update",ui);
    s.reply.set_value("Please adjust the subject");
    assert(s.submit_current(ui) && s.records[0].done.answer == kui_inbox::InboxAnswer.Choice);
    for _ in 0..3 { assert(s.submit_current(ui)); }
    ib_frame(s,ui,dl,390.0);
    assert(s.open_count() == 0 && kui_ui::drawlist_has_text(dl,"You're all caught up"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(root,"undo")));
    ib_frame(s,ui,dl,390.0);
    assert(s.open_count() == 1 && s.selected == s.records[0].id);
}

fn test_inbox_multi_tab_controls() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_inbox::new();
    let base = kui_ui::eid_hash(s.id_str);
    let doc = kui_ui::eid_child(kui_ui::eid_child(base,"artifact"),"ingest-design.md");
    ib_frame(s,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,101)));
    ib_frame(s,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(doc,2)));
    ib_frame(s,ui,dl);
    assert(s.artifacts[0].checklist[2].checked && s.events[0].kind == kui_inbox::AgentInboxEvent.ArtifactChanged);
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,102)));
    ib_frame(s,ui,dl);
    let sheet = kui_ui::eid_child(kui_ui::eid_child(base,"artifact"),"load-test-results.csv");
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(sheet,114)));
    ib_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"C2") && kui_ui::drawlist_has_text(dl,"Sum 53635"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"new-tab")));
    ib_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"Suggested artifacts"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(kui_ui::eid_child(base,"file"),"staging")));
    ib_frame(s,ui,dl);
    assert(s.panels.len == 4 && s.artifact_index() == 3);
    ui.set_focus(kui_inbox::editor_id(s.search));
    kui_ui::type_text(ui,"toml");
    ib_frame(s,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"docker-compose.yml"));
    assert(kui_ui::drawlist_has_text(dl,"replay-worker.toml"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_index(base,100)));
    ib_frame(s,ui,dl);
    assert(s.active_panel == 0 && s.artifacts[0].checklist[2].checked);
}

fn test_inbox_fast_send() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    var s = kui_inbox::new();
    let base = kui_ui::eid_hash(s.id_str);
    let send = kui_inbox::action(base,"send");
    kui_ui::set_test_clock(true,5.0);
    defer kui_ui::set_test_clock(false);
    ib_frame(s,ui,dl);
    let y = ui.bounds_of(send).origin.y;
    assert(kui_ui::click_eid(ui,kui_inbox::opt_id(base,"queue","sqs")));
    ib_frame(s,ui,dl);
    for _ in 0..8 {
        kui_ui::advance_test_clock(0.016);
        ib_frame(s,ui,dl);
        assert(abs(ui.bounds_of(send).origin.y-y)<1.0);
    }
    assert(kui_ui::click_eid(ui,send));
    ib_frame(s,ui,dl);
    assert(s.open_count() == 4 && s.records[0].done_label() == "SQS");
}
