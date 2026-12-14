import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.agent_run_detail;

fn test_migration_metrics() {
    var s = kui_agent_run_detail::new();
    let trace = s.trace();
    assert(trace.time == 43.0 && trace.count == 16 && trace.failed == 1);
    assert(abs(trace.cost-0.76) < 0.0001);
    assert(kui_agent_run_detail::fmt_tok_k(trace.tokens) == "46.6K");
    assert(kui_agent_run_detail::fmt_commas(s.run.steps[3].tokens.input) == "18,640");
    assert(kui_agent_run_detail::fmt_commas(s.run.steps[3].tokens.output) == "2,104");
    assert(trace.axis.ceiling == 70.0 && trace.axis.divisions == 7);
    assert(kui_agent_run_detail::fmt_time(60.0,false) == "1m");
    assert(kui_agent_run_detail::fmt_time(70.0,false) == "1m 10s");
    assert(kui_agent_run_detail::fmt_time(21.7,false) == "21.7s");
    s.step_filter = kui_agent_run_detail::StepFilter.Failed;
    let filtered = s.trace();
    assert(filtered.visible.len == 1 && s.run.steps[filtered.visible[0]].id == "dry-run");
    assert(filtered.tokens == trace.tokens);
}

fn test_custom_record() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    let task = kui_agent_run_detail::step("check","Verify output",kui_agent_run_detail::RunStepKind.Tool,0.3)
        .with_duration(2.45).with_app("Linear").with_cost(0.053).with_tokens(500,12).with_io("Input","Result")
        .with_artifacts([kui_agent_run_detail::RunStepArtifact {name:"Report",kind:"link",summary:"Review"}]);
    let record = kui_agent_run_detail::AgentRunRecord {id:"run",title:"Custom",agent_name:"Test",model:"Model",trigger:"PR 2",steps:[task]};
    var s = kui_agent_run_detail::new("screen").standalone().with_run(record).with_elapsed();
    assert(!s.is_live() && s.selected_step_id() == "check");
    let t = s.trace();
    assert(t.time == 2.75 && t.tokens == 512 && t.visible.len == 1);
    ui.begin_frame(320.0,760.0);
    let base = kui_ui::eid_hash(s.id_str);
    let el = s.page(ui,base,320.0,0.0);
    kui_ui::finish_frame(ui,dl,el.idx);
    assert(kui_ui::drawlist_has_text(dl,"$0.05") && kui_ui::drawlist_has_text(dl,"Verify output"));
    assert(ui.bounds_of(kui_agent_run_detail::row_id(base,"check")).size.height == 52.0);
}

fn run_frame(s:kui_agent_run_detail::AgentRunDetailScreen&,ui:kui_ui::Ui&,dl:kui_ui::DrawList&,width:f32=1280.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    let el = s.render(ui);
    kui_ui::finish_frame(ui,dl,el.idx);
    ui.clear_events();
}

fn test_replay_stop_and_completion() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,0.0);
    var s = kui_agent_run_detail::new();
    let base = kui_ui::eid_hash(s.id_str);
    let stop = kui_ui::eid_child(base,"btn-stop");
    let rerun = kui_ui::eid_child(base,"btn-rerun");
    run_frame(s,ui,dl);
    let first = ui.bounds_of(kui_agent_run_detail::row_id(base,"plan"));
    assert(first.size.height == 32.0 && first.origin.x == 293.0 && first.origin.y == 232.0);
    kui_ui::advance_test_clock(1.0);
    run_frame(s,ui,dl);
    assert(s.effective_elapsed() == 43.0 && s.is_live());
    assert(kui_ui::click_eid(ui,stop));
    run_frame(s,ui,dl);
    assert(s.stopped && s.events.len == 1 && s.events[0].kind == kui_agent_run_detail::AgentRunDetailEvent.Stop);
    assert(s.events[0].id == "run_0042" && s.trace().axis.ceiling == 50.0);
    assert(kui_ui::click_eid(ui,rerun));
    run_frame(s,ui,dl);
    assert(s.is_live() && s.events[0].kind == kui_agent_run_detail::AgentRunDetailEvent.Rerun);
    assert(s.trace().count == 2 && s.trace().time == 3.5 && s.trace().tokens == 4340);
    kui_ui::advance_test_clock(1.0);
    run_frame(s,ui,dl);
    assert(s.trace().count == 3 && s.trace().time == 7.0);
    assert(kui_ui::click_eid(ui,stop));
    run_frame(s,ui,dl);
    kui_ui::advance_test_clock(20.0);
    run_frame(s,ui,dl);
    assert(s.stopped && s.trace().time == 7.0 && s.trace().count == 3);
    assert(kui_ui::click_eid(ui,rerun));
    run_frame(s,ui,dl);
    kui_ui::advance_test_clock(12.7);
    run_frame(s,ui,dl);
    assert(s.is_live() && abs(s.trace().time-47.95) < 0.001);
    kui_ui::advance_test_clock(0.02);
    run_frame(s,ui,dl);
    assert(!s.is_live() && !s.stopped && s.base_elapsed < 0.0 && s.trace().count == 16);
    assert(kui_ui::drawlist_has_text(dl,"Failed"));
    kui_ui::set_test_clock(false);
}

fn test_filtered_navigation() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_run_detail::new();
    let base = kui_ui::eid_hash(s.id_str);
    run_frame(s,ui,dl);
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"step-flt-failed")));
    run_frame(s,ui,dl);
    assert(s.trace().visible.len == 1 && s.focused_idx == 0);
    let row = kui_agent_run_detail::row_id(base,"dry-run");
    assert(kui_ui::click_eid(ui,row));
    run_frame(s,ui,dl);
    assert(s.selected_step_id() == "dry-run" && s.events.len == 1 && s.events[0].id == "dry-run");
    assert(kui_ui::drawlist_has_text(dl,"SQLSTATE 55P03"));
    kui_ui::press_key(ui,"Escape");
    run_frame(s,ui,dl);
    assert(!s.shell.panel_open && s.events.len == 1 && s.events[0].id == "");
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"step-flt-llm")));
    run_frame(s,ui,dl);
    kui_ui::type_text(ui,"j");
    run_frame(s,ui,dl);
    assert(s.shell.panel_open && s.selected_step_id() == "write");
    kui_ui::press_key(ui,"End");
    run_frame(s,ui,dl);
    assert(s.selected_step_id() == "access-rules" && kui_ui::drawlist_has_text(dl,"Streaming step output"));
    kui_ui::type_text(ui,"k");
    run_frame(s,ui,dl);
    assert(s.selected_step_id() == "add-index");
    kui_ui::press_key(ui,"Home");
    run_frame(s,ui,dl);
    assert(s.selected_step_id() == "plan");
}

fn test_inspector_fold_and_copy() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    kui_ui::set_test_clock(true,0.0);
    var s = kui_agent_run_detail::new();
    let base = kui_ui::eid_hash(s.id_str);
    let row = kui_agent_run_detail::row_id(base,"write");
    let input = kui_ui::eid_child(row,"input");
    let output = kui_ui::eid_child(row,"output");
    let fold = kui_ui::eid_child(input,"fold");
    let copy = kui_ui::eid_child(output,"copy");
    let reason = kui_ui::eid_child(row,"reason");
    run_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"18,640 in · 2,104 out"));
    assert(kui_ui::click_eid(ui,copy));
    run_frame(s,ui,dl);
    assert(ui.clipboard_buf == s.run.steps[3].output && kui_ui::drawlist_has_text(dl,"Copied"));
    assert(s.events.len == 1 && s.events[0].kind == kui_agent_run_detail::AgentRunDetailEvent.CopyPayload);
    assert(s.events[0].field == "output" && s.events[0].id == "write");
    kui_ui::advance_test_clock(1.81);
    run_frame(s,ui,dl);
    assert(!kui_ui::drawlist_has_text(dl,"Copied"));
    let initial = ui.bounds_of(copy).origin.y;
    assert(kui_ui::click_eid(ui,fold));
    run_frame(s,ui,dl);
    kui_ui::advance_test_clock(0.08);
    run_frame(s,ui,dl);
    let middle = ui.bounds_of(copy).origin.y;
    kui_ui::advance_test_clock(0.7);
    run_frame(s,ui,dl);
    assert(initial > middle && middle > ui.bounds_of(copy).origin.y);
    assert(kui_ui::click_eid(ui,reason));
    run_frame(s,ui,dl);
    kui_ui::advance_test_clock(0.6);
    run_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"WAL lag"));
    assert(kui_ui::click_eid(ui,kui_agent_run_detail::row_id(base,"schema")));
    run_frame(s,ui,dl);
    kui_ui::advance_test_clock(0.5);
    run_frame(s,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"db/schema.sql"));
    assert(kui_ui::click_eid(ui,row));
    run_frame(s,ui,dl);
    assert(ui.state_of(fold).bool_val && ui.state_of(reason).bool_val);
    kui_ui::set_test_clock(false);
}

fn test_run_empty_and_loading() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var s = kui_agent_run_detail::new().with_empty(true).with_loading(true);
    let base = kui_ui::eid_hash(s.id_str);
    run_frame(s,ui,dl);
    assert(!s.is_live() && kui_ui::drawlist_has_text(dl,"Loading step"));
    s.set_loading(false);
    run_frame(s,ui,dl,390.0);
    assert(s.trace().count == 0 && kui_ui::drawlist_has_text(dl,"No steps recorded"));
    assert(kui_ui::click_eid(ui,kui_ui::eid_child(base,"empty-start")));
    run_frame(s,ui,dl,390.0);
    assert(s.is_live() && !s.empty && s.trace().count == 2);
}
