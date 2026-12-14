// Continuous premultiplied Oklab color transitions.
// Exact 1:1 port of KUI registry/src/primitives/color_motion.rs.

namespace kui;

import math;
import engine.color;
import engine.motion;

struct Oklab {
    l: f64,
    a: f64,
    b: f64,
    alpha: f64,
}

fn srgb_to_lin64(v: f32) -> f64 {
    let x = v as f64;
    if x <= 0.04045 { return x / 12.92; }
    pow((x + 0.055) / 1.055, 2.4)
}

fn lin64_to_srgb(v: f64) -> f32 {
    if v <= 0.0031308 { return (v * 12.92) as f32; }
    (1.055 * pow(v, 1.0 / 2.4) - 0.055) as f32
}

fn hsla_to_oklab(c: kgpui::Hsla) -> Oklab {
    let rg = kgpui::color_channels(c);
    let r = srgb_to_lin64(rg.r);
    let g = srgb_to_lin64(rg.g);
    let b = srgb_to_lin64(rg.b);
    let l = cbrt(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b);
    let m = cbrt(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b);
    let s = cbrt(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b);
    Oklab {
        l: 0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
        a: 1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
        b: 0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s,
        alpha: rg.a,
    }
}

fn oklab_mix(a_c: kgpui::Hsla, b_c: kgpui::Hsla, t: f64) -> kgpui::Hsla {
    if t <= 0.0 { return a_c; }
    if t >= 1.0 { return b_c; }
    let a = hsla_to_oklab(a_c);
    let b = hsla_to_oklab(b_c);
    let alpha = a.alpha + (b.alpha - a.alpha) * t;
    if alpha <= 0.00001 { return kgpui::transparent_black(); }
    let v0 = (a.l * a.alpha * (1.0 - t) + b.l * b.alpha * t) / alpha;
    let v1 = (a.a * a.alpha * (1.0 - t) + b.a * b.alpha * t) / alpha;
    let v2 = (a.b * a.alpha * (1.0 - t) + b.b * b.alpha * t) / alpha;
    let l_ = v0 + 0.3963377774 * v1 + 0.2158037573 * v2;
    let m_ = v0 - 0.1055613458 * v1 - 0.0638541728 * v2;
    let s_ = v0 - 0.0894841775 * v1 - 1.2914855480 * v2;
    let l = l_ * l_ * l_;
    let m = m_ * m_ * m_;
    let s = s_ * s_ * s_;
    kui_ui::rgba_to_hsla(kgpui::QuadColor {
        r: kui_ui::clamp01(lin64_to_srgb(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s)),
        g: kui_ui::clamp01(lin64_to_srgb(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s)),
        b: kui_ui::clamp01(lin64_to_srgb(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)),
        a: alpha as f32,
    })
}

struct ColorFade {
    from: kgpui::Hsla,
    to: kgpui::Hsla,
    at_secs: f64,
}

fn color_fade_new(c: kgpui::Hsla) -> ColorFade {
    ColorFade { from: c, to: c, at_secs: kui_ui::now_secs() }
}

fn fade_value(f: ColorFade, now: f64, seconds: f32) -> kgpui::Hsla, bool {
    if kui_ui::hsla_eq(f.from, f.to) || seconds <= 0.0 { return f.to, false; }
    let t = kui_ui::clamp01(((now - f.at_secs) as f32) / seconds);
    return oklab_mix(f.from, f.to, kui_ui::standard_ease(t)), t < 1.0;
}

fn fade_retarget(f: ColorFade&, to: kgpui::Hsla, now: f64, seconds: f32) -> kgpui::Hsla, bool {
    if !kui_ui::hsla_eq(f.to, to) {
        let cur, _ = fade_value(f, now, seconds);
        f.from = cur;
        f.to = to;
        f.at_secs = now;
    }
    return fade_value(f, now, seconds);
}
