// KUI Engine — Color helpers layered directly on official kense-labs/KGPUI (`kgpui`).
// All color types (`kgpui::Hsla`, `kgpui::Rgba`, `kgpui::Color`, `kgpui::QuadColor`)
// and core operations (`hsla`, `white`, `black`, `transparent_black`, `opacity`, `blend`,
// `with_alpha`, `to_rgb`, `to_hsla`, `parse_rgba`) come directly from official `kgpui`.

namespace kui_ui;

import std;
import math;
import kgpui;

fn clamp01(v: f32) -> f32 {
    if v < 0.0 { return 0.0; }
    if v > 1.0 { return 1.0; }
    v
}

fn clampf(v: f32, lo: f32, hi: f32) -> f32 {
    if v < lo { return lo; }
    if v > hi { return hi; }
    v
}

// Convert packed 0xRRGGBB hex to official `kgpui::Hsla` via `kgpui::rgb(...).to_hsla()`.
fn rgb(hex: u32) -> kgpui::Hsla {
    kgpui::rgb(hex).to_hsla()
}

// Convert packed 0xRRGGBBAA hex to official `kgpui::Hsla` via `kgpui::rgba(...).to_hsla()`.
fn rgba(hex: u32) -> kgpui::Hsla {
    kgpui::rgba(hex).to_hsla()
}

fn hsla(h: f32, s: f32, l: f32, a: f32 = 1.0) -> kgpui::Hsla {
    kgpui::hsla(h, s, l, a)
}

fn black() -> kgpui::Hsla { kgpui::black() }
fn white() -> kgpui::Hsla { kgpui::white() }
fn transparent_black() -> kgpui::Hsla { kgpui::transparent_black() }

fn to_rgba(c: kgpui::Hsla) -> kgpui::QuadColor {
    kgpui::color_channels(c)
}

fn rgba_to_hsla(c: kgpui::QuadColor) -> kgpui::Hsla {
    c.to_hsla()
}

fn rgba_to_hsla(c: kgpui::Rgba) -> kgpui::Hsla {
    c.to_hsla()
}

fn alpha(c: kgpui::Hsla, a: f32) -> kgpui::Hsla {
    c.with_alpha(a)
}

// Premultiplied RGBA linear interpolation (exact match with KUI pro_mix_color).
fn mix_color(from: kgpui::Hsla, to: kgpui::Hsla, t_in: f32) -> kgpui::Hsla {
    let t = clamp01(t_in);
    if t <= 0.001 { return from; }
    if t >= 0.999 { return to; }
    let a = kgpui::color_channels(from);
    let b = kgpui::color_channels(to);
    let inv = 1.0 - t;
    let out_a = a.a * inv + b.a * t;
    if out_a <= 0.00001 { return kgpui::transparent_black(); }
    let r = (a.r * a.a * inv + b.r * b.a * t) / out_a;
    let g = (a.g * a.a * inv + b.g * b.a * t) / out_a;
    let bl = (a.b * a.a * inv + b.b * b.a * t) / out_a;
    kgpui::QuadColor { r: clamp01(r), g: clamp01(g), b: clamp01(bl), a: clamp01(out_a) }.to_hsla()
}

fn srgb_linear(c: f32) -> f32 {
    if c <= 0.04045 { return c / 12.92; }
    pow((c + 0.055) / 1.055, 2.4 as f32)
}

// WCAG 2.1 relative luminance.
fn luminance(c: kgpui::Hsla) -> f32 {
    let rg = kgpui::color_channels(c);
    srgb_linear(rg.r) * 0.2126 + srgb_linear(rg.g) * 0.7152 + srgb_linear(rg.b) * 0.0722
}

// WCAG 2.1 contrast ratio in [1.0, 21.0].
fn contrast(a: kgpui::Hsla, b: kgpui::Hsla) -> f32 {
    let x = luminance(a);
    let y = luminance(b);
    (max(x, y) + 0.05) / (min(x, y) + 0.05)
}

fn to_hex_rgb(c: kgpui::Hsla) -> u32 {
    let rg = c.to_rgb();
    let r = rg.ink.r as u32;
    let g = rg.ink.g as u32;
    let b = rg.ink.b as u32;
    (r << 16) | (g << 8) | b
}

fn to_u8_rgba(c: kgpui::Hsla) -> u8[4] {
    let rg = c.to_rgb();
    [rg.ink.r, rg.ink.g, rg.ink.b, (clamp01(rg.alpha) * 255.0 + 0.5) as u8]
}

fn hsla_eq(a: kgpui::Hsla, b: kgpui::Hsla) -> bool {
    abs(a.h - b.h) < 0.001 && abs(a.s - b.s) < 0.001 && abs(a.l - b.l) < 0.001 && abs(a.a - b.a) < 0.001
}

// Parse #rgb, #rgba, #rrggbb, or #rrggbbaa via official `kgpui::parse_rgba`.
fn parse_hex(s: const u8[:]) -> kgpui::Hsla, bool {
    if s.len == 0 { return kgpui::transparent_black(), false; }
    if s[0] == '#' {
        let rg, ok = kgpui::parse_rgba(s);
        if ok { return rg.to_hsla(), true; }
        return kgpui::transparent_black(), false;
    }
    var buf: u8[>..] = [];
    buf.push('#');
    buf.append(s);
    let rg, ok = kgpui::parse_rgba(buf);
    if ok { return rg.to_hsla(), true; }
    return kgpui::transparent_black(), false;
}

// Convert HSV (h in 0..360, s in 0..1, v in 0..1) to official `kgpui::Hsla`.
fn hsv_to_hsla(h_deg: f32, s: f32, v: f32, a: f32 = 1.0) -> kgpui::Hsla {
    let h = ((h_deg % 360.0) + 360.0) % 360.0;
    let c = clamp01(v) * clamp01(s);
    let x = c * (1.0 - abs((h / 60.0) % 2.0 - 1.0));
    let m = clamp01(v) - c;
    var r: f32 = 0.0;
    var g: f32 = 0.0;
    var b: f32 = 0.0;
    if h < 60.0 { r = c; g = x; }
    else if h < 120.0 { r = x; g = c; }
    else if h < 180.0 { g = c; b = x; }
    else if h < 240.0 { g = x; b = c; }
    else if h < 300.0 { r = x; b = c; }
    else { r = c; b = x; }
    kgpui::QuadColor { r: r + m, g: g + m, b: b + m, a: clamp01(a) }.to_hsla()
}

fn hsla_to_hsv(color: kgpui::Hsla) -> f32, f32, f32 {
    let rg = kgpui::color_channels(color);
    let mx = max(rg.r, max(rg.g, rg.b));
    let mn = min(rg.r, min(rg.g, rg.b));
    let d = mx - mn;
    var h: f32 = 0.0;
    if d > 0.00001 {
        if mx == rg.r { h = 60.0 * (((rg.g - rg.b) / d) % 6.0); }
        else if mx == rg.g { h = 60.0 * ((rg.b - rg.r) / d + 2.0); }
        else { h = 60.0 * ((rg.r - rg.g) / d + 4.0); }
        if h < 0.0 { h += 360.0; }
    }
    let s = if mx > 0.00001 { d / mx } else { 0.0 };
    return h, s, mx;
}
