// AgentStatus (WorkBadge) — Show the current activity of an assistant during a run.
// Direct pure-K port of upstream KUI `registry/src/components/agent_status.rs`
// and `apps/story/src/family_story/operations.rs` ("agent-status").

namespace kui_agent_status;

import std;
import math;
import kgpui;
import engine.color;
import engine.text;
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
import primitives.ops_surface;
import components.pro_chrome;

struct Step {
    label: const u8[:],
    result: const u8[:],
    complete: bool,
}

struct WorkBadge {
    id_str: const u8[:],
    agent: const u8[:],
    activity: const u8[:],
    elapsed: i64 = 0,
    open: bool = false,
    working: bool = false,
    ring: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    steps: Step[..128] = [],
}

fn new(id: const u8[:] = "agent-status", agent: const u8[:] = "Assistant", activity: const u8[:] = "Ready", steps: Step[..128] = []) -> WorkBadge {
    var b = WorkBadge { id_str:id, agent:agent, activity:activity, .. };
    b.steps = steps;
    b
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn activity_label(ui: kui_ui::Ui&, base: u64, text: const u8[:]) -> kui_ui::El {
    let id = kui_ui::eid_child(base,"activity-label");
    let target = min(ceil(kui_ui::measure_text_width(text,14.0))+4.0,max(24.0,ui.viewport_w-120.0));
    let width = kui::ops_transition(ui,id,target,0.24);
    kui::ops_swap_label(ui,id,text,14.0,kui::paint_get().ink).w(width).flex_none()
}

fn render(st: WorkBadge&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(st.id_str);
    let toggle_id = kui_ui::eid_index(base,1);
    if ui.was_clicked(toggle_id) { st.open = !st.open; }
    var working = false;
    for step in st.steps { if !step.complete { working = true; break; } }
    if working && !st.working { st.ring.restart(false); }
    st.working = working;
    var turn:f32 = 0.0;
    if working && !rm {
        turn = st.ring.age(false)/1.2;
        ui.request_animation_frame();
    }
    var icon_wrap = kui_ui::div(ui)
        .relative()
        .size(24.0)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .child(
            kui_ui::div(ui)
                .absolute()
                .top(3.0)
                .left(3.0)
                .size(18.0)
                .rounded_full()
                .border_1()
                .border_color(if working { p.line } else { p.success })
        );
    if working {
        icon_wrap = icon_wrap.child(
            kui_ui::div(ui)
                .absolute()
                .inset_0()
                .child(kui::glyph_spinner(ui,24.0,turn,p.success))
        );
    }

    let brand, known = kui::infer_app_brand(st.agent);
    if st.steps.len > 0 && !working {
        icon_wrap = icon_wrap.child(kui::glyph_icon(ui,kui::Glyph.Check,12.0,p.success));
    } else if known {
        icon_wrap = icon_wrap.child(kui::brand_mark_el(ui,brand,13.0,p.ink));
    } else {
        icon_wrap = icon_wrap.child(kui::glyph_icon(ui,kui::Glyph.Bulb,12.0,p.success));
    }
    var aria:u8[>..] = [];
    aria.append(st.agent);
    aria.append(" · ");
    aria.append(st.activity);
    var pill = kui::ops_action(ui,toggle_id,aria).expanded(st.open).h(38.0).px_pad(8.0)
        .bg(p.panel).border_1().border_color(p.line).gap(8.0).child(icon_wrap)
        .child(activity_label(ui,base,st.activity));
    if st.elapsed > 0 {
        var time:u8[..32] = [];
        time.append(int_to_str(st.elapsed));
        time.append("s");
        pill = pill.child(kui::ops_note(ui,time).whitespace_nowrap());
    }
    pill = pill.child(kui::glyph_icon(ui,if st.open {kui::Glyph.Up} else {kui::Glyph.Down},12.0,p.faint));
    var body = kui_ui::div(ui).id_u64(base).w_full().flex_col().items_center().child(pill);
    let t = kui_ui::clamp01(kui::ops_transition(ui,kui_ui::eid_child(base,"fold"),if st.open {1.0} else {0.0},0.24));
    if !st.open && t <= 0.001 { return body; }
    let panel_id = kui_ui::eid_child(base,"steps");
    var panel = kui::ops_panel(ui).w_full().flex_none().id_u64(panel_id).child(kui::ops_title(ui,st.agent));
    for i in 0..st.steps.len {
        let step = st.steps[i];
        var labels = kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
            .child(kui_ui::text_el(ui,step.label).text_size(14.0).line_height(20.0).text_color(p.ink));
        if step.result.len > 0 {
            labels = labels.child(kui::ops_note(ui,step.result).id_u64(kui_ui::eid_index(panel_id,i)));
        }
        panel = panel.child(kui_ui::div(ui).w_full().flex_row().items_center().gap(8.0)
            .child(kui::glyph_icon(ui,if step.complete {kui::Glyph.Check} else {kui::Glyph.Clock},
                15.0,if step.complete {p.success} else {p.faint})).child(labels));
    }
    var shell = kui_ui::div(ui).w_full().max_w(360.0).flex_none().flex_col().opacity(t);
    if t < 0.999 {
        let measured = ui.bounds_of(panel_id).size.height;
        let height = if measured > 0.0 { measured+6.0 } else { 52.0+49.0*st.steps.len };
        shell = shell.h(height*t).overflow_hidden();
    }
    body.child(shell.child(kui_ui::div(ui).w_full().pt(6.0).flex_col().flex_none().child(panel)))
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let base = kui_ui::eid_hash("agent-status");
    let coding_id = kui_ui::eid_index(base,2);
    let research_id = kui_ui::eid_index(base,3);
    let sid = kui_ui::eid_hash("demo:agent-status");
    let now = kui_ui::now_secs();
    if ui.was_clicked(coding_id) || ui.was_clicked(research_id) {
        ui.state_of(sid).int_val = if ui.was_clicked(research_id) {1} else {0};
        ui.state_of(sid).clock.start_secs = now;
    }
    let mode = ui.state_of(sid).int_val;
    let start = ui.state_of(sid).clock.start_secs;
    let agent_name = if mode == 1 {
        kui::tr(ui, "Research agent", "研究助手")
    } else {
        kui::tr(ui, "Coding agent", "代码助手")
    };

    let step_labels: const u8[:][3] = if mode == 1 {
        [
            kui::tr(ui, "Search documents", "搜索文档"),
            kui::tr(ui, "Check sources", "核查来源"),
            kui::tr(ui, "Prepare report", "生成报告"),
        ]
    } else {
        [
            kui::tr(ui, "Inspect workspace", "检查工作区"),
            kui::tr(ui, "Run checks", "执行检查"),
            kui::tr(ui, "Summarize changes", "总结改动"),
        ]
    };

    var st = WorkBadge { id_str:"agent-status",agent:agent_name,activity:kui::tr(ui,"Ready","就绪"),.. };
    st.open = ui.state_of(sid).bool_val;
    st.working = ui.state_of(sid).initialized;
    st.ring = ui.state_of(sid).clock2;
    if start >= 0.0 {
        st.elapsed = min(3,floor(max(0.0,(now-start) as f32)/0.7) as i64);
        for i in 0..3 {
            let done = i < st.elapsed;
            st.steps.push(Step { label:step_labels[i], result:if done {kui::tr(ui,"Done","已完成")} else {""}, complete:done });
        }

        st.activity = if st.elapsed < 3 {step_labels[st.elapsed]} else {kui::tr(ui,"Complete","已完成")};
        if st.elapsed < 3 { ui.request_animation_frame(); }
    }
    let stage = kui_ui::div(ui).w_full().min_h(210.0).flex_col().items_center().justify_center().child(st.render(ui));
    ui.state_of(sid).bool_val = st.open;
    ui.state_of(sid).initialized = st.working;
    ui.state_of(sid).clock2 = st.ring;
    let radius = kui::surface_radius();
    let p = kui::paint_get();
    let coding = kui::ops_text_action(ui,coding_id,kui::tr(ui,"Coding agent","代码助手"))
        .selected(mode == 0).when(mode == 0) { it.bg(p.panel).border_1().border_color(p.line) };
    let research = kui::ops_text_action(ui,research_id,kui::tr(ui,"Research agent","研究助手"))
        .selected(mode == 1).when(mode == 1) { it.bg(p.panel).border_1().border_color(p.line) };
    let controls = kui_ui::div(ui).p(3.0).gap(2.0).flex_row().flex_wrap().items_center()
        .rounded(radius).bg(p.stage).border_1().border_color(p.line).child(coding).child(research);
    kui_ui::div(ui).w_full().max_w(600.0).flex_col().items_center().gap(8.0).child(stage).child(controls)
}
