// Compact action surfaces, Paint palette, and face builders shared across KUI controls.
// Exact 1:1 port of KUI registry/src/primitives/family.rs.

namespace kui;

import std;
import math;

import engine.color;
import engine.geom;
import engine.motion;
import engine.style;
import engine.text;
import engine.state;
import engine.element;
import foundation.tokens;
import foundation.theme;

enum Tone {
    Surface,
    Primary,
    Muted,
    Danger,
    Success,
    Clear,
}

struct Paint {
    stage: kgpui::Hsla,
    panel: kgpui::Hsla,
    tray: kgpui::Hsla,
    hover: kgpui::Hsla,
    ink: kgpui::Hsla,
    secondary: kgpui::Hsla,
    faint: kgpui::Hsla,
    line: kgpui::Hsla,
    bright: kgpui::Hsla,
    focus: kgpui::Hsla,
    inverse: kgpui::Hsla,
    neutral_inverse: kgpui::Hsla,
    accent: AccentPalette,
    danger: kgpui::Hsla,
    success: kgpui::Hsla,
}

fn paint_for_mode(mode: ThemeMode) -> Paint {
    let dark = mode == ThemeMode.Dark;
    if dark {
        return Paint {
            stage: kui_ui::rgb(0x242424),
            panel: kui_ui::rgb(0x191919),
            tray: kui_ui::rgb(0x303030),
            hover: kui_ui::rgb(0x353535),
            ink: kui_ui::rgb(0xf2f2f2),
            secondary: kui_ui::rgb(0xb5b5b5),
            faint: kui_ui::rgb(0x898989),
            line: kui_ui::rgb(0x2b2b2b),
            bright: kui_ui::rgb(0xf2f2f2),
            focus: kui_ui::rgb(0xf2f2f2),
            inverse: kui_ui::rgb(0x141414),
            neutral_inverse: kui_ui::rgb(0x141414),
            accent: accent_neutral(),
            danger: kui_ui::rgb(0xff746f),
            success: kui_ui::rgb(0x53d986),
        };
    }
    Paint {
        stage: kui_ui::rgb(0xf5f5f5),
        panel: kui_ui::rgb(0xffffff),
        tray: kui_ui::rgb(0xffffff),
        hover: kui_ui::rgb(0xe9e9e9),
        ink: kui_ui::rgb(0x1a1a1a),
        secondary: kui_ui::rgb(0x575757),
        faint: kui_ui::rgb(0x747474),
        line: kui_ui::rgb(0xe2e2e2),
        bright: kui_ui::rgb(0x181818),
        focus: kui_ui::rgb(0x181818),
        inverse: kui_ui::rgb(0xfafafa),
        neutral_inverse: kui_ui::rgb(0xfafafa),
        accent: accent_neutral(),
        danger: kui_ui::rgb(0xbd302c),
        success: kui_ui::rgb(0x008039),
    }
}

fn paint_for_theme(theme: const Theme&) -> Paint {
    var p = paint_for_mode(theme.mode);
    let tint = theme.accent.for_mode(theme.mode);
    if tint.is_transparent() { return p; }
    p.accent = theme.accent;
    p.bright = p.bright.blend(tint);
    p.focus = theme.tokens.colors.focus_outline;
    p.inverse = p.accent.on_fill(p.bright, p.neutral_inverse);
    p.hover = p.hover.blend(tint.opacity(0.12));
    p
}

fn paint_get() -> Paint {
    paint_for_theme(theme_global())
}

fn primary_hover(p: Paint, strength: f32) -> kgpui::Hsla {
    p.bright.blend(p.accent.hover_tint(p.bright, p.inverse, strength).opacity(strength))
}

fn tone_colors(p: Paint, t: Tone) -> kgpui::Hsla, kgpui::Hsla {
    match t {
        Primary => { return p.bright, p.inverse; },
        Success => { return p.panel.blend(p.success.opacity(0.10)), p.ink; },
        Muted => { return p.secondary, p.neutral_inverse; },
        Clear => { return kgpui::transparent_black(), p.ink; },
        _ => { return p.panel, p.ink; },
    }
}

fn disabled_motion() -> bool {
    theme_global().reduced_motion
}

fn face(ui: kui_ui::Ui&, id: const u8[:], name: const u8[:], height: f32, r: f32, t: Tone) -> kui_ui::El {
    let p = paint_get();
    let bg, fg = tone_colors(p, t);
    let ring = theme_global().tokens.colors.focus_outline;
    var el = kui_ui::div(ui)
        .id(id)
        .aria_label(name)
        .role(kgpui::Role.Button)
        .tab_index(0)
        .h(height)
        .flex_none()
        .flex_row()
        .items_center()
        .justify_center()
        .gap(8.0)
        .rounded(r)
        .bg(bg)
        .text_color(fg)
        .text_size(14.0)
        .line_height(19.6)
        .font_medium()
        .whitespace_nowrap()
        .cursor_pointer()
        .focus_ring(ring);
    if t == Tone.Danger { el = el.border_1().border_color(p.danger.opacity(0.42)); }
    if t == Tone.Success { el = el.border_1().border_color(p.success.opacity(0.40)); }
    el
}

// family.rs measure() reserves the medium-weight advance minus 1% em per scalar.
fn label_advance(label: const u8[:], size: f32) -> f32 {
    var count: i64 = 0;
    for b in label { if (b & 0xc0) != 0x80 { count += 1; } }
    let w = kui_ui::measure_text_width(label, size, kui_ui::FontFamily.Sans, kui_ui::FontWeight.Medium);
    max(0.0, w - size * 0.01 * count)
}

// The hit box follows the width spring. Only the inner face scales on press.
fn control_width(ui: kui_ui::Ui&, eid: u64, target: f32, seconds: f32, rm: bool) -> f32 {
    let st .= ui.state_of(kui_ui::eid_child(eid, "face-width"));
    if !st.initialized {
        st.primary_slide.reset(target);
        st.initialized = true;
    }
    if seconds > 0.0 { st.primary_slide.duration(target, seconds, rm); }
    else { st.primary_slide.set(target, rm); }
    let value, active = st.primary_slide.value(rm);
    if active { ui.request_animation_frame(); }
    max(0.0, value)
}

// Both phases share a single measured slot, so old lettering never pushes the icon.
fn control_lettering(ui: kui_ui::Ui&, old: const u8[:], label: const u8[:], size: f32,
                     ink: kgpui::Hsla, width: f32, age: f32) -> kui_ui::El {
    let elapsed = if old == label { 1.0 } else { age };
    let incoming = kui_ui::ease(elapsed / 0.16);
    var slot = kui_ui::div(ui).relative().w(width).h(size * 1.4).flex_none().flex_col();
    if elapsed < 0.10 {
        slot = slot.child(kui_ui::text_el(ui, old).absolute().inset_0()
            .text_center().whitespace_nowrap().font_medium().text_size(size)
            .text_color(ink.opacity(1.0 - kui_ui::standard_ease(elapsed / 0.10))));
    }
    slot.child(kui_ui::text_el(ui, label).w_full().top(2.0 * (1.0 - incoming))
        .text_center().whitespace_nowrap().font_medium().text_size(size).text_color(ink.opacity(incoming)))
}

struct LetterRun {
    start: i64,
    end: i64,
    x: f32,
}

fn letter_runs(s: const u8[:], size: f32, w: f32) -> LetterRun[..256] {
    var runs: LetterRun[..256] = [];
    var x = (w-kui_ui::measure_text_width(s,size,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium))*0.5;
    var i = 0;
    while i < s.len {
        let _,end = kui_ui::utf8_next(s,i);
        runs.push(LetterRun { start: i,end: end,x: x });
        x += kui_ui::measure_text_width(s[i..end],size,kui_ui::FontFamily.Sans,kui_ui::FontWeight.Medium);
        i = end;
    }
    runs
}

fn paint_letter(ui: kui_ui::Ui&, layer: kui_ui::El, text: const u8[:], x: f32, y: f32,
    alpha: f32, blur: f32, size: f32, ink: kgpui::Hsla) -> kui_ui::El {
    if alpha < 0.001 { return layer; }
    let taps = if blur > 0.22 { 5 } else { 1 };
    var out = layer;
    let dx: f32[5] = [0.0,-0.7,0.7,0.0,0.0];
    let dy: f32[5] = [0.0,0.0,0.0,-0.7,0.7];
    for j in 0..taps {
        out = out.child(kui_ui::text_el(ui,text).absolute().left(x+dx[j]*blur).top(y+dy[j]*blur)
            .text_size(size).font_medium().whitespace_nowrap().text_color(ink.opacity(if taps == 5 { alpha/4.3 } else { alpha })));
    }
    out
}

// Match repeated characters in order, using the same LCS tie break as family.rs.
fn matched_lettering(ui: kui_ui::Ui&, old: const u8[:], label: const u8[:], size: f32,
    ink: kgpui::Hsla, w: f32, age: f32) -> kui_ui::El {
    if old == label || age >= 0.48 || old.len >= 256 || label.len >= 256 {
        return control_lettering(ui,old,label,size,ink,w,age);
    }
    let left = letter_runs(old,size,w);
    let right = letter_runs(label,size,w);
    let stride = right.len+1;
    var lcs: i64[>..] = [];
    lcs.resize((left.len+1)*stride,0);
    for a in 0..left.len {
        let i = left.len-a-1;
        let l = left[i];
        for b in 0..right.len {
            let j = right.len-b-1;
            let r = right[j];
            let k = i*stride+j;
            lcs[k] = if old[l.start..l.end] == label[r.start..r.end] { 1+lcs[k+stride+1] }
                else { max(lcs[k+stride],lcs[k+1]) };
        }
    }
    var slot = kui_ui::div(ui).relative().w(w).h(size*1.4).flex_none();
    let fade = kui_ui::standard_ease(age/0.16);
    let layout = 1.0-(1.0+12.47*age)*exp(-12.47*age);
    var i = 0;
    var j = 0;
    var order = 0;
    while i < left.len || j < right.len {
        if i < left.len && j < right.len {
            let a = left[i];
            let b = right[j];
            if old[a.start..a.end] == label[b.start..b.end] {
                slot = paint_letter(ui,slot,old[a.start..a.end],a.x+(b.x-a.x)*layout,0.0,1.0,0.0,size,ink);
                i += 1;
                j += 1;
                continue;
            }
        }
        let k = i*stride+j;
        if j == right.len || (i < left.len && lcs[k+stride] >= lcs[k+1]) {
            let a = left[i];
            slot = paint_letter(ui,slot,old[a.start..a.end],a.x,-3.0*fade,1.0-fade,2.0*fade,size,ink);
            i += 1;
        } else {
            let b = right[j];
            let t = kui_ui::ease((age-min(0.1,(order as f32)*0.016))/0.24);
            slot = paint_letter(ui,slot,label[b.start..b.end],b.x,4.0*(1.0-t),t,2.0*(1.0-t),size,ink);
            j += 1;
            order += 1;
        }
    }
    slot
}
