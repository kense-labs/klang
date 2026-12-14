// KeycapKeyboard — A mechanical keyboard preview with interactive keycaps and a typed text readout.
// Source-to-source pure-K port of KUI registry/src/components/keycap_keyboard.rs
// and apps/story/src/extra_story/keycap_keyboard.rs.

namespace kui_keycap_keyboard;

import std;
import math;
import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.init;
import foundation.tokens;
import foundation.theme;
import primitives.control;
import primitives.family;

let SRC_KEY: u8 = 1;
let SRC_POINTER: u8 = 2;
let SRC_ACTIVATE: u8 = 4;
let SRC_PULSE: u8 = 8;
let SRC_MODIFIER: u8 = 16;

let DOWN_SECS: f32 = 0.035;
let RETURN_SECS: f32 = 0.20;
let GLOW_SECS: f32 = 0.70;
let FADE_SECS: f32 = 0.14;
let IDLE_SECS: f32 = 0.60;
let BLINK_SECS: f32 = 0.55;

enum KeycapLayout {
    Compact,
    Letters,
}

enum KeycapListen {
    Focus,
    Window,
}

struct Keycap {
    key: u8[..16] = [],
    span: f32 = 1.0,
}

fn keycap_legend(key: const u8[:]) -> const u8[:] {
    if key == "backspace" { return "⌫"; }
    if key == "enter" { return "↵"; }
    if key == "shift" { return "⇧"; }
    if key == "space" { return ""; }
    if key == "control" { return "ctrl"; }
    if key == "alt" { return "opt"; }
    if key == "platform" { return "cmd"; }
    key
}

fn keycap_label(ui: const kui_ui::Ui&, key: const u8[:]) -> const u8[:] {
    if key == "backspace" { return kui::tr(ui, "Delete", "删除"); }
    if key == "enter" { return kui::tr(ui, "Return", "回车"); }
    if key == "space" { return kui::tr(ui, "Space", "空格"); }
    if key == "tab" { return kui::tr(ui, "Tab", "制表"); }
    if key == "caps" { return kui::tr(ui, "Caps lock", "大写锁定"); }
    if key == "shift" { return "Shift"; }
    if key == "control" { return "Control"; }
    if key == "alt" { return "Option"; }
    if key == "platform" { return "Command"; }
    key
}

fn is_left_aligned_key(key: const u8[:]) -> bool {
    key == "shift" || key == "enter" || key == "backspace" || key == "caps" ||
    key == "tab" || key == "control" || key == "alt" || key == "platform"
}

fn shift_key_char(key: const u8[:]) -> const u8[:] {
    if key == "`" { return "~"; }
    if key == "1" { return "!"; }
    if key == "2" { return "@"; }
    if key == "3" { return "#"; }
    if key == "4" { return "$"; }
    if key == "5" { return "%"; }
    if key == "6" { return "^"; }
    if key == "7" { return "&"; }
    if key == "8" { return "*"; }
    if key == "9" { return "("; }
    if key == "0" { return ")"; }
    if key == "-" { return "_"; }
    if key == "=" { return "+"; }
    if key == "[" { return "{"; }
    if key == "]" { return "}"; }
    if key == "\\" { return "|"; }
    if key == ";" { return ":"; }
    if key == "'" { return "\""; }
    if key == "," { return "<"; }
    if key == "." { return ">"; }
    if key == "/" { return "?"; }
    if key == "a" { return "A"; } if key == "b" { return "B"; } if key == "c" { return "C"; }
    if key == "d" { return "D"; } if key == "e" { return "E"; } if key == "f" { return "F"; }
    if key == "g" { return "G"; } if key == "h" { return "H"; } if key == "i" { return "I"; }
    if key == "j" { return "J"; } if key == "k" { return "K"; } if key == "l" { return "L"; }
    if key == "m" { return "M"; } if key == "n" { return "N"; } if key == "o" { return "O"; }
    if key == "p" { return "P"; } if key == "q" { return "Q"; } if key == "r" { return "R"; }
    if key == "s" { return "S"; } if key == "t" { return "T"; } if key == "u" { return "U"; }
    if key == "v" { return "V"; } if key == "w" { return "W"; } if key == "x" { return "X"; }
    if key == "y" { return "Y"; } if key == "z" { return "Z"; }
    key
}

fn base_key_name(key: const u8[:]) -> const u8[:] {
    if key == "~" { return "`"; }
    if key == "!" { return "1"; }
    if key == "@" { return "2"; }
    if key == "#" { return "3"; }
    if key == "$" { return "4"; }
    if key == "%" { return "5"; }
    if key == "^" { return "6"; }
    if key == "&" { return "7"; }
    if key == "*" { return "8"; }
    if key == "(" { return "9"; }
    if key == ")" { return "0"; }
    if key == "_" { return "-"; }
    if key == "+" { return "="; }
    if key == "{" { return "["; }
    if key == "}" { return "]"; }
    if key == "|" { return "\\"; }
    if key == ":" { return ";"; }
    if key == "\"" { return "'"; }
    if key == "<" { return ","; }
    if key == ">" { return "."; }
    if key == "?" { return "/"; }
    if key == " " { return "space"; }
    if key == "Return" || key == "return" { return "enter"; }
    if key == "Backspace" || key == "Delete" || key == "delete" { return "backspace"; }
    if key == "Tab" { return "tab"; }
    if key == "Shift" { return "shift"; }
    key
}

fn eq_ascii_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in 0..a.len {
        var ca = a[i];
        var cb = b[i];
        if ca >= 'A' && ca <= 'Z' { ca += 32; }
        if cb >= 'A' && cb <= 'Z' { cb += 32; }
        if ca != cb { return false; }
    }
    true
}

struct Motion {
    held: u8 = 0,
    changed_secs: f64 = -10.0,
    start: f32 = 0.0,
    pulse_until: f64 = -1.0,
}

fn motion_elapsed(m: Motion, now: f64) -> f32 {
    if m.changed_secs < 0.0 { return GLOW_SECS + 1.0; }
    max(0.0, (now - m.changed_secs) as f32)
}

fn motion_pose(m: Motion, now: f64) -> f32 {
    let dt = motion_elapsed(m, now);
    if m.held != 0 {
        return 1.0 + (m.start - 1.0) * exp(-dt * 72.0);
    }
    if dt >= RETURN_SECS { return 0.0; }
    let t = dt / RETURN_SECS;
    let rest: f32 = if t < 0.62 {
        -0.085 * kui_ui::ease(t / 0.62)
    } else {
        -0.085 * (1.0 - kui_ui::ease((t - 0.62) / 0.38))
    };
    m.start * (1.0 - kui_ui::ease(t)) + rest
}

fn motion_glow(m: Motion, now: f64) -> f32 {
    let dt = motion_elapsed(m, now);
    if m.held != 0 {
        return kui_ui::clamp01(dt / DOWN_SECS);
    }
    pow(kui_ui::clamp01(1.0 - dt / GLOW_SECS), 2.5 as f32)
}

fn motion_change(m: Motion&, source: u8, down: bool, now: f64) {
    let old = m.held;
    if down { m.held = old | source; } else { m.held = old & (~source); }
    if (old == 0) != (m.held == 0) {
        var prev = m;
        prev.held = old;
        m.start = motion_pose(prev, now);
        m.changed_secs = now;
    }
}

fn motion_pulse(m: Motion&, now: f64) {
    motion_change(m, SRC_PULSE, true, now);
    m.pulse_until = now + 0.072;
}

fn motion_tick(m: Motion&, now: f64) -> bool {
    if m.pulse_until >= 0.0 && m.pulse_until <= now {
        let until = m.pulse_until;
        m.pulse_until = -1.0;
        motion_change(m, SRC_PULSE, false, until);
    }
    let limit: f32 = if m.held == 0 { GLOW_SECS } else { 0.09 };
    m.pulse_until >= 0.0 || motion_elapsed(m, now) < limit
}

struct Cap {
    key: Keycap = Keycap {},
    motion: Motion = Motion {},
}

struct RowSpan {
    start: i64 = 0,
    end: i64 = 0,
}

struct Metrics {
    unit: f32,
    gap_px: f32,
    travel: f32,
    pad_px: f32,
    radius: f32,
}

fn metrics_new(width: f32, span: f32) -> Metrics {
    let unit = kui_ui::clampf((width - 2.0) / (span * 1.14 - 0.14 + 0.784), 2.0, 54.0);
    Metrics {
        unit: unit,
        gap_px: unit * 0.14,
        travel: unit * 0.085,
        pad_px: unit * 0.392,
        radius: unit * 0.20,
    }
}

fn metrics_width(m: Metrics, span: f32) -> f32 {
    m.unit * span + m.gap_px * (span - 1.0)
}

struct Palette {
    shell: kgpui::Hsla,
    rim: kgpui::Hsla,
    well: kgpui::Hsla,
    top: kgpui::Hsla,
    base: kgpui::Hsla,
    edge: kgpui::Hsla,
    lip: kgpui::Hsla,
    legend: kgpui::Hsla,
    focus: kgpui::Hsla,
    accent: kgpui::Hsla,
    pressed: kgpui::Hsla,
}

fn palette_new() -> Palette {
    let p = kui::paint_get();
    let dark = kui::theme_global().mode == kui::ThemeMode.Dark;
    if dark {
        return Palette {
            shell: kui_ui::rgb(0x0e0e0e),
            rim: kui_ui::rgb(0x1b1b1b),
            well: kui_ui::rgb(0x040404),
            top: kui_ui::rgb(0x2b2b2b),
            base: kui_ui::rgb(0x222222),
            edge: kui_ui::rgb(0x363636),
            lip: kui_ui::rgb(0x191919),
            legend: kui_ui::rgb(0xbfbfbf),
            focus: p.focus,
            accent: p.bright,
            pressed: p.inverse,
        };
    }
    Palette {
        shell: kui_ui::rgb(0xe4e4e4),
        rim: kui_ui::rgb(0xd7d7d7),
        well: kui_ui::rgb(0xd0d0d0),
        top: kui_ui::rgb(0xffffff),
        base: kui_ui::rgb(0xf2f2f2),
        edge: kui_ui::rgb(0xffffff),
        lip: kui_ui::rgb(0xd8d8d8),
        legend: kui_ui::rgb(0x4f4f4f),
        focus: p.focus,
        accent: p.bright,
        pressed: p.inverse,
    }
}

struct KeycapKeyboard {
    id_str: const u8[:] = "keycap-keyboard",
    layout: KeycapLayout = KeycapLayout.Compact,
    listen: KeycapListen = KeycapListen.Window,
    rows: RowSpan[..8] = [],
    caps: Cap[..72] = [],
    max_span: f32 = 15.0,
    value: u8[..280] = [],
    max_length: i64 = 280,
    show_output: bool = true,
    virtual_shift: bool = false,
    last_input_secs: f64 = -10.0,
    last_added_len: i64 = 0,
}

fn push_row(kb: KeycapKeyboard&, keys: const (const u8[:])[:], spans: const f32[:]) {
    let start = kb.caps.len;
    var row_span: f32 = 0.0;
    for i in 0..keys.len {
        let sp: f32 = if i < spans.len { spans[i] } else { 1.0 };
        row_span += sp;
        if kb.caps.len < 72 {
            var kbuf: u8[..16] = [];
            let klen = min(16, keys[i].len);
            if klen > 0 { kbuf.append(keys[i][0..klen]); }
            kb.caps.push(Cap { key: Keycap { key: kbuf, span: sp }, motion: Motion {} });
        }
    }
    if row_span > kb.max_span { kb.max_span = row_span; }
    if kb.rows.len < 8 {
        kb.rows.push(RowSpan { start: start, end: kb.caps.len });
    }
}

fn rebuild_layout(kb: KeycapKeyboard&, layout: KeycapLayout) {
    kb.layout = layout;
    kb.rows.resize(0);
    kb.caps.resize(0);
    kb.virtual_shift = false;
    kb.max_span = 1.0;

    if layout == KeycapLayout.Compact {
        let r0: const u8[:][14] = ["`", "1", "2", "3", "4", "5", "6", "7", "8", "9", "0", "-", "=", "backspace"];
        let s0: f32[14] = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 2.0];
        let r1: const u8[:][14] = ["tab", "q", "w", "e", "r", "t", "y", "u", "i", "o", "p", "[", "]", "\\"];
        let s1: f32[14] = [1.5, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.5];
        let r2: const u8[:][13] = ["caps", "a", "s", "d", "f", "g", "h", "j", "k", "l", ";", "'", "enter"];
        let s2: f32[13] = [1.75, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 2.25];
        let r3: const u8[:][12] = ["shift", "z", "x", "c", "v", "b", "n", "m", ",", ".", "/", "shift"];
        let s3: f32[12] = [2.25, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 2.75];
        let r4: const u8[:][7] = ["control", "alt", "platform", "space", "platform", "alt", "control"];
        let s4: f32[7] = [1.25, 1.25, 1.5, 7.0, 1.5, 1.25, 1.25];
        push_row(kb, r0, s0);
        push_row(kb, r1, s1);
        push_row(kb, r2, s2);
        push_row(kb, r3, s3);
        push_row(kb, r4, s4);
    } else {
        let r0: const u8[:][10] = ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"];
        let s0: f32[10] = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0];
        let r1: const u8[:][9] = ["a", "s", "d", "f", "g", "h", "j", "k", "l"];
        let s1: f32[9] = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0];
        let r2: const u8[:][9] = ["shift", "z", "x", "c", "v", "b", "n", "m", "backspace"];
        let s2: f32[9] = [1.5, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.5];
        let r3: const u8[:][1] = ["space"];
        let s3: f32[1] = [6.0];
        push_row(kb, r0, s0);
        push_row(kb, r1, s1);
        push_row(kb, r2, s2);
        push_row(kb, r3, s3);
    }
}

fn new(id: const u8[:] = "keycap-keyboard") -> KeycapKeyboard {
    var kb = KeycapKeyboard { id_str: id, .. };
    rebuild_layout(kb, KeycapLayout.Compact);
    kb
}

fn cap_index(kb: const KeycapKeyboard&, key_in: const u8[:]) -> i64 {
    let base = base_key_name(key_in);
    for i in 0..kb.caps.len {
        if eq_ascii_ci(kb.caps[i].key.key, base) { return i; }
    }
    -1
}

fn record_backspace(kb: KeycapKeyboard&, now: f64) {
    if kb.value.len > 0 {
        // Trim last UTF-8 codepoint
        var n = kb.value.len - 1;
        while n > 0 && (kb.value[n] & 0xC0) == 0x80 { n -= 1; }
        kb.value.resize(n);
    }
    kb.last_input_secs = now;
    kb.last_added_len = 0;
}

fn record_insert(kb: KeycapKeyboard&, text: const u8[:], now: f64) {
    if text.len == 0 { return; }
    for b in text {
        if kb.value.len >= kb.max_length {
            // Keep tail by dropping first byte/codepoint
            var drop: i64 = 1;
            while drop < kb.value.len && (kb.value[drop] & 0xC0) == 0x80 { drop += 1; }
            var tail: u8[..280] = [];
            if drop < kb.value.len { tail.append(kb.value[drop..kb.value.len]); }
            kb.value = tail;
        }
        kb.value.push(b);
    }
    kb.last_input_secs = now;
    kb.last_added_len = text.len;
}

fn activate_virtual_key(kb: KeycapKeyboard&, index: i64, now: f64) {
    if index < 0 || index >= kb.caps.len { return; }
    let key = kb.caps[index].key.key;
    if key == "shift" {
        kb.virtual_shift = !kb.virtual_shift;
    } else if key == "backspace" {
        record_backspace(kb, now);
    } else if key == "enter" {
        record_insert(kb, "\n", now);
    } else if key == "space" {
        record_insert(kb, " ", now);
    } else if key.len == 1 && key[0] >= 32 {
        if kb.virtual_shift {
            record_insert(kb, shift_key_char(key), now);
            kb.virtual_shift = false;
        } else {
            record_insert(kb, key, now);
        }
    }
}

fn handle_events(kb: KeycapKeyboard&, ui: const kui_ui::Ui&, base_eid: u64, now: f64) {
    // Handle cap clicks
    for i in 0..kb.caps.len {
        let cid = kui_ui::eid_index(base_eid, 100 + i);
        if ui.was_clicked(cid) {
            motion_pulse(kb.caps[i].motion, now);
            activate_virtual_key(kb, i, now);
        }
    }
    // Handle physical key events
    for ev in ui.events {
        if ev.kind == kui_ui::UiEventKind.KeyDown {
            if ev.meta || ev.ctrl || ev.alt { continue; }
            let kname = ui.event_key_name(ev);
            let ci = cap_index(kb, kname);
            if ci >= 0 { motion_pulse(kb.caps[ci].motion, now); }
            if kname == "Backspace" || kname == "backspace" || kname == "Delete" {
                record_backspace(kb, now);
            } else if kname == "Enter" || kname == "Return" || kname == "enter" {
                record_insert(kb, "\n", now);
            } else if kname == "Space" || kname == " " || kname == "space" {
                record_insert(kb, " ", now);
            }
        } else if ev.kind == kui_ui::UiEventKind.TextInput {
            let cp = ev.codepoint;
            if cp >= 32 && cp < 127 {
                var ch: u8[..4] = [];
                ch.push(cp as u8);
                let ci = cap_index(kb, ch);
                if ci >= 0 { motion_pulse(kb.caps[ci].motion, now); }
                record_insert(kb, ch, now);
            }
        }
    }
}

fn render_output(kb: const KeycapKeyboard&, metrics: Metrics, ui: kui_ui::Ui&, now: f64, reduced: bool) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let height = max(48.0, metrics.unit * 2.0384 + 4.0);
    let em = kui_ui::clampf(metrics.unit * 0.784, 15.0, 38.0);
    let placeholder = kui::tr(ui, "Type anything", "试着输入文字");
    let empty = kb.value.len == 0;

    let elapsed = max(0.0, (now - kb.last_input_secs) as f32);
    var caret_bright = true;
    if !empty && !reduced && elapsed > IDLE_SECS {
        let cycle = ((elapsed - IDLE_SECS) / BLINK_SECS) as i64;
        caret_bright = (cycle % 2) == 0;
    }

    var content_row = kui_ui::div(ui)
        .w_full()
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center();

    if empty {
        content_row = content_row.child(
            kui_ui::text_el(ui, placeholder)
                .text_size(em)
                .line_height(em * 1.3)
                .text_color(p.faint)
                .text_center()
        );
    } else {
        let fading = !reduced && elapsed < FADE_SECS && kb.last_added_len > 0 && kb.last_added_len <= kb.value.len;
        if fading {
            let split_at = kb.value.len - kb.last_added_len;
            if split_at > 0 {
                content_row = content_row.child(
                    kui_ui::text_el(ui, kb.value[0..split_at])
                        .text_size(em)
                        .line_height(em * 1.3)
                        .text_color(p.ink)
                );
            }
            let fade_a = kui_ui::ease(elapsed / FADE_SECS);
            content_row = content_row.child(
                kui_ui::text_el(ui, kb.value[split_at..kb.value.len])
                    .text_size(em)
                    .line_height(em * 1.3)
                    .text_color(p.ink.opacity(fade_a))
            );
        } else {
            content_row = content_row.child(
                kui_ui::text_el(ui, kb.value)
                    .text_size(em)
                    .line_height(em * 1.3)
                    .text_color(p.ink)
            );
        }
        content_row = content_row.child(
            kui_ui::div(ui)
                .w(2.0)
                .h(em * 1.05)
                .ml(1.5)
                .rounded(1.0)
                .flex_none()
                .bg(if caret_bright { p.ink } else { kgpui::transparent_black() })
        );
    }

    kui_ui::div(ui)
        .id("keycap-output")
        .role(kgpui::Role.MultilineTextInput)
        .aria_label(kui::tr(ui, "Typed text", "已输入文字"))
        .tab_index(0)
        .w_full()
        .h(height)
        .flex_col()
        .justify_end()
        .items_center()
        .pb(2.0)
        .overflow_hidden()
        .rounded(radius)
        .border_1()
        .border_color(kgpui::transparent_black())
        .focus_ring(p.focus)
        .cursor_text()
        .child(content_row)
}

fn render_cap(
    kb: const KeycapKeyboard&,
    index: i64,
    metrics: Metrics,
    pal: Palette,
    base_eid: u64,
    ui: kui_ui::Ui&,
    now: f64,
    reduced: bool,
) -> kui_ui::El {
    let cap = kb.caps[index];
    let level = motion_glow(cap.motion, now);
    let pressed = cap.motion.held != 0 || (cap.key.key == "shift" && kb.virtual_shift);
    let pose: f32 = if reduced { 0.0 } else { motion_pose(cap.motion, now) };
    let light: f32 = if pressed { 0.86 } else { level * 0.22 };

    let top_c = pal.top.blend(pal.accent.opacity(light));
    let base_c = pal.base.blend(pal.accent.opacity(light));
    let leg_c = pal.legend.blend(pal.pressed.opacity(light));
    let w_px = metrics_width(metrics, cap.key.span);
    let unit = metrics.unit;
    let rad = min(metrics.radius, kui::surface_radius());
    let left_al = is_left_aligned_key(cap.key.key);
    let legend = keycap_legend(cap.key.key);
    let lbl = keycap_label(ui, cap.key.key);

    let lip = kui_ui::div(ui)
        .absolute()
        .left(1.0)
        .right(1.0)
        .bottom(1.0)
        .h(max(0.7, unit * 0.058))
        .rounded_bl(rad)
        .rounded_br(rad)
        .bg(pal.lip.opacity(1.0 - light * 0.55));

    var face_el = kui_ui::div(ui)
        .absolute()
        .top(metrics.travel * pose)
        .left(0.0)
        .right(0.0)
        .h(unit)
        .flex_row()
        .items_center()
        .rounded(rad)
        .bg_gradient(top_c, base_c, 1.570796)
        .border_1()
        .border_color(pal.edge.blend(pal.accent.opacity(light * 0.34)))
        .child(lip);

    if left_al {
        face_el = face_el.justify_start().pl(unit * 0.20);
    } else {
        face_el = face_el.justify_center();
    }
    if legend.len > 0 {
        face_el = face_el.child(
            kui_ui::text_el(ui, legend)
                .text_size(max(6.0, unit * 0.3074))
                .text_color(leg_c)
                .whitespace_nowrap()
        );
    }

    let well = kui_ui::div(ui)
        .absolute()
        .top(metrics.travel)
        .left(0.0)
        .right(0.0)
        .h(unit)
        .rounded(rad)
        .bg(pal.well)
        .shadow(kui_ui::box_shadow(kgpui::black().opacity(0.22), kui_ui::point(0.0, 1.0), unit * 0.17));

    var wrap = kui_ui::div(ui)
        .id_u64(kui_ui::eid_index(base_eid, 100 + index))
        .role(kgpui::Role.Button)
        .aria_label(lbl)
        .tab_index(0)
        .relative()
        .w(w_px)
        .h(unit + metrics.travel)
        .flex_none()
        .cursor_pointer()
        .rounded(rad)
        .focus_ring(pal.focus)
        .child(well);

    if level > 0.006 {
        wrap = wrap.child(
            kui_ui::div(ui)
                .absolute()
                .top(metrics.travel)
                .left(0.0)
                .right(0.0)
                .h(unit)
                .rounded(rad)
                .shadow(kui_ui::box_shadow(pal.accent.opacity(level * 0.33), kui_ui::point(0.0, 0.0), unit * 0.40))
        );
    }
    wrap.child(face_el)
}

fn render(kb: KeycapKeyboard&, ui: kui_ui::Ui&) -> kui_ui::El {
    let now = kui_ui::now_secs();
    let reduced = kui::disabled_motion() || ui.reduced_motion;
    let pal = palette_new();
    let radius = kui::surface_radius();
    let base_eid = kui_ui::eid_hash(kb.id_str);

    handle_events(kb, ui, base_eid, now);

    var any_motion = false;
    for i in 0..kb.caps.len {
        if motion_tick(kb.caps[i].motion, now) { any_motion = true; }
    }
    let text_fading = !reduced && kb.last_added_len > 0 && ((now - kb.last_input_secs) as f32) < FADE_SECS;
    if any_motion || text_fading || (!reduced && kb.value.len > 0) {
        ui.request_animation_frame();
    }

    let vw = max(320.0, min(522.0, ui.viewport_w - 48.0));
    let metrics = metrics_new(vw, kb.max_span);

    var board = kui_ui::div(ui)
        .w_full()
        .flex_col()
        .gap(metrics.gap_px)
        .p(metrics.pad_px)
        .bg(pal.shell)
        .rounded(radius)
        .border_1()
        .border_color(pal.rim)
        .shadow(kui_ui::box_shadow(kgpui::black().opacity(0.08), kui_ui::point(0.0, 1.0), 2.0));

    for r in kb.rows {
        var row_el = kui_ui::div(ui)
            .w_full()
            .flex_row()
            .justify_center()
            .gap(metrics.gap_px);
        for ci in r.start..r.end {
            row_el = row_el.child(render_cap(kb, ci, metrics, pal, base_eid, ui, now, reduced));
        }
        board = board.child(row_el);
    }

    var root = kui_ui::div(ui)
        .id_u64(base_eid)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Keyboard", "键盘"))
        .w_full()
        .max_w(546.0)
        .flex_col()
        .gap(20.0);

    if kb.show_output {
        root = root.child(render_output(kb, metrics, ui, now, reduced));
    }
    root.child(board)
}

var g_kb: KeycapKeyboard = KeycapKeyboard {};
var g_kb_inited: bool = false;

fn demo(ui: kui_ui::Ui&) -> kui_ui::El {
    let p = kui::paint_get();
    let radius = kui::surface_radius();
    let sid = kui_ui::eid_hash("demo:keycap-keyboard");
    let compact_id = kui_ui::eid_hash("keycap-layout-compact");
    let letters_id = kui_ui::eid_hash("keycap-layout-letters");

    if !g_kb_inited {
        g_kb = new("keycap-keyboard");
        g_kb_inited = true;
    }

    var layout_idx: i64 = 0;
    {
        let r .= ui.state_of(sid);
        if r.initialized {
            layout_idx = r.int_val & 1;
        }
    }

    if ui.was_clicked(compact_id) && layout_idx != 0 {
        layout_idx = 0;
        rebuild_layout(g_kb, KeycapLayout.Compact);
    } else if ui.was_clicked(letters_id) && layout_idx != 1 {
        layout_idx = 1;
        rebuild_layout(g_kb, KeycapLayout.Letters);
    }

    let kb_el = g_kb.render(ui);

    {
        let r .= ui.state_of(sid);
        r.initialized = true;
        r.int_val = layout_idx;
    }

    let compact_lbl = kui::tr(ui, "Compact", "完整");
    let letters_lbl = kui::tr(ui, "Letters", "字母");

    var btn0 = kui_ui::div(ui)
        .id_u64(compact_id)
        .role(kgpui::Role.Button)
        .aria_label(compact_lbl)
        .tab_index(0)
        .selected(layout_idx == 0)
        .flex_1()
        .min_w(0.0)
        .h(30.0)
        .rounded(max(4.0, radius - 2.0))
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus);
    if layout_idx == 0 { btn0 = btn0.bg(p.panel).shadow_sm(); } else { btn0 = btn0.bg(kgpui::transparent_black()).hover_bg(p.hover); }
    btn0 = btn0.child(
        kui_ui::text_el(ui, compact_lbl)
            .text_size(12.5)
            .font_weight(if layout_idx == 0 { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
            .text_color(if layout_idx == 0 { p.ink } else { p.secondary })
            .whitespace_nowrap()
    );

    var btn1 = kui_ui::div(ui)
        .id_u64(letters_id)
        .role(kgpui::Role.Button)
        .aria_label(letters_lbl)
        .tab_index(0)
        .selected(layout_idx == 1)
        .flex_1()
        .min_w(0.0)
        .h(30.0)
        .rounded(max(4.0, radius - 2.0))
        .flex_row()
        .items_center()
        .justify_center()
        .cursor_pointer()
        .focus_ring(p.focus);
    if layout_idx == 1 { btn1 = btn1.bg(p.panel).shadow_sm(); } else { btn1 = btn1.bg(kgpui::transparent_black()).hover_bg(p.hover); }
    btn1 = btn1.child(
        kui_ui::text_el(ui, letters_lbl)
            .text_size(12.5)
            .font_weight(if layout_idx == 1 { kui_ui::FontWeight.Medium } else { kui_ui::FontWeight.Regular })
            .text_color(if layout_idx == 1 { p.ink } else { p.secondary })
            .whitespace_nowrap()
    );

    let seg = kui_ui::div(ui)
        .role(kgpui::Role.Group)
        .aria_label(kui::tr(ui, "Keyboard layout", "键盘布局"))
        .w(180.0)
        .p(3.0)
        .rounded(radius)
        .bg(p.tray)
        .border_1()
        .border_color(p.line)
        .flex_row()
        .items_center()
        .gap(2.0)
        .child(btn0)
        .child(btn1);

    kui_ui::div(ui)
        .w_full()
        .h_full()
        .px_pad(16.0)
        .py_pad(28.0)
        .bg(p.stage)
        .flex_col()
        .items_center()
        .justify_center()
        .gap(18.0)
        .child(kb_el)
        .child(seg)
}
