// KUI GPU UI Engine — Complete SVG path & shape parser.
// Parses `<path d="...">`, `<circle>`, `<rect>`, `<line>`, `<polyline>`, `<polygon>`
// and renders them at arbitrary resolution through PathBuilder into DrawList.
// Directly supports all 70 ProIcons, brand marks, kense_mark, and inline component SVGs.

namespace kui_ui;

import std;
import math;
import kgpui;
import .color;
import .geom;
import .draw;
import .path;

fn is_ws(c: u8) -> bool {
    c == ' ' || c == '\t' || c == '\n' || c == '\r' || c == ','
}

fn is_digit(c: u8) -> bool { c >= '0' && c <= '9' }

fn is_alpha(c: u8) -> bool {
    (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
}

struct NumScan {
    val: f32,
    next: i64,
    ok: bool,
}

fn scan_f32(s: const u8[:], start: i64) -> NumScan {
    var i = start;
    while i < s.len && is_ws(s[i]) { i += 1; }
    if i >= s.len { return NumScan { val: 0.0, next: i, ok: false }; }
    var neg = false;
    if s[i] == '-' { neg = true; i += 1; }
    else if s[i] == '+' { i += 1; }
    var int_part: f64 = 0.0;
    var has_digits = false;
    while i < s.len && is_digit(s[i]) {
        int_part = int_part * 10.0 + (s[i] - '0');
        has_digits = true;
        i += 1;
    }
    var frac_part: f64 = 0.0;
    var frac_div: f64 = 1.0;
    if i < s.len && s[i] == '.' {
        i += 1;
        while i < s.len && is_digit(s[i]) {
            frac_part = frac_part * 10.0 + (s[i] - '0');
            frac_div *= 10.0;
            has_digits = true;
            i += 1;
        }
    }
    if !has_digits { return NumScan { val: 0.0, next: start, ok: false }; }
    var res = int_part + frac_part / frac_div;
    if i < s.len && (s[i] == 'e' || s[i] == 'E') {
        let save = i;
        i += 1;
        var eneg = false;
        if i < s.len && s[i] == '-' { eneg = true; i += 1; }
        else if i < s.len && s[i] == '+' { i += 1; }
        var exp_val: i64 = 0;
        var has_exp = false;
        while i < s.len && is_digit(s[i]) {
            exp_val = exp_val * 10 + (s[i] - '0');
            has_exp = true;
            i += 1;
        }
        if has_exp {
            let p = pow(10.0, (if eneg { -exp_val } else { exp_val }) as f64);
            res *= p;
        } else {
            i = save;
        }
    }
    if neg { res = -res; }
    NumScan { val: res as f32, next: i, ok: true }
}

fn scan_flag(s: const u8[:], start: i64) -> bool, i64, bool {
    var i = start;
    while i < s.len && is_ws(s[i]) { i += 1; }
    if i >= s.len { return false, i, false; }
    if s[i] == '0' { return false, i + 1, true; }
    if s[i] == '1' { return true, i + 1, true; }
    return false, start, false;
}

// Parse an SVG path `d` attribute into PathBuilder scaled & offset to target box.
fn parse_svg_path_d(
    pb: PathBuilder&,
    d: const u8[:],
    ox: f32,
    oy: f32,
    sx: f32,
    sy: f32,
) {
    var i: i64 = 0;
    var cmd: u8 = 0;
    var cx: f32 = 0.0;
    var cy: f32 = 0.0;
    var sx0: f32 = 0.0;
    var sy0: f32 = 0.0;
    var last_c2x: f32 = 0.0;
    var last_c2y: f32 = 0.0;
    var last_cmd: u8 = 0;

    fn xform(x: f32, y: f32) -> kgpui::Point { kgpui::Point { x: ox + x * sx, y: oy + y * sy } }

    while i < d.len {
        while i < d.len && is_ws(d[i]) { i += 1; }
        if i >= d.len { break; }
        if is_alpha(d[i]) {
            cmd = d[i];
            i += 1;
        } else if cmd == 0 {
            break;
        }

        if cmd == 'Z' || cmd == 'z' {
            pb.close();
            cx = sx0; cy = sy0;
            last_cmd = cmd;
            cmd = 0;
        } else if cmd == 'M' || cmd == 'm' {
            let nx = scan_f32(d, i); if !nx.ok { break; }
            let ny = scan_f32(d, nx.next); if !ny.ok { break; }
            i = ny.next;
            if cmd == 'm' { cx += nx.val; cy += ny.val; } else { cx = nx.val; cy = ny.val; }
            sx0 = cx; sy0 = cy;
            pb.move_to(xform(cx, cy));
            last_cmd = cmd;
            cmd = if cmd == 'm' { 'l' } else { 'L' };
        } else if cmd == 'L' || cmd == 'l' {
            let nx = scan_f32(d, i); if !nx.ok { break; }
            let ny = scan_f32(d, nx.next); if !ny.ok { break; }
            i = ny.next;
            if cmd == 'l' { cx += nx.val; cy += ny.val; } else { cx = nx.val; cy = ny.val; }
            pb.line_to(xform(cx, cy));
            last_cmd = cmd;
        } else if cmd == 'H' || cmd == 'h' {
            let nx = scan_f32(d, i); if !nx.ok { break; }
            i = nx.next;
            if cmd == 'h' { cx += nx.val; } else { cx = nx.val; }
            pb.line_to(xform(cx, cy));
            last_cmd = cmd;
        } else if cmd == 'V' || cmd == 'v' {
            let ny = scan_f32(d, i); if !ny.ok { break; }
            i = ny.next;
            if cmd == 'v' { cy += ny.val; } else { cy = ny.val; }
            pb.line_to(xform(cx, cy));
            last_cmd = cmd;
        } else if cmd == 'C' || cmd == 'c' {
            let a = scan_f32(d, i); if !a.ok { break; }
            let b = scan_f32(d, a.next); if !b.ok { break; }
            let c = scan_f32(d, b.next); if !c.ok { break; }
            let e = scan_f32(d, c.next); if !e.ok { break; }
            let f = scan_f32(d, e.next); if !f.ok { break; }
            let g = scan_f32(d, f.next); if !g.ok { break; }
            i = g.next;
            var x1 = a.val; var y1 = b.val;
            var x2 = c.val; var y2 = e.val;
            var x = f.val; var y = g.val;
            if cmd == 'c' {
                x1 += cx; y1 += cy; x2 += cx; y2 += cy; x += cx; y += cy;
            }
            pb.cubic_to(xform(x1, y1), xform(x2, y2), xform(x, y));
            last_c2x = x2; last_c2y = y2;
            cx = x; cy = y;
            last_cmd = cmd;
        } else if cmd == 'S' || cmd == 's' {
            let c = scan_f32(d, i); if !c.ok { break; }
            let e = scan_f32(d, c.next); if !e.ok { break; }
            let f = scan_f32(d, e.next); if !f.ok { break; }
            let g = scan_f32(d, f.next); if !g.ok { break; }
            i = g.next;
            var x1 = cx; var y1 = cy;
            if last_cmd == 'C' || last_cmd == 'c' || last_cmd == 'S' || last_cmd == 's' {
                x1 = 2.0 * cx - last_c2x;
                y1 = 2.0 * cy - last_c2y;
            }
            var x2 = c.val; var y2 = e.val;
            var x = f.val; var y = g.val;
            if cmd == 's' { x2 += cx; y2 += cy; x += cx; y += cy; }
            pb.cubic_to(xform(x1, y1), xform(x2, y2), xform(x, y));
            last_c2x = x2; last_c2y = y2;
            cx = x; cy = y;
            last_cmd = cmd;
        } else if cmd == 'Q' || cmd == 'q' {
            let a = scan_f32(d, i); if !a.ok { break; }
            let b = scan_f32(d, a.next); if !b.ok { break; }
            let c = scan_f32(d, b.next); if !c.ok { break; }
            let e = scan_f32(d, c.next); if !e.ok { break; }
            i = e.next;
            var x1 = a.val; var y1 = b.val;
            var x = c.val; var y = e.val;
            if cmd == 'q' { x1 += cx; y1 += cy; x += cx; y += cy; }
            pb.quad_to(xform(x1, y1), xform(x, y));
            last_c2x = x1; last_c2y = y1;
            cx = x; cy = y;
            last_cmd = cmd;
        } else if cmd == 'T' || cmd == 't' {
            let c = scan_f32(d, i); if !c.ok { break; }
            let e = scan_f32(d, c.next); if !e.ok { break; }
            i = e.next;
            var x1 = cx; var y1 = cy;
            if last_cmd == 'Q' || last_cmd == 'q' || last_cmd == 'T' || last_cmd == 't' {
                x1 = 2.0 * cx - last_c2x;
                y1 = 2.0 * cy - last_c2y;
            }
            var x = c.val; var y = e.val;
            if cmd == 't' { x += cx; y += cy; }
            pb.quad_to(xform(x1, y1), xform(x, y));
            last_c2x = x1; last_c2y = y1;
            cx = x; cy = y;
            last_cmd = cmd;
        } else if cmd == 'A' || cmd == 'a' {
            let rx = scan_f32(d, i); if !rx.ok { break; }
            let ry = scan_f32(d, rx.next); if !ry.ok { break; }
            let rot = scan_f32(d, ry.next); if !rot.ok { break; }
            let large, i1, ok1 = scan_flag(d, rot.next); if !ok1 { break; }
            let sweep, i2, ok2 = scan_flag(d, i1); if !ok2 { break; }
            let fx = scan_f32(d, i2); if !fx.ok { break; }
            let fy = scan_f32(d, fx.next); if !fy.ok { break; }
            i = fy.next;
            var x = fx.val; var y = fy.val;
            if cmd == 'a' { x += cx; y += cy; }
            pb.svg_arc_to(rx.val * sx, ry.val * sy, rot.val, large, sweep, xform(x, y));
            cx = x; cy = y;
            last_cmd = cmd;
        } else {
            break;
        }
    }
}

// Find XML attribute value inside a single opening tag slice `tag`.
fn svg_attr(tag: const u8[:], name: const u8[:]) -> const u8[:], bool {
    var i: i64 = 0;
    while i < tag.len {
        while i < tag.len && (tag[i] == ' ' || tag[i] == '\t' || tag[i] == '\n' || tag[i] == '\r') { i += 1; }
        let k0 = i;
        while i < tag.len && tag[i] != '=' && tag[i] != ' ' && tag[i] != '>' && tag[i] != '/' { i += 1; }
        let key = tag[k0..i];
        while i < tag.len && tag[i] == ' ' { i += 1; }
        if i >= tag.len || tag[i] != '=' {
            i += 1;
            continue;
        }
        i += 1;
        while i < tag.len && tag[i] == ' ' { i += 1; }
        if i >= tag.len { break; }
        let quote = tag[i];
        if quote != '"' && quote != '\'' { continue; }
        i += 1;
        let v0 = i;
        while i < tag.len && tag[i] != quote { i += 1; }
        let val = tag[v0..i];
        if i < tag.len { i += 1; }
        if key == name { return val, true; }
    }
    return "", false;
}

fn resolve_svg_color(val: const u8[:], current: kgpui::Hsla) -> kgpui::Hsla, bool {
    if val.len == 0 || val == "none" { return transparent_black(), false; }
    if val.len >= 4 && val[0..4] == "url(" { return transparent_black(), false; }
    if val == "currentColor" { return current, true; }
    if val == "white" { return white(), true; }
    if val == "black" { return black(), true; }
    let c, ok = parse_hex(val);
    if ok { return c, true; }
    return current, true;
}

// Render an inline SVG fragment (like Hugeicons `<path ...><circle ...>`) into `dl`
// scaled from a square `viewbox` (usually 24.0 or 16.0) into `rect`.
fn render_svg_fragment(
    dl: DrawList&,
    svg: const u8[:],
    rect: Bounds,
    viewbox: f32,
    current_color: kgpui::Hsla,
) {
    if svg.len == 0 || viewbox <= 0.0 || rect.size.width <= 0.0 || rect.size.height <= 0.0 { return; }
    var vb_x: f32 = 0.0;
    var vb_y: f32 = 0.0;
    var vb_w: f32 = viewbox;
    var vb_h: f32 = viewbox;
    var sx = rect.size.width / vb_w;
    var sy = rect.size.height / vb_h;
    var avg_s = (sx + sy) * 0.5;
    var ox = rect.origin.x - vb_x * sx;
    var oy = rect.origin.y - vb_y * sy;
    var root_fill_color = current_color;
    var root_fill_none = false;
    var root_has_fill = false;
    var root_stroke_color = transparent_black();
    var root_has_stroke = false;
    var root_sw: f32 = 1.8;

    var pb = PathBuilder { .. };
    var i: i64 = 0;
    while i < svg.len {
        if svg[i] != '<' { i += 1; continue; }
        if i + 1 < svg.len && (svg[i + 1] == '/' || svg[i + 1] == '!' || svg[i + 1] == '?') {
            while i < svg.len && svg[i] != '>' { i += 1; }
            i += 1;
            continue;
        }
        let start = i + 1;
        var j = start;
        while j < svg.len && svg[j] != '>' { j += 1; }
        let tag = svg[start..j];
        i = j + 1;

        var name_end: i64 = 0;
        while name_end < tag.len && tag[name_end] != ' ' && tag[name_end] != '/' && tag[name_end] != '\n' {
            name_end += 1;
        }
        let elem = tag[0..name_end];
        let attrs = tag[name_end..tag.len];

        if elem == "svg" {
            let vbs, has_vb = svg_attr(attrs, "viewBox");
            if has_vb {
                let s0 = scan_f32(vbs, 0);
                let s1 = scan_f32(vbs, s0.next);
                let s2 = scan_f32(vbs, s1.next);
                let s3 = scan_f32(vbs, s2.next);
                if s0.ok && s1.ok && s2.ok && s3.ok && s2.val > 0.0 && s3.val > 0.0 {
                    vb_x = s0.val; vb_y = s1.val; vb_w = s2.val; vb_h = s3.val;
                    let fit = min(rect.size.width / vb_w, rect.size.height / vb_h);
                    sx = fit; sy = fit; avg_s = fit;
                    ox = rect.origin.x + (rect.size.width - vb_w * fit) * 0.5 - vb_x * fit;
                    oy = rect.origin.y + (rect.size.height - vb_h * fit) * 0.5 - vb_y * fit;
                }
            }
            let rfs, has_rf = svg_attr(attrs, "fill");
            if has_rf {
                if rfs == "none" {
                    root_fill_none = true;
                    root_has_fill = false;
                } else {
                    let c, ok = resolve_svg_color(rfs, current_color);
                    if ok { root_fill_color = c; root_has_fill = true; root_fill_none = false; }
                }
            }
            let rss, has_rs = svg_attr(attrs, "stroke");
            if has_rs {
                let c, ok = resolve_svg_color(rss, current_color);
                if ok { root_stroke_color = c; root_has_stroke = true; }
            }
            let rsw, has_rsw = svg_attr(attrs, "stroke-width");
            if has_rsw {
                let s = scan_f32(rsw, 0);
                if s.ok { root_sw = s.val; }
            }
            continue;
        }

        var elem_alpha: f32 = 1.0;
        let op_str, has_op = svg_attr(attrs, "opacity");
        if has_op {
            let s = scan_f32(op_str, 0);
            if s.ok { elem_alpha = clamp01(s.val); }
        }
        var fill_alpha: f32 = elem_alpha;
        let fop_str, has_fop = svg_attr(attrs, "fill-opacity");
        if has_fop {
            let s = scan_f32(fop_str, 0);
            if s.ok { fill_alpha = clamp01(elem_alpha * s.val); }
        }
        var stroke_alpha: f32 = elem_alpha;
        let sop_str, has_sop = svg_attr(attrs, "stroke-opacity");
        if has_sop {
            let s = scan_f32(sop_str, 0);
            if s.ok { stroke_alpha = clamp01(elem_alpha * s.val); }
        }

        let fill_str, has_fill_attr = svg_attr(attrs, "fill");
        let stroke_str, has_stroke_attr = svg_attr(attrs, "stroke");
        let sw_str, has_sw = svg_attr(attrs, "stroke-width");
        var sw: f32 = root_sw;
        if has_sw {
            let s = scan_f32(sw_str, 0);
            if s.ok { sw = s.val; }
        }

        pb.reset();
        if elem == "path" {
            let d_str, has_d = svg_attr(attrs, "d");
            if has_d { pb.parse_svg_path_d(d_str, ox, oy, sx, sy); }
        } else if elem == "circle" {
            let cxs, _ = svg_attr(attrs, "cx");
            let cys, _ = svg_attr(attrs, "cy");
            let rs, _ = svg_attr(attrs, "r");
            let cxv = scan_f32(cxs, 0).val;
            let cyv = scan_f32(cys, 0).val;
            let rv = scan_f32(rs, 0).val;
            pb.add_circle(ox + cxv * sx, oy + cyv * sy, rv * avg_s, 24);
        } else if elem == "ellipse" {
            let cxs, _ = svg_attr(attrs, "cx");
            let cys, _ = svg_attr(attrs, "cy");
            let rxs, _ = svg_attr(attrs, "rx");
            let rys, _ = svg_attr(attrs, "ry");
            pb.add_ellipse(
                ox + scan_f32(cxs, 0).val * sx,
                oy + scan_f32(cys, 0).val * sy,
                scan_f32(rxs, 0).val * sx,
                scan_f32(rys, 0).val * sy,
                28,
            );
        } else if elem == "rect" {
            let xs, _ = svg_attr(attrs, "x");
            let ys, _ = svg_attr(attrs, "y");
            let ws, _ = svg_attr(attrs, "width");
            let hs, _ = svg_attr(attrs, "height");
            let rxs, has_rx = svg_attr(attrs, "rx");
            let rys, has_ry = svg_attr(attrs, "ry");
            let xv = scan_f32(xs, 0).val;
            let yv = scan_f32(ys, 0).val;
            let wv = scan_f32(ws, 0).val;
            let hv = scan_f32(hs, 0).val;
            var rxv: f32 = if has_rx { scan_f32(rxs, 0).val } else { 0.0 };
            var ryv: f32 = if has_ry { scan_f32(rys, 0).val } else { rxv };
            if !has_rx && has_ry { rxv = ryv; }
            pb.add_rounded_rect(ox + xv * sx, oy + yv * sy, wv * sx, hv * sy, rxv * sx, ryv * sy);
        } else if elem == "line" {
            let x1s, _ = svg_attr(attrs, "x1");
            let y1s, _ = svg_attr(attrs, "y1");
            let x2s, _ = svg_attr(attrs, "x2");
            let y2s, _ = svg_attr(attrs, "y2");
            pb.move_to(kgpui::Point { x: ox + scan_f32(x1s, 0).val * sx, y: oy + scan_f32(y1s, 0).val * sy });
            pb.line_to(kgpui::Point { x: ox + scan_f32(x2s, 0).val * sx, y: oy + scan_f32(y2s, 0).val * sy });
        } else if elem == "polyline" || elem == "polygon" {
            let ps, has_ps = svg_attr(attrs, "points");
            if has_ps {
                var k: i64 = 0;
                var first = true;
                while k < ps.len {
                    let vx = scan_f32(ps, k); if !vx.ok { break; }
                    let vy = scan_f32(ps, vx.next); if !vy.ok { break; }
                    k = vy.next;
                    let pt = kgpui::Point { x: ox + vx.val * sx, y: oy + vy.val * sy };
                    if first { pb.move_to(pt); first = false; } else { pb.line_to(pt); }
                }
                if elem == "polygon" { pb.close(); }
            }
        } else {
            continue;
        }

        // Fill if explicitly requested (not "none"), or inherited from root `<svg fill="...">`.
        if has_fill_attr {
            let fc, ok = resolve_svg_color(fill_str, current_color);
            if ok { pb.fill_into(dl, fc.opacity(fill_alpha)); }
        } else if root_has_fill {
            pb.fill_into(dl, root_fill_color.opacity(fill_alpha));
        } else if !root_fill_none && !has_stroke_attr && !root_has_stroke {
            pb.fill_into(dl, current_color.opacity(fill_alpha));
        }

        if has_stroke_attr {
            let sc, ok = resolve_svg_color(stroke_str, current_color);
            if ok { pb.stroke_into(dl, max(1.15, sw * avg_s), sc.opacity(stroke_alpha), true); }
        } else if root_has_stroke {
            pb.stroke_into(dl, max(1.15, sw * avg_s), root_stroke_color.opacity(stroke_alpha), true);
        }
    }
}
