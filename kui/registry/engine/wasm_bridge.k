// KUI Engine — Browser WebAssembly Bridge + Official `kgpui.browser` Presenter.
// Serializes DrawList (emitted from official `kgpui::Tree` layout) into compact JSON frames
// for the interactive browser Canvas2D host (`apps/web/www/kui_host.js`), and also supports
// direct official `browser::present(ui.kg_scene)` protocol emission.

namespace kui_ui;

import std;
import json;
import base64;
import kgpui;
import kgpui.browser;
import .color;
import .geom;
import .style;
import .draw;
import .state;
import .layout;

fn emit_rgba_json(out: u8[>..]&, c: kgpui::Hsla) {
    let rg = kgpui::color_channels(c);
    let r = (clamp01(rg.r) * 255.0 + 0.5) as! i64;
    let g = (clamp01(rg.g) * 255.0 + 0.5) as! i64;
    let b = (clamp01(rg.b) * 255.0 + 0.5) as! i64;
    format(out, "\"rgba(", r, ",", g, ",", b, ",", rg.a, ")\"");
}

// Emit official `kgpui.browser` wire protocol directly from `kg_scene`.
fn present_kgpui_browser(ui: Ui&, scale: f32 = 1.0) -> bool {
    if !paint_kgpui_scene(ui, scale) { return false; }
    browser::present(kg_scene);
    true
}

// Serialize a complete DrawList to a JSON frame packet for browser Web/WASM preview hosts.
fn drawlist_to_json(dl: const DrawList&, out: u8[>..]&) {
    format(out, "{\"w\":", dl.viewport_w, ",\"h\":", dl.viewport_h, ",\"clear\":");
    emit_rgba_json(out, dl.clear_color);
    out.append(",\"ops\":[");
    for i in 0..dl.ops.len {
        if i > 0 { out.push(','); }
        let op = dl.ops[i];
        match op.kind {
            ClipPush => {
                format(out, "{\"k\":\"cp\",\"x\":", op.clip.origin.x, ",\"y\":", op.clip.origin.y,
                       ",\"w\":", op.clip.size.width, ",\"h\":", op.clip.size.height);
                if op.clip_radii.top_left > 0.1 || op.clip_radii.top_right > 0.1 ||
                   op.clip_radii.bottom_right > 0.1 || op.clip_radii.bottom_left > 0.1 {
                    format(out, ",\"r\":[", op.clip_radii.top_left, ",", op.clip_radii.top_right, ",",
                           op.clip_radii.bottom_right, ",", op.clip_radii.bottom_left, "]");
                }
                out.push('}');
            },
            ClipPop => {
                out.append("{\"k\":\"cx\"}");
            },
            RadialGlow => {
                let g = dl.glows[op.index];
                format(out, "{\"k\":\"rg\",\"cx\":", g.cx, ",\"cy\":", g.cy,
                       ",\"rx\":", g.rx, ",\"ry\":", g.ry, ",\"c\":");
                emit_rgba_json(out, g.color.opacity(g.opacity));
                if g.compact_falloff { out.append(",\"compact\":1"); }
                out.push('}');
            },
            Shadow => {
                let s = dl.shadows[op.index];
                format(out, "{\"k\":\"sh\",\"x\":", s.rect.origin.x, ",\"y\":", s.rect.origin.y,
                       ",\"w\":", s.rect.size.width, ",\"h\":", s.rect.size.height,
                       ",\"r\":[", s.corners.top_left, ",", s.corners.top_right, ",",
                       s.corners.bottom_right, ",", s.corners.bottom_left, "]",
                       ",\"ox\":", s.shadow.offset.x, ",\"oy\":", s.shadow.offset.y,
                       ",\"blur\":", s.shadow.blur_radius, ",\"c\":");
                emit_rgba_json(out, shadow_color_hsla(s.shadow).opacity(s.opacity));
                out.push('}');
            },
            Quad => {
                let q = dl.quads[op.index];
                format(out, "{\"k\":\"q\",\"x\":", q.rect.origin.x, ",\"y\":", q.rect.origin.y,
                       ",\"w\":", q.rect.size.width, ",\"h\":", q.rect.size.height,
                       ",\"r\":[", q.corners.top_left, ",", q.corners.top_right, ",",
                       q.corners.bottom_right, ",", q.corners.bottom_left, "],\"bg\":");
                emit_rgba_json(out, q.fill.opacity(q.opacity));
                if q.has_gradient {
                    out.append(",\"bg2\":");
                    emit_rgba_json(out, q.fill_end.opacity(q.opacity));
                    format(out, ",\"ga\":", q.gradient_angle);
                    if q.smooth_gradient { out.append(",\"smooth\":1"); }
                }
                format(out, ",\"bw\":[", q.border_widths.top, ",", q.border_widths.right, ",",
                       q.border_widths.bottom, ",", q.border_widths.left, "],\"bc\":");
                emit_rgba_json(out, q.border_color.opacity(q.opacity));
                out.push('}');
            },
            Raster => {
                let b = dl.rasters[op.index];
                format(out,"{\"k\":\"rgba\",\"x\":",b.rect.origin.x,",\"y\":",b.rect.origin.y,
                    ",\"w\":",b.rect.size.width,",\"h\":",b.rect.size.height,",\"cols\":",b.width,
                    ",\"rows\":",b.height,",\"alpha\":",b.opacity,",\"data\":\"");
                let size = (b.width as i64)*b.height*4;
                base64::encode(out,dl.pixels[b.offset..b.offset+size]);
                out.append("\"}");
            },
            TriRange => {
                let tr = dl.tri_ranges[op.index];
                out.append("{\"k\":\"tr\",\"v\":[");
                for k in 0..tr.vertex_count {
                    if k > 0 { out.push(','); }
                    let v = dl.vertices[(tr.first_vertex + k) as i64];
                    format(out, v.x, ",", v.y, ",", v.r, ",", v.g, ",", v.b, ",", v.a);
                }
                out.append("]}");
            },
            Text => {
                let t = dl.texts[op.index];
                let s = dl.text_slice(t);
                let wt = match t.weight { Regular => 400, Medium => 500, SemiBold => 600, Bold => 700 };
                let mono = match t.family { Mono => 1, _ => 0 };
                let al = match t.align { Left => 0, Center => 1, Right => 2 };
                let nw = if t.nowrap { 1 } else { 0 };
                let tr = if t.truncate { 1 } else { 0 };
                format(out, "{\"k\":\"t\",\"x\":", t.x, ",\"y\":", t.y,
                       ",\"mw\":", t.max_width, ",\"sz\":", t.size, ",\"lh\":", t.line_height,
                       ",\"wt\":", wt, ",\"mo\":", mono, ",\"al\":", al,
                       ",\"nw\":", nw, ",\"tr\":", tr, ",\"c\":");
                emit_rgba_json(out, t.color);
                out.append(",\"s\":");
                if kgpui::valid_utf8(s) {
                    json::format_string(out, s);
                } else {
                    var clean: u8[>..] = [];
                    var ci: i64 = 0;
                    while ci < s.len {
                        let b = s[ci];
                        if b < 0x80 {
                            clean.push(b);
                            ci += 1;
                        } else if (b & 0xE0) == 0xC0 && ci + 1 < s.len && (s[ci + 1] & 0xC0) == 0x80 {
                            clean.push(b); clean.push(s[ci + 1]);
                            ci += 2;
                        } else if (b & 0xF0) == 0xE0 && ci + 2 < s.len && (s[ci + 1] & 0xC0) == 0x80 && (s[ci + 2] & 0xC0) == 0x80 {
                            clean.push(b); clean.push(s[ci + 1]); clean.push(s[ci + 2]);
                            ci += 3;
                        } else if (b & 0xF8) == 0xF0 && ci + 3 < s.len && (s[ci + 1] & 0xC0) == 0x80 && (s[ci + 2] & 0xC0) == 0x80 && (s[ci + 3] & 0xC0) == 0x80 {
                            clean.push(b); clean.push(s[ci + 1]); clean.push(s[ci + 2]); clean.push(s[ci + 3]);
                            ci += 4;
                        } else {
                            ci += 1;
                        }
                    }
                    json::format_string(out, clean);
                }
                out.push('}');
            },
        }
    }
    out.append("]}");
}
