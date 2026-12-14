// AgentTimeline (RunLanes) — Follow the steps of an agent run and inspect individual results.
// Direct pure-K port of upstream KUI `registry/src/components/agent_timeline.rs`
// and `apps/story/src/family_story/operations.rs` ("agent-timeline").

namespace kui_agent_timeline;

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
import primitives.pro_icons;
import primitives.ops_surface;
import components.pro_chrome;

let LANE_COLORS: u32[5] = [0x7594cb, 0x61ad94, 0xcd9b54, 0x9c83b4, 0xc67a79];
let ROW_H: f32 = 42.0;

struct Span {
    lane: i64,
    start: f32,
    end: f32,
    detail: const u8[:],
    kind: i64,
    parent: i64 = -1, // -1 if None
}

struct SpanSelected {
    index: i64,
}


struct RunLanes {
    id_str: const u8[:],
    title: const u8[:],
    lanes: const u8[:][..128] = [],
    models: const u8[:][..128] = [],
    spans: Span[..512] = [],
    totals: const u8[:] = "",
    cursor: f32 = 0.0,
    playing: bool = false,
    initialized: bool = false,
    visible: bool = true,
    available_width: f32 = 0.0,
    seeking: bool = false,
    speed: f32 = 1.0,
    selected: i64 = -1,
    last_secs: f64 = -1.0,
    events: SpanSelected[..1] = [],
}

fn new(id: const u8[:] = "agent-timeline", title: const u8[:] = "",
       lanes: const u8[:][..128] = [], spans: Span[..512] = []) -> RunLanes {
    RunLanes { id_str:id, title:title, lanes:lanes, spans:spans, .. }
}

fn with_models(st: RunLanes, models: const u8[:][..128]) -> RunLanes {
    var result = st;
    result.models = models;
    result
}

fn with_totals(st: RunLanes, totals: const u8[:]) -> RunLanes {
    var result = st;
    result.totals = totals;
    result
}

fn end_time(st: const RunLanes&) -> f32 {
    var end:f32 = 1.0;
    for span in st.spans { if is_finite(span.end) { end = max(end,span.end); } }
    end
}

fn seek(st: RunLanes&, position: f32) {
    st.initialized = true;
    st.playing = false;
    st.last_secs = -1.0;
    st.cursor = if is_finite(position) {max(0.0,min(st.end_time(),position))} else {0.0};
}

fn valid(st: const RunLanes&, span: Span) -> bool {
    span.lane >= 0 && span.lane < st.lanes.len && is_finite(span.start) && is_finite(span.end)
        && span.start < span.end && span.end > 0.0
}

fn highlighted(st: const RunLanes&, i:i64) -> bool {
    st.selected >= 0 && st.selected < st.spans.len && (st.selected == i || st.spans[st.selected].parent == i)
}

fn update(st: RunLanes&, ui: kui_ui::Ui&, base:u64, end:f32) {
    let now = kui_ui::now_secs();
    st.events.clear();
    if st.selected >= st.spans.len { st.selected = -1; }
    if !st.initialized {
        st.initialized = true;
        st.playing = !(kui::disabled_motion() || ui.reduced_motion);
        st.cursor = if st.playing {0.0} else {end};
        st.last_secs = now;
    }
    if st.cursor > end { st.cursor = end; }
    let play = kui_ui::eid_index(base,1);
    let rewind = kui_ui::eid_index(base,2);
    let seek_id = kui_ui::eid_index(base,5);
    if ui.was_clicked(play) {
        st.playing = !st.playing;
        if st.playing && st.cursor >= end { st.cursor = 0.0; }
        st.last_secs = now;
    }
    if ui.was_clicked(rewind) {
        st.cursor = 0.0;
        st.playing = true;
        st.last_secs = now;
    }
    if ui.was_clicked(kui_ui::eid_index(base,3)) { st.speed = 1.0; }
    if ui.was_clicked(kui_ui::eid_index(base,4)) { st.speed = 2.0; }
    if ui.is_pressed(seek_id) || ui.was_clicked(seek_id) {
        st.seeking = true;
        ui.set_focus(seek_id,false);
    }
    if st.seeking {
        let b = ui.bounds_of(seek_id);
        if b.size.width > 0.0 { st.seek(end*(ui.mouse_pos.x-b.origin.x)/b.size.width); }
        st.seeking = ui.mouse_down_left;
    }
    if ui.is_focused(seek_id) {
        if ui.key_pressed_named("Home") { st.seek(0.0); }
        if ui.key_pressed_named("End") { st.seek(end); }
        for key in ["Left","Down","ArrowLeft","ArrowDown"] { if ui.key_pressed_named(key) { st.seek(st.cursor-1.0); } }
        for key in ["Right","Up","ArrowRight","ArrowUp"] { if ui.key_pressed_named(key) { st.seek(st.cursor+1.0); } }
    }
    if st.playing {
        if st.visible && st.last_secs >= 0.0 {
            let dt = min(0.1,max(0.0,(now-st.last_secs) as f32));
            st.cursor = min(end,st.cursor+dt*st.speed);
        }
        st.last_secs = now;
        if st.cursor >= end { st.playing = false; }
        if st.playing && st.visible { ui.request_animation_frame(); }
    }
    for i in 0..st.spans.len {
        if ui.was_clicked(kui_ui::eid_index(base,30+i)) && st.valid(st.spans[i]) {
            st.selected = i;
            st.events.push(SpanSelected {index:i});
        }
    }
}

fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn fmt_one_dec(val: f32, suffix: const u8[:]) -> u8[..24] {
    let tenths = round(abs(val) * 10.0) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    var out: u8[..24] = [];
    if val < 0.0 { out.append("-"); }
    out.append(int_to_str(whole));
    out.append(".");
    out.append(int_to_str(frac));
    out.append(suffix);
    out
}


fn render(st: RunLanes&, ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let base = kui_ui::eid_hash(st.id_str);
    let end_t = st.end_time();
    st.update(ui,base,end_t);
    let spans = st.spans[..];
    let play_id = kui_ui::eid_index(base, 1);
    let rewind_id = kui_ui::eid_index(base, 2);
    let spd1_id = kui_ui::eid_index(base, 3);
    let spd2_id = kui_ui::eid_index(base, 4);
    let seek_id = kui_ui::eid_index(base, 5);


    let compact = ui.viewport_w < 500.0;
    let label_w:f32 = if compact {82.0} else {124.0};
    let pad_x:f32 = if compact {12.0} else {24.0};
    let measured = ui.bounds_of(base).size.width;
    let container = if st.available_width > 0.0 {st.available_width} else if measured > 0.0 {measured} else {ui.viewport_w};
    let panel_w = min(524.0,min(container,ui.viewport_w));
    let plot_w = max(1.0,panel_w-2.0*pad_x-label_w-2.0);
    let plot_h = ROW_H*st.lanes.len;
    let cursor_frac = kui_ui::clamp01(st.cursor/end_t);
    // Vector overlay canvas: vertical grid divisions, animated L-shaped dependency connectors, playhead
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    let divisions: i64 = if compact { 2 } else { 5 };
    for di in 0..(divisions + 1) {
        let gx = (plot_w - 1.0) * di / divisions;
        pb.reset();
        pb.add_rect(gx, 0.0, 1.0, plot_h);
        pb.fill_into(dl, p.line);
    }

    // Draw orthogonal handoff/dependency links between parent end and child start
    for si in 0..spans.len {
        let sp = spans[si];
        if sp.parent >= 0 && sp.parent < spans.len && st.valid(sp) {
            let par = spans[sp.parent];
            if !is_finite(par.end) || par.lane < 0 || par.lane >= st.lanes.len { continue; }
            let progress = kui_ui::clamp01((st.cursor - sp.start) / 0.36);
            if progress > 0.0 {
                let fx = kui_ui::clamp01(par.end / end_t) * plot_w;
                let fy = ROW_H * (par.lane + 0.5);
                let tx = kui_ui::clamp01(sp.start / end_t) * plot_w;
                let ty = ROW_H * (sp.lane + 0.5);
                let mx = tx;
                let my = fy;
                let is_sel = st.selected == si;
                let stroke_w: f32 = if is_sel { 2.0 } else { 1.0 };
                let stroke_c = p.secondary.opacity(if is_sel { 0.88 } else { 0.52 });

                pb.reset();
                pb.move_to(kui_ui::point(fx, fy));
                let t1 = min(1.0, progress * 2.0);
                pb.line_to(kui_ui::point(fx + (mx - fx) * t1, fy + (my - fy) * t1));
                if progress > 0.5 {
                    let t2 = min(1.0, progress * 2.0 - 1.0);
                    pb.line_to(kui_ui::point(mx + (tx - mx) * t2, my + (ty - my) * t2));
                }
                pb.stroke_into(dl, stroke_w, stroke_c, true);
            }
        }
    }

    // Playhead vertical line
    let px_pos = max(0.0, plot_w - 1.0) * cursor_frac;
    pb.reset();
    pb.add_rect(px_pos, 0.0, 1.0, plot_h);
    pb.fill_into(dl, p.ink.opacity(0.70));

    // Build lane label column + span rails
    var labels_col = kui_ui::div(ui).w(label_w).flex_none().flex_col().gap(0.0);

    var rails_col = kui_ui::div(ui).relative().w(plot_w).h(plot_h).flex_none().flex_col();
    for li in 0..st.lanes.len {
        let lc = kui_ui::rgb(LANE_COLORS[li % 5]);
        var name = kui_ui::div(ui).flex_1().min_w(0.0).flex_col()
            .child(kui_ui::text_el(ui,st.lanes[li]).text_size(12.0).line_height(20.0).text_color(p.ink).truncate());
        if li < st.models.len { name = name.child(kui::ops_note(ui,st.models[li]).truncate()); }
        labels_col = labels_col.child(kui_ui::div(ui).h(ROW_H).pr(8.0).flex_row().items_center().gap(8.0)
            .child(kui::ops_status_dot(ui,lc,7.0)).child(name));
        var rail = kui_ui::div(ui).relative().w_full().h(ROW_H);
        for si in 0..spans.len {
            let sp = spans[si];
            if sp.lane != li || !st.valid(sp) { continue; }
            let is_sel = st.highlighted(si);
            let start = max(0.0,sp.start);
            if st.cursor <= start && !is_sel { continue; }
            let c = kui_ui::rgb(LANE_COLORS[((sp.kind%5)+5)%5]);
            let left_px = start/end_t*plot_w;
            let width_px = (sp.end-start)/end_t*plot_w;
            let fill_frac = kui_ui::clamp01((st.cursor-start)/max(0.001,sp.end-start));
            let sp_id = kui_ui::eid_index(base, 30 + si);

            rail = rail.child(
                kui_ui::div(ui)
                    .id_u64(sp_id)
                    .role(kgpui::Role.Button)
                    .aria_label(sp.detail)
                    .selected(is_sel)
                    .tab_index(0)
                    .absolute()
                    .top(12.0)
                    .left(left_px)
                    .w(width_px)
                    .h(16.0)
                    .rounded(radius)
                    .overflow_hidden()
                    .bg(c.opacity(if is_sel { 0.36 } else { 0.16 }))
                    .cursor_pointer()
                    .focus_ring(p.focus)
                    .child(
                        kui_ui::div(ui)
                            .h_full()
                            .w_pct(fill_frac)
                            .bg(c.opacity(if is_sel { 1.0 } else { 0.76 }))
                    )
            );
        }
        rails_col = rails_col.child(rail);
    }

    if plot_h > 0.0 {
        rails_col = rails_col.child(kui_ui::div(ui).absolute().inset_0()
            .child(kui_ui::canvas_el(ui,plot_w,plot_h,dl.vertices)));
    }
    // Time axis + seek bar
    var axis = kui_ui::div(ui).w_full().mt(9.0).flex_row().items_center().justify_between();
    for ti in 0..(divisions + 1) {
        let secs = round(end_t * ti / divisions) as i64;
        var tbuf: u8[..16] = [];
        tbuf.append(int_to_str(secs));
        tbuf.append("s");
        axis = axis.child(kui::ops_note(ui,tbuf).whitespace_nowrap());
    }


    var aria:u8[..128] = [];
    aria.append(kui::tr(ui,"Run position","运行进度"));
    aria.append(" ");
    aria.append(fmt_one_dec(st.cursor," / "));
    aria.append(fmt_one_dec(end_t,"s"));
    let seek_bar = kui_ui::div(ui).id_u64(seek_id).role(kgpui::Role.Slider).aria_label(aria)
        .tab_index(0).relative().w(plot_w).h(28.0).cursor_pointer().focus_ring(p.focus)
        .child(kui_ui::div(ui).absolute().top(0.0).left(cursor_frac*plot_w-3.0).size(6.0).rounded_full().bg(p.ink))
        .child(axis);
    // Legend
    let kind_labels: const u8[:][5] = [
        kui::tr(ui, "Reasoning", "推理"),
        kui::tr(ui, "Tool", "工具"),
        kui::tr(ui, "Output", "输出"),
        kui::tr(ui, "Handoff", "转接"),
        kui::tr(ui, "Error", "错误"),
    ];
    var legend = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(12.0);
    for ki in 0..5 {
        var present = false;
        for span in spans { if ((span.kind%5)+5)%5 == ki { present = true; break; } }
        if !present { continue; }
        legend = legend.child(
            kui_ui::div(ui)
                .flex_row()
                .items_center()
                .gap(4.0)
                .child(kui_ui::div(ui).size(7.0).flex_none().rounded_full().bg(kui_ui::rgb(LANE_COLORS[ki])))
                .child(kui::ops_note(ui,kind_labels[ki]).whitespace_nowrap())
        );
    }

    let state_lbl = if st.playing {
        kui::tr(ui, "Running", "运行中")
    } else if st.cursor >= end_t {
        kui::tr(ui, "Completed", "已完成")
    } else {
        kui::tr(ui, "Paused", "已暂停")
    };
    var meta_buf: u8[..64] = [];
    meta_buf.append(state_lbl);
    meta_buf.append(" · ");
    meta_buf.append(fmt_one_dec(st.cursor, "s"));

    let play_lbl = if st.playing { kui::tr(ui, "Pause", "暂停") } else { kui::tr(ui, "Play", "播放") };
    let replay_lbl = kui::tr(ui, "Replay", "重播");


    let playback_row = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_center().gap(8.0)
        .child(kui::ops_action(ui,play_id,play_lbl).size(30.0)
            .child(kui::glyph_icon(ui,if st.playing {kui::Glyph.Pause} else {kui::Glyph.Play},16.0,p.secondary)))
        .child(kui::ops_action(ui,rewind_id,replay_lbl).size(30.0)
            .child(kui::glyph_icon(ui,kui::Glyph.Undo,16.0,p.secondary)))
        .child(kui_ui::div(ui).p(2.0).rounded(radius).bg(p.stage).flex_row().items_center()
            .child(kui::ops_text_action(ui,spd1_id,"1×",st.speed == 1.0).checked(st.speed == 1.0))
            .child(kui::ops_text_action(ui,spd2_id,"2×",st.speed == 2.0).checked(st.speed == 2.0)));
    var meta = kui_ui::div(ui).flex_row().flex_wrap().items_center().gap(8.0).child(kui::ops_note(ui,meta_buf));
    if st.totals.len > 0 { meta = meta.child(kui::ops_note(ui,st.totals)); }
    var card = kui::ops_panel(ui).id_u64(base).w_full().max_w(524.0).p(pad_x)
        .child(kui_ui::div(ui).w_full().flex_col().child(kui::ops_title(ui,st.title)).child(meta))
        .child(kui_ui::div(ui).w_full().flex_row().items_start().child(labels_col).child(rails_col))
        .child(kui_ui::div(ui).w_full().flex_row().items_center()
            .child(kui_ui::div(ui).w(label_w).flex_none()).child(seek_bar))
        .child(kui_ui::div(ui).w_full().flex_col().gap(10.0).child(playback_row).child(legend));
    if st.selected >= 0 && st.selected < spans.len && st.valid(spans[st.selected]) {
        let sp = spans[st.selected];
        var det:u8[>..] = [];
        det.append(fmt_one_dec(sp.start,""));
        det.append("–");
        det.append(fmt_one_dec(sp.end,"s · "));
        det.append(sp.detail);
        card = card.child(kui::ops_note(ui,det));
    }
    card
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let lanes: const u8[:][..128] = [
        kui::tr(ui, "Orchestrator", "编排器"),
        kui::tr(ui, "Checker", "检查器"),
        kui::tr(ui, "Researcher", "研究员"),
        kui::tr(ui, "Analyst", "分析师"),
        kui::tr(ui, "Writer", "撰写者"),
    ];
    let models: const u8[:][..128] = ["Kense", "Kense Mini", "Kense Mini", "Kense", "Kense"];
    let spans: Span[..512] = [
        Span { lane: 0, start: 0.0,  end: 2.4,  detail: kui::tr(ui, "Scope the conversion drop", "界定转化率下降范围"), kind: 0, parent: -1 },
        Span { lane: 1, start: 2.4,  end: 8.0,  detail: kui::tr(ui, "Read checkout events", "读取结账事件"),           kind: 1, parent: 0  },
        Span { lane: 2, start: 2.9,  end: 13.0, detail: kui::tr(ui, "Compare release notes", "对比发布记录"),           kind: 1, parent: 0  },
        Span { lane: 3, start: 8.0,  end: 18.2, detail: kui::tr(ui, "Locate the slow step", "定位缓慢环节"),            kind: 0, parent: 1  },
        Span { lane: 4, start: 18.2, end: 24.0, detail: kui::tr(ui, "Summarize the evidence", "汇总证据"),              kind: 2, parent: 3  },
        Span { lane: 0, start: 24.0, end: 26.0, detail: kui::tr(ui, "Hand off report", "交付报告"),                     kind: 3, parent: 4  },
    ];


    let sid = kui_ui::eid_hash("demo:agent-timeline");
    var st = RunLanes { id_str:"agent-timeline", title:kui::tr(ui,"Checkout conversion drop on Oct 14","10 月 14 日结账转化率下降"),
        lanes:lanes, spans:spans, models:models, totals:kui::tr(ui,"12.4k tokens · $0.08","12.4k 词元 · $0.08"), .. };
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            st.initialized = true;
            st.cursor = r.float_val;
            st.speed = r.float_val2;
            st.playing = r.bool_val;
            st.selected = r.int_val;
            st.last_secs = r.clock.start_secs;
        }
    }
    let drag = kui_ui::eid_child(sid,"seeking");
    st.available_width = max(1.0,ui.viewport_w-16.0);
    st.seeking = ui.state_of(drag).bool_val;
    let el = st.render(ui);
    ui.state_of(drag).bool_val = st.seeking;
    let r .= ui.state_of(sid);
    r.initialized = true;
    r.float_val = st.cursor;
    r.float_val2 = st.speed;
    r.bool_val = st.playing;
    r.int_val = st.selected;
    r.clock.start_secs = st.last_secs;
    el
}
