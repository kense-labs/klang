// SwipeActions — Reveal or commit list actions by dragging, or use the equivalent row menu.
// Source-to-source pure-K port of KUI `registry/src/components/swipe_actions.rs` & `family_story/collections.rs`.

namespace kui_swipe_actions;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.state;
import engine.element;
import foundation.init;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.glyph;
import primitives.menu;
import primitives.portraits;

struct SwipeAction {
    id: const u8[:],
    label: const u8[:],
    icon: kui::Glyph,
    destructive: bool = false,
    keep_row: bool = false,
}

fn action_new(id: const u8[:], label: const u8[:], icon: kui::Glyph) -> SwipeAction {
    SwipeAction { id: id, label: label, icon: icon, destructive: false, keep_row: false }
}

fn action_destructive(a: SwipeAction) -> SwipeAction {
    SwipeAction { destructive: true, ..a }
}

struct InboxRowData {
    id: const u8[:],
    name: const u8[:],
    time: const u8[:],
    title: const u8[:],
    blurb: const u8[:],
}

struct SwipeSelection {
    has_selection: bool = false,
    row_idx: i64 = -1,
    action_idx: i64 = -1,
    row: const u8[:] = "",
    action: const u8[:] = "",
}

fn keep_row(a: SwipeAction) -> SwipeAction { SwipeAction {keep_row:true,..a} }

struct SwipeRow {
    id: const u8[:], label: const u8[:],
    leading: SwipeAction[..4] = [],
    trailing: SwipeAction[..4] = [],
    offset: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    height: kui_ui::Slide = kui_ui::Slide {to:1.0},
    cover: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    menu: kui::MenuCore = kui::MenuCore {},
    removed: bool = false,
}
struct Sample { time: f64, x: f32 }
struct Drag {
    row: i64 = -1, x: f32 = 0.0, y: f32 = 0.0, base: f32 = 0.0,
    locked: bool = false, armed: bool = false, samples: Sample[..32] = [],
}
struct SwipeActions {
    id_str: const u8[:], label: const u8[:],
    rows: SwipeRow[..64] = [],
    row_height: f32 = 82.0,
    full: bool = true,
    width: f32 = 320.0,
    open: i64 = -1,
    drag: Drag = Drag {},
    selection: SwipeSelection = SwipeSelection {},
}

fn new(id: const u8[:] = "inbox", label: const u8[:] = "Inbox") -> SwipeActions {
    SwipeActions {id_str:id,label:label}
}
fn with_row_height(s: SwipeActions, h: f32) -> SwipeActions { SwipeActions {row_height:max(36.0,h),..s} }
fn with_full_swipe(s: SwipeActions, enabled: bool) -> SwipeActions { SwipeActions {full:enabled,..s} }
fn add_row(s: SwipeActions&, row: SwipeRow) -> bool {
    if s.rows.len >= 64 || row.id.len == 0 { return false; }
    for item in s.rows { if item.id == row.id { return false; } }
    s.rows.push(row);
    true
}
fn remaining(s: const SwipeActions&) -> i64 {
    var count: i64 = 0;
    for row in s.rows { if !row.removed { count += 1; } }
    count
}
fn restore(s: SwipeActions&, id: const u8[:], rm: bool = false) -> bool {
    for i in 0..s.rows.len {
        let row .= s.rows[i];
        if row.id == id {
            row.removed = false;
            row.offset.reset(0.0);
            row.cover.reset(0.0);
            row.height.set(1.0,rm || kui::disabled_motion());
            return true;
        }
    }
    false
}
fn close(s: SwipeActions&, rm: bool) {
    if s.open >= 0 { s.rows[s.open].offset.set(0.0,rm); }
    if s.drag.row >= 0 { s.rows[s.drag.row].offset.set(0.0,rm); }
    s.open = -1;
    s.drag = Drag {};
}
fn choice(row: const SwipeRow&, idx: i64) -> SwipeAction {
    if idx < row.leading.len { row.leading[idx] } else { row.trailing[idx-row.leading.len] }
}
fn commit(s: SwipeActions&, i: i64, j: i64, rm: bool) {
    let row .= s.rows[i];
    if row.removed || j < 0 || j >= row.leading.len+row.trailing.len { return; }
    let act = row.choice(j);
    s.open = -1;
    s.drag = Drag {};
    if act.keep_row { row.offset.set(0.0,rm); }
    else {
        row.removed = true;
        row.offset.duration(if j < row.leading.len { s.width+2.0 } else { -s.width-2.0 },0.21,rm);
        row.height.duration(0.0,0.32,rm);
    }
    s.selection = SwipeSelection {has_selection:true,row_idx:i,action_idx:j,row:row.id,action:act.id};
}

fn sample_time(ev: kui_ui::UiEvent) -> f64 {
    if ev.time_ms >= 0.0 { (ev.time_ms as f64)/1000.0 } else { kui_ui::now_secs() }
}
fn begin(s: SwipeActions&, i: i64, ev: kui_ui::UiEvent, rm: bool) {
    if s.rows[i].removed { return; }
    if s.open >= 0 && s.open != i { s.close(rm); }
    let initial,_ = s.rows[i].offset.value(rm);
    s.drag = Drag {row:i,x:ev.x,y:ev.y,base:initial};
    s.drag.samples.push(Sample {time:sample_time(ev),x:ev.x});
}

fn motion(s: SwipeActions&, ev: kui_ui::UiEvent) {
    let d .= s.drag;
    if d.row < 0 { return; }
    let dx = ev.x-d.x;
    let dy = ev.y-d.y;
    if !d.locked {
        if max(abs(dx),abs(dy)) < 8.0 { return; }
        if abs(dy) > abs(dx) { s.drag = Drag {}; return; }
        d.locked = true;
    }
    let row .= s.rows[d.row];
    let raw = d.base+dx;
    let count = if raw >= 0.0 { row.leading.len } else { row.trailing.len };
    let w = max(1.0,s.width);
    let limit: f32 = if count == 0 { 0.0 } else if s.full { w } else { count*76.0 };
    let over = max(0.0,abs(raw)-limit);
    let distance = min(abs(raw),limit)+w*(1.0-1.0/(1.0+over*0.55/w));
    row.offset.reset(if raw < 0.0 { -distance } else { distance });
    let threshold = max(w*0.56,count*76.0+48.0);
    d.armed = s.full && count > 0 && distance > threshold-(if d.armed { 20.0 } else { 0.0 });
    let time = sample_time(ev);
    // Keep the last 80 ms of real pointer samples, independent of rendering FPS.
    var used: i64 = 0;
    for k in 0..d.samples.len {
        let prev = d.samples[k];
        if time-prev.time <= 0.080001 && !(d.samples.len == 32 && k == 0) {
            d.samples[used] = prev;
            used += 1;
        }
    }
    d.samples.resize(used);
    d.samples.push(Sample {time:time,x:ev.x});
}

fn release(s: SwipeActions&, ev: kui_ui::UiEvent, rm: bool) {
    let d = s.drag;
    if d.row < 0 { return; }
    if !d.locked || ev.cancelled { s.close(rm); return; }
    s.drag = Drag {};
    let a = d.samples[0];
    let b = d.samples[d.samples.len-1];
    var speed: f32 = 0.0;
    if b.time > a.time && sample_time(ev)-b.time < 0.090 { speed = ((b.x-a.x)/(b.time-a.time)) as f32; }
    let row .= s.rows[d.row];
    let x,_ = row.offset.value(rm);
    let leading = x > 0.0;
    let dir: f32 = if leading { 1.0 } else { -1.0 };
    let count = if leading { row.leading.len } else { row.trailing.len };
    let limit: f32 = count*76.0;
    let out = speed*dir;
    let projected = abs(x)+out*0.1;
    let flick = abs(x) > limit && out > 900.0 && projected > max(limit+48.0,s.width*0.56);
    if count > 0 && s.full && ((d.armed && out > -900.0) || flick) {
        s.commit(d.row,if leading { 0 } else { row.leading.len+count-1 },rm);
    } else {
        let target = if count > 0 && projected > limit*0.5 { dir*limit } else { 0.0 };
        s.open = if target == 0.0 { -1 } else { d.row };
        row.offset.set(target,rm);
    }
}

fn row_key(base: u64, role: const u8[:], i: i64) -> u64 { kui_ui::eid_index(kui_ui::eid_child(base,role),i) }
fn commands(row: const SwipeRow&) -> kui::MenuItem[..8] {
    var items: kui::MenuItem[..8] = [];
    for i in 0..row.leading.len+row.trailing.len {
        let a = row.choice(i);
        items.push(kui::MenuItem {id:a.id,label:a.label,danger:a.destructive,has_icon:true,icon:a.icon});
    }
    items
}

fn update(s: SwipeActions&, ui: kui_ui::Ui&, base: u64, rm: bool) {
    s.selection = SwipeSelection {};
    let b = ui.bounds_of(base);
    if b.size.width > 0.0 { s.width = b.size.width; }
    if ui.key_pressed_named("Escape") { s.close(rm); }
    for e in ui.events {
        if e.cancelled { s.close(rm); continue; }
        if e.kind == kui_ui::UiEventKind.MouseDown && e.button == 1 {
            if !b.contains(kui_ui::point(e.x,e.y)) { s.close(rm); }
            for i in 0..s.rows.len {
                if ui.is_pressed(row_key(base,"body",i)) { s.begin(i,e,rm); break; }
            }
        } else if e.kind == kui_ui::UiEventKind.MouseMove && s.drag.row >= 0 {
            let last = s.drag.samples[s.drag.samples.len-1];
            if last.x != e.x || !s.drag.locked { s.motion(e); }
        } else if e.kind == kui_ui::UiEventKind.MouseUp && e.button == 1 {
            s.release(e,rm);
        }
    }
    for i in 0..s.rows.len {
        let row .= s.rows[i];
        if row.removed { continue; }
        let items = row.commands();
        let trigger = row_key(base,"more",i);
        let idx = row.menu.menu_input(ui,row_key(base,"menu",i),trigger,items);
        if idx >= 0 {
            s.commit(i,idx,rm);
            if s.rows[i].removed {
                var next: i64 = -1;
                for j in 0..s.rows.len {
                    if !s.rows[j].removed { next = j; if j > i { break; } }
                }
                if next >= 0 { ui.set_focus(row_key(base,"more",next),ui.focus_visible); }
            }
            return;
        }
        for j in 0..items.len {
            if ui.was_clicked(row_key(base,"rail",i*8+j)) { s.commit(i,j,rm); return; }
        }
    }
}

fn render(s: SwipeActions&, ui: kui_ui::Ui&, bodies: const kui_ui::El[:]) -> kui_ui::El, SwipeSelection {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;
    let base = kui_ui::eid_hash(s.id_str);
    s.update(ui,base,rm);
    var list = kui_ui::div(ui).id_u64(base).role(kgpui::Role.List).aria_label(s.label)
        .relative().w_full().flex_none().flex_col().rounded(r).overflow_hidden().bg(p.panel);
    var last: i64 = -1;
    for i in 0..s.rows.len {
        let height,_ = s.rows[i].height.value(rm);
        if !s.rows[i].removed || height*s.row_height >= 0.5 { last = i; }
    }
    for i in 0..s.rows.len {
        let row .= s.rows[i];
        let h,changing = row.height.value(rm);
        let x,sliding = row.offset.value(rm);
        if row.removed && h*s.row_height < 0.5 { continue; }
        let armed = (s.drag.row == i && s.drag.armed) || row.removed;
        row.cover.set(if armed { 1.0 } else { 0.0 },rm);
        let mix,covering = row.cover.value(rm);
        if changing || sliding || covering { ui.request_animation_frame(); }
        let leading = x >= 0.0;
        let count = if leading { row.leading.len } else { row.trailing.len };
        var face = kui_ui::div(ui).id_u64(row_key(base,"row",i)).role(kgpui::Role.ListItem).aria_label(row.label)
            .relative().w_full().h(s.row_height*h).flex_none().overflow_hidden();
        if abs(x) > 0.1 && count > 0 {
            var rail = kui_ui::div(ui).absolute().top(0.0).bottom(0.0).w(abs(x)).flex_row().overflow_hidden();
            if leading { rail = rail.left(0.0); } else { rail = rail.right(0.0); }
            for j in 0..count {
                let idx = if leading { j } else { row.leading.len+j };
                let a = row.choice(idx);
                let outer = if leading { j == 0 } else { j == count-1 };
                let part = abs(x)*((1.0-mix)/count+(if outer { mix } else { 0.0 }));
                let bg = if a.destructive { p.danger } else if leading { p.bright } else { p.secondary };
                let fg = if a.destructive { kgpui::white() } else if leading { p.inverse } else { p.neutral_inverse };
                rail = rail.child(kui_ui::div(ui).id_u64(row_key(base,"rail",i*8+idx)).role(kgpui::Role.Button)
                    .aria_label(a.label).disabled(row.removed).tab_index(-1).cursor_pointer().bg(bg)
                    .w(part).min_w(0.0).h_full().flex_none().overflow_hidden().flex_col().items_center().justify_center().gap(3.0)
                    .child(kui::glyph_icon(ui,a.icon,18.0,fg))
                    .child(kui_ui::text_el(ui,a.label).text_size(11.0).text_color(fg).whitespace_nowrap()));
            }
            face = face.child(rail);
        }
        var body = kui_ui::div(ui).id_u64(row_key(base,"body",i)).h_full().min_w(0.0).flex_1().cursor_grab();
        if i < bodies.len { body = body.child(bodies[i]); }
        let name = str(kui::tr(ui,"More actions","更多操作"),": ",row.label);
        let trigger = row_key(base,"more",i);
        let more = kui_ui::div(ui).id_u64(trigger).role(kgpui::Role.Button).aria_label(name).disabled(row.removed)
            .tab_index(if row.removed { -1 } else { 0 }).flex_none().size(32.0).rounded(r).hover_bg(p.hover).cursor_pointer()
            .focus_ring(p.focus).flex_row().items_center().justify_center().child(kui::glyph_icon(ui,kui::Glyph.More,15.0,p.secondary));
        let items = row.commands();
        let menu = row.menu.menu_popup(ui,row_key(base,"menu",i),trigger,name,items,more,kui::MenuAlign.End);
        var front = kui_ui::div(ui).absolute().left(x).top(0.0).w_full().h(s.row_height).bg(p.panel).flex_row()
            .items_center().pr(7.0).child(body).child(menu);
        if i != last { front = front.border_b_1().border_color(p.line); }
        list = list.child(face.child(front));
    }
    return list,s.selection;
}

struct Preview {
    inbox: SwipeActions = SwipeActions {id_str:"inbox",label:"Inbox"},
    last_row: i64 = -1,
    last_verb: i64 = -1,
}
var previews: Preview[24] = [Preview {};24];

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion() || ui.reduced_motion;

    let rows: InboxRowData[4] = [
        InboxRowData {
            id: "emma",
            name: "Emma Collins",
            time: "9:41",
            title: kui::tr(ui, "Atlas launch checklist", "Atlas 发布清单"),
            blurb: kui::tr(ui, "QA signed off. Two billing blockers left before Thursday.", "测试已通过。周四之前还有两个计费问题需要处理。"),
        },
        InboxRowData {
            id: "marcus",
            name: "Marcus Johnson",
            time: "8:15",
            title: kui::tr(ui, "Invoice INV-2048 from Northwind", "Northwind 发票 INV-2048"),
            blurb: kui::tr(ui, "$4,280.00 is due on October 3. The PDF is attached.", "4,280 美元于 10 月 3 日到期。请查看附件。"),
        },
        InboxRowData {
            id: "ava",
            name: "Ava Mitchell",
            time: kui::tr(ui, "Yesterday", "昨天"),
            title: kui::tr(ui, "Research readout moved to Friday", "调研分享改到周五"),
            blurb: kui::tr(ui, "Room 4B, 2:00 to 3:30. Interview clips are in the deck.", "下午两点至三点半，4B 会议室。访谈片段已放入演示稿。"),
        },
        InboxRowData {
            id: "sofia",
            name: "Sofia Ramirez",
            time: kui::tr(ui, "Mon", "周一"),
            title: kui::tr(ui, "Design crit notes", "设计评审笔记"),
            blurb: kui::tr(ui, "Navigation feedback, with an owner for each follow-up.", "导航反馈已整理，每个后续事项都有负责人。"),
        },
    ];

    let leading_act = action_new("archive", kui::tr(ui, "Archive", "归档"), kui::Glyph.Archive);
    let trailing_acts: SwipeAction[2] = [
        action_new("snooze", kui::tr(ui, "Snooze", "稍后处理"), kui::Glyph.Clock),
        action_destructive(action_new("delete", kui::tr(ui, "Delete", "删除"), kui::Glyph.Trash)),
    ];

    let preview .= previews[ui.preview_slot];
    let base = kui_ui::eid_hash("inbox");
    let undo_id = kui_ui::eid_child(base,"undo");
    let list_w = min(438.0,max(1.0,ui.viewport_w-32.0));
    if ui.begin_demo("swipe:preview",true) {
        preview = Preview {inbox:new("inbox",kui::tr(ui,"Inbox","收件箱"))};
        for data in rows {
            var row = SwipeRow {id:data.id,label:data.title};
            row.leading.push(leading_act);
            row.trailing.append(trailing_acts);
            let _ = preview.inbox.add_row(row);
        }
    }
    if preview.last_row >= 0 && ui.was_clicked(undo_id) {
        let _ = preview.inbox.restore(rows[preview.last_row].id,rm);
        preview.last_row = -1;
    }
    var bodies: kui_ui::El[..4] = [];
    for i in 0..4 {
        let rd = rows[i];
        let body = kui_ui::div(ui)
            .size_full()
            .px_pad(14.0)
            .flex_row()
            .items_center()
            .gap(10.0)
            .cursor_grab()
            .child(kui::collection_portrait(ui,i,38.0))
            .child(
                kui_ui::div(ui)
                    .flex_1()
                    .min_w(0.0)
                    .flex_col()
                    .child(
                        kui_ui::div(ui)
                            .w_full()
                            .flex_row()
                            .items_center()
                            .justify_between()
                            .gap(8.0)
                            .child(kui_ui::text_el(ui, rd.name).text_size(14.0).line_height(22.0).font_medium().text_color(p.ink).whitespace_nowrap())
                            .child(kui_ui::text_el(ui, rd.time).text_size(11.0).text_color(p.faint).whitespace_nowrap().flex_none())
                    )
                    .child(kui_ui::text_el(ui, rd.title).text_size(13.0).line_height(21.0).text_color(p.ink).truncate())
                    .child(kui_ui::text_el(ui, rd.blurb).text_size(12.0).line_height(19.0).text_color(p.secondary).truncate())
            );

        bodies.push(body);
    }
    let list,selected = preview.inbox.render(ui,bodies);
    if selected.has_selection { preview.last_row = selected.row_idx; preview.last_verb = selected.action_idx; }
    let last_row = preview.last_row;
    let last_verb = preview.last_verb;
    let remaining = preview.inbox.remaining();
    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(kui_ui::text_el(ui, kui::tr(ui, "Inbox", "收件箱")).text_size(18.0).line_height(28.0).font_medium().text_color(p.ink))
        .child(
            kui_ui::text_el(ui, str(remaining, " ", kui::tr(ui, "left to triage", "封待处理")))
                .text_size(13.0)
                .text_color(p.secondary)
                .whitespace_nowrap()
        );

    var footer = kui_ui::div(ui)
        .h(30.0)
        .w_full()
        .flex_row()
        .items_center()
        .gap(8.0);

    var note_str: u8[>..] = [];
    if last_row >= 0 && last_row < 4 {
        let verb = if last_verb == 0 {
            kui::tr(ui, "Archived", "已归档")
        } else if last_verb == 1 {
            kui::tr(ui, "Snoozed", "已延后")
        } else {
            kui::tr(ui, "Deleted", "已删除")
        };
        format(note_str, verb, " · ", rows[last_row].title);
    } else {
        note_str.append(kui::tr(ui, "Swipe a message, or use its menu.", "滑动消息，或使用更多菜单。"));
    }

    footer = footer.child(
        kui_ui::text_el(ui, note_str)
            .text_size(13.0)
            .text_color(p.secondary)
            .max_w(list_w-64.0)
            .truncate()
    );

    if last_row >= 0 && last_row < 4 {
        footer = footer.child(
            kui_ui::div(ui)
                .id_u64(undo_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Undo", "撤销"))
                .tab_index(0)
                .h(28.0)
                .px_pad(10.0)
                .rounded(r)
                .flex_none()
                .flex_row()
                .items_center()
                .justify_center()
                .hover_bg(p.hover)
                .cursor_pointer()
                .focus_ring(p.focus)
                .child(kui_ui::text_el(ui, kui::tr(ui, "Undo", "撤销")).text_size(13.0).font_medium().text_color(p.ink).whitespace_nowrap())
        );
    }

    var root = kui_ui::div(ui)
        .w(list_w)
        .max_w(438.0)
        .flex_col()
        .gap(12.0)
        .child(header)
        .child(list);

    if remaining == 0 {
        root = root.child(
            kui_ui::text_el(ui, kui::tr(ui, "Inbox cleared", "收件箱已清空"))
                .text_size(14.0)
                .text_color(p.secondary)
        );
    }

    root.child(footer)
}
