// ToolCall (InvocationInspector) — Inspect a tool invocation, its arguments, approval gates, and results.
// Direct pure-K port of upstream KUI `registry/src/components/tool_call.rs`
// and `apps/story/src/family_story/operations.rs` ("tool-call").

namespace kui_tool_call;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.clipboard;
import primitives.ops_surface;
import components.pro_chrome;

enum ToolState {
    Running,
    Approval,
    Done,
    Failed,
    Denied,
}

struct Invocation {
    name: const u8[:],
    action: const u8[:],
    input: const u8[:],
    output: const u8[:],
    duration: const u8[:] = "",
    state: ToolState,
}

enum ToolAction {
    Approve,
    Deny,
    Retry,
}

struct Event {
    kind: ToolAction,
    index: i64,
}

struct InvocationInspector {
    id_str: const u8[:] = "tool-call",
    calls: Invocation[..64] = [],
    group_open: bool = true,
    group_epoch: i64 = 0,
    open_idx: i64 = -1,
    copied_idx: i64 = -1,
    copy_ok: bool = false,
    compact: bool = false,
    visible: bool = true,
    clock: f64 = 0.0,
    events: Event[..1] = [],
}

fn new(id:const u8[:] = "tool-call", calls:Invocation[..64] = []) -> InvocationInspector {
    InvocationInspector {id_str:id,calls:calls,clock:kui_ui::now_secs()}
}

fn durations(st:InvocationInspector, labels:const u8[:][..64]) -> InvocationInspector {
    var result = st;
    for i in 0..result.calls.len { result.calls[i].duration = if i < labels.len {labels[i]} else {""}; }
    result
}
fn visibility(st:InvocationInspector, visible:bool) -> InvocationInspector {
    InvocationInspector {visible:visible,..st}
}

fn request(st:InvocationInspector&, i:i64, action:ToolAction) {
    if i < 0 || i >= st.calls.len || st.events.len > 0 { return; }
    let state = st.calls[i].state;
    if action == ToolAction.Retry {
        if state != ToolState.Failed { return; }
    } else if state != ToolState.Approval { return; }
    st.calls[i].state = if action == ToolAction.Deny {ToolState.Denied} else {ToolState.Running};
    st.events.push(Event {kind:action,index:i});
}

fn key(base:u64, i:i64, name:const u8[:]) -> u64 {
    kui_ui::eid_child(kui_ui::eid_index(base,20+i),name)
}

fn update(st:InvocationInspector&, ui:kui_ui::Ui&, base:u64) {
    st.events.clear();
    let head = kui_ui::eid_child(base,"tools");
    let width = ui.bounds_of(head).size.width;
    let compact = if width > 0.0 {width+2.0 < 440.0} else {ui.viewport_w < 470.0};
    if width <= 0.0 { ui.request_animation_frame(); }
    st.compact = compact;
    if ui.was_clicked(head) {
        st.group_open = !st.group_open;
        if st.group_open { st.group_epoch += 1; }
    }
    if st.open_idx >= st.calls.len { st.open_idx = -1; }
    for i in 0..st.calls.len {
        if st.group_open {
            if ui.was_clicked(key(base,i,"call")) {
                st.open_idx = if st.open_idx == i {-1} else {i};
                st.copied_idx = -1;
            }
            if ui.was_clicked(key(base,i,"approve")) { st.request(i,ToolAction.Approve); }
            if ui.was_clicked(key(base,i,"deny")) { st.request(i,ToolAction.Deny); }
            if ui.was_clicked(key(base,i,"retry")) { st.request(i,ToolAction.Retry); }
        }
        let copy = key(base,i,"copy");
        let activated = st.group_open && st.open_idx == i && ui.was_clicked(copy);
        let feedback = kui::copy_feedback(ui,copy,st.calls[i].input,activated);
        if feedback != 0 {
            st.copied_idx = i;
            st.copy_ok = feedback > 0;
        }
    }
}

fn wrap(ui:kui_ui::Ui&, id:u64, content:kui_ui::El, amount:f32) -> kui_ui::El {
    let h = ui.bounds_of(id).size.height;
    var shell = kui_ui::div(ui).w_full().flex_none().flex_col().opacity(amount);
    if amount < 0.999 { shell = shell.h(amount*(if h > 0.0 {h} else {125.0})).overflow_hidden(); }
    shell.child(content.id_u64(id).w_full().flex_none())
}

fn detail(st:const InvocationInspector&, ui:kui_ui::Ui&, base:u64, i:i64) -> kui_ui::El {
    let p = kui::paint_get();
    let call = st.calls[i];
    let copy = if st.copied_idx != i {kui::tr(ui,"Copy input","复制输入")}
        else if st.copy_ok {kui::tr(ui,"Copied","已复制")} else {kui::tr(ui,"Copy failed","复制失败")};
    kui_ui::div(ui).flex_col().pl(if st.compact {10.0} else {35.0}).pr(10.0).pb(12.0).gap(8.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().justify_between()
            .child(kui::ops_title(ui,kui::tr(ui,"Input","输入")))
            .child(kui::ops_text_action(ui,key(base,i,"copy"),copy)))
        .child(kui_ui::div(ui).id_u64(key(base,i,"code")).w_full().p(8.0).flex_row().rounded(kui::surface_radius())
            .bg(p.stage).overflow_x_scroll().child(kui::ops_note(ui,call.input).flex_none().whitespace_nowrap()))
        .child(kui::ops_title(ui,kui::tr(ui,"Output","输出")))
        .child(kui::ops_note(ui,if call.output.len > 0 {call.output} else {"—"}))
}

fn action_button(ui:kui_ui::Ui&, id:u64, label:const u8[:], action:const u8[:], primary:bool=false) -> kui_ui::El {
    var aria:u8[>..] = [];
    aria.append(label);
    aria.append(": ");
    aria.append(action);
    let button = kui::ops_text_action(ui,id,label,primary).aria_label(aria);
    if primary {return button;}
    button.border_1().border_color(kui::paint_get().line)
}

fn reason(st:const InvocationInspector&, ui:kui_ui::Ui&, base:u64, i:i64, state:const u8[:]) -> kui_ui::El {
    let call = st.calls[i];
    var row = kui_ui::div(ui).w_full().gap(8.0).pr(10.0).pl(35.0).pb(8.0);
    var note = kui::ops_note(ui,if call.output.len > 0 {call.output} else {state});
    if st.compact {
        row = row.flex_col().items_start();
        note = note.w_full();
    } else {
        row = row.flex_row().items_center();
        note = note.flex_1();
    }
    var buttons = kui_ui::div(ui).flex_row().items_center().gap(6.0);
    if call.state == ToolState.Approval {
        buttons = buttons.child(action_button(ui,key(base,i,"deny"),kui::tr(ui,"Deny","拒绝"),call.action))
            .child(action_button(ui,key(base,i,"approve"),kui::tr(ui,"Allow","批准"),call.action,true));
    } else if call.state == ToolState.Failed {
        buttons = buttons.child(action_button(ui,key(base,i,"retry"),kui::tr(ui,"Retry","重试"),call.action));
    }
    row.child(note).child(buttons)
}
fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}
fn tool_mark(ui: kui_ui::Ui&, name: const u8[:], side: f32, fallback_color: kgpui::Hsla) -> kui_ui::El {
    let bm, ok = kui::infer_app_brand(name);
    if ok {
        return kui::brand_mark_el(ui, bm, side, fallback_color);
    }
    kui::glyph_icon(ui, kui::Glyph.Settings, side, fallback_color)
}

fn section(st:const InvocationInspector&, ui:kui_ui::Ui&, base:u64, i:i64, turn:f32, motion:bool, rm:bool) -> kui_ui::El {
    let p = kui::paint_get();
    let call = st.calls[i];
    var status = kui::tr(ui,"Running","运行中");
    var glyph = kui::Glyph.Clock;
    var ink = p.secondary;
    match call.state {
        Running => {},
        Approval => { status = kui::tr(ui,"Approval required","等待批准"); glyph = kui::Glyph.Lock; },
        Done => { status = kui::tr(ui,"Done","完成"); glyph = kui::Glyph.Check; ink = p.success; },
        Failed => { status = kui::tr(ui,"Failed","失败"); glyph = kui::Glyph.Alert; ink = p.danger; },
        Denied => { status = kui::tr(ui,"Denied","已拒绝"); glyph = kui::Glyph.Close; },
    }
    let open = st.open_idx == i;
    var meta:u8[>..] = [];
    if call.state == ToolState.Done {
        if !st.compact && call.output.len > 0 {
            meta.append(call.output);
            if call.duration.len > 0 { meta.append(" · "); }
        }
        meta.append(call.duration);
    }
    let running = call.state == ToolState.Running;
    let symbol = if running {kui::glyph_spinner(ui,14.0,turn,ink)} else {kui::glyph_icon(ui,glyph,14.0,ink)};
    let blend:f32 = if !running {0.0} else if motion {0.26+sin(turn*TAU)*0.18} else {0.32};
    var aria:u8[>..] = [];
    aria.append(call.name);
    aria.append(": ");
    aria.append(call.action);
    aria.append(" · ");
    aria.append(status);
    var reason_label: u8[..64] = [];
    reason_label.append(status);
    var toggle = kui::ops_action(ui,key(base,i,"call"),aria).w_full().h(40.0).px_pad(10.0).gap(9.0).expanded(open)
        .child(tool_mark(ui,call.name,16.0,p.secondary))
        .child(kui::ops_swap_label(ui,key(base,i,"title"),call.action,13.0,kui_ui::mix_color(p.ink,p.secondary,blend),20.0,true).flex_1().min_w_0());
    if meta.len > 0 { toggle = toggle.child(kui::ops_note(ui,meta).max_w(106.0).truncate()); }
    toggle = toggle.child(symbol).child(kui::glyph_icon(ui,if open {kui::Glyph.Up} else {kui::Glyph.Down},12.0,p.secondary));
    var row = kui_ui::div(ui).w_full().flex_col().child(toggle);
    if call.state == ToolState.Approval || call.state == ToolState.Failed || call.state == ToolState.Denied {
        row = row.child(st.reason(ui,base,i,reason_label));
    }
    let t = kui_ui::clamp01(kui::ops_transition(ui,key(base,i,"fold"),if open {1.0} else {0.0},0.26));
    if open || t > 0.001 {
        row = row.child(wrap(ui,key(base,i,"detail"),st.detail(ui,base,i),t));
    }
    let enter = key(base,i,"enter");
    if !ui.state_of(enter).initialized || ui.state_of(enter).int_val != st.group_epoch {
        ui.state_of(enter).initialized = true;
        ui.state_of(enter).int_val = st.group_epoch;
        ui.state_of(enter).clock.restart(rm);
    }
    let delay:f32 = min(12,i)*0.02;
    let age, active = ui.state_of(enter).clock.time(0.16+delay,rm);
    if active {
        ui.request_animation_frame();
        let phase = kui_ui::clamp01((age-delay)/0.16);
        row = row.relative().top(6.0*(1.0-phase)).opacity(phase);
    }
    row
}

fn render(st:InvocationInspector&, ui:kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    st.update(ui,base);
    let p = kui::paint_get();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    var running = false;
    var failed:i64 = 0;
    var seen:const u8[:][..3] = [];
    var marks = kui_ui::div(ui).flex_row().items_center().flex_none().gap(2.0);
    for call in st.calls {
        if call.state == ToolState.Running { running = true; }
        if call.state == ToolState.Failed { failed += 1; }
        if seen.len >= 3 { continue; }
        var known = false;
        for name in seen { if name == call.name { known = true; break; } }
        if known { continue; }
        seen.push(call.name);
        marks = marks.child(kui_ui::div(ui).size(20.0).flex_row().items_center().justify_center().rounded_full()
            .bg(p.panel).border_1().border_color(p.line).child(tool_mark(ui,call.name,12.0,p.ink)));
    }
    let motion = !rm && st.visible;
    var turn:f32 = 0.0;
    if running && motion {
        turn = (kui_ui::now_secs()-st.clock) as f32*1.15;
        ui.request_animation_frame();
    }
    var title:u8[..128] = [];
    title.append(if running {kui::tr(ui,"Using ","正在使用 ")} else {kui::tr(ui,"Used ","使用了 ")});
    title.append(int_to_str(st.calls.len));
    title.append(if st.calls.len == 1 {kui::tr(ui," tool"," 个工具")} else {kui::tr(ui," tools"," 个工具")});
    var head = kui::ops_action(ui,kui_ui::eid_child(base,"tools"),kui::tr(ui,"Tool calls","工具调用"))
        .w_full().h(45.0).px_pad(14.0).gap(8.0).expanded(st.group_open).border_1().border_color(kgpui::transparent_black())
        .child(marks).child(kui::ops_swap_label(ui,kui_ui::eid_child(base,"title"),title,13.0,p.ink,20.0,true).flex_1().min_w_0());
    if failed > 0 {
        var warning:u8[..64] = [];
        warning.append(int_to_str(failed));
        warning.append(kui::tr(ui," failed"," 项失败"));
        head = head.child(kui::ops_note(ui,warning).text_color(p.danger));
    }
    head = head.child(kui::glyph_icon(ui,if st.group_open {kui::Glyph.Up} else {kui::Glyph.Down},13.0,p.secondary));
    var card = kui::ops_panel(ui).id_u64(base).p(0.0).gap(0.0).w_full().max_w(560.0).child(head);
    let t = kui_ui::clamp01(kui::ops_transition(ui,kui_ui::eid_child(base,"group"),if st.group_open {1.0} else {0.0},0.26));
    if !st.group_open && t <= 0.001 { return card; }
    var rows = kui_ui::div(ui).flex_col().border_t_1().border_color(p.line).p(4.0);
    for i in 0..st.calls.len { rows = rows.child(st.section(ui,base,i,turn,motion,rm)); }
    card.child(wrap(ui,kui_ui::eid_child(base,"rows"),rows,t))
}

fn sample(ui:const kui_ui::Ui&) -> InvocationInspector {
    new("tool-call",[
        Invocation {name:"GitHub",action:kui::tr(ui,"Searched issues in kense-labs/KUI","搜索 kense-labs/KUI 的问题"),
            input:"{\"label\": \"blocking-release\"}",output:kui::tr(ui,"4 results","4 条结果"),state:ToolState.Done},
        Invocation {name:"Linear",action:kui::tr(ui,"Read the release project","查看发布项目"),
            input:"{\"project\": \"KUI Release\"}",output:kui::tr(ui,"2 blocked","2 项阻塞"),state:ToolState.Done},
        Invocation {name:"PostgreSQL",action:kui::tr(ui,"Query pending migrations","查询待处理迁移"),
            input:"SELECT id, status FROM migrations WHERE status = 'pending';",output:kui::tr(ui,"The database connection timed out.","数据库连接超时。"),state:ToolState.Failed},
    ]).durations(["1.2s","760ms","910ms"])
}

var previews: InvocationInspector[24] = [InvocationInspector {};24];

fn demo(ui:kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    let sid = kui_ui::eid_hash("demo:tool-call");
    if ui.begin_demo("tool-call:preview",true) {
        st = sample(ui);
        for i in 0..3 { ui.state_of(key(sid,i,"clock")).clock.stop(); }
    }
    let fail = kui_ui::eid_child(sid,"fail");
    let approve = kui_ui::eid_child(sid,"approval");
    if ui.was_clicked(fail) {
        st.calls[2].state = ToolState.Failed;
        st.calls[2].output = kui::tr(ui,"The database connection timed out.","数据库连接超时。");
    }
    if ui.was_clicked(approve) {
        st.calls[1].state = ToolState.Approval;
        st.calls[1].action = kui::tr(ui,"Create a release checklist","创建发布检查清单");
        st.calls[1].output = kui::tr(ui,"This will create a new issue in Linear.","将在 Linear 创建一个问题。");
    }
    for i in 0..3 {
        if st.calls[i].state != ToolState.Running { continue; }
        if ui.state_of(key(sid,i,"clock")).clock.age(false) >= 0.72 {
            st.calls[i].state = ToolState.Done;
            st.calls[i].output = if i == 2 {kui::tr(ui,"1 pending migration","1 项待处理迁移")} else {kui::tr(ui,"Checklist created","已创建检查清单")};
        } else { ui.request_animation_frame(); }
    }
    let p = kui::paint_get();
    let cap = max(100.0,min(560.0,ui.viewport_w-(if ui.viewport_w < 500.0 {28.0} else {84.0})));
    let card = st.render(ui);
    for event in st.events {
        if event.kind != ToolAction.Deny {
            ui.state_of(key(sid,event.index,"clock")).clock.restart(false);
            ui.request_animation_frame();
        }
    }
    let transcript = kui_ui::div(ui).w_full().flex_col().gap(10.0)
        .child(kui_ui::div(ui).w_full().flex_row().justify_end()
            .child(kui_ui::div(ui).max_w(cap*0.9).px_pad(12.0).py_pad(8.0).rounded(kui::surface_radius()).bg(p.hover)
                .child(kui_ui::text_el(ui,kui::tr(ui,"Is anything blocking the next release?","下次发布还有阻塞项吗？")).text_size(15.0).line_height(24.5).text_color(p.ink))))
        .child(kui_ui::text_el(ui,kui::tr(ui,"Let me check the open issues, project and database.","我来检查待处理问题、项目和数据库。")).text_size(15.0).line_height(24.5).text_color(p.ink))
        .child(card);
    kui_ui::div(ui).w_full().max_w(cap).flex_col().items_center().gap(8.0).child(transcript)
        .child(kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0)
            .child(kui::ops_text_action(ui,fail,kui::tr(ui,"Simulate failure","模拟失败")))
            .child(kui::ops_text_action(ui,approve,kui::tr(ui,"Request approval","请求批准"))))
}
