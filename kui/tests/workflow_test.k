import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.workflow_builder;

fn test_default_route_and_disabled_step() {
    kui::reset_theme();
    var st = kui_workflow_builder::new();
    assert(st.nodes.len == 7 && st.edges.len == 5);
    let plan = st.build_execution_plan();
    assert(plan.len == 5 && plan[0].id == "n1" && plan[1].id == "n3" && plan[2].id == "n4" && plan[3].id == "n5" && plan[4].id == "n6");
    st.start_test_run(true);
    assert(st.runs[0].total_ms == 932 && st.runs[0].total_credits == 21);
    st.nodes[3].enabled = false;
    let skip = st.build_execution_plan();
    assert(skip.len == 4 && skip[2].id == "n5" && skip[2].incoming == 3);
    st.remove_edge(3);
    st.start_test_run(true);
    assert(st.runs[0].steps[3].id == "n7" && st.runs[0].number == 105 && st.runs[1].steps[4].id == "n6");
}

fn test_graph_and_run_frames() {
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    var st = kui_workflow_builder::new();
    st.start_test_run(false);
    ui.begin_frame(880.0,750.0);
    let base = kui_ui::eid_hash(st.id_str);
    st.update(ui,base);
    let root = st.graph(ui,base,2,0.3);
    kui_ui::finish_frame(ui,dl,root.idx);
    assert(kui_ui::drawlist_has_text(dl,"Running"));
    assert(kui_ui::drawlist_has_text(dl,"640ms"));
    assert(dl.vertices.len > 5000);
}

fn draw_wf(st: kui_workflow_builder::WorkflowBuilderScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, width: f32 = 1152.0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    let root = st.render(ui);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_desktop_first_frame_and_palette() {
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = true;
    var st = kui_workflow_builder::new();
    let base = kui_ui::eid_hash(st.id_str);
    draw_wf(st,ui,dl);
    let b = ui.bounds_of(kui_workflow_builder::act(base,"node",0));
    assert(abs(b.origin.x-675.0)<1.0 && b.size.width == 256.0 && b.size.height == 103.0);
    assert(st.selected_node == -1 && kui_ui::drawlist_has_text(dl,"94%"));
    assert(kui_ui::click_eid(ui,kui_workflow_builder::act(base,"template",3)));
    draw_wf(st,ui,dl);
    assert(st.nodes.len == 8 && st.nodes[7].title == "Webhook" && st.selected_node == 7);
}

fn test_agent_utf16_patterns() {
    let c0 = kui::agent_pixel_cells("Classify customer");
    assert(!c0[0] && c0[1] && !c0[2] && !c0[3] && c0[4] && !c0[5] && c0[6] && c0[7] && c0[8]);
    let c1 = kui::agent_pixel_cells(" 风控助手 ");
    assert(c1[0] && c1[1] && c1[2] && !c1[3] && c1[4] && !c1[5] && c1[6] && !c1[7] && c1[8]);
    let c2 = kui::agent_pixel_cells("审核🚀");
    assert(!c2[0] && c2[1] && !c2[2] && !c2[3] && c2[4] && !c2[5] && c2[6] && c2[7] && c2[8]);
    let c3 = kui::agent_pixel_cells("");
    assert(c3[0] && !c3[1] && c3[2] && c3[3] && c3[4] && c3[5] && !c3[6] && c3[7] && !c3[8]);
}

fn hit(st: kui_workflow_builder::WorkflowBuilderScreen&, ui: kui_ui::Ui&, dl: kui_ui::DrawList&, name: const u8[:], index: i64 = -1) {
    let base = kui_ui::eid_hash(st.id_str);
    assert(kui_ui::click_eid(ui,kui_workflow_builder::act(base,name,index)));
    draw_wf(st,ui,dl);
}

fn test_inspector_keyboard_picker_and_comments() {
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = true;
    var st = kui_workflow_builder::new();
    draw_wf(st,ui,dl);
    hit(st,ui,dl,"node",2);
    assert(st.selected_node == 2);
    hit(st,ui,dl,"menu",4);
    hit(st,ui,dl,"option",1);
    hit(st,ui,dl,"agent-tool",2);
    assert(st.nodes[2].model == 1 && st.nodes[2].tools.len == 3);
    hit(st,ui,dl,"title");
    kui_ui::press_key(ui,"a",false,true);
    kui_ui::type_text(ui,"客户分类");
    draw_wf(st,ui,dl);
    assert(st.nodes[2].title == "客户分类");
    hit(st,ui,dl,"expr");
    kui_ui::press_key(ui,"a",false,true);
    kui_ui::type_text(ui,"rvc");
    draw_wf(st,ui,dl);
    assert(st.nodes[2].expr == "rvc" && !st.run_panel_open);
    kui_ui::press_key(ui,"Escape");
    draw_wf(st,ui,dl);
    hit(st,ui,dl,"node",2);
    assert(st.title.value == "客户分类" && st.expr.value == "rvc");
    kui_ui::press_key(ui,"a");
    draw_wf(st,ui,dl);
    assert(st.picker == 2 && ui.is_focused(st.search.id));
    kui_ui::type_text(ui,"mail");
    draw_wf(st,ui,dl);
    hit(st,ui,dl,"pick",15);
    assert(st.nodes.len == 8 && st.edges.len == 6 && st.nodes[7].title == "Send email");
    kui_ui::press_key(ui,"Delete");
    draw_wf(st,ui,dl);
    assert(st.nodes.len == 7 && st.edges.len == 5);
    kui_ui::press_key(ui,"c");
    draw_wf(st,ui,dl);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,button:1,x:540.0,y:210.0,..},"");
    draw_wf(st,ui,dl);
    assert(st.open_comment == 0 && st.comments.len == 1);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,button:1,x:540.0,y:210.0,..},"");
    draw_wf(st,ui,dl);
    hit(st,ui,dl,"resolve");
    assert(st.comments.len == 0 && st.open_comment == -1);
}

fn test_run_timing_errors_tabs_and_replay() {
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    kui_ui::set_test_clock(true,4.0);
    var st = kui_workflow_builder::new();
    draw_wf(st,ui,dl);
    hit(st,ui,dl,"run");
    assert(st.running && st.events[0].kind == kui_workflow_builder::WorkflowBuilderEvent.RunStarted);
    kui_ui::advance_test_clock(0.1);
    draw_wf(st,ui,dl);
    assert(st.ch > 522.0 && st.ch < 742.0);
    kui_ui::advance_test_clock(0.62);
    draw_wf(st,ui,dl);
    assert(kui_ui::drawlist_has_text(dl,"12ms") && !kui_ui::drawlist_has_text(dl,"640ms"));
    kui_ui::advance_test_clock(2.079);
    draw_wf(st,ui,dl);
    assert(st.running && st.runs.len == 0);
    kui_ui::advance_test_clock(0.002);
    draw_wf(st,ui,dl);
    assert(!st.running && st.runs.len == 1 && st.events[0].value == 932);
    assert(kui_ui::drawlist_has_text(dl,"932ms · 21 credits"));
    ui.reduced_motion = true;
    hit(st,ui,dl,"tab",0);
    assert(kui_ui::drawlist_has_text(dl,"elena@linear.app"));
    hit(st,ui,dl,"tab",1);
    assert(kui_ui::drawlist_has_text(dl,"Active"));
    hit(st,ui,dl,"tab",2);
    hit(st,ui,dl,"run-row",1);
    hit(st,ui,dl,"source",1);
    assert(st.nodes[1].configured && st.nodes[1].sub == "From S3 Uploads");
    assert(kui_ui::drawlist_has_text(dl,"No warnings or errors"));
    hit(st,ui,dl,"tab",3);
    assert(kui_ui::drawlist_has_text(dl,"92ms"));
    hit(st,ui,dl,"rerun");
    assert(!st.running && st.run_count == 2 && st.runs[0].number == 105);
    kui_ui::set_test_clock(false);
}

fn test_pan_drag_shortcuts_and_mobile() {
    kui::reset_theme();
    var ui = kui_ui::Ui { .. };
    var dl = kui_ui::DrawList { .. };
    kui::init(ui);
    ui.reduced_motion = true;
    var st = kui_workflow_builder::new();
    draw_wf(st,ui,dl);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:749.0,y:250.0,..},"");
    draw_wf(st,ui,dl);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseMove,x:745.0,y:250.0,..},"");
    draw_wf(st,ui,dl);
    assert(st.nodes[2].x == 0.0);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,x:655.0,y:250.0,..},"");
    draw_wf(st,ui,dl);
    assert(st.selected_node == -1 && abs(st.nodes[2].x+100.0) < 0.01);
    kui_ui::press_key(ui,"Down");
    draw_wf(st,ui,dl);
    kui_ui::press_key(ui,"Down");
    draw_wf(st,ui,dl);
    assert(st.selected_node == 2);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.KeyDown,alt:true,shift:true,..},"Right");
    draw_wf(st,ui,dl);
    assert(abs(st.nodes[2].x+50.0) < 0.01);
    kui_ui::press_key(ui,"Escape");
    draw_wf(st,ui,dl);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseDown,x:548.0,y:204.0,..},"");
    draw_wf(st,ui,dl);
    ui.push_event_key(kui_ui::UiEvent {kind:kui_ui::UiEventKind.MouseUp,x:448.0,y:224.0,..},"");
    draw_wf(st,ui,dl);
    assert(abs(st.pan_x-302.16)<0.01 && st.pan_y == 96.0);
    draw_wf(st,ui,dl,390.0);
    st.fit_to_view();
    draw_wf(st,ui,dl,390.0);
    let base = kui_ui::eid_hash(st.id_str);
    let box = ui.bounds_of(kui_workflow_builder::act(base,"palette"));
    assert(st.zoom == 0.55 && box.size.width == 356.0 && box.size.height == 340.0);
    st.set_loading(true);
    st.start_test_run(true);
    assert(!st.running && st.runs.len == 0);
    st.set_loading(false);
    st.set_empty(true);
    assert(st.build_execution_plan().len == 0);
}

fn test_custom_workflow_reorder_cycle_and_cleanup() {
    var st = kui_workflow_builder::new();
    let items: kui_workflow_builder::WorkflowNode[3] = [
        kui_workflow_builder::node("end",kui_workflow_builder::template_at(17),0.0,300.0),
        kui_workflow_builder::node("hook",kui_workflow_builder::template_at(3),0.0,0.0),
        kui_workflow_builder::node("notify",kui_workflow_builder::template_at(14),0.0,150.0),
    ];
    assert(st.with_nodes(items));
    var edges: kui_workflow_builder::WorkflowEdge[2] = [
        kui_workflow_builder::WorkflowEdge {id:3,src:1,dst:2},
        kui_workflow_builder::WorkflowEdge {id:5,src:2,dst:1},
    ];
    assert(st.with_edges(edges));
    let plan = st.build_execution_plan();
    assert(plan.len == 2 && plan[0].id == "hook" && plan[1].id == "notify");
    edges[0].dst = 9;
    assert(!st.with_edges(edges) && st.edges[0].dst == 2);
    assert(st.delete_node(0) && st.edges[0].dst == 1 && st.edges[0].src == 0);
    assert(st.delete_node(1) && st.edges.len == 0);
    for i in 0..18 {
        let idx = st.add_node_from_template(kui_workflow_builder::template_at(i));
        assert(idx == i+1);
    }
    assert(st.nodes.len == 19 && st.nodes[18].node_type == "end");
}
