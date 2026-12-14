// KUI Engine — Device-independent GPU DrawList command buffer emitted from official `kgpui::Tree` layout.
// Shared identically across:
//   1. Native Desktop SDL3 GPU backend (`gpu.k`, Metal/Vulkan/D3D12) + official `kgpui.desktop`
//   2. Headless GPU PNG screenshot backend (`gpu.k`, `gfx::open_headless`)
//   3. Pure-K CPU headless TestApp inspection (`host.k`) + official `kgpui::Semantics`
//   4. WebAssembly / browser Canvas2D bridge (`wasm_bridge.k`) + official `kgpui.browser`

namespace kui_ui;

import std;
import kgpui;
import .color;
import .geom;
import .style;

enum DrawOpKind {
    Quad,
    Shadow,
    RadialGlow,
    Raster,
    TriRange,
    Text,
    ClipPush,
    ClipPop,
}

struct RadialGlowCmd {
    cx: f32,
    cy: f32,
    rx: f32,
    ry: f32,
    compact_falloff: bool = false,
    color: kgpui::Hsla,
    opacity: f32 = 1.0,
}

struct RasterCmd {
    rect: Bounds,
    width: i32,
    height: i32,
    offset: i64,
    opacity: f32,
}

struct QuadCmd {
    rect: Bounds,
    corners: kgpui::CornerRadii,
    fill: kgpui::Hsla,
    fill_end: kgpui::Hsla = kgpui::Hsla { .. },
    gradient_angle: f32 = 0.0,
    has_gradient: bool = false,
    smooth_gradient: bool = false,
    border_widths: kgpui::BorderWidths = kgpui::BorderWidths { .. },
    border_color: kgpui::Hsla = kgpui::Hsla { .. },
    opacity: f32 = 1.0,
}

struct ShadowCmd {
    rect: Bounds,
    corners: kgpui::CornerRadii,
    shadow: kgpui::BoxShadow,
    opacity: f32 = 1.0,
}

// Single colored 2D triangle vertex for anti-aliased vector paths, icons, and charts.
struct PathVertex {
    x: f32,
    y: f32,
    r: f32,
    g: f32,
    b: f32,
    a: f32,
}

struct TriRangeCmd {
    first_vertex: i32,
    vertex_count: i32,
}

struct TextCmd {
    x: f32,
    y: f32,
    max_width: f32,
    text_offset: i32,
    text_len: i32,
    color: kgpui::Hsla,
    size: f32,
    line_height: f32,
    weight: FontWeight,
    family: FontFamily,
    align: TextAlign,
    truncate: bool,
    nowrap: bool,
}

struct DrawOp {
    kind: DrawOpKind,
    index: i32,
    clip: Bounds = Bounds {},
    clip_radii: kgpui::CornerRadii = kgpui::CornerRadii { .. },
}

root struct DrawList {
    ops: DrawOp[>..] = [],
    quads: QuadCmd[>..] = [],
    shadows: ShadowCmd[>..] = [],
    glows: RadialGlowCmd[>..] = [],
    rasters: RasterCmd[>..] = [],
    pixels: u8[>..] = [],
    tri_ranges: TriRangeCmd[>..] = [],
    vertices: PathVertex[>..] = [],
    texts: TextCmd[>..] = [],
    text_buf: u8[>..] = [],
    viewport_w: f32 = 720.0,
    viewport_h: f32 = 420.0,
    clear_color: kgpui::Hsla = kgpui::Hsla { h: 0.0, s: 0.0, l: 1.0, a: 1.0 },
}

fn clear_drawlist(dl: DrawList&) {
    dl.ops.resize(0);
    dl.quads.resize(0);
    dl.shadows.resize(0);
    dl.glows.resize(0);
    dl.rasters.resize(0);
    dl.pixels.resize(0);
    dl.tri_ranges.resize(0);
    dl.vertices.resize(0);
    dl.texts.resize(0);
    dl.text_buf.resize(0);
}

fn push_quad(dl: DrawList&, q: QuadCmd) {
    let idx = dl.quads.len as i32;
    dl.quads.push(q);
    dl.ops.push(DrawOp { kind: DrawOpKind.Quad, index: idx, .. });
}

fn push_shadow(dl: DrawList&, s: ShadowCmd) {
    let idx = dl.shadows.len as i32;
    dl.shadows.push(s);
    dl.ops.push(DrawOp { kind: DrawOpKind.Shadow, index: idx, .. });
}

fn push_radial_glow(dl: DrawList&, g: RadialGlowCmd) {
    let idx = dl.glows.len as i32;
    dl.glows.push(g);
    dl.ops.push(DrawOp { kind: DrawOpKind.RadialGlow, index: idx, .. });
}

fn push_clip(dl: DrawList&, clip: Bounds) {
    dl.ops.push(DrawOp { kind: DrawOpKind.ClipPush, index: 0, clip: clip, .. });
}

fn push_clip_rounded(dl: DrawList&, clip: Bounds, radii: kgpui::CornerRadii) {
    dl.ops.push(DrawOp { kind: DrawOpKind.ClipPush, index: 0, clip: clip, clip_radii: radii });
}

fn pop_clip(dl: DrawList&) {
    dl.ops.push(DrawOp { kind: DrawOpKind.ClipPop, index: 0, .. });
}

fn push_text(
    dl: DrawList&,
    x: f32,
    y: f32,
    max_width: f32,
    content: const u8[:],
    color: kgpui::Hsla,
    size: f32,
    line_height: f32,
    weight: FontWeight,
    family: FontFamily,
    align: TextAlign,
    truncate: bool,
    nowrap: bool,
) {
    if content.len == 0 { return; }
    let off = dl.text_buf.len as i32;
    dl.text_buf.append(content);
    let idx = dl.texts.len as i32;
    dl.texts.push(TextCmd {
        x: x,
        y: y,
        max_width: max_width,
        text_offset: off,
        text_len: content.len as i32,
        color: color,
        size: size,
        line_height: line_height,
        weight: weight,
        family: family,
        align: align,
        truncate: truncate,
        nowrap: nowrap,
    });
    dl.ops.push(DrawOp { kind: DrawOpKind.Text, index: idx, .. });
}

fn begin_tris(dl: DrawList&) -> i32 {
    dl.vertices.len as i32
}

fn emit_tri(
    dl: DrawList&,
    x0: f32, y0: f32,
    x1: f32, y1: f32,
    x2: f32, y2: f32,
    c: kgpui::QuadColor,
) {
    dl.vertices.push(PathVertex { x: x0, y: y0, r: c.r, g: c.g, b: c.b, a: c.a });
    dl.vertices.push(PathVertex { x: x1, y: y1, r: c.r, g: c.g, b: c.b, a: c.a });
    dl.vertices.push(PathVertex { x: x2, y: y2, r: c.r, g: c.g, b: c.b, a: c.a });
}

fn end_tris(dl: DrawList&, start_vertex: i32) {
    let count = (dl.vertices.len as i32) - start_vertex;
    if count <= 0 { return; }
    let idx = dl.tri_ranges.len as i32;
    dl.tri_ranges.push(TriRangeCmd { first_vertex: start_vertex, vertex_count: count });
    dl.ops.push(DrawOp { kind: DrawOpKind.TriRange, index: idx, .. });
}

fn text_slice(dl: const DrawList&, cmd: TextCmd) -> const u8[:] {
    let lo = cmd.text_offset as i64;
    let hi = (cmd.text_offset + cmd.text_len) as i64;
    dl.text_buf[lo..hi]
}
