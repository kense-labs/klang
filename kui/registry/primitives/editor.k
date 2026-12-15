// Full interactive text Editor primitive (single-line, multiline, password, search, inline).
// Supports typing, backspace, delete, cursor arrows, Home/End, Ctrl/Cmd+A/C/V, password masking.
// Exact semantic parity with KUI registry/src/primitives/editor.rs.

namespace kui;

import std;
import engine.color;
import engine.geom;
import engine.style;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import .clipboard;

enum InputMode {
    Single,
    Multi,
    Password,
    Search,
    InlineSingle,
    InlineMulti,
}

enum EditEvent {
    None,
    Changed,
    Submitted,
    Cancelled,
}

struct Editor {
    id: u64,
    mode: InputMode = InputMode.Single,
    placeholder: const u8[:] = "",
    value: u8[..256] = [],
    cursor: i64 = 0,
    select_all: bool = false,
    masked: bool = false,
    disabled: bool = false,
    read_only: bool = false,
    invalid: bool = false,
}

fn editor_new(id: const u8[:], mode: InputMode = InputMode.Single, placeholder: const u8[:] = "") -> Editor {
    Editor {
        id: kui_ui::eid_hash(id),
        mode: mode,
        placeholder: placeholder,
        masked: mode == InputMode.Password,
        ..
    }
}

fn set_text(ed: Editor&, s: const u8[:]) {
    ed.value.resize(0);
    var n = min(s.len, 256);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { ed.value.append(s[0..n]); }
    ed.cursor = ed.value.len;
    ed.select_all = false;
}

fn text_value(ed: const Editor&) -> const u8[:] {
    ed.value
}

fn append_utf8(buf: u8[..256]&, cp: u32) {
    if cp < 0x80 {
        if buf.len + 1 <= 256 { buf.push(cp as u8); }
    } else if cp < 0x800 {
        if buf.len + 2 <= 256 {
            buf.push((0xC0 | (cp >> 6)) as u8);
            buf.push((0x80 | (cp & 0x3F)) as u8);
        }
    } else if cp < 0x10000 {
        if buf.len + 3 <= 256 {
            buf.push((0xE0 | (cp >> 12)) as u8);
            buf.push((0x80 | ((cp >> 6) & 0x3F)) as u8);
            buf.push((0x80 | (cp & 0x3F)) as u8);
        }
    } else if buf.len + 4 <= 256 {
        buf.push((0xF0 | (cp >> 18)) as u8);
        buf.push((0x80 | ((cp >> 12) & 0x3F)) as u8);
        buf.push((0x80 | ((cp >> 6) & 0x3F)) as u8);
        buf.push((0x80 | (cp & 0x3F)) as u8);
    }
}

// The public cursor is a UTF-8 byte offset. Never split a scalar when moving
// the caret, deleting in the middle of the draft or filling the fixed buffer.
fn previous_char(text: const u8[:], index: i64) -> i64 {
    var i = max(0, index - 1);
    while i > 0 && (text[i] & 0xc0) == 0x80 { i -= 1; }
    i
}

fn following_char(text: const u8[:], index: i64) -> i64 {
    var i = min(text.len, index + 1);
    while i < text.len && (text[i] & 0xc0) == 0x80 { i += 1; }
    i
}

fn editor_replace(ed: Editor&, start: i64, end: i64, text: const u8[:]) {
    var buf: u8[..256] = [];
    buf.append(ed.value[0..start]);
    var n = min(256 - start - (ed.value.len - end), text.len);
    while n > 0 && n < text.len && (text[n] & 0xc0) == 0x80 { n -= 1; }
    buf.append(text[0..n]);
    buf.append(ed.value[end..ed.value.len]);
    ed.value = buf;
    ed.cursor = start + n;
    ed.select_all = false;
}

fn insert_text(ed: Editor&, text: const u8[:]) {
    if ed.select_all { ed.editor_replace(0, ed.value.len, text); }
    else { ed.editor_replace(ed.cursor, ed.cursor, text); }
}

// Process keyboard and text input events when this editor is focused.
fn handle_input(ed: Editor&, ui: kui_ui::Ui&, demo_mask: bool = false, command_submit: bool = false) -> EditEvent {
    if ed.disabled || ed.read_only { return EditEvent.None; }
    if !ui.is_focused(ed.id) { return EditEvent.None; }
    var ev_out = EditEvent.None;
    ed.cursor = min(ed.value.len, max(0, ed.cursor));
    while ed.cursor > 0 && ed.cursor < ed.value.len && (ed.value[ed.cursor] & 0xc0) == 0x80 { ed.cursor -= 1; }

    for i in 0..ui.events.len {
        let ev = ui.events[i];
        if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint >= 32 {
                var cp: u8[..256] = [];
                append_utf8(cp, if demo_mask { 0x2022 } else { ev.codepoint });
                ed.insert_text(cp);
                ev_out = EditEvent.Changed;
            } else {
                let raw = ui.event_key_name(ev);
                var off: i64 = 0;
                while off < raw.len {
                    let cp_v, nxt = kui_ui::utf8_next(raw, off);
                    off = nxt;
                    if cp_v >= 32 {
                        var cp: u8[..256] = [];
                        append_utf8(cp, if demo_mask { 0x2022 } else { cp_v });
                        ed.insert_text(cp);
                        ev_out = EditEvent.Changed;
                    }
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Backspace" || k == "Delete" {
                if ed.select_all {
                    ed.editor_replace(0, ed.value.len, "");
                    ev_out = EditEvent.Changed;
                } else if k == "Backspace" && ed.cursor > 0 {
                    ed.editor_replace(previous_char(ed.value, ed.cursor), ed.cursor, "");
                    ev_out = EditEvent.Changed;
                } else if k == "Delete" && ed.cursor < ed.value.len {
                    ed.editor_replace(ed.cursor, following_char(ed.value, ed.cursor), "");
                    ev_out = EditEvent.Changed;
                }
            } else if k == "Return" {
                if command_submit && (ev.ctrl || ev.meta) { ev_out = EditEvent.Submitted; }
                else if ed.mode == InputMode.Multi || (ed.mode == InputMode.InlineMulti && ev.shift) {
                    if ed.value.len < 256 { ed.insert_text("\n"); ev_out = EditEvent.Changed; }
                } else {
                    ev_out = EditEvent.Submitted;
                }
            } else if k == "Escape" {
                ev_out = EditEvent.Cancelled;
            } else if k == "Left" {
                ed.cursor = if ed.select_all { 0 } else { previous_char(ed.value, ed.cursor) };
                ed.select_all = false;
            } else if k == "Right" {
                ed.cursor = if ed.select_all { ed.value.len } else { following_char(ed.value, ed.cursor) };
                ed.select_all = false;
            } else if k == "Home" {
                ed.cursor = 0; ed.select_all = false;
            } else if k == "End" {
                ed.cursor = ed.value.len; ed.select_all = false;
            } else if (ev.ctrl || ev.meta) && (k == "a" || k == "A") {
                ed.select_all = true;
            } else if (ev.ctrl || ev.meta) && (k == "c" || k == "C") {
                clipboard_write(ui, ed.value);
            } else if !demo_mask && (ev.ctrl || ev.meta) && (k == "x" || k == "X") {
                if ed.value.len > 0 {
                    clipboard_write(ui, ed.value);
                    ed.editor_replace(0, ed.value.len, "");
                    ev_out = EditEvent.Changed;
                }
            } else if !demo_mask && (ev.ctrl || ev.meta) && (k == "v" || k == "V") {
                let clip = clipboard_read(ui);
                if clip.len > 0 {
                    ed.insert_text(clip);
                    ev_out = EditEvent.Changed;
                }
            }
        }
    }
    ev_out
}

fn render_editor(ed: Editor&, ui: kui_ui::Ui&) -> kui_ui::El, EditEvent {
    let ev = ed.handle_input(ui);
    let t = theme_global();
    let c = t.tokens.colors;
    let focused = ui.is_focused(ed.id);
    let is_multi = ed.mode == InputMode.Multi || ed.mode == InputMode.InlineMulti;

    var display: u8[>..] = [];
    let empty = ed.value.len == 0;
    if empty {
        display.append(ed.placeholder);
    } else if ed.masked {
        for _ in 0..ed.value.len { display.append("•"); }
    } else {
        display.append(ed.value);
    }

    let bcol = if ed.invalid { c.danger }
               else if focused { c.focus_outline }
               else { c.border };
    let tcol = if empty { c.text_muted } else { c.foreground };
    let role = if ed.mode == InputMode.Search { kgpui::Role.SearchInput } else { kgpui::Role.TextInput };

    let el = kui_ui::div(ui)
        .id_u64(ed.id)
        .role(role)
        .aria_label(if ed.placeholder.len > 0 { ed.placeholder } else { "Text input" })
        .tab_index(if ed.disabled { -1 } else { 0 })
        .disabled(ed.disabled)
        .flex_row()
        .items_center()
        .w_full()
        .min_h(if is_multi { 88.0 } else { 40.0 })
        .px_pad(12.0)
        .py_pad(if is_multi { 10.0 } else { 8.0 })
        .rounded(t.tokens.radius.md)
        .bg(if ed.disabled { c.surface_muted } else { c.surface })
        .border_1()
        .border_color(bcol)
        .cursor_text()
        .focus_ring(c.focus_outline)
        .when(ed.disabled) { it.opacity(0.55) }
        .child(
            kui_ui::text_el(ui, display)
                .text_size(14.0)
                .text_color(tcol)
                .when(!is_multi) { it.whitespace_nowrap() }
        )
        .when(focused && !ed.disabled) {
            it.child(
                kui_ui::div(ui)
                    .w(1.5)
                    .h(16.0)
                    .ml(1.0)
                    .bg(c.accent)
            )
        };
    return el, ev;
}

fn edit_input(ed: Editor&, ui: kui_ui::Ui&, demo_mask: bool = false, command_submit: bool = false) -> EditEvent {
    if ed.read_only || ed.disabled || !ui.is_focused(ed.id) { return EditEvent.None; }
    var entry = Editor { id: ed.id, mode: ed.mode, value: ed.value, cursor: ed.cursor, select_all: ed.select_all, .. };
    let ev = entry.handle_input(ui, demo_mask, command_submit);
    ed.value = entry.value;
    ed.cursor = entry.cursor;
    ed.select_all = entry.select_all;
    ev
}


fn input_line(ui: kui_ui::Ui&, ed: const Editor&, placeholder: const u8[:], size: f32, height: f32, ink: kgpui::Hsla, muted: kgpui::Hsla, selection: kgpui::Hsla) -> kui_ui::El {
    let empty = ed.value.len == 0;
    let focused = ui.is_focused(ed.id);
    var masked_buf: u8[>..] = [];
    var caret_prefix: u8[>..] = [];
    let cur = min(ed.cursor, ed.value.len);
    if !empty && ed.masked {
        var off: i64 = 0;
        while off < ed.value.len {
            let _, nxt = kui_ui::utf8_next(ed.value, off);
            masked_buf.append("•");
            if off < cur { caret_prefix.append("•"); }
            off = nxt;
        }
    }
    let text: const u8[:] = if empty { placeholder } else if ed.masked { masked_buf } else { ed.value };
    var line = kui_ui::div(ui).id_u64(ed.id).tab_index(if ed.disabled { -1 } else { 0 }).aria_label(placeholder)
        .role(if ed.mode == InputMode.Search { kgpui::Role.SearchInput } else { kgpui::Role.TextInput })
        .relative().h(height).flex_1().min_w_0().overflow_hidden().cursor_text().flex_row().items_center();
    let x = if ed.masked {
        kui_ui::measure_text_width(caret_prefix, size)
    } else {
        kui_ui::measure_text_width(ed.value[0..cur], size)
    };
    let available = ui.bounds_of(ed.id).size.width;
    let shift = if available > 0.0 { min(0.0, available - x - 2.0) } else { 0.0 };
    if focused && ed.select_all {
        line = line.child(kui_ui::div(ui).absolute().inset_0().bg(selection));
    }
    line = line.child(kui_ui::text_el(ui, text).relative().left(shift).flex_none().whitespace_nowrap()
        .text_size(size).text_color(if empty { muted } else { ink }));
    if focused && !ed.select_all && !ed.disabled {
        line = line.child(kui_ui::div(ui).absolute().top((height - size - 3.0) * 0.5).left(x + shift).w(1.2).h(size + 3.0).bg(ink));
    }
    line
}

// Frameless auto-growing multiline inline editor matching Rust Editor::new(..., InputMode::InlineMulti).
fn input_multi(
    ui: kui_ui::Ui&,
    ed: const Editor&,
    placeholder: const u8[:],
    size: f32,
    line_h: f32,
    min_h: f32,
    max_h: f32,
    ink: kgpui::Hsla,
    muted: kgpui::Hsla,
    selection: kgpui::Hsla,
) -> kui_ui::El {
    let empty = ed.value.len == 0;
    let focused = ui.is_focused(ed.id);
    let role = if ed.mode == InputMode.Multi || ed.mode == InputMode.InlineMulti {
        kgpui::Role.MultilineTextInput
    } else if ed.mode == InputMode.Search {
        kgpui::Role.SearchInput
    } else {
        kgpui::Role.TextInput
    };
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .tab_index(if ed.disabled { -1 } else { 0 })
        .aria_label(if placeholder.len > 0 { placeholder } else { "Text input" })
        .role(role)
        .relative()
        .w_full()
        .min_w_0()
        .min_h(min_h)
        .max_h(max_h)
        .overflow_y_scroll()
        .cursor_text()
        .flex_col();

    if empty {
        var row = kui_ui::div(ui).relative().w_full().min_h(line_h).flex_row().items_center();
        if focused && !ed.disabled {
            row = row.child(
                kui_ui::div(ui)
                    .absolute()
                    .top((line_h - size - 3.0) * 0.5)
                    .left(0.0)
                    .w(1.2)
                    .h(size + 3.0)
                    .bg(ink)
            );
        }
        row = row.child(
            kui_ui::text_el(ui, placeholder)
                .text_size(size)
                .line_height(line_h)
                .text_color(muted)
        );
        return box.child(row);
    }

    if focused && ed.select_all {
        box = box.child(kui_ui::div(ui).absolute().inset_0().rounded(3.0).bg(selection));
    }

    let cur = min(ed.value.len, max(0, ed.cursor));
    var start: i64 = 0;
    var i: i64 = 0;
    while i <= ed.value.len {
        let at_end = i == ed.value.len;
        let is_nl = !at_end && ed.value[i] == 10;
        if at_end || is_nl {
            let line_slice = ed.value[start..i];
            let has_caret = focused && !ed.disabled && !ed.select_all && cur >= start && cur <= i;
            var row = kui_ui::div(ui).relative().w_full().min_h(line_h).flex_col();
            if line_slice.len > 0 {
                row = row.child(
                    kui_ui::text_el(ui, line_slice)
                        .w_full()
                        .text_size(size)
                        .line_height(line_h)
                        .text_color(ink)
                );
            } else {
                row = row.child(kui_ui::div(ui).h(line_h));
            }
            if has_caret {
                let prefix = ed.value[start..cur];
                let cx = kui_ui::measure_text_width(prefix, size);
                let avail = ui.bounds_of(ed.id).size.width;
                var caret_x = cx;
                var caret_y = (line_h - size - 3.0) * 0.5;
                if avail > 24.0 && cx > avail {
                    let wrapped_row = (cx / avail) as i64;
                    caret_x = cx - wrapped_row * avail;
                    caret_y = wrapped_row * line_h + (line_h - size - 3.0) * 0.5;
                }
                row = row.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(caret_y)
                        .left(caret_x)
                        .w(1.2)
                        .h(size + 3.0)
                        .bg(ink)
                );
            }
            box = box.child(row);
            start = i + 1;
        }
        i += 1;
    }
    box
}

// Count Unicode scalar values (matches Rust `str::chars().count()`).
fn utf8_char_count(s: const u8[:]) -> i64 {
    var count: i64 = 0;
    var off: i64 = 0;
    while off < s.len {
        let _, nxt = kui_ui::utf8_next(s, off);
        count += 1;
        if nxt <= off { off += 1; } else { off = nxt; }
    }
    count
}

// High-capacity multiline editor (4,096 UTF-8 bytes) for long context & instruction textareas
// (e.g. 500 / 1,500 / 2,000-char settings fields) without inflating single-line `Editor`.
struct LongEditor {
    id: u64,
    mode: InputMode = InputMode.Multi,
    placeholder: const u8[:] = "",
    value: u8[..4096] = [],
    cursor: i64 = 0,
    select_all: bool = false,
    disabled: bool = false,
    read_only: bool = false,
    invalid: bool = false,
}

fn long_editor_new(id: const u8[:], mode: InputMode = InputMode.Multi, placeholder: const u8[:] = "") -> LongEditor {
    LongEditor {
        id: kui_ui::eid_hash(id),
        mode: mode,
        placeholder: placeholder,
        ..
    }
}

fn long_set_text(ed: LongEditor&, s: const u8[:]) {
    ed.value.resize(0);
    var n = min(s.len, 4096);
    while n > 0 && n < s.len && (s[n] & 0xc0) == 0x80 { n -= 1; }
    if n > 0 { ed.value.append(s[0..n]); }
    ed.cursor = ed.value.len;
    ed.select_all = false;
}

fn long_text_value(ed: const LongEditor&) -> const u8[:] {
    ed.value
}

fn long_editor_replace(ed: LongEditor&, start: i64, end: i64, text: const u8[:]) {
    var buf: u8[..4096] = [];
    buf.append(ed.value[0..start]);
    var n = min(4096 - start - (ed.value.len - end), text.len);
    while n > 0 && n < text.len && (text[n] & 0xc0) == 0x80 { n -= 1; }
    buf.append(text[0..n]);
    buf.append(ed.value[end..ed.value.len]);
    ed.value = buf;
    ed.cursor = start + n;
    ed.select_all = false;
}

fn long_insert_text(ed: LongEditor&, text: const u8[:]) {
    if ed.select_all { long_editor_replace(ed, 0, ed.value.len, text); }
    else { long_editor_replace(ed, ed.cursor, ed.cursor, text); }
}

fn long_edit_input(ed: LongEditor&, ui: kui_ui::Ui&, command_submit: bool = false) -> EditEvent {
    if ed.disabled || ed.read_only || !ui.is_focused(ed.id) { return EditEvent.None; }
    var ev_out = EditEvent.None;
    ed.cursor = min(ed.value.len, max(0, ed.cursor));
    while ed.cursor > 0 && ed.cursor < ed.value.len && (ed.value[ed.cursor] & 0xc0) == 0x80 { ed.cursor -= 1; }

    for i in 0..ui.events.len {
        let ev = ui.events[i];
        if ev.kind == kui_ui::UiEventKind.TextInput {
            if ev.codepoint >= 32 {
                var cp: u8[..256] = [];
                append_utf8(cp, ev.codepoint);
                long_insert_text(ed, cp);
                ev_out = EditEvent.Changed;
            } else {
                let raw = ui.event_key_name(ev);
                var off: i64 = 0;
                while off < raw.len {
                    let cp_v, nxt = kui_ui::utf8_next(raw, off);
                    off = nxt;
                    if cp_v >= 32 {
                        var cp: u8[..256] = [];
                        append_utf8(cp, cp_v);
                        long_insert_text(ed, cp);
                        ev_out = EditEvent.Changed;
                    }
                }
            }
        } else if ev.kind == kui_ui::UiEventKind.KeyDown {
            let k = ui.event_key_name(ev);
            if k == "Backspace" || k == "Delete" {
                if ed.select_all {
                    long_editor_replace(ed, 0, ed.value.len, "");
                    ev_out = EditEvent.Changed;
                } else if k == "Backspace" && ed.cursor > 0 {
                    long_editor_replace(ed, previous_char(ed.value, ed.cursor), ed.cursor, "");
                    ev_out = EditEvent.Changed;
                } else if k == "Delete" && ed.cursor < ed.value.len {
                    long_editor_replace(ed, ed.cursor, following_char(ed.value, ed.cursor), "");
                    ev_out = EditEvent.Changed;
                }
            } else if k == "Return" {
                if command_submit && (ev.ctrl || ev.meta) { ev_out = EditEvent.Submitted; }
                else if ed.mode == InputMode.Multi || (ed.mode == InputMode.InlineMulti && ev.shift) {
                    if ed.value.len < 4096 { long_insert_text(ed, "\n"); ev_out = EditEvent.Changed; }
                } else {
                    ev_out = EditEvent.Submitted;
                }
            } else if k == "Escape" {
                ev_out = EditEvent.Cancelled;
            } else if k == "Left" {
                ed.cursor = if ed.select_all { 0 } else { previous_char(ed.value, ed.cursor) };
                ed.select_all = false;
            } else if k == "Right" {
                ed.cursor = if ed.select_all { ed.value.len } else { following_char(ed.value, ed.cursor) };
                ed.select_all = false;
            } else if k == "Home" {
                ed.cursor = 0; ed.select_all = false;
            } else if k == "End" {
                ed.cursor = ed.value.len; ed.select_all = false;
            } else if (ev.ctrl || ev.meta) && (k == "a" || k == "A") {
                ed.select_all = true;
            } else if (ev.ctrl || ev.meta) && (k == "c" || k == "C") {
                clipboard_write(ui, ed.value);
            } else if (ev.ctrl || ev.meta) && (k == "x" || k == "X") {
                if ed.value.len > 0 {
                    clipboard_write(ui, ed.value);
                    long_editor_replace(ed, 0, ed.value.len, "");
                    ev_out = EditEvent.Changed;
                }
            } else if (ev.ctrl || ev.meta) && (k == "v" || k == "V") {
                let clip = clipboard_read(ui);
                if clip.len > 0 {
                    long_insert_text(ed, clip);
                    ev_out = EditEvent.Changed;
                }
            }
        }
    }
    ev_out
}

fn long_input_multi(
    ui: kui_ui::Ui&,
    ed: const LongEditor&,
    placeholder: const u8[:],
    size: f32,
    line_h: f32,
    min_h: f32,
    max_h: f32,
    ink: kgpui::Hsla,
    muted: kgpui::Hsla,
    selection: kgpui::Hsla,
) -> kui_ui::El {
    let empty = ed.value.len == 0;
    let focused = ui.is_focused(ed.id);
    var box = kui_ui::div(ui)
        .id_u64(ed.id)
        .tab_index(if ed.disabled { -1 } else { 0 })
        .aria_label(if placeholder.len > 0 { placeholder } else { "Text input" })
        .role(kgpui::Role.MultilineTextInput)
        .relative()
        .w_full()
        .min_w_0()
        .min_h(min_h)
        .max_h(max_h)
        .overflow_y_scroll()
        .cursor_text()
        .flex_col();

    if empty {
        var row = kui_ui::div(ui).relative().w_full().min_h(line_h).flex_row().items_center();
        if focused && !ed.disabled {
            row = row.child(
                kui_ui::div(ui)
                    .absolute()
                    .top((line_h - size - 3.0) * 0.5)
                    .left(0.0)
                    .w(1.2)
                    .h(size + 3.0)
                    .bg(ink)
            );
        }
        row = row.child(
            kui_ui::text_el(ui, placeholder)
                .text_size(size)
                .line_height(line_h)
                .text_color(muted)
        );
        return box.child(row);
    }

    if focused && ed.select_all {
        box = box.child(kui_ui::div(ui).absolute().inset_0().rounded(3.0).bg(selection));
    }

    let cur = min(ed.value.len, max(0, ed.cursor));
    var start: i64 = 0;
    var i: i64 = 0;
    while i <= ed.value.len {
        let at_end = i == ed.value.len;
        let is_nl = !at_end && ed.value[i] == 10;
        if at_end || is_nl {
            let line_slice = ed.value[start..i];
            let has_caret = focused && !ed.disabled && !ed.select_all && cur >= start && cur <= i;
            var row = kui_ui::div(ui).relative().w_full().min_h(line_h).flex_col();
            if line_slice.len > 0 {
                row = row.child(
                    kui_ui::text_el(ui, line_slice)
                        .w_full()
                        .text_size(size)
                        .line_height(line_h)
                        .text_color(ink)
                );
            } else {
                row = row.child(kui_ui::div(ui).h(line_h));
            }
            if has_caret {
                let prefix = ed.value[start..cur];
                let cx = kui_ui::measure_text_width(prefix, size);
                let avail = ui.bounds_of(ed.id).size.width;
                var caret_x = cx;
                var caret_y = (line_h - size - 3.0) * 0.5;
                if avail > 24.0 && cx > avail {
                    let wrapped_row = (cx / avail) as i64;
                    caret_x = cx - wrapped_row * avail;
                    caret_y = wrapped_row * line_h + (line_h - size - 3.0) * 0.5;
                }
                row = row.child(
                    kui_ui::div(ui)
                        .absolute()
                        .top(caret_y)
                        .left(caret_x)
                        .w(1.2)
                        .h(size + 3.0)
                        .bg(ink)
                );
            }
            box = box.child(row);
            start = i + 1;
        }
        i += 1;
    }
    box
}
