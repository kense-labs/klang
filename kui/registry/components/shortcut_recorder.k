// ShortcutRecorder — Record a shortcut, preview held keys, resolve conflicting bindings, and search live shortcut reference.
// Source-to-source pure-K translation of KUI registry/src/components/shortcut_recorder.rs and apps/story/src/family_story/forms/shortcuts.rs.

namespace kui_shortcut_recorder;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.draw;
import engine.path;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;
import primitives.editor;
import primitives.glyph;

enum ShortcutPlatform {
    Mac,
    Windows,
}

struct ShortcutChanged {
    has_value: bool = false,
    chord: u8[..48] = [],
}

struct KeycapList {
    items: u8[..16][..8] = [],
}

struct ShortcutRecorder {
    id_str: const u8[:],
    label_en: const u8[:] = "",
    label_zh: const u8[:] = "",
    has_value: bool = false,
    value: u8[..48] = [],
    has_initial: bool = false,
    initial: u8[..48] = [],
    has_candidate: bool = false,
    candidate: u8[..48] = [],
    recording: bool = false,
    message_buf: u8[..96] = [],
    platform: ShortcutPlatform = ShortcutPlatform.Mac,
    listen_started_at: f64 = 0.0,
    caps_started_at: f64 = -10.0,
}

struct ShortcutDemo {
    fields: ShortcutRecorder[3],
    platform: ShortcutPlatform = ShortcutPlatform.Mac,
    values: u8[..48][9],
    search: kui::Editor = kui::Editor { id: 0, .. },
    opened: bool = false,
    held_ctrl: bool = false,
    held_alt: bool = false,
    held_shift: bool = false,
    held_meta: bool = false,
}

fn lower_ascii(c: u8) -> u8 {
    if c >= 'A' && c <= 'Z' { return c + 32; }
    c
}

fn upper_ascii(c: u8) -> u8 {
    if c >= 'a' && c <= 'z' { return c - 32; }
    c
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        if lower_ascii(a[i]) != lower_ascii(b[i]) { return false; }
    }
    true
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        var ok = true;
        for j in 0..needle.len {
            if lower_ascii(hay[i + j]) != lower_ascii(needle[j]) { ok = false; break; }
        }
        if ok { return true; }
    }
    false
}

fn push_cap(list: KeycapList&, s: const u8[:]) {
    if list.items.len >= 8 { return; }
    var b: u8[..16] = [];
    let n = min(s.len, 16);
    if n > 0 { b.append(s[0..n]); }
    list.items.push(b);
}

fn platform_tokens(plat: ShortcutPlatform, chord: const u8[:]) -> KeycapList {
    var ctrl = false;
    var alt = false;
    var shift = false;
    var cmd = false;
    var key_buf: u8[..16] = [];
    var has_key = false;

    var start: i64 = 0;
    var i: i64 = 0;
    while i <= chord.len {
        if i == chord.len || chord[i] == '+' {
            if i > start {
                let tok = chord[start..i];
                if eq_ci(tok, "ctrl") || eq_ci(tok, "control") || tok == "⌃" {
                    ctrl = true;
                } else if eq_ci(tok, "alt") || eq_ci(tok, "option") || tok == "⌥" {
                    alt = true;
                } else if eq_ci(tok, "shift") || tok == "⇧" {
                    shift = true;
                } else if eq_ci(tok, "cmd") || eq_ci(tok, "command") || eq_ci(tok, "mod") || tok == "⌘" {
                    if plat == ShortcutPlatform.Mac { cmd = true; } else { ctrl = true; }
                } else if eq_ci(tok, "meta") || eq_ci(tok, "win") || eq_ci(tok, "super") {
                    cmd = true;
                } else {
                    has_key = true;
                    key_buf.resize(0);
                    let mac = plat == ShortcutPlatform.Mac;
                    if eq_ci(tok, "enter") || eq_ci(tok, "return") {
                        key_buf.append(if mac { "↩" } else { "Enter" });
                    } else if eq_ci(tok, "tab") {
                        key_buf.append(if mac { "⇥" } else { "Tab" });
                    } else if eq_ci(tok, "backspace") {
                        key_buf.append(if mac { "⌫" } else { "Backspace" });
                    } else if eq_ci(tok, "delete") {
                        key_buf.append(if mac { "⌦" } else { "Del" });
                    } else if eq_ci(tok, "space") {
                        key_buf.append("Space");
                    } else if eq_ci(tok, "escape") {
                        key_buf.append("Esc");
                    } else if eq_ci(tok, "up") {
                        key_buf.append("↑");
                    } else if eq_ci(tok, "down") {
                        key_buf.append("↓");
                    } else if eq_ci(tok, "left") {
                        key_buf.append("←");
                    } else if eq_ci(tok, "right") {
                        key_buf.append("→");
                    } else if eq_ci(tok, "period") {
                        key_buf.append(".");
                    } else if eq_ci(tok, "comma") {
                        key_buf.append(",");
                    } else {
                        for k in 0..min(tok.len, 16) {
                            key_buf.push(upper_ascii(tok[k]));
                        }
                    }
                }
            }
            start = i + 1;
        }
        i += 1;
    }

    var out = KeycapList {};
    let mac = plat == ShortcutPlatform.Mac;
    if ctrl { push_cap(out, if mac { "⌃" } else { "Ctrl" }); }
    if alt { push_cap(out, if mac { "⌥" } else { "Alt" }); }
    if shift { push_cap(out, if mac { "⇧" } else { "Shift" }); }
    if cmd { push_cap(out, if mac { "⌘" } else { "Win" }); }
    if has_key { push_cap(out, key_buf); }
    out
}

fn platform_matches(plat: ShortcutPlatform, a: const u8[:], b: const u8[:]) -> bool {
    if a.len == 0 || b.len == 0 { return false; }
    let ta = platform_tokens(plat, a);
    let tb = platform_tokens(plat, b);
    if ta.items.len != tb.items.len { return false; }
    for i in 0..ta.items.len {
        if ta.items[i] != tb.items[i] { return false; }
    }
    true
}

fn platform_spoken(plat: ShortcutPlatform, chord: const u8[:]) -> u8[..96] {
    let toks = platform_tokens(plat, chord);
    var out: u8[..96] = [];
    for i in 0..toks.items.len {
        if i > 0 && out.len < 96 { out.push(' '); }
        let k = toks.items[i];
        let word = if k == "⌘" { "Command" }
            else if k == "⌃" || k == "Ctrl" { "Control" }
            else if k == "⌥" { "Option" }
            else if k == "⇧" { "Shift" }
            else if k == "⇥" { "Tab" }
            else if k == "↩" { "Return" }
            else if k == "⌫" { "Backspace" }
            else if k == "⌦" { "Delete" }
            else if k == "." { "Period" }
            else if k == "," { "Comma" }
            else { k };
        let room = min(96 - out.len, word.len);
        if room > 0 { out.append(word[0..room]); }
    }
    out
}

fn chord_from_event(plat: ShortcutPlatform, ev: kui_ui::UiEvent, key_name: const u8[:]) -> u8[..48] {
    var out: u8[..48] = [];
    if ev.ctrl {
        out.append(if plat == ShortcutPlatform.Windows { "Mod" } else { "Ctrl" });
    }
    if ev.meta {
        if out.len > 0 { out.push('+'); }
        out.append(if plat == ShortcutPlatform.Mac { "Cmd" } else { "Win" });
    }
    if ev.alt {
        if out.len > 0 { out.push('+'); }
        out.append("Alt");
    }
    if ev.shift {
        if out.len > 0 { out.push('+'); }
        out.append("Shift");
    }
    if key_name.len > 0 {
        if out.len > 0 { out.push('+'); }
        for i in 0..min(key_name.len, 48 - out.len) {
            out.push(upper_ascii(key_name[i]));
        }
    }
    out
}

fn is_modifier_key(k: const u8[:]) -> bool {
    eq_ci(k, "control") || eq_ci(k, "shift") || eq_ci(k, "alt") || eq_ci(k, "option")
        || eq_ci(k, "meta") || eq_ci(k, "cmd") || eq_ci(k, "super")
        || eq_ci(k, "capslock") || eq_ci(k, "fn") || eq_ci(k, "dead")
}

fn is_function_key(k: const u8[:]) -> bool {
    if k.len < 2 || k.len > 3 { return false; }
    if k[0] != 'f' && k[0] != 'F' { return false; }
    var n: i64 = 0;
    for i in 1..k.len {
        if k[i] < '0' || k[i] > '9' { return false; }
        n = n * 10 + (k[i] - '0');
    }
    n >= 1 && n <= 24
}

fn is_reserved_chord(plat: ShortcutPlatform, key: const u8[:]) -> bool {
    let list: const u8[:][12] = [
        "Mod+W", "Mod+T", "Mod+N", "Mod+Q", "Mod+L", "Mod+R",
        "Mod+C", "Mod+V", "Mod+X", "Mod+Z", "Mod+A", "Mod+Shift+T",
    ];
    for r in list {
        if platform_matches(plat, r, key) { return true; }
    }
    false
}

fn add_poly(pb: kui_ui::PathBuilder&, pts: const f32[:], scale: f32) {
    if pts.len < 4 { return; }
    pb.move_to(kui_ui::point(pts[0] * scale, pts[1] * scale));
    var i: i64 = 2;
    while i + 1 < pts.len {
        pb.line_to(kui_ui::point(pts[i] * scale, pts[i + 1] * scale));
        i += 2;
    }
}

// Vector-drawn macOS/system key symbols matching upstream shortcut_recorder.rs `key_symbol`
fn key_symbol_el(ui: kui_ui::Ui&, key: const u8[:], ink: kgpui::Hsla) -> kui_ui::El {
    let is_sym = key == "⌘" || key == "⌥" || key == "⇧" || key == "⌃"
        || key == "↩" || key == "⇥" || key == "⌫" || key == "⌦"
        || key == "↑" || key == "↓" || key == "←" || key == "→";
    if !is_sym {
        return kui_ui::text_el(ui, key)
            .text_size(12.0)
            .font_medium()
            .text_color(ink)
            .whitespace_nowrap();
    }
    let side: f32 = 11.0;
    let sc: f32 = side / 13.0;
    var dl = kui_ui::DrawList { .. };
    var pb = kui_ui::PathBuilder { .. };
    if key == "⌘" {
        let sq: f32[10] = [4.0, 4.0, 9.0, 4.0, 9.0, 9.0, 4.0, 9.0, 4.0, 4.0];
        add_poly(pb, sq, sc);
        let cx: f32[4] = [4.0, 9.0, 9.0, 4.0];
        let cy: f32[4] = [4.0, 4.0, 9.0, 9.0];
        let sx: f32[4] = [-1.0, 1.0, 1.0, -1.0];
        let sy: f32[4] = [-1.0, -1.0, 1.0, 1.0];
        for j in 0..4 {
            let x = cx[j];
            let y = cy[j];
            let dx = sx[j];
            let dy = sy[j];
            pb.move_to(kui_ui::point(x * sc, y * sc));
            pb.line_to(kui_ui::point((x + 1.5 * dx) * sc, y * sc));
            pb.quad_to(kui_ui::point((x + 3.0 * dx) * sc, y * sc), kui_ui::point((x + 3.0 * dx) * sc, (y + 1.5 * dy) * sc));
            pb.quad_to(kui_ui::point((x + 3.0 * dx) * sc, (y + 3.0 * dy) * sc), kui_ui::point((x + 1.5 * dx) * sc, (y + 3.0 * dy) * sc));
            pb.quad_to(kui_ui::point(x * sc, (y + 3.0 * dy) * sc), kui_ui::point(x * sc, (y + 1.5 * dy) * sc));
            pb.line_to(kui_ui::point(x * sc, y * sc));
        }
    } else if key == "⌥" {
        let p1: f32[8] = [0.5, 3.0, 4.0, 3.0, 9.0, 10.0, 12.5, 10.0];
        let p2: f32[4] = [8.0, 3.0, 12.5, 3.0];
        add_poly(pb, p1, sc);
        add_poly(pb, p2, sc);
    } else if key == "⇧" {
        let p1: f32[16] = [1.0, 6.0, 6.5, 1.0, 12.0, 6.0, 9.0, 6.0, 9.0, 11.5, 4.0, 11.5, 4.0, 6.0, 1.0, 6.0];
        add_poly(pb, p1, sc);
    } else if key == "⌃" {
        let p1: f32[6] = [1.0, 9.0, 6.5, 4.0, 12.0, 9.0];
        add_poly(pb, p1, sc);
    } else if key == "↩" {
        let p1: f32[6] = [12.0, 2.0, 12.0, 8.0, 1.0, 8.0];
        let p2: f32[6] = [4.5, 4.5, 1.0, 8.0, 4.5, 11.5];
        add_poly(pb, p1, sc);
        add_poly(pb, p2, sc);
    } else if key == "⇥" || key == "→" {
        let p1: f32[4] = [0.5, 6.5, 10.0, 6.5];
        let p2: f32[6] = [6.0, 2.5, 10.0, 6.5, 6.0, 10.5];
        add_poly(pb, p1, sc);
        add_poly(pb, p2, sc);
        if key == "⇥" {
            let p3: f32[4] = [12.0, 2.0, 12.0, 11.0];
            add_poly(pb, p3, sc);
        }
    } else if key == "←" {
        let p1: f32[4] = [12.0, 6.5, 1.0, 6.5];
        let p2: f32[6] = [5.0, 2.5, 1.0, 6.5, 5.0, 10.5];
        add_poly(pb, p1, sc);
        add_poly(pb, p2, sc);
    } else if key == "↑" {
        let p1: f32[4] = [6.5, 12.0, 6.5, 1.0];
        let p2: f32[6] = [2.5, 5.0, 6.5, 1.0, 10.5, 5.0];
        add_poly(pb, p1, sc);
        add_poly(pb, p2, sc);
    } else if key == "↓" {
        let p1: f32[4] = [6.5, 1.0, 6.5, 12.0];
        let p2: f32[6] = [2.5, 8.0, 6.5, 12.0, 10.5, 8.0];
        add_poly(pb, p1, sc);
        add_poly(pb, p2, sc);
    } else {
        let del = key == "⌦";
        let f0 = if del { 12.5 } else { 0.5 };
        let f1 = if del { 8.5 } else { 4.5 };
        let f2 = if del { 1.0 } else { 12.0 };
        let p1: f32[12] = [f0, 6.5, f1, 2.0, f2, 2.0, f2, 11.0, f1, 11.0, f0, 6.5];
        let x1 = if del { 7.0 } else { 6.0 };
        let x2 = if del { 4.0 } else { 9.0 };
        let p2: f32[4] = [x1, 5.0, x2, 8.0];
        let p3: f32[4] = [x2, 5.0, x1, 8.0];
        add_poly(pb, p1, sc);
        add_poly(pb, p2, sc);
        add_poly(pb, p3, sc);
    }
    pb.stroke_into(dl, 1.15, ink, true);
    kui_ui::canvas_el(ui, side, side, dl.vertices)
}

fn cap_el(ui: kui_ui::Ui&, key: const u8[:], small: bool, pressed: bool, warn: bool, p: kui::Paint) -> kui_ui::El {
    let side: f32 = if small { 22.0 } else { 26.0 };
    let warning = kui::theme_global().tokens.colors.warning;
    let bdr = if warn {
        p.faint.blend(warning.opacity(0.55))
    } else if pressed {
        p.secondary
    } else {
        p.faint.opacity(0.65)
    };
    let bg_c = if warn {
        p.panel.blend(warning.opacity(0.12))
    } else if pressed {
        p.hover
    } else {
        p.panel.blend(p.ink.opacity(0.025))
    };
    kui_ui::div(ui)
        .flex_none()
        .min_w(side)
        .h(side)
        .px_pad(if small { 6.0 } else { 8.0 })
        .rounded(6.0)
        .border_1()
        .border_color(bdr)
        .bg(bg_c)
        .flex_row()
        .items_center()
        .justify_center()
        .child(key_symbol_el(ui, key, p.ink))
}

fn keycaps_row(ui: kui_ui::Ui&, plat: ShortcutPlatform, chord: const u8[:], small: bool, pressed: bool, warn: bool, p: kui::Paint) -> kui_ui::El {
    let toks = platform_tokens(plat, chord);
    var row = kui_ui::div(ui).flex_none().flex_row().items_center().gap(4.0);
    for i in 0..toks.items.len {
        row = row.child(cap_el(ui, toks.items[i], small, pressed, warn, p));
    }
    row
}

fn set_buf(dst: u8[..48]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 48);
    if n > 0 { dst.append(s[0..n]); }
}

fn set_msg(dst: u8[..96]&, s: const u8[:]) {
    dst.resize(0);
    let n = min(s.len, 96);
    if n > 0 { dst.append(s[0..n]); }
}

fn shortcut_name_en(i: i64) -> const u8[:] {
    match i {
        0 => "Open command menu",
        1 => "Create issue",
        2 => "Toggle sidebar",
        3 => "Go to inbox",
        4 => "Go to projects",
        5 => "Search everything",
        6 => "Bold",
        7 => "Insert link",
        _ => "Save draft",
    }
}

fn shortcut_name_zh(i: i64) -> const u8[:] {
    match i {
        0 => "打开命令菜单",
        1 => "创建问题",
        2 => "切换侧栏",
        3 => "前往收件箱",
        4 => "前往项目",
        5 => "全局搜索",
        6 => "粗体",
        7 => "插入链接",
        _ => "保存草稿",
    }
}

fn shortcut_default(i: i64) -> const u8[:] {
    match i {
        0 => "Mod+K",
        1 => "Alt+N",
        2 => "Mod+.",
        3 => "Alt+1",
        4 => "Alt+2",
        5 => "Shift+Mod+F",
        6 => "Mod+B",
        7 => "Shift+Mod+L",
        _ => "Mod+S",
    }
}

fn recorder_cancel(rec: ShortcutRecorder&) {
    rec.recording = false;
    rec.has_candidate = false;
    rec.candidate.resize(0);
    rec.message_buf.resize(0);
}

fn recorder_commit(rec: ShortcutRecorder&, has_v: bool, chord: const u8[:], now: f64) -> bool {
    let changed = (rec.has_value != has_v) || (has_v && rec.value != chord);
    rec.has_value = has_v;
    if has_v { set_buf(rec.value, chord); } else { rec.value.resize(0); }
    rec.recorder_cancel();
    rec.caps_started_at = now;
    changed
}

fn recorder_propose(
    rec: ShortcutRecorder&,
    chord: const u8[:],
    self_idx: i64,
    all_values: const u8[..48][9]&,
    ui: const kui_ui::Ui&,
    now: f64,
) -> bool {
    if rec.has_value && platform_matches(rec.platform, rec.value, chord) {
        rec.recorder_cancel();
        return false;
    }
    var conflict_idx: i64 = -1;
    for j in 0..9 {
        if j != self_idx && all_values[j].len > 0 && platform_matches(rec.platform, all_values[j], chord) {
            conflict_idx = j;
            break;
        }
    }
    let reserved = is_reserved_chord(rec.platform, chord);
    if conflict_idx >= 0 || reserved {
        if conflict_idx >= 0 {
            let cname = kui::tr(ui, shortcut_name_en(conflict_idx), shortcut_name_zh(conflict_idx));
            set_msg(rec.message_buf, str(kui::tr(ui, "Already used by", "已被占用 ·"), " ", cname));
        } else {
            set_msg(rec.message_buf, kui::tr(ui, "Reserved by the system", "系统保留的快捷键"));
        }
        rec.recording = false;
        rec.has_candidate = true;
        set_buf(rec.candidate, chord);
        return false;
    }
    rec.recorder_commit(true, chord, now)
}

fn render_recorder(
    rec: ShortcutRecorder&,
    self_idx: i64,
    all_values: const u8[..48][9]&,
    ui: kui_ui::Ui&,
) -> kui_ui::El, bool {
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let rm = kui::disabled_motion();
    let now = kui_ui::now_secs();
    let warning = kui::theme_global().tokens.colors.warning;
    let base = kui_ui::eid_hash(rec.id_str);
    let rec_id = kui_ui::eid_child(base, "record");
    let reset_id = kui_ui::eid_child(base, "reset");
    let clear_id = kui_ui::eid_child(base, "clear");
    let replace_id = kui_ui::eid_child(base, "replace");
    let cancel_id = kui_ui::eid_child(base, "cancel");
    var committed = false;

    // Click to toggle recording
    if ui.was_clicked(rec_id) {
        if rec.recording {
            rec.recorder_cancel();
        } else {
            rec.recorder_cancel();
            rec.recording = true;
            rec.listen_started_at = now;
            ui.set_focus(rec_id, true);
        }
    }
    if ui.was_clicked(reset_id) {
        if rec.has_initial {
            if rec.recorder_propose(rec.initial, self_idx, all_values, ui, now) {
                committed = true;
            }
        } else {
            if rec.recorder_commit(false, "", now) { committed = true; }
        }
    }
    if ui.was_clicked(clear_id) {
        if rec.recorder_commit(false, "", now) { committed = true; }
    }
    if ui.was_clicked(replace_id) && rec.has_candidate {
        var cand: u8[..48] = [];
        cand.append(rec.candidate);
        if rec.recorder_commit(true, cand, now) { committed = true; }
    }
    if ui.was_clicked(cancel_id) {
        rec.recorder_cancel();
    }

    // Real keystroke capture while recording
    if rec.recording {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                let any_mod = ev.ctrl || ev.alt || ev.meta;
                if eq_ci(k, "Escape") && !any_mod && !ev.shift {
                    rec.recorder_cancel();
                    break;
                } else if (eq_ci(k, "Backspace") || eq_ci(k, "Delete")) && !any_mod && !ev.shift {
                    if rec.recorder_commit(false, "", now) { committed = true; }
                    break;
                } else if is_modifier_key(k) {
                    // keep listening
                } else if !any_mod && !is_function_key(k) {
                    set_msg(rec.message_buf, kui::tr(ui, "Include Command, Control, or Alt", "请同时按住修饰键"));
                } else {
                    let chord = chord_from_event(rec.platform, ev, k);
                    if rec.recorder_propose(chord, self_idx, all_values, ui, now) {
                        committed = true;
                    }
                    break;
                }
            }
        }
    }

    let pending = rec.has_candidate;
    let sel_empty = if pending { rec.candidate.len == 0 } else if rec.has_value { rec.value.len == 0 } else { true };
    let name = kui::tr(ui, rec.label_en, rec.label_zh);

    var keys = kui_ui::div(ui).flex_row().items_center().gap(4.0);
    if rec.recording {
        let alpha: f32 = if rm {
            1.0
        } else {
            ui.request_animation_frame();
            let age = (now - rec.listen_started_at) as f32;
            0.675 + 0.325 * cos(age * TAU / 1.4)
        };
        keys = keys.child(
            kui_ui::div(ui)
                .size(7.0)
                .ml(3.0)
                .mr(2.0)
                .rounded_full()
                .bg(p.ink.opacity(alpha))
        );
    }

    if rec.recording {
        keys = keys.child(
            kui_ui::text_el(ui, kui::tr(ui, "Press keys", "按下快捷键"))
                .text_size(12.5)
                .text_color(p.faint)
                .whitespace_nowrap()
        );
    } else if sel_empty {
        keys = keys.child(
            kui_ui::text_el(ui, kui::tr(ui, "Record shortcut", "录制快捷键"))
                .text_size(12.5)
                .text_color(p.faint)
                .whitespace_nowrap()
        );
    } else {
        let caps_age = (now - rec.caps_started_at) as f32;
        let pressed_cap = !pending && caps_age >= 0.0 && caps_age < 0.35;
        if pressed_cap && !rm { ui.request_animation_frame(); }
        if pending {
            keys = keys.child(keycaps_row(ui, rec.platform, rec.candidate, false, false, true, p));
        } else {
            keys = keys.child(keycaps_row(ui, rec.platform, rec.value, false, pressed_cap, false, p));
        }
    }

    let rec_aria = if rec.recording {
        str(name, " · ", kui::tr(ui, "Recording", "正在录制"))
    } else if sel_empty {
        str(name, " · ", kui::tr(ui, "Unassigned", "未设置"))
    } else if pending {
        str(name, " · ", platform_spoken(rec.platform, rec.candidate))
    } else {
        str(name, " · ", platform_spoken(rec.platform, rec.value))
    };

    let rec_area = kui_ui::div(ui)
        .id_u64(rec_id)
        .role(kgpui::Role.Button)
        .aria_label(rec_aria)
        .tab_index(0)
        .flex_1()
        .min_w(0.0)
        .h_full()
        .pl(9.0)
        .pr(6.0)
        .rounded(r)
        .cursor_pointer()
        .flex_row()
        .items_center()
        .child(keys);

    let bdr_col = if pending { warning }
        else if rec.recording || ui.is_focus_visible(rec_id) { p.ink }
        else { p.faint.opacity(0.68) };
    let ctl_bg = if rec.recording { p.panel.blend(p.hover.opacity(0.30)) } else { p.panel };

    var control = kui_ui::div(ui)
        .w_full()
        .h(44.0)
        .gap(2.0)
        .pr(4.0)
        .rounded(r)
        .border_1()
        .border_color(bdr_col)
        .bg(ctl_bg)
        .flex_row()
        .items_center()
        .child(rec_area);

    let at_default = (rec.has_value == rec.has_initial)
        && (!rec.has_value || platform_matches(rec.platform, rec.value, rec.initial));
    if (!at_default || pending) && !rec.recording {
        control = control.child(
            kui_ui::div(ui)
                .id_u64(reset_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Reset shortcut", "恢复默认快捷键"))
                .tab_index(0)
                .flex_none()
                .size(32.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Undo, 15.0, p.secondary))
        );
    }
    if rec.has_value && !rec.recording && !pending {
        control = control.child(
            kui_ui::div(ui)
                .id_u64(clear_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear shortcut", "清除快捷键"))
                .tab_index(0)
                .flex_none()
                .size(32.0)
                .rounded(6.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 15.0, p.secondary))
        );
    }

    var root = kui_ui::div(ui)
        .id_u64(base)
        .w_full()
        .flex_col()
        .gap(6.0)
        .child(
            kui_ui::text_el(ui, name)
                .text_size(14.0)
                .font_medium()
                .text_color(p.ink)
        )
        .child(control);

    let show_status = rec.message_buf.len > 0 || rec.recording;
    if show_status {
        var msg_left = kui_ui::div(ui).flex_row().items_center().gap(6.0).flex_1().min_w(0.0);
        if pending {
            msg_left = msg_left.child(kui_ui::div(ui).flex_none().size(6.0).rounded_full().bg(warning));
        }
        let status_txt = if rec.message_buf.len > 0 {
            rec.message_buf
        } else {
            kui::tr(ui, "Esc to cancel, Backspace to clear", "Esc 取消，退格键清除")
        };
        msg_left = msg_left.child(
            kui_ui::text_el(ui, status_txt)
                .text_size(12.0)
                .text_color(p.faint)
        );
        var msg_row = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .flex_wrap()
            .items_center()
            .justify_between()
            .gap(6.0)
            .child(msg_left);
        if pending {
            msg_row = msg_row.child(
                kui_ui::div(ui)
                    .flex_none()
                    .flex_row()
                    .items_center()
                    .gap(8.0)
                    .child(
                        kui_ui::div(ui)
                            .id_u64(replace_id)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .h(22.0)
                            .px_pad(4.0)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Use anyway", "仍然使用")).text_size(12.0).font_medium().text_color(p.ink).whitespace_nowrap())
                    )
                    .child(
                        kui_ui::div(ui)
                            .id_u64(cancel_id)
                            .role(kgpui::Role.Button)
                            .tab_index(0)
                            .h(22.0)
                            .px_pad(4.0)
                            .cursor_pointer()
                            .flex_row()
                            .items_center()
                            .child(kui_ui::text_el(ui, kui::tr(ui, "Cancel", "取消")).text_size(12.0).text_color(p.faint).whitespace_nowrap())
                    )
            );
        }
        root = root.child(msg_row);
    }

    return root, committed;
}

var g_demo: ShortcutDemo = ShortcutDemo {
    fields: [
        ShortcutRecorder { id_str: "sc-0", .. },
        ShortcutRecorder { id_str: "sc-1", .. },
        ShortcutRecorder { id_str: "sc-2", .. },
    ],
    values: [[], [], [], [], [], [], [], [], []],
    ..
};
var g_init: bool = false;

fn init_demo() {
    g_demo.platform = ShortcutPlatform.Mac;
    g_demo.opened = false;
    g_demo.search = kui::editor_new("sc-search", kui::InputMode.Search, "Search shortcuts");
    for i in 0..9 {
        set_buf(g_demo.values[i], shortcut_default(i));
    }
    for i in 0..3 {
        g_demo.fields[i] = ShortcutRecorder {
            id_str: if i == 0 { "sc-0" } else if i == 1 { "sc-1" } else { "sc-2" },
            label_en: shortcut_name_en(i),
            label_zh: shortcut_name_zh(i),
            has_value: true,
            has_initial: true,
            platform: ShortcutPlatform.Mac,
            ..
        };
        set_buf(g_demo.fields[i].value, shortcut_default(i));
        set_buf(g_demo.fields[i].initial, shortcut_default(i));
    }
}

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    if !g_init {
        g_init = true;
        init_demo();
    }
    let p = kui::paint_get();
    let r = kui::surface_radius();
    let two_col = ui.viewport_w >= 620.0;
    let inset: f32 = if ui.viewport_w < 425.0 { 16.0 } else if two_col { 20.0 } else { 24.0 };

    // Key style switcher (Mac / Windows)
    let mac_id = kui_ui::eid_hash("sc-plat-mac");
    let win_id = kui_ui::eid_hash("sc-plat-win");
    if ui.was_clicked(mac_id) && g_demo.platform != ShortcutPlatform.Mac {
        g_demo.platform = ShortcutPlatform.Mac;
        for i in 0..3 {
            g_demo.fields[i].platform = ShortcutPlatform.Mac;
            g_demo.fields[i].recorder_cancel();
        }
        g_demo.opened = false;
    }
    if ui.was_clicked(win_id) && g_demo.platform != ShortcutPlatform.Windows {
        g_demo.platform = ShortcutPlatform.Windows;
        for i in 0..3 {
            g_demo.fields[i].platform = ShortcutPlatform.Windows;
            g_demo.fields[i].recorder_cancel();
        }
        g_demo.opened = false;
    }

    let is_mac = g_demo.platform == ShortcutPlatform.Mac;
    let chooser = kui_ui::div(ui)
        .flex_none()
        .h(30.0)
        .p(2.0)
        .rounded(r)
        .bg(p.stage)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(
            kui_ui::div(ui)
                .id_u64(mac_id)
                .role(kgpui::Role.Tab)
                .aria_label(kui::tr(ui, "Key style", "键帽样式"))
                .selected(is_mac)
                .tab_index(0)
                .h_full()
                .px_pad(10.0)
                .rounded(6.0)
                .bg(if is_mac { p.panel } else { kgpui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, "Mac").text_size(12.0).font_medium().text_color(if is_mac { p.ink } else { p.secondary }).whitespace_nowrap())
        )
        .child(
            kui_ui::div(ui)
                .id_u64(win_id)
                .role(kgpui::Role.Tab)
                .selected(!is_mac)
                .tab_index(0)
                .h_full()
                .px_pad(10.0)
                .rounded(6.0)
                .bg(if !is_mac { p.panel } else { kgpui::transparent_black() })
                .cursor_pointer()
                .flex_row()
                .items_center()
                .child(kui_ui::text_el(ui, "Windows").text_size(12.0).font_medium().text_color(if !is_mac { p.ink } else { p.secondary }).whitespace_nowrap())
        );

    let header = kui_ui::div(ui)
        .w_full()
        .flex_row()
        .flex_wrap()
        .items_center()
        .justify_between()
        .gap(8.0)
        .child(
            kui_ui::text_el(ui, kui::tr(ui, "Shortcuts", "快捷键"))
                .text_size(18.0)
                .font_semibold()
                .text_color(p.ink)
        )
        .child(chooser);

    var form = kui_ui::div(ui)
        .p(inset)
        .gap(16.0)
        .flex_col()
        .child(header);
    if two_col { form = form.flex_1().min_w(0.0); }

    for i in 0..3 {
        let field_el, changed = g_demo.fields[i].render_recorder(i, g_demo.values, ui);
        if changed {
            g_demo.opened = false;
            var next_chord: u8[..48] = [];
            if g_demo.fields[i].has_value { next_chord.append(g_demo.fields[i].value); }
            for j in 0..9 {
                if j != i && next_chord.len > 0 && platform_matches(g_demo.platform, g_demo.values[j], next_chord) {
                    g_demo.values[j].resize(0);
                    if j < 3 {
                        g_demo.fields[j].has_value = false;
                        g_demo.fields[j].value.resize(0);
                    }
                }
            }
            g_demo.values[i] = next_chord;
        }
        form = form.child(field_el);
    }

    // Live test-shortcut prompt
    let test_id = kui_ui::eid_hash("test-shortcut");
    if ui.was_clicked(test_id) {
        g_demo.opened = !g_demo.opened;
    }
    if ui.is_focused(test_id) {
        for ev in ui.events {
            if ev.kind == kui_ui::UiEventKind.KeyDown {
                let k = ui.event_key_name(ev);
                if eq_ci(k, "Escape") {
                    g_demo.opened = false;
                } else {
                    let chord = chord_from_event(g_demo.platform, ev, k);
                    if platform_matches(g_demo.platform, g_demo.values[0], chord) {
                        g_demo.opened = true;
                    }
                }
            }
        }
    }

    var test_row = kui_ui::div(ui)
        .id_u64(test_id)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .w_full()
        .min_h(30.0)
        .px_pad(6.0)
        .py_pad(4.0)
        .rounded(r)
        .hover_bg(p.hover)
        .cursor_pointer()
        .flex_row()
        .flex_wrap()
        .items_center()
        .gap(5.0);
    if g_demo.opened {
        test_row = test_row.child(
            kui_ui::text_el(ui, kui::tr(ui, "Command menu opened", "命令菜单已打开"))
                .text_size(12.0)
                .font_medium()
                .text_color(p.ink)
        );
    } else if g_demo.values[0].len == 0 {
        test_row = test_row.child(
            kui_ui::text_el(ui, kui::tr(ui, "Record a shortcut to try it here", "先录制快捷键，即可在此试用"))
                .text_size(12.0)
                .text_color(p.secondary)
        );
    } else {
        test_row = test_row
            .child(kui_ui::text_el(ui, kui::tr(ui, "Press", "按")).text_size(12.0).text_color(p.secondary))
            .child(keycaps_row(ui, g_demo.platform, g_demo.values[0], true, false, false, p))
            .child(kui_ui::text_el(ui, kui::tr(ui, "here to open the command menu", "在这里打开命令菜单")).text_size(12.0).text_color(p.secondary));
    }
    form = form.child(test_row);

    // Right column: searchable shortcut reference
    g_demo.search.placeholder = kui::tr(ui, "Search shortcuts", "搜索快捷键");
    let sev = g_demo.search.handle_input(ui);
    if sev == kui::EditEvent.Cancelled {
        g_demo.search.set_text("");
    }
    let clear_s_id = kui_ui::eid_hash("sc-clear-search");
    if ui.was_clicked(clear_s_id) {
        g_demo.search.set_text("");
    }
    let q = g_demo.search.text_value();
    let s_focused = ui.is_focused(g_demo.search.id);

    var search_box = kui_ui::div(ui)
        .w_full()
        .h(36.0)
        .pl(12.0)
        .pr(6.0)
        .gap(8.0)
        .rounded(r)
        .bg(p.panel)
        .border_1()
        .border_color(if s_focused { p.faint } else { p.line })
        .flex_row()
        .items_center()
        .child(kui::glyph_icon(ui, kui::Glyph.Search, 15.0, p.faint))
        .child(
            kui_ui::div(ui)
                .id_u64(g_demo.search.id)
                .role(kgpui::Role.SearchInput)
                .aria_label(g_demo.search.placeholder)
                .tab_index(0)
                .flex_1()
                .min_w(0.0)
                .h_full()
                .flex_row()
                .items_center()
                .cursor_text()
                .child(
                    kui_ui::text_el(ui, if q.len == 0 { g_demo.search.placeholder } else { q })
                        .text_size(13.0)
                        .text_color(if q.len == 0 { p.faint } else { p.ink })
                        .truncate()
                )
        );
    if q.len > 0 {
        search_box = search_box.child(
            kui_ui::div(ui)
                .id_u64(clear_s_id)
                .role(kgpui::Role.Button)
                .aria_label(kui::tr(ui, "Clear search", "清空搜索"))
                .tab_index(0)
                .flex_none()
                .size(24.0)
                .rounded(4.0)
                .hover_bg(p.hover)
                .cursor_pointer()
                .flex_row()
                .items_center()
                .justify_center()
                .child(kui::glyph_icon(ui, kui::Glyph.Close, 13.0, p.secondary))
        );
    }

    var list = kui_ui::div(ui)
        .border_color(p.line)
        .bg(p.panel.blend(p.stage.opacity(0.30)))
        .p(inset)
        .flex_col()
        .gap(0.0)
        .child(search_box);
    if two_col {
        list = list.flex_1().min_w(0.0).border_l_1();
    } else {
        list = list.w_full().border_t_1();
    }

    let group_en: const u8[:][3] = ["Workspace", "Navigation", "Editing"];
    let group_zh: const u8[:][3] = ["工作空间", "导航", "编辑"];
    var any_row = false;
    for g in 0..3 {
        var first_in_group = true;
        for k in 0..3 {
            let idx = g * 3 + k;
            let name_en = shortcut_name_en(idx);
            let name_zh = shortcut_name_zh(idx);
            let name = kui::tr(ui, name_en, name_zh);
            let val = g_demo.values[idx];
            let spoken = platform_spoken(g_demo.platform, val);
            let hit = q.len == 0
                || contains_ci(group_en[g], q)
                || contains_ci(group_zh[g], q)
                || contains_ci(name_en, q)
                || contains_ci(name_zh, q)
                || contains_ci(val, q)
                || contains_ci(spoken, q);
            if !hit { continue; }
            if first_in_group {
                list = list.child(
                    kui_ui::div(ui)
                        .mt(12.0)
                        .mb(4.0)
                        .child(kui_ui::text_el(ui, kui::tr(ui, group_en[g], group_zh[g])).text_size(12.0).text_color(p.faint))
                );
            }
            var row_el = kui_ui::div(ui)
                .w_full()
                .min_h(36.0)
                .gap(8.0)
                .flex_row()
                .items_center()
                .justify_between()
                .child(
                    kui_ui::div(ui)
                        .flex_1()
                        .min_w(0.0)
                        .child(kui_ui::text_el(ui, name).text_size(13.0).text_color(p.secondary).truncate())
                );
            if !first_in_group {
                row_el = row_el.border_t_1().border_color(p.line);
            }
            if val.len == 0 {
                row_el = row_el.child(kui_ui::text_el(ui, kui::tr(ui, "Unassigned", "未设置")).text_size(12.0).text_color(p.faint).flex_none());
            } else {
                row_el = row_el.child(keycaps_row(ui, g_demo.platform, val, true, false, false, p));
            }
            list = list.child(row_el);
            any_row = true;
            first_in_group = false;
        }
    }
    if !any_row {
        list = list.child(
            kui_ui::div(ui)
                .py_pad(16.0)
                .child(kui_ui::text_el(ui, kui::tr(ui, "No matching shortcuts", "没有匹配的快捷键")).text_size(12.5).text_color(p.faint))
        );
    }

    var shell = kui_ui::div(ui)
        .id("shortcuts-demo")
        .w_full()
        .max_w(if two_col { 720.0 } else { 522.0 })
        .min_w(0.0)
        .border_1()
        .border_color(p.line)
        .rounded(r)
        .overflow_hidden()
        .bg(p.panel)
        .child(form)
        .child(list);
    if two_col {
        shell = shell.flex_row().items_stretch();
    } else {
        shell = shell.flex_col();
    }

    kui_ui::div(ui)
        .w_full()
        .flex_col()
        .items_center()
        .justify_center()
        .child(shell)
}
