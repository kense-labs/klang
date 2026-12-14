// ContextWindow (CapacityBands) — Inspect how different parts of a conversation consume its context budget.
// Direct pure-K port of upstream KUI `registry/src/components/context_window.rs`
// and `apps/story/src/family_story/operations.rs` ("context-window").

namespace kui_context_window;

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
import primitives.ops_surface;
import components.pro_chrome;

let CELL_COUNT: i64 = 200;
let CELL_DELAY: f32 = 0.006;
let CELL_FADE: f32 = 0.720;

struct Band {
    label: const u8[:],
    tokens: i64,
    color: kgpui::Hsla,
}

enum CapacityAction {
    Message,
    Attach,
    Compact,
}

struct Cell {
    color: kgpui::Hsla,
    alpha: f32 = 1.0,
}

struct Compaction {
    active: bool = false,
    clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
    first: i64 = 0,
    last: i64 = 0,
    previous: Cell[..200] = [],
}

struct CapacityBands {
    id_str: const u8[:] = "context-window",
    model: const u8[:] = "",
    capacity: i64 = 0,
    reserved: i64 = 0,
    threshold: f32 = 0.8,
    bands: Band[..64] = [],
    selected: i64 = -1,
    hovered: i64 = -1,
    freed: i64 = 0,
    values: kui_ui::Slide[..64] = [],
    painted: Cell[..200] = [],
    wave: Compaction = Compaction {},
    start_wave: bool = false,
    events: CapacityAction[..1] = [],
    available_width: f32 = 0.0,
}

fn new(id:const u8[:] = "context-window", model:const u8[:] = "", capacity:i64 = 0, bands:Band[..64] = []) -> CapacityBands {
    var result = CapacityBands {id_str:id,model:model,capacity:capacity,bands:bands};
    for band in bands { result.values.push(kui_ui::slide_new(max(0,band.tokens) as f32)); }
    result
}

fn plus(a:i64,b:i64) -> i64 { a+min(9223372036854775807-a,max(0,b)) }

fn used(st:const CapacityBands&) -> i64 {
    var total:i64 = 0;
    for band in st.bands { total = plus(total,band.tokens); }
    total
}
fn used_tokens(st:const CapacityBands&) -> i64 { st.used() }

fn did_compact(st:CapacityBands&, previous_used:i64) {
    let total = st.used();
    if previous_used > total {
        st.freed = previous_used-total;
        st.start_wave = true;
    }
}

fn changed(old:Cell, target:kgpui::Hsla) -> bool {
    old.alpha != 1.0 || !kui_ui::hsla_eq(old.color,target)
}

fn paint(wave:const Compaction&, i:i64, target:kgpui::Hsla, elapsed:f32) -> Cell {
    let settled = Cell {color:target};
    if !wave.active || i < wave.first || i > wave.last { return settled; }
    let old = wave.previous[i];
    if !changed(old,target) { return settled; }
    let t = (elapsed-(i-wave.first)*CELL_DELAY)/CELL_FADE;
    if t <= 0.0 { return old; }
    if t < 0.55 {
        return Cell {color:old.color,alpha:old.alpha+(0.35-old.alpha)*kui_ui::standard_ease(t/0.55)};
    }
    if t < 1.0 {
        let mix = kui_ui::standard_ease((t-0.55)/0.45);
        return Cell {color:old.color.blend(target.opacity(mix)),alpha:0.35+0.15*mix};
    }
    Cell {color:target,alpha:0.5+0.5*kui_ui::standard_ease((t-1.0)*CELL_FADE/0.14)}
}

fn cell(st:const CapacityBands&, i:i64, boundaries:const i64[:], p:kui::Paint) -> i64,kgpui::Hsla,bool {
    let limit = max(1,st.capacity);
    let position = (i as f64)/200.0*limit;
    var end:i64 = 0;
    for j in 0..boundaries.len {
        end = plus(end,boundaries[j]);
        if position < end { return j,st.bands[j].color,false; }
    }
    let reserved = position >= limit-max(0,st.reserved);
    return -1,if reserved {p.panel} else {p.stage},reserved;
}

fn grid(st:CapacityBands&, ui:kui_ui::Ui&, base:u64, p:kui::Paint, rm:bool) -> kui_ui::El,i64 {
    var target:i64[..64] = [];
    var displayed:i64[..64] = [];
    if st.values.len != st.bands.len {
        st.values.clear();
        for b in st.bands { st.values.push(kui_ui::slide_new(max(0,b.tokens) as f32)); }
    }
    var total:i64 = 0;
    for i in 0..st.bands.len {
        let n = max(0,st.bands[i].tokens);
        target.push(n);
        st.values[i].duration(n as f32,0.36,rm);
        let v, moving = st.values[i].value(rm);
        if moving { ui.request_animation_frame(); }
        let tokens = if !moving {n} else if v >= 9.223372e18 {9223372036854775807} else {max(0,round(v) as i64)};
        displayed.push(tokens);
        total = plus(total,tokens);
    }
    if rm { st.wave.active = false; }
    if st.start_wave && st.painted.len == CELL_COUNT && !rm {
        var first = CELL_COUNT;
        var last:i64 = -1;
        for i in 0..CELL_COUNT {
            let _, color, _ = st.cell(i,target,p);
            if changed(st.painted[i],color) { first = min(first,i); last = i; }
        }
        if last >= first {
            st.wave.previous = st.painted;
            st.wave.first = first;
            st.wave.last = last;
            st.wave.clock.restart(false);
            st.wave.active = true;
        }
    }
    st.start_wave = false;
    let elapsed = st.wave.clock.age(rm);
    if st.wave.active {
        let end = CELL_FADE+(st.wave.last-st.wave.first)*CELL_DELAY+0.14;
        if elapsed >= end { st.wave.active = false; }
        else { ui.request_animation_frame(); }
    }
    st.painted.clear();
    let id = kui_ui::eid_child(base,"capacity-grid");
    let measured = ui.bounds_of(id).size.width;
    let fallback = min(488.0,max(160.0,ui.viewport_w-64.0));
    let width = if st.available_width > 0.0 {max(1.0,min(522.0,st.available_width)-34.0)} else if measured > 0.0 {measured} else {fallback};
    let side = max(1.0,(width-38.0)/20.0);
    let stride = side+2.0;
    let threshold_row = round(10.0*st.threshold) as i64;
    let gap:f32 = if threshold_row >= 1 && threshold_row <= 10 {6.0} else {0.0};
    let height = side*10.0+18.0+gap;
    let highlighted = if st.hovered >= 0 {st.hovered} else {st.selected};
    let boundaries = if st.wave.active {target} else {displayed};
    var grid = kui_ui::div(ui).relative().w_full().id_u64(id).h(height).flex_none();
    if abs(measured-width) > 0.5 || measured == 0.0 { ui.request_animation_frame(); }
    for i in 0..CELL_COUNT {
        let index, color, reserved = st.cell(i,boundaries,p);
        let painted = st.wave.paint(i,color,elapsed);
        st.painted.push(painted);
        let alpha = painted.alpha*(if highlighted < 0 || highlighted == index {1.0} else {0.25});
        let y = stride*(i/20)+(if i/20 >= threshold_row {gap} else {0.0});
        var tile = kui_ui::div(ui).absolute().left(stride*(i%20)).top(y).size(side).rounded(2.0).bg(painted.color.opacity(alpha));
        if reserved { tile = tile.border_1().border_color(p.line.opacity(alpha)); }
        grid = grid.child(tile);
    }
    if gap > 0.0 { grid = grid.child(kui::ops_divider(ui).absolute().top(stride*threshold_row+1.0).left(0.0)); }
    return grid,total;
}
fn int_to_str(v: i64) -> u8[..24] {
    var b: u8[..24] = [];
    format(b, v);
    b
}

fn fmt_k_tokens(tokens: i64) -> u8[..24] {
    var out: u8[..24] = [];
    if tokens >= 1000 {
        let tenths = round((tokens as f32) / 100.0) as i64;
        let whole = tenths / 10;
        let frac = tenths % 10;
        out.append(int_to_str(whole));
        if frac != 0 {
            out.append(".");
            out.append(int_to_str(frac));
        }
        out.append("K");
    } else {
        out.append(int_to_str(tokens));
    }
    out
}

fn fmt_pct1(tokens: i64, limit: i64) -> u8[..24] {
    let tenths = round(1000.0 * tokens / max(1.0, limit as f32)) as i64;
    let whole = tenths / 10;
    let frac = tenths % 10;
    var out: u8[..24] = [];
    out.append(int_to_str(whole));
    out.append(".");
    out.append(int_to_str(frac));
    out.append("%");
    out
}

fn breakdown(ui:kui_ui::Ui&, row:kui_ui::El, label:const u8[:], square:kui_ui::El, amount:i64, limit:i64) -> kui_ui::El {
    row.w_full().flex_row().items_center().justify_start().gap(8.0).child(square)
        .child(kui_ui::text_el(ui,label).flex_1().min_w_0().text_size(14.0).line_height(20.0).text_color(kui::paint_get().ink))
        .child(kui_ui::div(ui).flex_row().items_center().gap(12.0)
            .child(kui::ops_note(ui,fmt_k_tokens(amount)))
            .child(kui::ops_note(ui,fmt_pct1(amount,limit)).w(38.0).text_right().whitespace_nowrap()))
}

fn render(st:CapacityBands&, ui:kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let rm = ui.reduced_motion || kui::disabled_motion();
    let base = kui_ui::eid_hash(st.id_str);
    let limit = max(1,st.capacity);
    st.events.clear();
    if ui.was_clicked(kui_ui::eid_index(base,1)) { st.events.push(CapacityAction.Message); }
    if ui.was_clicked(kui_ui::eid_index(base,2)) { st.events.push(CapacityAction.Attach); }
    if ui.was_clicked(kui_ui::eid_index(base,3)) { st.events.push(CapacityAction.Compact); }
    st.hovered = -1;
    if st.selected >= st.bands.len { st.selected = -1; }
    for i in 0..st.bands.len {
        let id = kui_ui::eid_index(base,20+i);
        if ui.was_clicked(id) { st.selected = if st.selected == i {-1} else {i}; }
        if ui.is_hovered(id) { st.hovered = i; }
    }
    let grid, used = st.grid(ui,base,p,rm);
    let reserve = min(limit,max(0,st.reserved));
    let free = max(0,max(0,limit-used)-reserve);
    // Header metrics
    var big_buf: u8[..24] = [];
    if used >= 1000 {
        big_buf.append(int_to_str(round((used as f32) / 1000.0) as i64));
        big_buf.append("K");
    } else {
        big_buf.append(int_to_str(used));
    }

    var of_buf: u8[..64] = [];
    of_buf.append(kui::tr(ui, "of", "总量"));
    of_buf.append(" ");
    of_buf.append(int_to_str(limit / 1000));
    of_buf.append("K ");
    of_buf.append(kui::tr(ui, "tokens", "词元"));

    var free_buf: u8[..64] = [];
    free_buf.append(int_to_str(round(100.0 * used / limit) as i64));
    free_buf.append("% · ");
    free_buf.append(int_to_str(free));
    free_buf.append(" ");
    free_buf.append(kui::tr(ui, "free", "可用"));

    var status_buf: u8[..128] = [];
    if st.freed > 0 {
        status_buf.append(kui::tr(ui, "Context compacted", "上下文已压缩"));
        status_buf.append(" · ");
        status_buf.append(int_to_str(st.freed));
        status_buf.append(" ");
        status_buf.append(kui::tr(ui, "tokens freed", "词元已释放"));
    } else {
        status_buf.append(kui::tr(ui, "Tokens per cell", "每格词元"));
        status_buf.append(" ");
        status_buf.append(int_to_str(limit / 200));
        status_buf.append("  ·  ");
        status_buf.append(kui::tr(ui, "Compacts at", "压缩阈值"));
        status_buf.append(" ");
        status_buf.append(int_to_str(round(st.threshold * 100.0) as i64));
        status_buf.append("%");
    }

    let brand, known = kui::infer_app_brand(st.model);
    var model = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if known { model = model.child(kui::brand_mark_el(ui,brand,14.0,p.ink)); }
    model = model.child(kui_ui::div(ui).px_pad(6.0).rounded(kui::surface_radius()).bg(p.stage)
        .child(kui_ui::text_el(ui,st.model).text_size(11.0).line_height(20.0).text_color(p.ink)));
    let header = kui_ui::div(ui).w_full().flex_row().items_center().justify_between().gap(8.0)
        .child(kui_ui::div(ui).flex_col().min_w_0().gap(8.0)
            .child(kui::ops_title(ui,big_buf).text_size(26.0))
            .child(kui::ops_note(ui,of_buf)).child(kui::ops_note(ui,free_buf))).child(model);
    let status = kui_ui::div(ui).id_u64(kui_ui::eid_child(base,"capacity-status")).role(kgpui::Role.Status)
        .aria_label(status_buf).w_full().h(17.0).flex_col()
        .child(kui::ops_swap_label(ui,kui_ui::eid_child(base,"status-label"),status_buf,12.0,p.secondary,17.0));
    var list = kui_ui::div(ui).w_full().flex_col();
    for i in 0..st.bands.len {
        let b = st.bands[i];
        let row = kui::ops_action(ui,kui_ui::eid_index(base,20+i),b.label).selected(st.selected == i).px_pad(8.0).py_pad(6.0);
        let square = kui_ui::div(ui).size(9.0).flex_none().rounded(2.0).bg(b.color);
        list = list.child(breakdown(ui,row,b.label,square,max(0,b.tokens),limit));
    }
    for outline in [false,true] {
        let label = if outline {kui::tr(ui,"Reserved for output","预留输出")} else {kui::tr(ui,"Free","可用")};
        var square = kui_ui::div(ui).size(9.0).flex_none().rounded(2.0).bg(p.stage);
        if outline { square = square.border_1().border_color(p.line); }
        list = list.child(breakdown(ui,kui_ui::div(ui).min_h(30.0),label,square,if outline {reserve} else {free},limit));
    }
    let actions = kui_ui::div(ui).w_full().flex_row().flex_wrap().gap(8.0)
        .child(kui::ops_text_action(ui,kui_ui::eid_index(base,1),kui::tr(ui,"Send message","发送消息")))
        .child(kui::ops_text_action(ui,kui_ui::eid_index(base,2),kui::tr(ui,"Attach file","附加文件")))
        .child(kui::ops_text_action(ui,kui_ui::eid_index(base,3),kui::tr(ui,"Compact now","立即压缩")));
    kui::ops_panel(ui).w_full().max_w(522.0).id_u64(base).child(header).child(grid).child(status).child(list).child(actions)
}

fn sample(ui:const kui_ui::Ui&) -> CapacityBands {
    new("context-window","Claude Opus 5.5",1000000,[
        Band {label:kui::tr(ui,"System prompt","系统指令"),tokens:4100,color:kui_ui::rgb(0x782ba6)},
        Band {label:kui::tr(ui,"Tools","工具"),tokens:32000,color:kui_ui::rgb(0xe49a12)},
        Band {label:kui::tr(ui,"Files and memory","文件和记忆"),tokens:100000,color:kui_ui::rgb(0x089b86)},
        Band {label:kui::tr(ui,"Summary","摘要"),tokens:0,color:kui_ui::rgb(0x92b9dd)},
        Band {label:kui::tr(ui,"Messages","消息"),tokens:291000,color:kui_ui::rgb(0x287cc1)},
    ])
}

fn sample_action(st:CapacityBands&, action:CapacityAction) {
    let before = st.used();
    var compacted = action == CapacityAction.Compact;
    match action {
        Message => { st.bands[4].tokens += 21000; },
        Attach => { st.bands[2].tokens += 44000; },
        Compact => {
            st.bands[3].tokens += st.bands[4].tokens/8;
            st.bands[4].tokens = 0;
        },
    }
    if st.used() >= st.threshold*st.capacity {
        compacted = true;
        st.bands[3].tokens = (st.bands[3].tokens+st.bands[4].tokens)/8;
        st.bands[4].tokens = 0;
        st.bands[2].tokens /= 2;
    }
    if compacted { st.did_compact(before); }
}

var previews:CapacityBands[24] = [CapacityBands {};24];
fn demo(ui:kui_ui::Ui&) -> kui_ui::El {
    let st .= previews[ui.preview_slot];
    if ui.begin_demo("context-window:preview",true) {
        st = sample(ui);
        st.reserved = 64000;
    }
    st.available_width = max(1.0,ui.viewport_w-16.0);
    let panel = st.render(ui);
    if st.events.len > 0 { st.sample_action(st.events[0]); ui.request_animation_frame(); }
    panel
}
