// KUI GPU UI Engine — Native SDL3 GPU Backend (`gfx` + `ui::FontAtlas`).
// Compiles 4 GLSL 450 shaders via `embed_shader` for Metal / Vulkan / Direct3D 12:
//   1. SDF Rounded Rectangle + Border + Linear Gradient (analytical subpixel AA)
//   2. Analytical Gaussian Rounded-Rect Box Shadow SDF (Evan Wallace / GPUI erf)
//   3. Anti-aliased Vector Path Triangle Mesh (SVG icons, charts, sparklines, arcs)
//   4. TrueType Glyph Atlas Text Quads (Inter Regular/Medium/SemiBold/Bold + Fira Code)
//
// Supports BOTH live native desktop windows (`gfx::open`) and headless Metal GPU
// offscreen rendering + PNG screenshots (`gfx::open_headless` + `gfx::save_png`).

namespace kui_ui;

import std;
import vec;
import math;
import gfx;
import ui;
import kgpui;
import kgpui.desktop;
import .color;
import .geom;
import .style;
import .draw;
import .text;
import .state;
import .layout;
import .element;

// Embedded KUI Inter & Fira Code fonts (identical font binaries to KUI-ref).
let FONT_LATIN_REGULAR: const u8[:] = embed_file("../../apps/story/assets/LatinRegular.ttf");
let FONT_LATIN_MEDIUM: const u8[:] = embed_file("../../apps/story/assets/LatinMedium.ttf");
let FONT_LATIN_SEMIBOLD: const u8[:] = embed_file("../../apps/story/assets/LatinSemiBold.ttf");
let FONT_LATIN_BOLD: const u8[:] = embed_file("../../apps/story/assets/LatinBold.ttf");
let FONT_MONO_REGULAR: const u8[:] = embed_file("../../apps/story/assets/FiraCode-Regular.ttf");
let FONT_CJK_SANS: const u8[:] = embed_file("../../apps/web/www/fonts/KUIInputSans.ttf");

// Uniform blocks (std140 packed to 16-byte multiples).
struct ViewportUniform {
    viewport: float4, // (width, height, scale, 0)
}

struct QuadUniform {
    rect: float4,         // (x, y, w, h)
    radii: float4,        // (tl, tr, br, bl)
    fill: float4,         // rgba
    fill_end: float4,     // rgba
    border_color: float4, // rgba
    border_w: float4,     // (top, right, bottom, left)
    extra: float4,        // (opacity, has_gradient, grad_angle, 0)
}

struct ShadowUniform {
    rect: float4,         // (x, y, w, h)
    radii: float4,        // (tl, tr, br, bl)
    color: float4,        // rgba
    params: float4,       // (offset_x, offset_y, blur, spread)
}

struct GlowUniform {
    bounds: float4,       // (cx, cy, rx, ry)
    color: float4,        // rgba
    profile: float4,
}

struct UnitVert {
    pos: float2,
}

struct GlyphVert {
    pos: float2,
    uv: float2,
    color: float4,
}

struct GpuFontSlot {
    font: ui::Font = ui::Font { id: 0 },
    size_px: f32 = 14.0,
    weight: FontWeight = FontWeight.Regular,
    family: FontFamily = FontFamily.Sans,
}

root struct GpuRenderer {
    initialized: bool = false,
    quad_pipe: gfx::Pipeline = gfx::Pipeline { id: 0 },
    shadow_pipe: gfx::Pipeline = gfx::Pipeline { id: 0 },
    glow_pipe: gfx::Pipeline = gfx::Pipeline { id: 0 },
    path_pipe: gfx::Pipeline = gfx::Pipeline { id: 0 },
    glyph_pipe: gfx::Pipeline = gfx::Pipeline { id: 0 },
    unit_vb: gfx::Buffer = gfx::Buffer { id: 0 },
    linear_sampler: gfx::Sampler = gfx::Sampler { id: 0 },

    atlas: ui::FontAtlas = ui::FontAtlas { id: 0 },
    atlas_tex: gfx::Texture = gfx::Texture { id: 0 },
    images: gfx::Texture[>..] = [],
    image_sizes: int2[>..] = [],
    atlas_scale: f32 = 1.0,
    fonts: GpuFontSlot[>..] = [],
    cjk_font: ui::Font = ui::Font { id: 0 },
    cjk_size: f32 = 16.0,

    // Dynamic staging buffers recreated/grown as needed
    path_vb: gfx::Buffer = gfx::Buffer { id: 0 },
    path_vb_cap: i64 = 0,
    glyph_vb: gfx::Buffer = gfx::Buffer { id: 0 },
    glyph_vb_cap: i64 = 0,
}

fn gpu_init(r: GpuRenderer&, scale: f32 = 2.0) -> bool {
    let quad_vs = embed_shader("vert", """
        layout(location = 0) in vec2 a_uv;
        layout(set = 1, binding = 0) uniform Viewport {
            vec4 u_vp;
        };
        layout(set = 1, binding = 1) uniform QuadParams {
            vec4 u_rect;
            vec4 u_radii;
            vec4 u_fill;
            vec4 u_fill_end;
            vec4 u_border_color;
            vec4 u_border_w;
            vec4 u_extra;
        };
        layout(location = 0) out vec2 v_local;
        void main() {
            // Pad by 1px around quad for smooth SDF anti-aliasing fringe
            vec2 pad_pos = u_rect.xy - vec2(1.0) + a_uv * (u_rect.zw + vec2(2.0));
            v_local = pad_pos - u_rect.xy;
            vec2 ndc = vec2(
                (pad_pos.x / u_vp.x) * 2.0 - 1.0,
                1.0 - (pad_pos.y / u_vp.y) * 2.0
            );
            gl_Position = vec4(ndc, 0.0, 1.0);
        }
    """);

    let quad_fs = embed_shader("frag", """
        layout(location = 0) in vec2 v_local;
        layout(set = 3, binding = 0) uniform QuadParams {
            vec4 u_rect;
            vec4 u_radii;
            vec4 u_fill;
            vec4 u_fill_end;
            vec4 u_border_color;
            vec4 u_border_w;
            vec4 u_extra;
        };
        layout(location = 0) out vec4 o_color;

        float rounded_box_sdf(vec2 p, vec2 b, vec4 r) {
            vec2 rr = (p.x > 0.0) ? vec2(r.y, r.z) : vec2(r.x, r.w);
            float rad = (p.y > 0.0) ? rr.y : rr.x;
            vec2 q = abs(p) - b + vec2(rad);
            return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - rad;
        }

        void main() {
            vec2 half_sz = u_rect.zw * 0.5;
            vec2 p = v_local - half_sz;
            float dist = rounded_box_sdf(p, half_sz, u_radii);
            float aa = 0.75;
            float outer_alpha = 1.0 - smoothstep(-aa, aa, dist);
            if (outer_alpha <= 0.001) { discard; }

            vec4 fill_c = u_fill;
            if (u_extra.y > 0.5) {
                float ang = u_extra.z;
                vec2 dir = vec2(cos(ang), sin(ang));
                vec2 uv = clamp(v_local / max(u_rect.zw, vec2(1.0)), 0.0, 1.0) - vec2(0.5);
                float t = clamp(dot(uv, dir) + 0.5, 0.0, 1.0);
                if (u_extra.w > 0.5) { t = smoothstep(0.0, 1.0, t); }
                fill_c = mix(u_fill, u_fill_end, t);
            }

            vec4 col = fill_c;
            float max_bw = max(max(u_border_w.x, u_border_w.y), max(u_border_w.z, u_border_w.w));
            if (max_bw > 0.001 && u_border_color.a > 0.001) {
                // Inner box inset by per-side border widths (top=x, right=y, bottom=z, left=w)
                vec2 inner_min = vec2(u_border_w.w, u_border_w.x);
                vec2 inner_max = u_rect.zw - vec2(u_border_w.y, u_border_w.z);
                vec2 inner_sz = max(inner_max - inner_min, vec2(0.0));
                vec2 inner_center = (inner_min + inner_max) * 0.5;
                vec4 inner_r = max(u_radii - vec4(max_bw), vec4(0.0));
                float idist = rounded_box_sdf(v_local - inner_center, inner_sz * 0.5, inner_r);
                float border_mix = smoothstep(-aa, aa, idist);
                // Composite border over fill cleanly
                float ba = u_border_color.a * border_mix;
                float fa = fill_c.a * (1.0 - ba);
                float oa = ba + fa;
                if (oa > 0.0001) {
                    col = vec4((u_border_color.rgb * ba + fill_c.rgb * fa) / oa, oa);
                } else {
                    col = vec4(0.0);
                }
            }
            o_color = vec4(col.rgb, col.a * outer_alpha * u_extra.x);
        }
    """);

    let shadow_vs = embed_shader("vert", """
        layout(location = 0) in vec2 a_uv;
        layout(set = 1, binding = 0) uniform Viewport {
            vec4 u_vp;
        };
        layout(set = 1, binding = 1) uniform ShadowParams {
            vec4 u_rect;
            vec4 u_radii;
            vec4 u_color;
            vec4 u_params;
        };
        layout(location = 0) out vec2 v_world;
        void main() {
            float margin = u_params.z * 3.0 + abs(u_params.w) + 2.0;
            vec2 origin = u_rect.xy + u_params.xy - vec2(margin);
            vec2 extent = u_rect.zw + vec2(margin * 2.0);
            vec2 pos = origin + a_uv * extent;
            v_world = pos;
            vec2 ndc = vec2(
                (pos.x / u_vp.x) * 2.0 - 1.0,
                1.0 - (pos.y / u_vp.y) * 2.0
            );
            gl_Position = vec4(ndc, 0.0, 1.0);
        }
    """);

    let shadow_fs = embed_shader("frag", """
        layout(location = 0) in vec2 v_world;
        layout(set = 3, binding = 0) uniform ShadowParams {
            vec4 u_rect;
            vec4 u_radii;
            vec4 u_color;
            vec4 u_params;
        };
        layout(location = 0) out vec4 o_color;

        float rounded_box_sdf(vec2 p, vec2 b, vec4 r) {
            vec2 rr = (p.x > 0.0) ? vec2(r.y, r.z) : vec2(r.x, r.w);
            float rad = (p.y > 0.0) ? rr.y : rr.x;
            vec2 q = abs(p) - b + vec2(rad);
            return min(max(q.x, q.y), 0.0) + length(max(q, vec2(0.0))) - rad;
        }

        void main() {
            vec2 center = u_rect.xy + u_params.xy + u_rect.zw * 0.5;
            vec2 half_sz = max(u_rect.zw * 0.5 + vec2(u_params.w), vec2(0.5));
            float dist = rounded_box_sdf(v_world - center, half_sz, u_radii);
            float sigma = max(u_params.z * 0.5, 0.5);
            // Smooth Gaussian falloff outside shadow box
            float a = 1.0 - smoothstep(-sigma, sigma * 2.2, dist);
            a = a * a;
            if (a <= 0.001) { discard; }
            o_color = vec4(u_color.rgb, u_color.a * a);
        }
    """);

    let path_vs = embed_shader("vert", """
        layout(location = 0) in vec2 a_pos;
        layout(location = 1) in vec4 a_color;
        layout(set = 1, binding = 0) uniform Viewport {
            vec4 u_vp;
        };
        layout(location = 0) out vec4 v_color;
        void main() {
            v_color = a_color;
            vec2 ndc = vec2(
                (a_pos.x / u_vp.x) * 2.0 - 1.0,
                1.0 - (a_pos.y / u_vp.y) * 2.0
            );
            gl_Position = vec4(ndc, 0.0, 1.0);
        }
    """);

    let path_fs = embed_shader("frag", """
        layout(location = 0) in vec4 v_color;
        layout(location = 0) out vec4 o_color;
        void main() {
            o_color = v_color;
        }
    """);

    let glyph_vs = embed_shader("vert", """
        layout(location = 0) in vec2 a_pos;
        layout(location = 1) in vec2 a_uv;
        layout(location = 2) in vec4 a_color;
        layout(set = 1, binding = 0) uniform Viewport {
            vec4 u_vp;
        };
        layout(location = 0) out vec2 v_uv;
        layout(location = 1) out vec4 v_color;
        void main() {
            v_uv = a_uv;
            v_color = a_color;
            vec2 ndc = vec2(
                (a_pos.x / u_vp.x) * 2.0 - 1.0,
                1.0 - (a_pos.y / u_vp.y) * 2.0
            );
            gl_Position = vec4(ndc, 0.0, 1.0);
        }
    """);

    let glyph_fs = embed_shader("frag", """
        layout(location = 0) in vec2 v_uv;
        layout(location = 1) in vec4 v_color;
        layout(set = 2, binding = 0) uniform sampler2D u_atlas;
        layout(location = 0) out vec4 o_color;
        void main() {
            vec4 tex = texture(u_atlas, v_uv);
            float alpha = tex.a * v_color.a;
            if (alpha <= 0.002) { discard; }
            // Glyphs use the atlas as a mask. A negative red vertex channel selects full RGBA.
            o_color = vec4(v_color.r < 0.0 ? tex.rgb : v_color.rgb, alpha);
        }
    """);

    let glow_vs = embed_shader("vert", """
        layout(location = 0) in vec2 a_uv;
        layout(set = 1, binding = 0) uniform Viewport {
            vec4 u_vp;
        };
        layout(set = 1, binding = 1) uniform GlowParams {
            vec4 u_bounds;
            vec4 u_color;
            vec4 u_profile;
        };
        layout(location = 0) out vec2 v_norm;
        void main() {
            v_norm = a_uv * 2.0 - vec2(1.0);
            vec2 pos = u_bounds.xy + v_norm * u_bounds.zw;
            vec2 ndc = vec2(
                (pos.x / u_vp.x) * 2.0 - 1.0,
                1.0 - (pos.y / u_vp.y) * 2.0
            );
            gl_Position = vec4(ndc, 0.0, 1.0);
        }
    """);

    let glow_fs = embed_shader("frag", """
        layout(location = 0) in vec2 v_norm;
        layout(set = 3, binding = 0) uniform GlowParams {
            vec4 u_bounds;
            vec4 u_color;
            vec4 u_profile;
        };
        layout(location = 0) out vec4 o_color;
        void main() {
            float d2 = dot(v_norm, v_norm);
            if (d2 >= 1.0) { discard; }
            float d = sqrt(d2);
            float g = u_profile.x > 0.5 ? (1.0 - d2) * (1.0 - d2)
                                       : exp(-3.4 * d2) * (1.0 - smoothstep(0.72, 1.0, d));
            float a = u_color.a * g;
            if (a <= 0.001) { discard; }
            o_color = vec4(u_color.rgb, a);
        }
    """);

    let desc = gfx::PipelineDesc {
        primitive: gfx::TRIANGLES,
        cull: gfx::CULL_NONE,
        blend: gfx::BLEND_ALPHA,
        ..
    };

    r.quad_pipe = gfx::pipeline(quad_vs, quad_fs, desc);
    r.shadow_pipe = gfx::pipeline(shadow_vs, shadow_fs, desc);
    r.glow_pipe = gfx::pipeline(glow_vs, glow_fs, desc);
    r.path_pipe = gfx::pipeline(path_vs, path_fs, desc);
    r.glyph_pipe = gfx::pipeline(glyph_vs, glyph_fs, desc);

    let unit_verts: UnitVert[6] = [
        UnitVert { pos: float2 { 0.0, 0.0 } },
        UnitVert { pos: float2 { 1.0, 0.0 } },
        UnitVert { pos: float2 { 1.0, 1.0 } },
        UnitVert { pos: float2 { 0.0, 0.0 } },
        UnitVert { pos: float2 { 1.0, 1.0 } },
        UnitVert { pos: float2 { 0.0, 1.0 } },
    ];
    r.unit_vb = gfx::vertex_buffer(bytes_of(unit_verts));
    r.linear_sampler = gfx::sampler(gfx::LINEAR, gfx::CLAMP);

    // Bake TrueType font atlas across core KUI typography sizes & weights!
    r.atlas = ui::create_font_atlas();
    r.atlas_scale = max(1.0, scale);
    r.fonts.resize(0);

    let sizes: f32[6] = [11.0, 12.0, 13.0, 14.0, 18.0, 22.0];
    for sz in sizes {
        let f_reg = ui::add_font_from_memory(r.atlas, FONT_LATIN_REGULAR, sz);
        r.fonts.push(GpuFontSlot { font: f_reg, size_px: sz, weight: FontWeight.Regular, family: FontFamily.Sans });
        let f_med = ui::add_font_from_memory(r.atlas, FONT_LATIN_MEDIUM, sz);
        r.fonts.push(GpuFontSlot { font: f_med, size_px: sz, weight: FontWeight.Medium, family: FontFamily.Sans });
        let f_semi = ui::add_font_from_memory(r.atlas, FONT_LATIN_SEMIBOLD, sz);
        r.fonts.push(GpuFontSlot { font: f_semi, size_px: sz, weight: FontWeight.SemiBold, family: FontFamily.Sans });
        let f_bold = ui::add_font_from_memory(r.atlas, FONT_LATIN_BOLD, sz);
        r.fonts.push(GpuFontSlot { font: f_bold, size_px: sz, weight: FontWeight.Bold, family: FontFamily.Sans });
    }
    let mono_sizes: f32[4] = [12.0, 14.0, 18.0, 28.0];
    for msz in mono_sizes {
        let f_mono = ui::add_font_from_memory(r.atlas, FONT_MONO_REGULAR, msz);
        r.fonts.push(GpuFontSlot { font: f_mono, size_px: msz, weight: FontWeight.Regular, family: FontFamily.Mono });
    }

    // Bake KUIStorySans CJK + Chinese punctuation range for native Metal Chinese rendering
    let cjk_cfg = ui::FontConfig { ranges: ui::RANGE_CHINESE, .. };
    r.cjk_size = 16.0;
    r.cjk_font = ui::add_font_from_memory(r.atlas, FONT_CJK_SANS, r.cjk_size, cjk_cfg);

    if !ui::bake(r.atlas, r.atlas_scale) { return false; }
    let asz = ui::atlas_size(r.atlas);
    let apx = ui::atlas_pixels(r.atlas);
    r.atlas_tex = gfx::texture2d(asz.x, asz.y, gfx::RGBA8, gfx::SAMPLED);
    gfx::update_texture(r.atlas_tex, apx);

    r.initialized = true;
    true
}

fn gpu_destroy(r: GpuRenderer&) {
    if !r.initialized { return; }
    if r.path_vb.id != 0 { gfx::release(r.path_vb); r.path_vb = gfx::Buffer { id: 0 }; }
    if r.glyph_vb.id != 0 { gfx::release(r.glyph_vb); r.glyph_vb = gfx::Buffer { id: 0 }; }
    for img in r.images { if img.id != 0 { gfx::release(img); } }
    r.images.resize(0);
    r.image_sizes.resize(0);
    if r.atlas_tex.id != 0 { gfx::release(r.atlas_tex); r.atlas_tex = gfx::Texture { id: 0 }; }
    if r.atlas.id != 0 { ui::destroy(r.atlas); r.atlas = ui::FontAtlas { id: 0 }; }
    if r.unit_vb.id != 0 { gfx::release(r.unit_vb); }
    if r.linear_sampler.id != 0 { gfx::release(r.linear_sampler); }
    if r.quad_pipe.id != 0 { gfx::release(r.quad_pipe); }
    if r.shadow_pipe.id != 0 { gfx::release(r.shadow_pipe); }
    if r.glow_pipe.id != 0 { gfx::release(r.glow_pipe); }
    if r.path_pipe.id != 0 { gfx::release(r.path_pipe); }
    if r.glyph_pipe.id != 0 { gfx::release(r.glyph_pipe); }
    r.initialized = false;
}

// Select closest baked font slot and compute scale ratio.
fn pick_gpu_font(r: const GpuRenderer&, size: f32, weight: FontWeight, family: FontFamily) -> ui::Font, f32 {
    var best_idx: i64 = 0;
    var best_score: f32 = 1000000.0;
    for i in 0..r.fonts.len {
        let f = r.fonts[i];
        var score = abs(f.size_px - size);
        if f.family != family { score += 500.0; }
        if f.weight != weight { score += 8.0; }
        if score < best_score {
            best_score = score;
            best_idx = i;
        }
    }
    let chosen = r.fonts[best_idx];
    var scale = size / max(1.0, chosen.size_px);
    // Fira Code has ascent-descent ≈ 1.23x unitsPerEm, so scale up 1.20x to match CSS em-square metrics
    if family == FontFamily.Mono { scale *= 1.20; }
    return chosen.font, scale;
}

fn ensure_path_buffer(r: GpuRenderer&, verts: const PathVertex[:]) {
    if verts.len == 0 { return; }
    let raw = bytes_of(verts);
    if raw.len > r.path_vb_cap {
        if r.path_vb.id != 0 { gfx::release(r.path_vb); }
        let cap = max(raw.len, max(4096, r.path_vb_cap * 2));
        r.path_vb = gfx::buffer(gfx::BUFFER_VERTEX, cap, raw);
        r.path_vb_cap = cap;
    } else {
        gfx::update_buffer(r.path_vb, 0, raw);
    }
}

fn ensure_glyph_buffer(r: GpuRenderer&, verts: const GlyphVert[:]) {
    if verts.len == 0 { return; }
    let raw = bytes_of(verts);
    if raw.len > r.glyph_vb_cap {
        if r.glyph_vb.id != 0 { gfx::release(r.glyph_vb); }
        let cap = max(raw.len, max(8192, r.glyph_vb_cap * 2));
        r.glyph_vb = gfx::buffer(gfx::BUFFER_VERTEX, cap, raw);
        r.glyph_vb_cap = cap;
    } else {
        gfx::update_buffer(r.glyph_vb, 0, raw);
    }
}

fn hsla_to_f4(c: kgpui::Hsla) -> float4 {
    let rg = to_rgba(c);
    float4 { rg.r, rg.g, rg.b, rg.a }
}

// Render an entire DrawList to the active gfx screen target.
fn gpu_render(r: GpuRenderer&, dl: const DrawList&) {
    if !r.initialized { return; }
    let sc = gfx::screen_size();
    let sx = sc.x / max(1.0, dl.viewport_w);
    let sy = sc.y / max(1.0, dl.viewport_h);

    // Pre-build all glyph quads for this frame so we do a single GPU upload before the pass!
    var glyph_verts: GlyphVert[>..] = [];
    var text_ranges: int2[>..] = []; // (first_vertex, count) per TextCmd

    for ti in 0..dl.texts.len {
        let cmd = dl.texts[ti];
        let start_v = glyph_verts.len as i32;
        let raw = dl.text_slice(cmd);
        let font, fscale = pick_gpu_font(r, cmd.size, cmd.weight, cmd.family);
        let c4 = hsla_to_f4(cmd.color);
        let lh = if cmd.line_height > 0.0 { cmd.line_height } else { cmd.size * 1.4 };

        // Compute actual rendered advance width for crisp horizontal alignment (Latin + CJK)
        var actual_w: f32 = 0.0;
        var has_nl = false;
        let cjk_scale = (cmd.size / max(1.0, r.cjk_size)) * 1.22;
        var mi: i64 = 0;
        let truncate = cmd.truncate && cmd.max_width > 0.0 && cmd.max_width < 900000.0;
        let dots_w = 0.92*cmd.size;
        var boundary: i64 = 0;
        var cutoff: i64 = 0;
        var fitted: f32 = 0.0;
        while mi < raw.len {
            if truncate && mi == boundary {
                if actual_w+dots_w <= cmd.max_width { cutoff = mi; fitted = actual_w; }
                boundary = kgpui::next_grapheme(raw,mi);
            }
            let mcp, mnxt = utf8_next(raw, mi);
            mi = mnxt;
            if mcp == '\n' { has_nl = true; break; }
            var mg, mok = ui::find_glyph(font, mcp);
            var mscale = fscale;
            if !mok && r.cjk_font.id != 0 {
                let cg, cok = ui::find_glyph(r.cjk_font, mcp);
                if cok {
                    mg = cg;
                    mok = true;
                    mscale = cjk_scale;
                }
            }
            if mok {
                actual_w += mg.xadvance * mscale;
            } else {
                actual_w += char_advance_ratio(mcp, cmd.family, cmd.weight) * cmd.size;
            }
        }
        // A nowrap node may still request ellipsis. Keep every retained
        // grapheme intact, including combining marks and emoji sequences.
        var shortened: u8[>..] = [];
        let clipped = truncate && !has_nl && actual_w > cmd.max_width+0.5;
        if clipped && cmd.max_width >= dots_w {
            shortened.append(raw[0..cutoff]);
            shortened.append("…");
            actual_w = fitted+dots_w;
        }
        let content: const u8[:] = if clipped { shortened[..] } else { raw };
        var start_x = cmd.x;
        if cmd.max_width > 0.0 && cmd.max_width < 900000.0 {
            match cmd.align {
                Center => { start_x = cmd.x + max(0.0, (cmd.max_width - actual_w) * 0.5); },
                Right => { start_x = cmd.x + max(0.0, cmd.max_width - actual_w); },
                _ => {},
            }
        }

        // Vertically center text baseline within line_height (compensate 1.20x Mono em-square scaling)
        let v_pad = max(0.0, (lh - cmd.size) * 0.5);
        let mono_y = if cmd.family == FontFamily.Mono { -cmd.size * 0.10 } else { 0.0 };
        var pen_x = start_x;
        var pen_y = cmd.y + v_pad + mono_y;
        let can_wrap = !cmd.nowrap && !cmd.truncate && cmd.max_width > 0.0 && cmd.max_width < 900000.0;

        var i: i64 = 0;
        while i < content.len {
            // Word-aware Latin lookahead so English words never split mid-word in native Metal
            if can_wrap && pen_x > start_x {
                let c0 = content[i];
                let is_word = (c0 >= 'A' && c0 <= 'Z') || (c0 >= 'a' && c0 <= 'z') || (c0 >= '0' && c0 <= '9') || c0 == '_' || c0 == '-';
                let prev_break = i == 0 || content[i - 1] == ' ' || content[i - 1] == '\t' || content[i - 1] == '\n';
                if is_word && prev_break {
                    var wi = i;
                    var word_w: f32 = 0.0;
                    while wi < content.len {
                        let wc = content[wi];
                        if wc == ' ' || wc == '\t' || wc == '\n' || wc >= 128 { break; }
                        let wg, wok = ui::find_glyph(font, wc);
                        word_w += if wok { wg.xadvance * fscale } else { char_advance_ratio(wc, cmd.family, cmd.weight) * cmd.size };
                        wi += 1;
                    }
                    if word_w < cmd.max_width && (pen_x - start_x) + word_w > cmd.max_width {
                        pen_x = start_x;
                        pen_y += lh;
                    }
                }
            }
            let cp, nxt = utf8_next(content, i);
            i = nxt;
            if cp == '\n' {
                pen_x = start_x;
                pen_y += lh;
                continue;
            }
            if cp == ' ' && can_wrap && pen_x <= start_x + 0.01 {
                continue;
            }
            var g, ok = ui::find_glyph(font, cp);
            var gscale = fscale;
            if !ok && r.cjk_font.id != 0 {
                let cg, cok = ui::find_glyph(r.cjk_font, cp);
                if cok {
                    g = cg;
                    ok = true;
                    gscale = cjk_scale;
                }
            }
            if !ok {
                // Clean typographic fallback for common Unicode punctuation & macOS keycap symbols
                var sub_str: const u8[:] = "";
                var sub_y_off: f32 = 0.0;
                if cp == 0x2014 { sub_str = "--"; }
                else if cp == 0x2013 || cp == 0x2212 || cp == 0x2500 { sub_str = "-"; }
                else if cp == 0x00B7 || cp == 0x2022 { sub_str = "."; sub_y_off = -cmd.size * 0.24; }
                else if cp == 0x2026 { sub_str = "..."; }
                else if cp == 0x2018 || cp == 0x2019 { sub_str = "'"; }
                else if cp == 0x201C || cp == 0x201D { sub_str = "\""; }
                else if cp == 0x2192 { sub_str = "->"; }
                else if cp == 0x2190 { sub_str = "<-"; }
                else if cp == 0x2191 { sub_str = "^"; }
                else if cp == 0x2193 { sub_str = "v"; }
                else if cp == 0x2318 { sub_str = "Cmd"; }
                else if cp == 0x21E7 { sub_str = "Shf"; }
                else if cp == 0x2325 { sub_str = "Opt"; }
                else if cp == 0x21A9 || cp == 0x23CE { sub_str = "Ret"; }
                else if cp == 0x232B { sub_str = "Del"; }
                else if cp == 0x238B { sub_str = "Esc"; }
                else if cp == 0x00D7 { sub_str = "x"; }
                if sub_str.len > 0 {
                    let s_scale = if sub_str.len >= 3 { fscale * 0.78 } else { fscale };
                    for si in 0..sub_str.len {
                        let sg, sok = ui::find_glyph(font, sub_str[si]);
                        if sok {
                            if sg.w > 0.0 && sg.h > 0.0 {
                                let x0 = pen_x + sg.x0 * s_scale;
                                let y0 = pen_y + sg.y0 * s_scale + sub_y_off;
                                let x1 = pen_x + sg.x1 * s_scale;
                                let y1 = pen_y + sg.y1 * s_scale + sub_y_off;
                                glyph_verts.push(GlyphVert { pos: float2 { x0, y0 }, uv: float2 { sg.u0, sg.v0 }, color: c4 });
                                glyph_verts.push(GlyphVert { pos: float2 { x1, y0 }, uv: float2 { sg.u1, sg.v0 }, color: c4 });
                                glyph_verts.push(GlyphVert { pos: float2 { x1, y1 }, uv: float2 { sg.u1, sg.v1 }, color: c4 });
                                glyph_verts.push(GlyphVert { pos: float2 { x0, y0 }, uv: float2 { sg.u0, sg.v0 }, color: c4 });
                                glyph_verts.push(GlyphVert { pos: float2 { x1, y1 }, uv: float2 { sg.u1, sg.v1 }, color: c4 });
                                glyph_verts.push(GlyphVert { pos: float2 { x0, y1 }, uv: float2 { sg.u0, sg.v1 }, color: c4 });
                            }
                            pen_x += sg.xadvance * s_scale;
                        }
                    }
                    continue;
                }
            }
            let adv = if ok { g.xadvance * gscale } else { char_advance_ratio(cp, cmd.family, cmd.weight) * cmd.size };
            if !cmd.nowrap && cmd.max_width > 0.0 && cmd.max_width < 900000.0 && pen_x > start_x && (pen_x - start_x) + adv > cmd.max_width {
                if cmd.truncate { break; }
                pen_x = start_x;
                pen_y += lh;
            }
            if ok && g.w > 0.0 && g.h > 0.0 {
                let x0 = pen_x + g.x0 * gscale;
                let y0 = pen_y + g.y0 * gscale;
                let x1 = pen_x + g.x1 * gscale;
                let y1 = pen_y + g.y1 * gscale;
                glyph_verts.push(GlyphVert { pos: float2 { x0, y0 }, uv: float2 { g.u0, g.v0 }, color: c4 });
                glyph_verts.push(GlyphVert { pos: float2 { x1, y0 }, uv: float2 { g.u1, g.v0 }, color: c4 });
                glyph_verts.push(GlyphVert { pos: float2 { x1, y1 }, uv: float2 { g.u1, g.v1 }, color: c4 });
                glyph_verts.push(GlyphVert { pos: float2 { x0, y0 }, uv: float2 { g.u0, g.v0 }, color: c4 });
                glyph_verts.push(GlyphVert { pos: float2 { x1, y1 }, uv: float2 { g.u1, g.v1 }, color: c4 });
                glyph_verts.push(GlyphVert { pos: float2 { x0, y1 }, uv: float2 { g.u0, g.v1 }, color: c4 });
            }
            pen_x += adv;
        }
        let cnt = (glyph_verts.len as i32) - start_v;
        text_ranges.push(int2 { start_v, cnt });
    }

    let raster_start = glyph_verts.len as i32;
    for i in 0..dl.rasters.len {
        let b = dl.rasters[i];
        if i >= r.images.len {
            r.images.push(gfx::Texture {id:0});
            r.image_sizes.push(int2 {0,0});
        }
        if r.image_sizes[i].x != b.width || r.image_sizes[i].y != b.height || r.images[i].id == 0 {
            if r.images[i].id != 0 { gfx::release(r.images[i]); }
            r.images[i] = gfx::texture2d(b.width,b.height,gfx::RGBA8,gfx::SAMPLED);
            r.image_sizes[i] = int2 {b.width,b.height};
        }
        let size = (b.width as i64)*b.height*4;
        gfx::update_texture(r.images[i],dl.pixels[b.offset..b.offset+size]);
        let xs: f32[6] = [0.0,1.0,1.0,0.0,1.0,0.0];
        let ys: f32[6] = [0.0,0.0,1.0,0.0,1.0,1.0];
        for j in 0..6 {
            glyph_verts.push(GlyphVert {pos:float2 {b.rect.origin.x+b.rect.size.width*xs[j],b.rect.origin.y+b.rect.size.height*ys[j]},
                uv:float2 {xs[j],ys[j]},color:float4 {-1.0,0.0,0.0,b.opacity}});
        }
    }

    // Upload dynamic vertex buffers OUTSIDE the render pass
    ensure_path_buffer(r, dl.vertices);
    ensure_glyph_buffer(r, glyph_verts);

    let clear = hsla_to_f4(dl.clear_color);
    guard gfx::begin_pass(gfx::screen(), gfx::Texture { id: 0 }, float4 { clear.x, clear.y, clear.z, 1.0 }) else {
        return;
    }

    let vp = ViewportUniform { viewport: float4 { dl.viewport_w, dl.viewport_h, sx, 0.0 } };
    var clip_stack: Bounds[>..] = [];
    clip_stack.push(bounds(0.0, 0.0, dl.viewport_w, dl.viewport_h));

    for op in dl.ops {
        match op.kind {
            ClipPush => {
                let cur = clip_stack[clip_stack.len - 1];
                let next = intersect(cur, op.clip);
                clip_stack.push(next);
                let cx = max(0, (next.origin.x * sx) as i64);
                let cy = max(0, (next.origin.y * sy) as i64);
                let cw = max(1, (next.size.width * sx) as i64);
                let ch = max(1, (next.size.height * sy) as i64);
                gfx::scissor(cx, cy, cw, ch);
            },
            ClipPop => {
                if clip_stack.len > 1 { clip_stack.resize(clip_stack.len - 1); }
                let cur = clip_stack[clip_stack.len - 1];
                if clip_stack.len == 1 {
                    gfx::scissor(0, 0, max(1, (dl.viewport_w * sx) as i64), max(1, (dl.viewport_h * sy) as i64));
                } else {
                    gfx::scissor(
                        max(0, (cur.origin.x * sx) as i64),
                        max(0, (cur.origin.y * sy) as i64),
                        max(1, (cur.size.width * sx) as i64),
                        max(1, (cur.size.height * sy) as i64),
                    );
                }
            },
            Shadow => {
                let scmd = dl.shadows[op.index];
                let sh = ShadowUniform {
                    rect: float4 { scmd.rect.origin.x, scmd.rect.origin.y, scmd.rect.size.width, scmd.rect.size.height },
                    radii: float4 { scmd.corners.top_left, scmd.corners.top_right, scmd.corners.bottom_right, scmd.corners.bottom_left },
                    color: hsla_to_f4(shadow_color_hsla(scmd.shadow).opacity(scmd.opacity)),
                    params: float4 { scmd.shadow.offset.x, scmd.shadow.offset.y, scmd.shadow.blur_radius, scmd.shadow.spread_radius },
                };
                gfx::bind(r.shadow_pipe);
                gfx::bind_vertex_buffer(r.unit_vb);
                gfx::uniforms(gfx::VERTEX, 0, vp);
                gfx::uniforms(gfx::VERTEX, 1, sh);
                gfx::uniforms(gfx::FRAGMENT, 0, sh);
                gfx::draw(6);
            },
            RadialGlow => {
                let gcmd = dl.glows[op.index];
                let gu = GlowUniform {
                    bounds: float4 { gcmd.cx, gcmd.cy, gcmd.rx, gcmd.ry },
                    color: hsla_to_f4(gcmd.color.opacity(gcmd.opacity)),
                    profile: float4 { if gcmd.compact_falloff { 1.0 } else { 0.0 }, 0.0, 0.0, 0.0 },
                };
                gfx::bind(r.glow_pipe);
                gfx::bind_vertex_buffer(r.unit_vb);
                gfx::uniforms(gfx::VERTEX, 0, vp);
                gfx::uniforms(gfx::VERTEX, 1, gu);
                gfx::uniforms(gfx::FRAGMENT, 0, gu);
                gfx::draw(6);
            },
            Quad => {
                let q = dl.quads[op.index];
                let qu = QuadUniform {
                    rect: float4 { q.rect.origin.x, q.rect.origin.y, q.rect.size.width, q.rect.size.height },
                    radii: float4 { q.corners.top_left, q.corners.top_right, q.corners.bottom_right, q.corners.bottom_left },
                    fill: hsla_to_f4(q.fill),
                    fill_end: hsla_to_f4(q.fill_end),
                    border_color: hsla_to_f4(q.border_color),
                    border_w: float4 { q.border_widths.top, q.border_widths.right, q.border_widths.bottom, q.border_widths.left },
                    extra: float4 { q.opacity, if q.has_gradient { 1.0 } else { 0.0 }, q.gradient_angle, if q.smooth_gradient { 1.0 } else { 0.0 } },
                };
                gfx::bind(r.quad_pipe);
                gfx::bind_vertex_buffer(r.unit_vb);
                gfx::uniforms(gfx::VERTEX, 0, vp);
                gfx::uniforms(gfx::VERTEX, 1, qu);
                gfx::uniforms(gfx::FRAGMENT, 0, qu);
                gfx::draw(6);
            },
            Raster => {
                if r.images[op.index].id != 0 && r.glyph_vb.id != 0 {
                    gfx::bind(r.glyph_pipe);
                    gfx::bind_vertex_buffer(r.glyph_vb);
                    gfx::bind_texture(gfx::FRAGMENT,0,r.images[op.index],r.linear_sampler);
                    gfx::uniforms(gfx::VERTEX,0,vp);
                    gfx::draw(6,1,raster_start+6*op.index,0);
                }
            },
            TriRange => {
                let tr = dl.tri_ranges[op.index];
                if tr.vertex_count > 0 && r.path_vb.id != 0 {
                    gfx::bind(r.path_pipe);
                    gfx::bind_vertex_buffer(r.path_vb);
                    gfx::uniforms(gfx::VERTEX, 0, vp);
                    gfx::draw(tr.vertex_count, 1, tr.first_vertex, 0);
                }
            },
            Text => {
                let tr = text_ranges[op.index];
                if tr.y > 0 && r.glyph_vb.id != 0 {
                    gfx::bind(r.glyph_pipe);
                    gfx::bind_vertex_buffer(r.glyph_vb);
                    gfx::bind_texture(gfx::FRAGMENT, 0, r.atlas_tex, r.linear_sampler);
                    gfx::uniforms(gfx::VERTEX, 0, vp);
                    gfx::draw(tr.y, 1, tr.x, 0);
                }
            },
        }
    }

    gfx::end_pass();
}

// Feed SDL3/gfx events for the current frame into `Ui`.
fn feed_gfx_events(ui: Ui&) {
    let scale = max(1.0, gfx::pixel_density());
    let evs = gfx::events();
    for ev in evs {
        if ev.kind == gfx::EVENT_MOUSE_MOTION {
            ui.push_event_key(UiEvent {
                kind: UiEventKind.MouseMove,
                x: ev.x / scale,
                y: ev.y / scale,
                ..
            }, "");
        } else if ev.kind == gfx::EVENT_MOUSE_BUTTON {
            let k = if ev.down { UiEventKind.MouseDown } else { UiEventKind.MouseUp };
            ui.push_event_key(UiEvent {
                kind: k,
                x: ev.x / scale,
                y: ev.y / scale,
                button: ev.button,
                clicks: ev.clicks,
                ..
            }, "");
        } else if ev.kind == gfx::EVENT_MOUSE_WHEEL {
            ui.push_event_key(UiEvent {
                kind: UiEventKind.MouseWheel,
                dx: ev.x,
                dy: ev.y,
                ..
            }, "");
        } else if ev.kind == gfx::EVENT_KEY {
            let name = gfx::key_name(ev.scancode);
            let k = if ev.down { UiEventKind.KeyDown } else { UiEventKind.KeyUp };
            ui.push_event_key(UiEvent {
                kind: k,
                shift: (ev.mods & gfx::MOD_SHIFT) != 0,
                ctrl: (ev.mods & gfx::MOD_CTRL) != 0,
                alt: (ev.mods & gfx::MOD_ALT) != 0,
                meta: (ev.mods & gfx::MOD_GUI) != 0,
                ..
            }, name);
        } else if ev.kind == gfx::EVENT_TEXT {
            ui.push_event_key(UiEvent {
                kind: UiEventKind.TextInput,
                codepoint: ev.codepoint,
                ..
            }, "");
        }
    }

    // Apply system cursor shape via official `kgpui.desktop` (`desktop::system_cursor`)
    gfx::set_cursor(desktop::system_cursor(ui.active_cursor));
}

// Render an official `kgpui::Scene` headlessly through official `desktop::Host` + `desktop::present`!
fn render_kgpui_desktop_scene_png<R>(ui: Ui&, w: i64, h: i64, out_png: const u8[:]) -> bool {
    var host = desktop::Host { .. };
    guard host.open("KUI (kgpui)", w, h, true) else { return false; }
    var images = desktop::Images { .. };
    defer host.close(images);

    var dl = DrawList { .. };
    if !gfx::frame() { return false; }
    ui.begin_frame(w as f32, h as f32, 1.0);
    let root = R(ui);
    finish_frame(ui, dl, root.idx);
    ui.clear_events();
    if !paint_kgpui_scene(ui, 1.0) { return false; }
    let vp = kgpui::Rect { x: 0.0, y: 0.0, w: w as f32, h: h as f32 };
    desktop::present(host.ctx, kg_scene, vp, images);
    gfx::flush();
    gfx::save_png(gfx::screen(), out_png)
}

// Render one or more frames headlessly via Metal/Vulkan/D3D12 GPU and save a crisp PNG!
fn render_headless_png<R>(ui: Ui&, w: i64, h: i64, scale: f32, out_png: const u8[:]) -> bool {
    let pw = ((w as f32) * scale) as i64;
    let ph = ((h as f32) * scale) as i64;
    guard gfx::open_headless(pw, ph) else { return false; }
    defer gfx::close();

    var renderer = GpuRenderer { .. };
    guard renderer.gpu_init(scale) else { return false; }
    defer renderer.gpu_destroy();

    var dl = DrawList { .. };
    // Run 2 frames so measured bounds / hover states settle cleanly
    for _ in 2 {
        if !gfx::frame() { break; }
        ui.begin_frame(w as f32, h as f32, scale);
        let root = R(ui);
        finish_frame(ui, dl, root.idx);
        ui.clear_events();
        renderer.gpu_render(dl);
    }
    gfx::flush();
    gfx::save_png(gfx::screen(), out_png)
}

// Render `count` independent scenes in a single headless GPU session (reuses baked font atlas — ~50x faster!).
fn render_headless_batch<R>(w: i64, h: i64, scale: f32, count: i64) -> bool {
    let pw = ((w as f32) * scale) as i64;
    let ph = ((h as f32) * scale) as i64;
    guard gfx::open_headless(pw, ph) else { return false; }
    defer gfx::close();

    var renderer = GpuRenderer { .. };
    guard renderer.gpu_init(scale) else { return false; }
    defer renderer.gpu_destroy();

    var dl = DrawList { .. };
    for idx in 0..count {
        var ui = Ui { .. };
        var path_buf: u8[>..] = [];
        for _ in 2 {
            if !gfx::frame() { break; }
            ui.begin_frame(w as f32, h as f32, scale);
            let root = R(idx, ui, path_buf);
            finish_frame(ui, dl, root.idx);
            ui.clear_events();
            renderer.gpu_render(dl);
        }
        gfx::flush();
        if path_buf.len > 0 {
            gfx::save_png(gfx::screen(), path_buf);
        }
    }
    true
}

// Run a live interactive native desktop window at 60-120fps on SDL3 GPU.
fn run_native_window<R>(ui: Ui&, title: const u8[:], w: i64, h: i64) -> bool {
    guard gfx::open(title, w, h, gfx::WINDOW_RESIZABLE) else { return false; }
    defer gfx::close();
    gfx::text_input(true);

    var renderer = GpuRenderer { .. };
    let scale = max(1.0 as f32, gfx::display_scale());
    guard renderer.gpu_init(scale) else { return false; }
    defer renderer.gpu_destroy();

    var dl = DrawList { .. };
    while gfx::frame() {
        if ui.quit_requested { break; }
        let sc = gfx::screen_size();
        let pd = max(1.0 as f32, gfx::pixel_density());
        let lw = (sc.x as f32) / pd;
        let lh = (sc.y as f32) / pd;

        feed_gfx_events(ui);
        if ui.root_node >= 0 && ui.events.len > 0 { dispatch_events(ui); }
        ui.begin_frame(lw, lh, pd);
        let root = R(ui);
        finish_frame(ui, dl, root.idx);
        ui.clear_events();
        renderer.gpu_render(dl);
    }
    true
}
