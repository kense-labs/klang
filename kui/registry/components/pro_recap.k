// Shared peak area, hit targets and tooltip for MissionControl and MissionTimeline.
namespace kui_recap;

import std;
import math;
import engine.motion;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import primitives.control;
import primitives.pro_icons;
import components.pro_chrome;

let RECAP_NEEDS_SVG: const u8[:] = "<circle cx=\"12\" cy=\"8\" r=\"3.7\" stroke=\"currentColor\" stroke-width=\"1.9\" fill=\"none\"/><path d=\"M5 19.5c.9-3.4 3.6-5.5 7-5.5s6.1 2.1 7 5.5\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" fill=\"none\"/>";
let RECAP_FAIL_SVG: const u8[:] = "<path d=\"M10.7 4.1a1.5 1.5 0 0 1 2.6 0l7.8 13.8a1.5 1.5 0 0 1-1.3 2.25H4.2a1.5 1.5 0 0 1-1.3-2.25z\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linejoin=\"round\" fill=\"none\"/><path d=\"M12 9.75v4.1M12 16.8v.02\" stroke=\"currentColor\" stroke-width=\"1.9\" stroke-linecap=\"round\" fill=\"none\"/>";

enum Kind { Done, NeedsYou, Failed }

struct Point {
    position: f32,
    weight: f32,
    kind: Kind,
    visible: bool,
    at_label: const u8[:],
    title: const u8[:],
}

struct Model {
    timeline: bool = false,
    since_label: const u8[:],
    now_label: const u8[:],
    events: Point[..64] = [],
    hovered_event: i64 = -1,
    last_event: i64 = -1,
    cursor: kui_ui::Slide = kui_ui::Slide {},
    tip_alpha: kui_ui::Slide = kui_ui::Slide {},
}

fn eval_peak_curve(u: f32, pos: const f32[:], wts: const f32[:]) -> f32 {
    var acc: f32 = 0.0;
    for i in 0..pos.len {
        if wts[i] > 0.001 {
            let d = (u - pos[i]) / 0.048;
            acc += wts[i] * exp(0.0 - d * d);
        }
    }
    if acc > 0.92 { 0.92 } else if acc < 0.0 { 0.0 } else { acc }
}

fn chart(st: Model&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    let rm = ui.reduced_motion || kui::disabled_motion();
    var pos: f32[..64] = [];
    var weights: f32[..64] = [];
    var dots: f32[..64] = [];
    var hot: f32[..64] = [];
    let height: f32 = if st.timeline { 76.0 } else { 78.0 };
    let floor_y = height-4.0;
    let plot_id = kui_ui::eid_child(base,"plot");
    var layer = kui_ui::div(ui).id_u64(plot_id).relative().w_full().h(height).flex_none();
    for i in 0..st.events.len {
        let e = st.events[i];
        let show = e.visible;
        let id = kui_ui::eid_index(base,100+i);
        let seconds: f32 = if st.timeline { 0.26 } else { 0.28 };
        let phase = kui::pro_phase(ui,kui_ui::eid_child(id,"weight"),show,seconds,seconds);
        let weight = e.weight*phase;
        if weight > 0.004 { pos.push(e.position); weights.push(weight); }
        dots.push(if st.timeline { phase } else { kui::pro_phase(ui,kui_ui::eid_child(id,"dot"),show,0.24,0.24) });
        let active = show && st.hovered_event == i;
        hot.push(if st.timeline { kui::pro_snappy(ui,kui_ui::eid_child(id,"hot"),active) }
            else { kui::pro_phase(ui,kui_ui::eid_child(id,"hot"),active,0.18,0.18) });
    }
    let opened = st.hovered_event >= 0;
    if opened {
        let target = st.events[st.hovered_event].position;
        let alpha,_ = st.tip_alpha.value(rm);
        if alpha < 0.08 { st.cursor.reset(target); } else { st.cursor.set(target,rm); }
    }
    st.tip_alpha.set(if opened { 1.0 } else { 0.0 },rm);
    let u,moving_x = st.cursor.value(rm);
    let t,moving_t = st.tip_alpha.value(rm);
    if moving_x || moving_t { ui.request_animation_frame(); }
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    for i in 0..3 {
        pb.reset();
        pb.move_to(kui_ui::point(0.0,height*0.5*i));
        pb.line_to(kui_ui::point(w,height*0.5*i));
        pb.stroke_into(dl,1.0,p.line_soft,false);
    }
    for i in 1..8 {
        pb.reset();
        pb.move_to(kui_ui::point(w*i/8.0,0.0));
        pb.line_to(kui_ui::point(w*i/8.0,height));
        pb.stroke_into(dl,1.0,p.line_soft.opacity(0.65),false);
    }
    if pos.len > 0 {
        let start = dl.vertices.len;
        let fill = kui_ui::to_rgba(p.ink.opacity(0.08));
        var prev = kui_ui::point(0.0,floor_y-(floor_y-8.0)*eval_peak_curve(0.0,pos,weights));
        var top = prev.y;
        pb.reset();
        pb.move_to(prev);
        for j in 1..113 {
            let x = j/112.0;
            let pt = kui_ui::point(w*x,floor_y-(floor_y-8.0)*eval_peak_curve(x,pos,weights));
            top = min(top,pt.y);
            dl.emit_tri(prev.x,prev.y,pt.x,pt.y,pt.x,floor_y,fill);
            dl.emit_tri(prev.x,prev.y,pt.x,floor_y,prev.x,floor_y,fill);
            pb.line_to(pt);
            prev = pt;
        }
        for j in start..dl.vertices.len {
            dl.vertices[j].a *= kui_ui::clamp01((floor_y-dl.vertices[j].y)/max(1.0,floor_y-top));
        }
        pb.stroke_into(dl,1.5,p.ink.opacity(0.46),false);
    }
    if t > 0.01 {
        pb.reset();
        pb.move_to(kui_ui::point(w*u,0.0));
        pb.line_to(kui_ui::point(w*u,height));
        pb.stroke_into(dl,1.0,p.line_strong.opacity(t),false);
    }
    for i in 0..st.events.len {
        if dots[i] <= 0.01 { continue; }
        let e = st.events[i];
        let c = match e.kind { Done => if st.timeline { p.green } else { p.ink.opacity(0.62) }, NeedsYou => p.orange, Failed => p.red };
        let r = if st.timeline { (2.8+1.6*hot[i])*max(0.35,dots[i]) } else { 2.8+1.5*hot[i] };
        let pt = kui_ui::point(w*e.position,floor_y-(floor_y-8.0)*eval_peak_curve(e.position,pos,weights));
        pb.reset();
        pb.add_circle(pt.x,pt.y,r+1.6,24);
        pb.fill_into(dl,p.card.opacity(dots[i]));
        pb.reset();
        pb.add_circle(pt.x,pt.y,r,24);
        pb.fill_into(dl,c.opacity(dots[i]));
    }
    layer = layer.child(kui_ui::canvas_el(ui,w,height,dl.vertices));
    for i in 0..st.events.len {
        let e = st.events[i];
        if e.visible {
            layer = layer.child(kui_ui::div(ui).id_u64(kui_ui::eid_index(base,100+i)).absolute().top(0.0)
                .left(w*max(0.0,min(0.91,e.position-0.045))).h(height).w(w*0.09).cursor_pointer()
                .aria_label(e.title).role(kgpui::Role.Button).tab_index(-1));
        }
    }
    if t > 0.01 && st.last_event >= 0 && st.last_event < st.events.len {
        let e = st.events[st.last_event];
        let cap = min(264.0,w-16.0);
        let x = if st.timeline { max(8.0,min(w-cap-8.0,w*u-cap*0.5)) } else { max(6.0,min(max(6.0,w-254.0),w*u-124.0)) };
        let fg = if p.dark { kui_ui::rgb(0x111113) } else { kui_ui::rgb(0xfafafa) };
        let title = e.title;
        let tw = min(if st.timeline { cap } else { min(280.0,w-x) },
            kui_ui::measure_text_width(title,11.5)+kui_ui::measure_text_width(e.at_label,11.5)+(if st.timeline { 34.0 } else { 22.0 }));
        var tip = kui_ui::div(ui).absolute().left(x).top(4.0+(if st.timeline { 3.0 } else { 4.0 })*(1.0-t)).w(tw).h(25.0).px_pad(8.0).rounded(8.0)
            .bg(if p.dark { kui_ui::rgb(0xf4f4f5) } else { kui_ui::rgb(0x18181b) }).opacity(t).flex_row().items_center().gap(6.0);
        if st.timeline {
            let dot = match e.kind { Done => p.green, NeedsYou => p.orange, Failed => p.red };
            tip = tip.child(kui_ui::div(ui).size(6.0).rounded_full().bg(dot).flex_none());
        }
        layer = layer.child(tip.child(kui_ui::text_el(ui,e.at_label).text_size(11.5).text_color(fg.opacity(0.68)).flex_none())
            .child(kui_ui::text_el(ui,title).text_size(11.5).text_color(fg).flex_1().min_w_0().truncate()));
    }
    layer
}

fn recap(st: Model&, ui: kui_ui::Ui&, base: u64, w: f32) -> kui_ui::El {
    let p = kui::pro_palette();
    var counts: i64[3] = [0,0,0];
    for e in st.events {
        if e.visible {
            let i = match e.kind { Done => 0, NeedsYou => 1, Failed => 2 };
            counts[i] += 1;
        }
    }
    let labels = [kui::tr(ui,"done","已完成"),kui::tr(ui,"need you","待你确认"),kui::tr(ui,"failed","失败")];
    var legend = kui_ui::div(ui).h(21.0).pt(2.0).flex_row().items_center().gap(12.0).flex_none();
    for i in 0..3 {
        let glyph = if i == 0 { kui::pro_check_draw(ui,kui_ui::eid_child(base,"rc-check"),counts[0]>0,13.0,false,p.green) }
            else if i == 1 { kui_ui::svg_el(ui,RECAP_NEEDS_SVG,13.0,24.0,p.orange) }
            else { kui_ui::svg_el(ui,RECAP_FAIL_SVG,13.0,24.0,p.red) };
        legend = legend.child(kui_ui::div(ui).flex_row().gap(5.0).items_center().child(glyph)
            .child(kui::pro_swap_label(ui,kui_ui::eid_index(base,600+i),str(counts[i]),12.0,p.ink,true))
            .child(kui_ui::text_el(ui,labels[i]).text_size(12.0).text_color(p.muted).whitespace_nowrap()));
    }
    let title = kui_ui::div(ui).flex_none().flex_col().gap(2.0)
        .child(kui_ui::text_el(ui,kui::tr(ui,"Since you looked","自上次查看以来")).text_size(13.0).line_height(20.0).font_medium().text_color(p.strong))
        .child(kui_ui::div(ui).h(19.0).flex_row().items_center().gap(6.0)
            .child(kui_ui::text_el(ui,str(kui::tr(ui,"Since ","始于 "),st.since_label)).text_size(12.0).text_color(p.muted))
            .child(kui_ui::div(ui).h(18.0).px_pad(6.0).rounded(5.0).bg(p.chip).flex_row().items_center()
                .child(kui_ui::text_el(ui,"45m").text_size(11.0).text_color(p.text))));
    let header = kui_ui::div(ui).w_full().flex_row().flex_wrap().items_start().justify_between().gap(8.0).child(title).child(legend);
    kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"recap")).w_full().flex_none().px_pad(16.0).pt(if st.timeline { 13.0 } else { 14.0 }).pb(10.0)
        .rounded(8.0).border_1().border_color(p.line).bg(p.card).shadow_sm().flex_col().gap(if st.timeline { 8.0 } else { 10.0 })
        .child(header).child(st.chart(ui,base,w-34.0))
        .child(kui_ui::div(ui).w_full().h(18.0).flex_row().items_center().justify_between()
            .child(kui_ui::text_el(ui,st.since_label).text_size(10.5).text_color(p.muted))
            .child(kui_ui::text_el(ui,st.now_label).text_size(10.5).text_color(p.muted)))
}


