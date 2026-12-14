// KUI Engine — Geometry helpers backed directly by official kense-labs/KGPUI (`kgpui`).
// Uses official `kgpui::Point`, `kgpui::Size`, `kgpui::Rect`, `kgpui::CornerRadii`,
// `kgpui::BorderWidths`, `kgpui::BoxShadow`, `kgpui::fitted_corners`, and `kgpui::intersection`.

namespace kui_ui;

import std;
import kgpui;
import .color;

struct Bounds {
    origin: kgpui::Point = kgpui::Point { .. },
    size: kgpui::Size = kgpui::Size { .. },
}

fn px(v: f32) -> f32 { v }
fn point(x: f32, y: f32) -> kgpui::Point { kgpui::Point { x: x, y: y } }
fn size2d(w: f32, h: f32) -> kgpui::Size { kgpui::Size { width: w, height: h } }
fn bounds(x: f32, y: f32, w: f32, h: f32) -> Bounds {
    Bounds { origin: kgpui::Point { x: x, y: y }, size: kgpui::Size { width: w, height: h } }
}

fn to_rect(b: Bounds) -> kgpui::Rect {
    kgpui::Rect { x: b.origin.x, y: b.origin.y, w: b.size.width, h: b.size.height }
}

fn from_rect(r: kgpui::Rect) -> Bounds {
    bounds(r.x, r.y, r.w, r.h)
}

fn corners_all(r: f32) -> kgpui::CornerRadii {
    kgpui::uniform_corners(r)
}

fn edges_all(v: f32) -> kgpui::BorderWidths {
    kgpui::uniform_border(v)
}

fn edges_xy(x: f32, y: f32) -> kgpui::BorderWidths {
    kgpui::BorderWidths { top: y, right: x, bottom: y, left: x }
}

fn left(b: Bounds) -> f32 { b.origin.x }
fn top(b: Bounds) -> f32 { b.origin.y }
fn right(b: Bounds) -> f32 { b.origin.x + b.size.width }
fn bottom(b: Bounds) -> f32 { b.origin.y + b.size.height }
fn center(b: Bounds) -> kgpui::Point {
    kgpui::Point { x: b.origin.x + b.size.width * 0.5, y: b.origin.y + b.size.height * 0.5 }
}

fn contains(b: Bounds, p: kgpui::Point) -> bool {
    kgpui::inside(to_rect(b), p.x, p.y)
}

fn intersect(a: Bounds, b: Bounds) -> Bounds {
    from_rect(kgpui::intersection(to_rect(a), to_rect(b)))
}

fn inset(b: Bounds, amount: f32) -> Bounds {
    bounds(
        b.origin.x + amount,
        b.origin.y + amount,
        max(0.0, b.size.width - amount * 2.0),
        max(0.0, b.size.height - amount * 2.0),
    )
}

// Clamp corner radii to half the shorter dimension via official `kgpui::fitted_corners`.
fn clamp_radii(c: kgpui::CornerRadii, sz: kgpui::Size) -> kgpui::CornerRadii {
    let safe = kgpui::CornerRadii {
        top_left: max(0.0, c.top_left),
        top_right: max(0.0, c.top_right),
        bottom_right: max(0.0, c.bottom_right),
        bottom_left: max(0.0, c.bottom_left),
    };
    safe.fitted_corners(kgpui::Rect { x: 0.0, y: 0.0, w: max(0.0, sz.width), h: max(0.0, sz.height) })
}

// Construct an official `kgpui::BoxShadow` from a `kgpui::Hsla` color.
fn box_shadow(color: kgpui::Hsla, offset: kgpui::Point, blur_radius: f32, spread_radius: f32 = 0.0, inset_shadow: bool = false) -> kgpui::BoxShadow {
    let rg = color.to_rgb();
    kgpui::BoxShadow {
        offset: offset,
        blur_radius: max(0.0, blur_radius),
        spread_radius: spread_radius,
        ink: rg.ink,
        opacity: clamp01(rg.alpha),
        inset: inset_shadow,
    }
}

fn shadow_color_hsla(s: kgpui::BoxShadow) -> kgpui::Hsla {
    kgpui::rgba(s.ink, clamp01(s.opacity)).to_hsla()
}

fn shadow_sm_token(dark: bool) -> kgpui::BoxShadow {
    kgpui::BoxShadow {
        offset: kgpui::Point { x: 0.0, y: 1.0 },
        blur_radius: 3.0,
        spread_radius: 0.0,
        ink: kgpui::gray(0),
        opacity: if dark { 0.32 } else { 0.10 },
        inset: false,
    }
}

fn shadow_md_token(dark: bool) -> kgpui::BoxShadow {
    kgpui::BoxShadow {
        offset: kgpui::Point { x: 0.0, y: 4.0 },
        blur_radius: 12.0,
        spread_radius: -2.0,
        ink: kgpui::gray(0),
        opacity: if dark { 0.42 } else { 0.14 },
        inset: false,
    }
}

fn shadow_lg_token(dark: bool) -> kgpui::BoxShadow {
    kgpui::BoxShadow {
        offset: kgpui::Point { x: 0.0, y: 10.0 },
        blur_radius: 26.0,
        spread_radius: -4.0,
        ink: kgpui::gray(0),
        opacity: if dark { 0.52 } else { 0.18 },
        inset: false,
    }
}
