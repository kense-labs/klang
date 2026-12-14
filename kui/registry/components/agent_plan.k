// AgentPlan (TaskPlan) — Review an ordered execution plan, reorder/edit steps, approve and execute live.
// Direct pure-K port of upstream KUI `registry/src/components/agent_plan.rs`
// and `apps/story/src/family_story/operations.rs` ("agent-plan").

namespace kui_agent_plan;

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
import primitives.field;
import primitives.family;
import primitives.glyph;
import primitives.brand_mark;
import primitives.ops_surface;
import components.pro_chrome;

enum PlanEvent {
    Changed,
    Approve,
    Revise,
    Pause,
    Restart,
}


struct Event {
    kind: PlanEvent,
    paused: bool = false,
}

struct TaskPlan {
    id_str: const u8[:] = "agent-plan",
    goal: const u8[:] = "",
    model_name: const u8[:] = "Kense",
    steps: u8[..4096][..64] = [],
    completed: i64 = 0,
    approved: bool = false,
    paused: bool = false,
    failed: bool = false,
    failure: u8[..4096] = [],
    visible: bool = true,
    clock: f64 = -1.0,
    editing: i64 = -1,
    menu_idx: i64 = -1,
    edit: kui::Field = kui::Field {},
    drag: i64 = -1,
    dragging: bool = false,
    down: kgpui::Point = kgpui::Point {..},
    over: i64 = -1,
    events: Event[..8] = [],
    failure_pending: bool = false,
}

fn new(id: const u8[:] = "agent-plan", goal: const u8[:] = "", steps: const u8[:][..64] = []) -> TaskPlan {
    var st = TaskPlan {id_str:id,goal:goal,clock:kui_ui::now_secs()};
    st.edit.id = kui_ui::eid_child(kui_ui::eid_hash(id),"edit");
    st.edit.height = 36.0;
    for name in steps { st.steps.push(kui::normalized_field_value(name,false,4096)); }
    st
}

fn model(st: TaskPlan, name: const u8[:]) -> TaskPlan { TaskPlan {model_name:name,..st} }
fn visibility(st: TaskPlan, visible: bool) -> TaskPlan { TaskPlan {visible:visible,..st} }
fn editor_id(st: const TaskPlan&) -> u64 { kui_ui::eid_child(st.edit.id,"editor") }
fn row_id(base:u64, i:i64) -> u64 { kui_ui::eid_index(kui_ui::eid_child(base,"row"),i) }
fn part(base:u64, i:i64, key:const u8[:]) -> u64 { kui_ui::eid_child(row_id(base,i),key) }
fn emit(st:TaskPlan&, kind:PlanEvent) {
    if st.events.len < 8 { st.events.push(Event {kind:kind,paused:st.paused}); }
}

fn fail_current(st:TaskPlan&, reason:const u8[:]) {
    if !st.approved || st.completed >= st.steps.len { return; }
    st.paused = true;
    st.failed = true;
    st.failure = kui::normalized_field_value(reason,true,4096);
    st.events.clear();
    st.emit(PlanEvent.Pause);
    st.failure_pending = true;
}

fn move_step(st:TaskPlan&, from:i64, to:i64) {
    if st.approved || from < 0 || to < 0 || from >= st.steps.len || to >= st.steps.len || from == to { return; }
    let item = st.steps[from];
    var j = from;
    let delta:i64 = if from < to {1} else {-1};
    while j != to { st.steps[j] = st.steps[j+delta]; j += delta; }
    st.steps[to] = item;
    if st.editing == from { st.editing = to; }
    else if st.editing >= min(from,to) && st.editing <= max(from,to) { st.editing -= delta; }
    st.menu_idx = -1;
    st.emit(PlanEvent.Changed);
}

fn rename(st:TaskPlan&, ui:kui_ui::Ui&, i:i64) {
    if st.approved || i < 0 || i > st.steps.len || i >= 64 { return; }
    st.editing = i;
    st.edit.set_value(if i == st.steps.len {""} else {st.steps[i][..]});
    ui.set_focus(st.editor_id(),ui.focus_visible);
}

fn commit(st:TaskPlan&, ui:kui_ui::Ui&) {
    let i = st.editing;
    if st.approved || i < 0 || i > st.steps.len || i >= 64 { return; }
    let value = trim(st.edit.value());
    if value.len == 0 { ui.set_focus(st.editor_id(),true); return; }
    let name = kui::normalized_field_value(value,false,4096);
    if i == st.steps.len { st.steps.push(name); } else { st.steps[i] = name; }
    st.editing = -1;
    st.emit(PlanEvent.Changed);
    ui.set_focus(part(kui_ui::eid_hash(st.id_str),i,"step"),ui.focus_visible);
}

fn drag_step(st:TaskPlan&, ui:kui_ui::Ui&, base:u64) -> bool {
    if st.drag < 0 || st.drag >= st.steps.len { return false; }
    let pos = ui.mouse_pos;
    if abs(pos.x-st.down.x)+abs(pos.y-st.down.y) >= 4.0 { st.dragging = true; }
    st.over = -1;
    if st.dragging {
        for i in 0..st.steps.len {
            if ui.bounds_of(row_id(base,i)).contains(pos) { st.over = i; break; }
        }
    }
    if ui.mouse_down_left { return st.dragging; }
    let was_drag = st.dragging;
    if was_drag && st.over >= 0 { st.move_step(st.drag,st.over); }
    st.drag = -1;
    st.over = -1;
    st.dragging = false;
    was_drag
}

fn update(st:TaskPlan&, ui:kui_ui::Ui&, base:u64, width:f32) {
    if !st.failure_pending { st.events.clear(); }
    st.failure_pending = false;
    if st.approved {
        if st.completed >= st.steps.len {
            if ui.was_clicked(kui_ui::eid_index(base,4)) {
                st.approved = false;
                st.completed = 0;
                st.paused = false;
                st.failed = false;
                st.failure.clear();
                st.emit(PlanEvent.Restart);
            }
        } else if st.failed {
            let skip = ui.was_clicked(kui_ui::eid_index(base,8));
            if skip || ui.was_clicked(kui_ui::eid_index(base,7)) {
                if skip { st.completed += 1; }
                st.failed = false;
                st.failure.clear();
                st.paused = false;
                st.emit(PlanEvent.Pause);
            }
        } else if ui.was_clicked(kui_ui::eid_index(base,3)) {
            st.paused = !st.paused;
            st.emit(PlanEvent.Pause);
        }
        return;
    }
    if st.drag_step(ui,base) { return; }
    if st.editing >= 0 {
        if ui.key_pressed_named("Escape") {
            let target = if st.editing == st.steps.len {kui_ui::eid_index(base,5)} else {part(base,st.editing,"step")};
            ui.set_focus(target,true);
            st.editing = -1;
            return;
        }
        var ed = kgpui::Editor {..};
        var layout = kgpui::TextLayout {..};
        let event = st.edit.field_edit(ui,ed,layout,width);
        if event == kui::FieldEvent.Submitted || ui.was_clicked(kui_ui::eid_index(base,9)) {
            st.commit(ui);
            return;
        }
    }
    if ui.was_clicked(kui_ui::eid_index(base,1)) && st.steps.len > 0 && st.editing < 0 {
        st.approved = true;
        st.menu_idx = -1;
        st.emit(PlanEvent.Approve);
        return;
    }
    if ui.was_clicked(kui_ui::eid_index(base,2)) { st.emit(PlanEvent.Revise); }
    if ui.was_clicked(kui_ui::eid_index(base,5)) { st.rename(ui,st.steps.len); return; }
    for i in 0..st.steps.len {
        let grip = part(base,i,"handle");
        let step = part(base,i,"step");
        if ui.is_pressed(grip) && st.drag < 0 {
            st.drag = i;
            st.down = ui.mouse_pos;
        }
        if ui.was_clicked(grip) { st.menu_idx = if st.menu_idx == i {-1} else {i}; }
        if ui.was_clicked(step) { st.rename(ui,i); return; }
        if st.menu_idx == i {
            if ui.was_clicked(part(base,i,"up")) { st.move_step(i,i-1); return; }
            if ui.was_clicked(part(base,i,"down")) { st.move_step(i,i+1); return; }
            if ui.was_clicked(part(base,i,"delete")) {
                for j in i..(st.steps.len-1) { st.steps[j] = st.steps[j+1]; }
                st.steps.resize(st.steps.len-1);
                st.editing = -1;
                st.menu_idx = -1;
                st.emit(PlanEvent.Changed);
                return;
            }
        }
        if ui.is_focused(grip) || ui.is_focused(step) || (st.editing == i && ui.is_focused(st.editor_id())) {
            for ev in ui.events {
                if ev.kind != kui_ui::UiEventKind.KeyDown || !ev.alt { continue; }
                let key = ui.event_key_name(ev);
                if key == "Up" || key == "Down" || key == "ArrowUp" || key == "ArrowDown" {
                    let to = if key == "Up" || key == "ArrowUp" {i-1} else {i+1};
                    st.move_step(i,to);
                    if to >= 0 && to < st.steps.len && !ui.is_focused(st.editor_id()) {
                        ui.set_focus(part(base,to,if ui.is_focused(grip) {"handle"} else {"step"}),true);
                    }
                    return;
                }
            }
        }
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn default_step_text(ui: const kui_ui::Ui&, idx: i64) -> const u8[:] {
    match idx {
        0 => kui::tr(ui, "Map the public API routes", "梳理公开 API 路由"),
        1 => kui::tr(ui, "Choose a sliding window rate limit", "确定滑动窗口限流规则"),
        2 => kui::tr(ui, "Add expiring request counters", "添加会过期的请求计数器"),
        3 => kui::tr(ui, "Return retry and rate limit headers", "返回重试和限流响应头"),
        4 => kui::tr(ui, "Test bursts and window resets", "测试突发请求和窗口重置"),
        5 => kui::tr(ui, "Document the limits in the API reference", "在 API 文档记录限制"),
        _ => "",
    }
}

fn render_grip(ui: kui_ui::Ui&, ink: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let ys: f32[3] = [3.5, 7.5, 11.5];
    let xs: f32[2] = [5.5, 9.5];
    for y in ys {
        for x in xs {
            pb.reset();
            pb.add_circle(x, y, 0.9, 8);
            pb.fill_into(dl, ink);
        }
    }
    kui_ui::canvas_el(ui, 15.0, 15.0, dl.vertices)
}

fn marker(ui:kui_ui::Ui&, id:u64, t:f32, p:kui::Paint) -> kui_ui::El {
    var dl = kui_ui::DrawList {..};
    if t > 0.0 {
        var path = kui_ui::PathBuilder {..};
        let first = sqrt(2.1*2.1+2.05*2.05);
        let second = sqrt(3.9*3.9+4.3*4.3);
        let len = (first+second)*t;
        let a = min(1.0,len/first);
        let b = max(0.0,(len-first)/second);
        path.move_to(kui_ui::point(3.0,6.25));
        path.line_to(kui_ui::point((3.0+2.1*a) as f32,(6.25+2.05*a) as f32));
        if b > 0.0 { path.line_to(kui_ui::point((5.1+3.9*b) as f32,(8.3-4.3*b) as f32)); }
        path.stroke_into(dl,1.6,p.panel,true);
    }
    kui_ui::div(ui).relative().size(20.0).flex_none().id_u64(id)
        .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(id,"disc")).absolute().top(3.0).left(3.0)
            .size(14.0).rounded_full().bg(p.success.opacity(t)))
        .child(kui_ui::div(ui).absolute().top(3.5).left(3.5).size(13.0).rounded_full().border_1().border_color(p.faint.opacity(1.0-t)))
        .child(kui_ui::div(ui).id_u64(kui_ui::eid_child(id,"check")).absolute().top(4.0).left(4.0)
            .size(12.0).child(kui_ui::canvas_el(ui,12.0,12.0,dl.vertices)))
}

fn input(st:TaskPlan&, ui:kui_ui::Ui&, width:f32) -> kui_ui::El {
    let p = kui::paint_get();
    var ed = kgpui::Editor {..};
    var layout = kgpui::TextLayout {..};
    kui::restore_buffer(st.edit.editor,ed);
    kui::field_shape(layout,ed,false,width,false);
    st.edit.label = kui::tr(ui,"Step name","步骤名称");
    st.edit.placeholder = st.edit.label;
    st.edit.editor.focused = ui.is_focused(st.editor_id());
    kui_ui::div(ui).id_u64(kui_ui::eid_child(st.edit.id,"shell")).h(36.0).flex_1().min_w(0.0)
        .flex_row().items_center().px_pad(8.0).rounded(kui::surface_radius()).bg(p.panel)
        .border_1().border_color(if ui.is_focus_visible(st.editor_id()) {p.focus} else {p.line})
        .child(st.edit.field_text(ui,ed,layout,width,ui.reduced_motion || kui::disabled_motion()))
}

fn icon_action(ui:kui_ui::Ui&, id:u64, label:const u8[:], glyph:kui::Glyph) -> kui_ui::El {
    kui::ops_action(ui,id,label).size(30.0).child(kui::glyph_icon(ui,glyph,16.0,kui::paint_get().secondary))
}

fn text(ui:kui_ui::Ui&, value:const u8[:], ink:kgpui::Hsla) -> kui_ui::El {
    kui_ui::text_el(ui,value).min_w_0().text_size(14.0).line_height(20.0).text_color(ink)
}

fn heading(st:const TaskPlan&, ui:kui_ui::Ui&, done:bool) -> u8[..128] {
    var title:u8[..128] = [];
    if done { title.append(kui::tr(ui,"Plan complete","计划已完成")); }
    else if st.approved {
        title.append(if st.paused {kui::tr(ui,"Paused","已暂停")} else {kui::tr(ui,"Executing plan","正在执行计划")});
        title.append(" · ");
        title.append(int_to_str(st.completed));
        title.append(" / ");
        title.append(int_to_str(st.steps.len));
    } else {
        title.append(kui::tr(ui,"Plan","计划"));
        title.append(" · ");
        title.append(int_to_str(st.steps.len));
        title.append(kui::tr(ui," steps"," 个步骤"));
    }
    title
}

fn render(st:TaskPlan&, ui:kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash(st.id_str);
    let p = kui::paint_get();
    let measured = ui.bounds_of(base).size.width;
    let width = max(1.0,min(560.0,if measured > 0.0 {measured} else {ui.viewport_w})-74.0);
    st.update(ui,base,width);
    let total = st.steps.len;
    let done = st.approved && st.completed >= total;
    let motion = !kui::disabled_motion() && !ui.reduced_motion && st.visible;
    var turn:f32 = 0.0;
    if st.approved && !done && !st.paused && motion {
        turn = (kui_ui::now_secs()-st.clock) as f32*1.15;
        ui.request_animation_frame();
    }
    let brand, known = kui::infer_app_brand(st.model_name);
    let icon = if known {kui::brand_mark_el(ui,brand,16.0,p.ink)} else {kui::glyph_icon(ui,kui::Glyph.Book,16.0,p.secondary)};
    let title = st.heading(ui,done);
    var header = kui_ui::div(ui).w_full().flex_col().px_pad(16.0).py_pad(12.0).gap(4.0)
        .child(kui_ui::div(ui).w_full().flex_row().items_center().gap(10.0).child(icon)
            .child(kui::ops_swap_label(ui,kui_ui::eid_child(base,"heading"),title,13.0,p.ink).flex_1().min_w_0())
            .child(kui::ops_note(ui,st.model_name).truncate().max_w(128.0)))
        .child(kui::ops_note(ui,st.goal).pl(26.0));
    if st.approved {
        let t = kui_ui::clamp01(kui::ops_transition(ui,kui_ui::eid_child(base,"completion"),st.completed as f32/max(1,total),0.26));
        header = header.child(kui_ui::div(ui).w_full().h(5.0).rounded_full().overflow_hidden().bg(p.stage)
            .child(kui_ui::div(ui).h_full().w_pct(t).rounded_full().bg(p.success)));
    }
    var body = kui_ui::div(ui).w_full().flex_col().px_pad(12.0).py_pad(8.0);
    for i in 0..total {
        let fraction = kui_ui::clamp01(kui::ops_transition(ui,part(base,i,"fraction"),if i < st.completed {1.0} else {0.0},0.22));
        let name = st.steps[i][..];
        if st.approved {
            let current = i == st.completed;
            var slot = marker(ui,part(base,i,"marker"),fraction,p);
            if current {
                let glyph = if st.failed {kui::Glyph.Alert} else {kui::Glyph.Pause};
                let ink = if st.failed {p.danger} else {p.secondary};
                let symbol = if st.paused {kui::glyph_icon(ui,glyph,14.0,ink)} else {kui::glyph_spinner(ui,16.0,turn,p.bright)};
                slot = kui_ui::div(ui).relative().size(20.0).flex_none().child(slot.opacity(0.0))
                    .child(kui_ui::div(ui).absolute().inset_0().flex_row().items_center().justify_center().child(symbol));
            }
            let blend = if current && !st.paused && motion {0.15+sin(turn*TAU)*0.12} else {fraction};
            body = body.child(kui_ui::div(ui).w_full().min_h(36.0).flex_row().items_center().gap(12.0).child(slot)
                .child(text(ui,name,kui_ui::mix_color(p.ink,p.secondary,blend)).flex_1()));
            if current && st.failed {
                body = body.child(kui_ui::div(ui).w_full().flex_col().pl(32.0).pb(8.0).gap(8.0)
                    .child(kui::ops_note(ui,st.failure).text_color(p.danger))
                    .child(kui_ui::div(ui).flex_row().gap(8.0)
                        .child(kui::ops_text_action(ui,kui_ui::eid_index(base,7),kui::tr(ui,"Retry","重试")))
                        .child(kui::ops_text_action(ui,kui_ui::eid_index(base,8),kui::tr(ui,"Skip","跳过")))));
            }
        } else {
            let handle = kui::ops_action(ui,part(base,i,"handle"),kui::tr(ui,"Step actions","步骤操作")).size(24.0)
                .expanded(st.menu_idx == i).child(render_grip(ui,p.faint));
            var row = kui_ui::div(ui).id_u64(row_id(base,i)).w_full().min_h(36.0).flex_row().items_center()
                .gap(6.0).rounded(kui::surface_radius()).child(handle);
            if st.over == i { row = row.bg(p.hover); }
            if st.editing == i { row = row.child(st.input(ui,width)); }
            else {
                row = row.child(kui::ops_action(ui,part(base,i,"step"),name).justify_start().flex_1().min_w_0().min_h(30.0).p(4.0)
                    .child(text(ui,name,p.ink).flex_1()));
            }
            body = body.child(row);
            if st.menu_idx == i {
                body = body.child(kui_ui::div(ui).flex_row().flex_wrap().pl(29.0).gap(4.0)
                    .child(icon_action(ui,part(base,i,"up"),kui::tr(ui,"Move up","上移"),kui::Glyph.Up))
                    .child(icon_action(ui,part(base,i,"down"),kui::tr(ui,"Move down","下移"),kui::Glyph.Down))
                    .child(icon_action(ui,part(base,i,"delete"),kui::tr(ui,"Remove step","移除步骤"),kui::Glyph.Trash)));
            }
        }
    }
    if !st.approved {
        if st.editing == total {
            body = body.child(kui_ui::div(ui).w_full().flex_row().pl(30.0).child(st.input(ui,width)));
        } else if total < 64 {
            let add = kui::tr(ui,"Add step","添加步骤");
            body = body.child(kui::ops_action(ui,kui_ui::eid_index(base,5),add).min_h(36.0).px_pad(4.0).gap(11.0)
                .justify_start().child(kui::glyph_icon(ui,kui::Glyph.Plus,16.0,p.secondary)).child(text(ui,add,p.secondary)));
        }
        if st.editing >= 0 {
            body = body.child(kui_ui::div(ui).w_full().flex_row().justify_end()
                .child(kui::ops_text_action(ui,kui_ui::eid_index(base,9),kui::tr(ui,"Save step","保存步骤"),true)));
        }
    }
    var footer = kui_ui::div(ui).w_full().flex_row().items_center().justify_end().flex_wrap().gap(8.0)
        .px_pad(12.0).py_pad(8.0).border_t_1().border_color(p.line);
    if st.approved {
        var counter:u8[..96] = [];
        if done { counter.append(kui::tr(ui,"Steps completed: ","已完成步骤： ")); }
        else { counter.append(int_to_str(st.completed)); counter.append(" / "); }
        counter.append(int_to_str(total));
        footer = footer.child(kui::ops_note(ui,counter).flex_1());
        if done || !st.failed {
            let label = if done {kui::tr(ui,"Start over","重新开始")} else if st.paused {kui::tr(ui,"Resume","继续执行")} else {kui::tr(ui,"Pause","暂停")};
            footer = footer.child(kui::ops_text_action(ui,kui_ui::eid_index(base,if done {4} else {3}),label).border_1().border_color(p.line));
        }
    } else {
        footer = footer.child(kui::ops_text_action(ui,kui_ui::eid_index(base,2),kui::tr(ui,"Keep planning","继续规划")).border_1().border_color(p.line))
            .child(kui::ops_text_action(ui,kui_ui::eid_index(base,1),kui::tr(ui,"Approve plan","批准计划"),true));
    }
    var aria:u8[>..] = [];
    aria.append(st.model_name);
    aria.append(" · ");
    aria.append(st.goal);
    var card = kui::ops_panel(ui).relative().id_u64(base).role(kgpui::Role.Group).aria_label(aria)
        .w_full().max_w(560.0).p(0.0).gap(0.0).child(header).child(kui::ops_divider(ui)).child(body).child(footer);
    if st.dragging && st.drag >= 0 && st.drag < total {
        let b = ui.bounds_of(base);
        card = card.child(kui_ui::div(ui).absolute().left(ui.mouse_pos.x-b.origin.x+8.0).top(ui.mouse_pos.y-b.origin.y+8.0)
            .max_w(300.0).px_pad(10.0).py_pad(6.0).rounded(kui::surface_radius()).bg(p.panel).border_1().border_color(p.line)
            .shadow_sm().child(text(ui,st.steps[st.drag],p.ink).truncate()));
    }
    card
}

var previews: TaskPlan[24] = [TaskPlan {};24];

fn demo(ui:kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    let sid = kui_ui::eid_hash("demo:agent-plan");
    if ui.begin_demo("agent-plan:preview",true) {
        st = new("agent-plan",kui::tr(ui,"Add rate limiting to the public API","为公开 API 添加限流"));
        st.model_name = "Claude Opus 5.5";
        for i in 0..6 { st.steps.push(kui::normalized_field_value(default_step_text(ui,i),false,4096)); }
        ui.state_of(sid).clock.stop();
        ui.state_of(sid).bool_val = false;
    }
    let fail = kui_ui::eid_index(kui_ui::eid_hash(st.id_str),6);
    if ui.was_clicked(fail) { st.fail_current(kui::tr(ui,"The local check timed out.","本地检查超时。")); }
    let now = kui_ui::now_secs();
    if st.approved && !st.paused && st.completed < st.steps.len {
        let elapsed = max(0.0,(now-ui.state_of(sid).clock.start_secs) as f32);
        st.completed = min(st.steps.len,ui.state_of(sid).int_val + floor(elapsed/0.68) as i64);
        if st.completed < st.steps.len { ui.request_animation_frame(); }
    }
    let card = st.render(ui);
    for event in st.events {
        if event.kind == PlanEvent.Approve || (event.kind == PlanEvent.Pause && !event.paused) {
            ui.state_of(sid).int_val = st.completed;
            ui.state_of(sid).clock.start_secs = now;
            ui.state_of(sid).bool_val = false;
            ui.request_animation_frame();
        } else if event.kind == PlanEvent.Revise { ui.state_of(sid).bool_val = true; }
        else if event.kind == PlanEvent.Pause || event.kind == PlanEvent.Restart { ui.state_of(sid).clock.stop(); }
    }
    let cap = max(100.0,min(560.0,ui.viewport_w-(if ui.viewport_w < 500.0 {28.0} else {84.0})));
    let option = kui::ops_text_action(ui,fail,kui::tr(ui,"Fail current step","模拟当前步骤失败"))
        .bg(kui::paint_get().panel).border_1().border_color(kui::paint_get().line);
    var stage = kui_ui::div(ui).w_full().max_w(cap).flex_col().items_center().gap(8.0).child(card).child(option);
    if ui.state_of(sid).bool_val {
        stage = stage.child(kui::ops_note(ui,kui::tr(ui,"Edit a step or add the missing work.","编辑步骤，或添加尚未列出的工作。")));
    }
    stage
}
