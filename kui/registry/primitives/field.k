// KGPUI editor and labelled field chrome shared by the four FieldStyle controls.
// See registry/src/primitives/{editor,field}.rs at 1bc549e.
namespace kui;

import std;
import math;
import kgpui;
import engine.color;
import engine.geom;
import engine.motion;
import engine.text;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.theme;
import .control;
import .editor;
import .clipboard;
import .family;
import .glyph;

enum FieldEvent { None, Changed, Submitted, Visibility, Blurred }
enum FieldCheck { None, Project, AccessKey }

// KGPUI's variable-length editor is local to a frame. Persist grapheme
// indices and byte deltas with the control, including its redo position.
struct FieldBuffer {
    text: u8[..4096] = [],
    selection: kgpui::Selection = kgpui::Selection { .. },
    upstream: bool = false,
    history: kgpui::Edit[..128] = [],
    bytes: u8[..8192] = [],
    position: i64 = 0,
    preferred: f32 = -1.0,
    follow: bool = true,
    scroll_x: f32 = 0.0, scroll_y: f32 = 0.0,
    dragging: bool = false, down_x: f32 = 0.0, down_y: f32 = 0.0, focused: bool = false,
    last_edit: f64 = 0.0,
}

struct Field {
    id: u64 = 0, label: const u8[:] = "",
    mode: InputMode = InputMode.Single,
    placeholder: const u8[:] = "",
    description: const u8[:] = "",
    error: const u8[:] = "", error_copy: const u8[:] = "",
    editor: FieldBuffer = FieldBuffer {},
    height: f32 = 44.0, resizing: bool = false, start_y: f32 = 0.0, start_h: f32 = 0.0,
    disabled: bool = false, revealed: bool = false,
    note_height: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    error_height: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    action: kui_ui::Slide = kui_ui::Slide {omega:20.14},
    note_clock: kui_ui::PhaseClock = kui_ui::PhaseClock {},
}

fn field_new(id: const u8[:], label: const u8[:], mode: InputMode = InputMode.Single, placeholder: const u8[:] = "") -> Field {
    Field {id:kui_ui::eid_hash(id),label:label,mode:mode,placeholder:placeholder,height:if mode == InputMode.Multi { 110.0 } else { 44.0 }}
}
fn value(f: const Field&) -> const u8[:] { f.editor.text }
fn set_error(f: Field&, message: const u8[:]) {
    if message == f.error { return; }
    f.error = message;
    if message.len > 0 { f.error_copy = message; }
    f.error_height.set(if message.len > 0 { 1.0 } else { 0.0 },disabled_motion());
    f.note_clock.restart(disabled_motion());
}
fn set_description(f: Field&, text: const u8[:]) {
    if text == f.description { return; }
    f.description = text;
    f.note_clock.restart(disabled_motion());
}
fn set_disabled(f: Field&, disabled: bool) { f.disabled = disabled; }
fn normalized_field_value(text: const u8[:], multi: bool, max_bytes: i64) -> u8[..4096] {
    var out: u8[..4096] = [];
    var i: i64 = 0;
    while i < text.len {
        let end = kgpui::next_grapheme(text,i);
        if text[i] == 10 || text[i] == 13 {
            if out.len >= max_bytes { break; }
            out.push(if multi { 10 } else { 32 });
        } else {
            if out.len+end-i > max_bytes { break; }
            out.append(text[i..end]);
        }
        i = end;
    }
    out
}
fn set_value(f: Field&, text: const u8[:]) {
    let normalized = normalized_field_value(text,f.mode == InputMode.Multi,4096);
    var count: i64 = 0;
    var i: i64 = 0;
    while i < normalized.len { i = kgpui::next_grapheme(normalized,i); count += 1; }
    f.editor = FieldBuffer {text:normalized,selection:kgpui::Selection {anchor:count,cursor:count}};
}

fn restore_buffer(b: const FieldBuffer&, ed: kgpui::Editor&) {
    let _ = ed.load_text(b.text);
    ed.selection = b.selection;
    ed.upstream = b.upstream;
    ed.bytes.append(b.bytes);
    ed.history.append(b.history);
    ed.position = b.position;
}

fn save_buffer(b: FieldBuffer&, ed: kgpui::Editor&) {
    b.selection = ed.selection;
    b.upstream = ed.upstream;
    b.text.clear();
    b.text.append(ed.text);
    var start = max(0,ed.history.len-128);
    while start < ed.history.len && ed.bytes.len-ed.history[start].data > 8192 { start += 1; }
    let offset = if start < ed.history.len { ed.history[start].data } else { ed.bytes.len };
    b.position = ed.position-start;
    b.bytes.clear();
    b.bytes.append(ed.bytes[offset..ed.bytes.len]);
    b.history.clear();
    for i in start..ed.history.len {
        let edit = ed.history[i];
        b.history.push(kgpui::Edit {data:edit.data-offset,..edit});
    }
}

fn field_shape(layout: kgpui::TextLayout&, ed: kgpui::Editor&, multi: bool, width: f32, masked: bool) {
    let _ = layout.typeset(ed,if multi { max(1.0,width) } else { 0.0 },21.0) { cluster =>
        if masked { 7.8 } else { kui_ui::measure_text_width(cluster,14.0) }
    };
}
fn word_class(ed: kgpui::Editor&, i: i64) -> i64 {
    let cp,_ = kui_ui::utf8_next(ed.text,ed.boundaries[i]);
    if cp <= 32 || cp == 0x3000 { return 0; }
    if cp >= 0x3400 && cp <= 0x9fff { return i+3; }
    if (cp >= 'a' && cp <= 'z') || (cp >= 'A' && cp <= 'Z') || (cp >= '0' && cp <= '9') || cp == '_' || cp >= 128 { return 1; }
    i+3
}
fn word_edge(ed: kgpui::Editor&, i: i64, right: bool) -> i64 {
    let n = ed.boundaries.len-1;
    if (right && i >= n) || (!right && i == 0) { return i; }
    var j = if right { i } else { i-1 };
    let kind = word_class(ed,j);
    if right {
        while j < n && word_class(ed,j) == kind { j += 1; }
    } else {
        while j > 0 && word_class(ed,j-1) == kind { j -= 1; }
    }
    j
}
fn line_edge(ed: kgpui::Editor&, right: bool) -> i64 {
    var i = ed.selection.cursor;
    if right {
        while i+1 < ed.boundaries.len && !ed.hard_break(i) { i += 1; }
    } else {
        while i > 0 && !ed.hard_break(i-1) { i -= 1; }
    }
    i
}
fn field_insert(ed: kgpui::Editor&, text: const u8[:], multi: bool) -> bool {
    let s = ed.selection;
    let room = 4096-ed.text.len+abs(ed.boundaries[s.anchor]-ed.boundaries[s.cursor]);
    let normalized = normalized_field_value(text,multi,room);
    normalized.len > 0 && ed.insert_text(normalized)
}

fn field_key(ed: kgpui::Editor&, layout: kgpui::TextLayout&, ui: kui_ui::Ui&, ev: kui_ui::UiEvent,
             key: const u8[:], mode: InputMode, preferred: f32&) -> FieldEvent {
    let s = ed.selection;
    let multi = mode == InputMode.Multi;
    let cmd = ev.meta || ev.ctrl;
    let n = ed.boundaries.len-1;
    let selected = s.anchor != s.cursor;
    var changed = false;
    if cmd && (key == "a" || key == "A") {
        let _ = ed.select_range(0,n);
    } else if cmd && (key == "z" || key == "Z" || key == "y" || key == "Y") {
        changed = if ev.shift || key == "y" || key == "Y" { ed.redo() } else { ed.undo() };
    } else if cmd && (key == "c" || key == "C" || key == "x" || key == "X") {
        if selected && mode != InputMode.Password {
            let _ = clipboard_write(ui,ed.text[ed.boundaries[min(s.anchor,s.cursor)]..ed.boundaries[max(s.anchor,s.cursor)]]);
            if key == "x" || key == "X" { changed = ed.erase(true); }
        }
    } else if cmd && (key == "v" || key == "V") {
        changed = field_insert(ed,clipboard_read(ui),multi);
    } else if key == "Left" || key == "Right" {
        let right = key == "Right";
        if (!ev.shift && selected) || (!cmd && !ev.alt) { ed.move_cursor(right,ev.shift); }
        else {
            let to = if ev.meta { line_edge(ed,right) } else { word_edge(ed,s.cursor,right) };
            let _ = ed.select_range(if ev.shift { s.anchor } else { to },to);
        }
    } else if key == "End" || key == "Home" {
        let to = if cmd { if key == "End" { n } else { 0 } } else { line_edge(ed,key == "End") };
        let _ = ed.select_range(if ev.shift { s.anchor } else { to },to);
    } else if key == "Backspace" || key == "Delete" {
        if !selected && (ev.ctrl || ev.alt) {
            let _ = ed.select_range(word_edge(ed,s.cursor,key == "Delete"),s.cursor);
        }
        changed = ed.erase(key == "Backspace");
    } else if multi && (key == "Up" || key == "Down") {
        let _ = layout.move_row(ed,if key == "Up" { -1 } else { 1 },ev.shift,preferred);
    } else if key == "Return" || key == "Enter" {
        if !multi { return FieldEvent.Submitted; }
        changed = field_insert(ed,"\n",true);
    } else if key == "Escape" && mode == InputMode.Search && n > 0 {
        changed = ed.replace_range(0,n,"");
    }
    if changed { FieldEvent.Changed } else { FieldEvent.None }
}

fn field_edit(f: Field&, ui: kui_ui::Ui&, ed: kgpui::Editor&, layout: kgpui::TextLayout&, width: f32) -> FieldEvent {
    let id = kui_ui::eid_child(f.id,"editor");
    let action = kui_ui::eid_child(f.id,"trailing");
    let resize = kui_ui::eid_child(f.id,"resize");
    let label = kui_ui::eid_child(f.id,"label");
    let multi = f.mode == InputMode.Multi;
    let b .= f.editor;
    let box = ui.bounds_of(id);
    let shell = ui.bounds_of(kui_ui::eid_child(f.id,"shell"));
    let secret = f.mode == InputMode.Password;
    restore_buffer(b,ed);
    field_shape(layout,ed,multi,width,secret && !f.revealed);
    if f.disabled {
        if ui.is_focused(id) || ui.is_focused(action) { ui.clear_focus(); }
        b.focused = false;
        b.dragging = false;
        f.resizing = false;
        return FieldEvent.None;
    }
    var result = FieldEvent.None;
    let now = kui_ui::now_secs();
    if ui.was_clicked(label) { ui.set_focus(id,false); }
    let via_key = ui.is_focused(action) && (ui.key_pressed_named("Return") || ui.key_pressed_named("Space"));
    let activate = ui.was_clicked(action) || via_key;
    if activate {
        if secret {
            f.revealed = !f.revealed;
            field_shape(layout,ed,false,width,!f.revealed);
            result = FieldEvent.Visibility;
            if !via_key && b.focused { ui.set_focus(id,false); }
        } else if f.mode == InputMode.Search {
            if ed.replace_range(0,ed.boundaries.len-1,"") { result = FieldEvent.Changed; }
            ui.set_focus(id,false);
        }
        b.follow = true;
    }
    for ev in ui.events {
        if ev.cancelled { b.dragging = false; f.resizing = false; continue; }
        let pt = kui_ui::point(ev.x,ev.y);
        let down = ev.kind == kui_ui::UiEventKind.MouseDown && ev.button == 1;
        let moved = ev.kind == kui_ui::UiEventKind.MouseMove;
        if down {
            if multi && ui.bounds_of(resize).contains(pt) {
                f.resizing = true;
                f.start_y = ev.y;
                f.start_h = f.height;
                if b.focused { ui.set_focus(id,false); }
                continue;
            }
            if (secret || f.mode == InputMode.Search) && ui.bounds_of(action).contains(pt) {
                if b.focused { ui.set_focus(id,false); }
                continue;
            }
            if shell.contains(pt) || box.contains(pt) {
                ui.set_focus(id,false);
                b.dragging = box.contains(pt);
                b.down_x = ev.x; b.down_y = ev.y;
                b.follow = true;
                b.last_edit = now;
            }
        }
        if ev.kind == kui_ui::UiEventKind.MouseUp {
            b.dragging = false;
            f.resizing = false;
        }
        if f.resizing && moved {
            f.height = kui_ui::clampf(f.start_h+ev.y-f.start_y,110.0,kui_ui::clampf(ui.viewport_h-100.0,110.0,640.0));
        }
        if ev.kind == kui_ui::UiEventKind.MouseWheel && multi && box.contains(pt) {
            b.scroll_y = max(0.0,b.scroll_y-ev.dy*32.0);
            b.follow = false;
        }
        if (moved || down) && b.dragging {
            let y = if multi { ev.y-box.origin.y+b.scroll_y } else { 0.0 };
            let hit = layout.hit_text(ev.x-box.origin.x+b.scroll_x,y);
            let n = ed.boundaries.len-1;
            if down && ev.clicks >= 3 { let _ = ed.select_range(0,n); }
            else if down && ev.clicks == 2 && hit.index < n {
                let _ = ed.select_range(word_edge(ed,hit.index+1,false),word_edge(ed,hit.index,true));
            } else if down || ev.x != b.down_x || ev.y != b.down_y {
                let _ = ed.select_caret(hit,!down || ev.shift);
            }
            b.follow = true;
            b.preferred = -1.0;
            b.last_edit = now;
        }
        if activate || !ui.is_focused(id) { continue; }
        if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint == 0 && ev.key_len > 0 {
                if field_insert(ed,ui.event_key_name(ev),multi) { result = FieldEvent.Changed; }
                b.follow = true;
                b.preferred = -1.0;
                b.last_edit = now;
            } else if ev.codepoint >= 32 || ev.codepoint == 10 || ev.codepoint == 13 || ev.codepoint == 9 {
                var text: u8[..256] = [];
                append_utf8(text,ev.codepoint);
                if field_insert(ed,text,multi) { result = FieldEvent.Changed; }
                b.follow = true;
                b.preferred = -1.0;
                b.last_edit = now;
            }
        } else if ev.kind == kui_ui::UiEventKind.KeyDown {
            let key = ui.event_key_name(ev);
            if key != "Up" && key != "Down" { b.preferred = -1.0; }
            if layout.revision != ed.revision { field_shape(layout,ed,multi,width,secret && !f.revealed); }
            let change = field_key(ed,layout,ui,ev,key,f.mode,b.preferred);
            if change != FieldEvent.None { result = change; }
            b.follow = true;
            b.last_edit = now;
        }
    }
    if layout.revision != ed.revision { field_shape(layout,ed,multi,width,secret && !f.revealed); }
    let focused = ui.is_focused(id);
    if focused && !b.focused { b.last_edit = now; b.follow = true; }
    if !focused && b.focused && result == FieldEvent.None { result = FieldEvent.Blurred; }
    b.focused = focused;
    save_buffer(b,ed);
    result
}

fn field_text(f: Field&, ui: kui_ui::Ui&, ed: kgpui::Editor&, layout: kgpui::TextLayout&, width: f32, rm: bool) -> kui_ui::El {
    let p = paint_get();
    let multi = f.mode == InputMode.Multi;
    let masked = f.mode == InputMode.Password && !f.revealed;
    let b .= f.editor;
    let id = kui_ui::eid_child(f.id,"editor");
    let h = if multi { f.height-22.0 } else { f.height-2.0 };
    let sel = ed.selection;
    let cursor = layout.caret_rect(kgpui::Caret {index:sel.cursor,upstream:ed.upstream});
    if b.follow {
        b.scroll_x = if multi { 0.0 } else { max(min(b.scroll_x,cursor.x),cursor.x-width+2.0) };
        b.scroll_y = max(min(b.scroll_y,cursor.y),cursor.y-max(0.0,h-21.0));
        b.follow = false;
    }
    b.scroll_x = kui_ui::clampf(b.scroll_x,0.0,max(0.0,layout.width+2.0-width));
    b.scroll_y = kui_ui::clampf(b.scroll_y,0.0,max(0.0,layout.lines.len*21.0-h));
    let top = if multi { -b.scroll_y } else { (h-21.0)*0.5 };
    let role = if multi { kgpui::Role.MultilineTextInput } else if f.mode == InputMode.Search { kgpui::Role.SearchInput } else { kgpui::Role.TextInput };
    var area = kui_ui::div(ui).id_u64(id).relative().flex_1().min_w_0().h_full().overflow_hidden()
        .role(role).aria_label(f.label).disabled(f.disabled).tab_index(if f.disabled { -1 } else { 0 }).cursor_text();
    if ed.text.len == 0 && f.placeholder.len > 0 {
        area = area.child(kui_ui::text_el(ui,f.placeholder).absolute().top(top).left(0.0).text_size(14.0)
            .line_height(21.0).text_color(p.secondary).whitespace_nowrap());
    }
    for j in 0..layout.lines.len {
        let row = layout.lines[j];
        let y = top+j*21.0;
        if y+21.0 < 0.0 || y >= h { continue; }
        let x = layout.line_left(j)-b.scroll_x;
        let l = max(row.start,min(sel.anchor,sel.cursor));
        let r = min(row.end,max(sel.anchor,sel.cursor));
        if b.focused && r > l {
            let start = layout.line_x(row,l);
            area = area.child(kui_ui::div(ui).absolute().left(x+start).top(y)
                .w(layout.line_x(row,r)-start).h(21.0).bg(p.ink.opacity(0.19)));
        }
        if row.start == row.end { continue; }
        var bullets: u8[>..] = [];
        if masked { for k in row.start..row.end { bullets.append("•"); } }
        let text = if masked { bullets[..] } else { ed.text[ed.boundaries[row.start]..ed.boundaries[row.end]] };
        area = area.child(kui_ui::text_el(ui,text).absolute().left(x).top(y).text_size(14.0).line_height(21.0)
            .text_color(if f.disabled { p.secondary } else { p.ink }).whitespace_nowrap());
    }
    if b.focused && sel.anchor == sel.cursor {
        if !rm { ui.request_animation_frame(); }
        let phase = max(0.0,kui_ui::now_secs()-b.last_edit);
        if rm || ((phase/0.53) as! i64)%2 == 0 {
            area = area.child(kui_ui::div(ui).absolute().left(cursor.x-b.scroll_x).top(top+cursor.y+2.0)
                .w(1.0).h(17.0).bg(p.ink));
        }
    }
    area
}
fn resize_grip(ui: kui_ui::Ui&, color: kgpui::Hsla) -> kui_ui::El {
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    // Two diagonal strokes anchored 4.5px inside the bottom-right corner of 20x20 handle
    pb.move_to(kui_ui::point(8.5, 15.5));
    pb.line_to(kui_ui::point(15.5, 8.5));
    pb.move_to(kui_ui::point(12.0, 15.5));
    pb.line_to(kui_ui::point(15.5, 12.0));
    pb.stroke_into(dl, 1.0, color, true);
    kui_ui::canvas_el(ui, 20.0, 20.0, dl.vertices)
}

fn field_action(f: Field&, ui: kui_ui::Ui&, rm: bool) -> kui_ui::El {
    let secret = f.mode == InputMode.Password;
    let p = paint_get();
    let show = if secret { f.revealed } else { f.editor.text.len > 0 };
    f.action.set(if show { 1.0 } else { 0.0 },rm);
    let slide,moving = f.action.value(rm);
    if moving { ui.request_animation_frame(); }
    var slot = kui_ui::div(ui).size(30.0).flex_none();
    if !secret && !show && slide <= 0.01 { return slot; }
    let name = if !secret { tr(ui,"Clear search","清除搜索") }
        else if f.revealed { tr(ui,"Hide password","隐藏密码") } else { tr(ui,"Show password","显示密码") };
    let enabled = !f.disabled && (secret || show);
    var btn = kui_ui::div(ui).id_u64(kui_ui::eid_child(f.id,"trailing")).aria_label(name).role(kgpui::Role.Button)
        .tab_index(if enabled { 0 } else { -1 }).disabled(!enabled).cursor_pointer().focus_ring(p.focus)
        .size(30.0).rounded(surface_radius()).hover_bg(p.hover).flex_row().items_center().justify_center();
    if secret {
        btn = btn.checked(f.revealed).child(kui_ui::div(ui).size(18.0).relative()
            .child(glyph_icon(ui,Glyph.Eye,18.0,p.secondary))
            .child(glyph_icon(ui,Glyph.Slash,18.0,p.secondary).absolute().left(0.0).top(0.0).opacity(slide)));
    } else {
        btn = btn.opacity(slide).child(glyph_icon(ui,Glyph.Close,16.0*(0.8+0.2*slide),p.secondary));
    }
    slot.child(btn)
}

fn render_control(f: Field&, ui: kui_ui::Ui&, available: f32 = 0.0, check: FieldCheck = FieldCheck.None) -> kui_ui::El, FieldEvent {
    let p = paint_get();
    let rm = ui.reduced_motion || disabled_motion();
    let multi = f.mode == InputMode.Multi;
    let search = f.mode == InputMode.Search;
    let secret = f.mode == InputMode.Password;
    let shell_id = kui_ui::eid_child(f.id,"shell");
    let measured = ui.bounds_of(shell_id).size.width;
    let w = if available > 0.0 { available } else if measured > 0.0 { measured } else { max(1.0,ui.viewport_w-32.0) };
    let width = max(1.0,w-26.0-(if search { 62.0 } else if secret { 38.0 } else { 0.0 }));
    var ed = kgpui::Editor { .. };
    var layout = kgpui::TextLayout { .. };
    let event = f.field_edit(ui,ed,layout,width);
    if event == FieldEvent.Changed {
        if check == FieldCheck.Project {
            f.set_error(if trim(f.editor.text).len == 0 { tr(ui,"Enter a project name.","请输入项目名称。") } else { "" });
        } else if check == FieldCheck.AccessKey {
            var count: i64 = 0;
            for byte in f.editor.text { if byte & 0xc0 != 0x80 { count += 1; } }
            f.set_error(if count > 0 && count < 8 { tr(ui,"Access key is too short.","访问密钥太短。") } else { "" });
        }
    }
    let border_color = if f.error.len > 0 { p.danger } else if f.editor.focused { p.ink }
        else if !f.disabled && ui.bounds_of(shell_id).contains(ui.mouse_pos) { p.faint } else { p.line };
    let label = kui_ui::div(ui).id_u64(kui_ui::eid_child(f.id,"label")).cursor_text().flex_none().h(22.0)
        .child(kui_ui::text_el(ui,f.label).text_size(14.0).line_height(22.0).text_color(p.ink).font_medium());
    var shell = kui_ui::div(ui).id_u64(shell_id).relative().w_full().min_w_0().h(f.height).flex_none().mt(7.0)
        .flex_row().items_center().gap(8.0).px_pad(12.0).border_1().border_color(border_color).bg(p.panel).rounded(surface_radius());
    if multi { shell = shell.py_pad(10.0); }
    if search { shell = shell.child(glyph_icon(ui,Glyph.Search,16.0,p.secondary).flex_none()); }
    shell = shell.child(f.field_text(ui,ed,layout,width,rm));
    if search || secret { shell = shell.child(f.field_action(ui,rm)); }
    if multi && !f.disabled {
        let grip = kui_ui::eid_child(f.id,"resize");
        let color = if f.resizing || ui.is_hovered(grip) { p.secondary } else { p.faint };
        shell = shell.child(kui_ui::div(ui).absolute().right(0.0).bottom(0.0).size(20.0).id_u64(grip)
            .aria_label(tr(ui,"Resize height","调整高度")).cursor(kgpui::CursorStyle.ResizeUpDown).child(resize_grip(ui,color)));
    }
    var root = kui_ui::div(ui).id_u64(f.id).flex_col().w_full().min_w_0().flex_none()
        .opacity(if f.disabled { 0.55 } else { 1.0 }).child(label).child(shell);
    f.note_height.set(if f.description.len > 0 || f.error.len > 0 { 1.0 } else { 0.0 },rm);
    let show,showing = f.note_height.value(rm);
    let reveal,revealing = f.error_height.value(rm);
    let age,changing = f.note_clock.time(0.18,rm);
    if changing || showing || revealing { ui.request_animation_frame(); }
    if show > 0.001 {
        var note = kui_ui::div(ui).w_full().mt(8.0*show).flex_col().gap(2.0)
            .opacity(show*(0.55+0.45*kui_ui::ease(age/0.18)));
        if f.description.len > 0 {
            note = note.child(kui_ui::text_el(ui,f.description).w_full().text_size(13.0).line_height(21.0).text_color(p.secondary));
        }
        if reveal > 0.001 && f.error_copy.len > 0 {
            let content = kui_ui::paragraph_el(ui,f.error_copy,max(64.0,w),13.0,19.0,p.danger);
            let lines = ui.nodes[content.idx].child_count;
            var err = kui_ui::div(ui).id_u64(kui_ui::eid_child(f.id,"error")).relative().w_full()
                .h(max(1,lines)*19.0*reveal).overflow_hidden().opacity(reveal);
            if f.error.len > 0 { err = err.role(kgpui::Role.Alert); }
            note = note.child(err.child(content.relative().top(3.0*(1.0-reveal))));
        }
        root = root.child(note);
    }
    return root,event;
}

fn render_field(f: Field&, ui: kui_ui::Ui&) -> kui_ui::El, EditEvent {
    let el,event = f.render_control(ui);
    let result = if event == FieldEvent.Changed { EditEvent.Changed } else if event == FieldEvent.Submitted { EditEvent.Submitted } else { EditEvent.None };
    return el,result;
}
