import std;
import math;
import kgpui from "../vendor/kgpui";
import kgpui.browser;
import kui from "../registry";
import kui.components.tool_call;

fn inspector_frame(st:kui_tool_call::InvocationInspector&,ui:kui_ui::Ui&,dl:kui_ui::DrawList&,width:f32=390.0,feedback:i32=0) {
    if ui.events.len > 0 { kui_ui::dispatch_events(ui); }
    ui.begin_frame(width,760.0);
    ui.clipboard_result = feedback;
    let el = st.render(ui);
    let root = kui_ui::div(ui).size_full().flex_col().items_center().child(el);
    kui_ui::finish_frame(ui,dl,root.idx);
    ui.clear_events();
}

fn test_tool_decisions() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.reduced_motion = true;
    var st = kui_tool_call::new("host",[
        kui_tool_call::Invocation {name:"A",action:"First",input:"1",output:"Confirm",state:kui_tool_call::ToolState.Approval},
        kui_tool_call::Invocation {name:"A",action:"Second",input:"2",output:"Confirm",state:kui_tool_call::ToolState.Approval},
        kui_tool_call::Invocation {name:"B",action:"Third",input:"3",output:"Timed out",state:kui_tool_call::ToolState.Failed}
    ]).durations(["90ms"]).visibility(false);
    let base = kui_ui::eid_hash("host");
    inspector_frame(st,ui,dl);
    assert(st.compact && !st.visible && st.calls[0].duration == "90ms");
    st.request(0,kui_tool_call::ToolAction.Retry);
    st.request(2,kui_tool_call::ToolAction.Approve);
    assert(st.events.len == 0);
    assert(kui_ui::click_eid(ui,kui_tool_call::key(base,0,"deny")));
    inspector_frame(st,ui,dl);
    assert(st.calls[0].state == kui_tool_call::ToolState.Denied && st.events[0].kind == kui_tool_call::ToolAction.Deny);
    assert(kui_ui::click_eid(ui,kui_tool_call::key(base,1,"approve")));
    inspector_frame(st,ui,dl);
    assert(st.calls[1].state == kui_tool_call::ToolState.Running && st.events[0].index == 1);
    assert(kui_ui::click_eid(ui,kui_tool_call::key(base,2,"retry")));
    inspector_frame(st,ui,dl);
    assert(st.events.len == 1 && st.events[0].index == 2 && st.events[0].kind == kui_tool_call::ToolAction.Retry);
    assert(st.calls[1].state == kui_tool_call::ToolState.Running && st.calls[2].state == kui_tool_call::ToolState.Running);
    st.calls[1].state = kui_tool_call::ToolState.Done;
    st.calls[1].output = "Host result";
    inspector_frame(st,ui,dl,628.0);
    inspector_frame(st,ui,dl,628.0);
    assert(!st.compact && kui_ui::drawlist_has_text(dl,"Host result") && st.events.len == 0);
}

fn test_tool_copy_and_disclosure() {
    var ui = kui_ui::Ui {..};
    var dl = kui_ui::DrawList {..};
    kui::reset_theme();
    kui::init(ui);
    ui.clipboard_async = true;
    kui_ui::set_test_clock(true,1.0);
    var st = kui_tool_call::sample(ui);
    let base = kui_ui::eid_hash(st.id_str);
    let head = kui_ui::eid_child(base,"tools");
    let copy = kui_tool_call::key(base,2,"copy");
    inspector_frame(st,ui,dl);
    kui_ui::advance_test_clock(0.5);
    inspector_frame(st,ui,dl);
    let normal = ui.bounds_of(base).size.height;
    assert(ui.bounds_of(head).size.height == 45.0);
    assert(kui_ui::click_eid(ui,kui_tool_call::key(base,2,"call")));
    inspector_frame(st,ui,dl);
    kui_ui::advance_test_clock(0.10);
    inspector_frame(st,ui,dl);
    let middle = ui.bounds_of(base).size.height;
    kui_ui::advance_test_clock(0.6);
    inspector_frame(st,ui,dl);
    assert(st.open_idx == 2 && middle > normal && ui.bounds_of(base).size.height > middle);
    assert(kui_ui::click_eid(ui,copy));
    inspector_frame(st,ui,dl);
    assert(ui.clipboard_pending && ui.clipboard_buf == st.calls[2].input && st.copied_idx == -1);
    inspector_frame(st,ui,dl,390.0,-1);
    assert(st.copied_idx == 2 && !st.copy_ok && kui_ui::drawlist_has_text(dl,"Copy failed"));
    assert(kui_ui::click_eid(ui,copy));
    inspector_frame(st,ui,dl);
    inspector_frame(st,ui,dl,390.0,1);
    assert(st.copy_ok && kui_ui::drawlist_has_text(dl,"Copied"));
    assert(kui_ui::click_eid(ui,kui_tool_call::key(base,0,"call")));
    inspector_frame(st,ui,dl);
    assert(st.copied_idx == -1 && st.open_idx == 0);
    assert(kui_ui::click_eid(ui,head));
    inspector_frame(st,ui,dl);
    kui_ui::advance_test_clock(0.6);
    inspector_frame(st,ui,dl);
    assert(!st.group_open && ui.bounds_of(base).size.height == 47.0);
    assert(kui_ui::click_eid(ui,head));
    inspector_frame(st,ui,dl);
    assert(st.group_open && st.group_epoch == 1 && st.open_idx == 0);
    kui_ui::set_test_clock(false);
}
