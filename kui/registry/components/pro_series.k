// Shared plot interpolation and readouts from KpiInteractiveSeries and DashboardTrendCanvas.
namespace kui_series;

import std;
import math;
import engine.color;
import engine.geom;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import engine.motion;
import components.pro_chrome;

struct PlotState {
    source: f64[..64] = [],
    destination: f64[..64] = [],
    start: f64 = -10.0,
    alpha: kui_ui::Slide = kui_ui::Slide {},
    position: kui_ui::Slide = kui_ui::Slide {},
    last: i64 = -1,
}

fn number(value: f64, precision: i64, grouped: bool = true) -> u8[..64] {
    let v = if is_finite(value) { min(abs(value), 1.0e12) } else { 0.0 };
    let decimals = min(6, max(0, precision));
    var factor: i64 = 1;
    for i in 0..decimals { factor *= 10; }
    let integer = floor(v) as i64;
    let fract = (v - integer) * factor;
    let lo = floor(fract) as i64;
    let tail = fract - lo;
    let rounded = integer * factor + lo + (if tail > 0.5 || (tail == 0.5 && (integer*factor+lo) % 2 == 1) { 1 } else { 0 });
    let digits = str(rounded / factor);
    var out: u8[..64] = [];
    if value < 0.0 && rounded > 0 { out.push('-'); }
    for i in 0..digits.len {
        if grouped && i > 0 && (digits.len-i)%3 == 0 { out.push(','); }
        out.push(digits[i]);
    }
    if decimals > 0 {
        let rest = str(rounded % factor);
        out.push('.');
        for i in 0..(decimals-rest.len) { out.push('0'); }
        out.append(rest);
    }
    out
}

// Resample the visible line before retargeting, including partial transitions.
fn sample(data: const f64[:], ratio: f32) -> f64 {
    if data.len == 0 { return 0.0; }
    let pos = kui_ui::clamp01(ratio) * (data.len-1);
    let i = min(data.len-1, pos as i64);
    let a = data[i];
    let b = data[min(data.len-1, i+1)];
    if !is_finite(a) { return b; }
    if !is_finite(b) { return a; }
    a + (b-a)*(pos-i)
}

fn morph(plot: PlotState&, ui: kui_ui::Ui&, data: const f64[:]) -> f64[..64] {
    let now = kui_ui::now_secs();
    let rm = ui.reduced_motion || kui::disabled_motion();
    var t = if rm { 1.0 } else { kui::pro_ease(((now - plot.start) / 0.30) as f32) };
    var changed = plot.destination.len != data.len;
    if !changed {
        for i in 0..data.len {
            let old = plot.destination[i];
            if old != data[i] && (is_finite(old) || is_finite(data[i])) { changed = true; break; }
        }
    }
    if changed {
        var from: f64[..64] = [];
        if plot.destination.len == 0 || rm { from.append(data); }
        else {
            for i in 0..data.len {
                let x = (i as f32) / max(1, data.len-1);
                let a = sample(plot.source, x);
                let b = sample(plot.destination, x);
                from.push(a+(b-a)*t);
            }
            plot.start = now;
            t = 0.0;
        }
        plot.source = from;
        plot.destination.clear();
        plot.destination.append(data);
    }
    if t >= 0.999 { return plot.destination; }
    ui.request_animation_frame();
    var result: f64[..64] = [];
    for i in 0..data.len { result.push(plot.source[i]+(plot.destination[i]-plot.source[i])*t); }
    result
}

fn scrub(plot: PlotState&, ui: kui_ui::Ui&, day: i64, n: i64) -> f32, f32 {
    let rm = ui.reduced_motion || kui::disabled_motion();
    let before, _ = plot.alpha.value(rm);
    if day >= 0 && day < n {
        plot.last = day;
        let goal = day / max(1.0, (n-1) as f32);
        if before < 0.08 { plot.position.reset(goal); } else { plot.position.set(goal, rm); }
        plot.alpha.set(1.0, rm);
    } else { plot.alpha.set(0.0, rm); }
    let ratio, moving = plot.position.value(rm);
    let opacity, fading = plot.alpha.value(rm);
    if moving || fading { ui.request_animation_frame(); }
    return kui_ui::clamp01(ratio), kui_ui::clamp01(opacity);
}

struct ChartScale {
    lo: f64, span: f64, w: f32, h: f32, top: f32, floor_y: f32,
}

fn point_at(scale: ChartScale, x: f32, value: f64) -> kgpui::Point {
    let y = 1.0 - kui_ui::clamp01(((value-scale.lo)/scale.span) as f32);
    kui_ui::point(scale.w*x, scale.top + y*max(6.0, scale.floor_y-scale.top))
}

fn line_segment(pb: kui_ui::PathBuilder&, x: f32, y: f32, end_x: f32, end_y: f32) {
    pb.move_to(kui_ui::point(x,y));
    pb.line_to(kui_ui::point(end_x,end_y));
}

fn marker(dl: kui_ui::DrawList&, pb: kui_ui::PathBuilder&, point: kgpui::Point, big: bool, alpha: f32, prev: bool) {
    let p = kui::pro_palette();
    let scale = 0.78+0.22*alpha;
    pb.reset();
    pb.add_circle(point.x, point.y, (if big { 5.5 } else { 4.5 }) * scale, 20);
    pb.fill_into(dl, p.card.opacity(alpha));
    pb.reset();
    pb.add_circle(point.x, point.y, (if big { 3.75 } else { 3.0 }) * scale, 20);
    pb.fill_into(dl, p.blue.opacity(if prev { alpha*0.55 } else { alpha }));
}

fn series_canvas(ui: kui_ui::Ui&, w: f32, h: f32, cur: const f64[:], prev: const f64[:], grid: bool,
    reveal: f32, ratio: f32, alpha: f32, ceiling: f64 = 0.0) -> kui_ui::El {
    let p = kui::pro_palette();
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    var lo: f64 = 1.0e100;
    var hi: f64 = -1.0e100;
    for v in cur { if is_finite(v) { lo = min(lo,v); hi = max(hi,v); } }
    for v in prev { if is_finite(v) { lo = min(lo,v); hi = max(hi,v); } }
    if hi < lo { lo = 0.0; hi = 1.0; }
    let raw = max(0.001, hi-lo);
    if grid { lo = max(0.0, lo-raw*0.42); hi += raw*0.12; }
    else { lo -= raw*0.24; hi += raw*0.08; }
    let fixed = ceiling > 0.0;
    if fixed { lo = 0.0; hi = ceiling; }
    let top: f32 = if fixed { 4.0 } else { 6.0 };
    let floor_y = if fixed { h - 2.0 } else { h - 6.0 };
    let scale = ChartScale { lo: lo, span: max(0.001, hi-lo), w: w, h: h, top: top, floor_y: floor_y };
    if grid {
        for i in 0..3 {
            let y = top + i*0.5*(floor_y-top);
            line_segment(pb,0.0,y,w,y);
        }
    } else { line_segment(pb,0.0,h-0.5,w,h-0.5); }
    pb.stroke_into(dl,1.0,p.line_soft,false);
    if prev.len > 1 {
        pb.reset();
        let last = min(prev.len-1, max(1, ceil((prev.len-1)*reveal) as i64));
        let denom = (prev.len-1) as f32;
        for i in 0..last {
            if !is_finite(prev[i]) || !is_finite(prev[i+1]) { continue; }
            let a = point_at(scale,i/denom,prev[i]);
            let b = point_at(scale,(i+1)/denom,prev[i+1]);
            let dx = b.x-a.x;
            let dy = b.y-a.y;
            let steps = max(1,ceil(sqrt(dx*dx+dy*dy)/6.0) as i64);
            for j in 0..steps {
                let t0 = (j as f32)/steps;
                let t1 = (j+0.52)/steps;
                line_segment(pb,a.x+dx*t0,a.y+dy*t0,a.x+dx*t1,a.y+dy*t1);
            }
        }
        pb.stroke_into(dl,if fixed { 1.3 } else { 1.35 },p.blue.opacity(0.38),false);
    }
    if cur.len > 1 {
        pb.reset();
        let n = min(cur.len, max(2, 1+(ceil((cur.len-1)*reveal) as i64)));
        let denom = (cur.len-1) as f32;
        let start = dl.vertices.len;
        let fill = if fixed { 0.20 } else if grid { if p.dark { 0.24 } else { 0.18 } } else { if p.dark { 0.22 } else { 0.16 } };
        let col = kui_ui::to_rgba(p.blue.opacity(fill));
        for i in 1..n {
            if !is_finite(cur[i-1]) || !is_finite(cur[i]) { continue; }
            let a = point_at(scale,(i-1)/denom,cur[i-1]);
            let b = point_at(scale,i/denom,cur[i]);
            dl.emit_tri(a.x,a.y,b.x,b.y,b.x,h,col);
            dl.emit_tri(a.x,a.y,b.x,h,a.x,h,col);
        }
        for i in start..dl.vertices.len { dl.vertices[i].a *= kui_ui::clamp01((h-dl.vertices[i].y)/h); }
        var pen = false;
        for i in 0..n {
            if !is_finite(cur[i]) { pen = false; continue; }
            let q = point_at(scale,i/denom,cur[i]);
            if pen { pb.line_to(q); } else { pb.move_to(q); }
            pen = true;
        }
        pb.stroke_into(dl,1.75,p.blue,false);
    }
    if alpha > 0.01 && cur.len > 0 && is_finite(sample(cur,ratio)) {
        let pt = point_at(scale,ratio,sample(cur,ratio));
        pb.reset();
        line_segment(pb,pt.x,0.0,pt.x,h);
        pb.stroke_into(dl,1.0,p.line_strong.opacity(p.line_strong.a * alpha),false);
        if prev.len > 0 && is_finite(sample(prev,ratio)) {
            marker(dl,pb,point_at(scale,ratio,sample(prev,ratio)),false,alpha,true);
        }
        marker(dl,pb,pt,grid,alpha,false);
    }
    kui_ui::canvas_el(ui,w,h,dl.vertices)
}

fn roll(ui: kui_ui::Ui&, id: u64, v: f64, decimals: i64, prefix: const u8[:], suffix: const u8[:], size: f32, h: f32) -> kui_ui::El {
    let current, shift = kui::pro_rolling_value(ui,id,if is_finite(v) { v } else { 0.0 });
    let value = if shift == 0.0 { v } else { current };
    kui_ui::text_el(ui,str(prefix,number(value,decimals),suffix)).relative().top(shift).text_size(size).line_height(h)
        .font_medium().text_color(kui::pro_palette().strong).whitespace_nowrap()
}

