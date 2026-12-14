// Pure-K 3D Industrial Sculpture Mesh Engine for Kense / KUI.
// Exact 1:1 pure-K port of KUI website/client/src/company/solids.rs geometry builder.
// Compiles all 9 chamfered-bevel PBR 3D assemblies into a zero-copy little-endian binary pack
// (`/assets/client/<hash>/solids.bin`) consumed directly by the thin WebGL canvas host.

namespace kui_site;

import std;
import math;
import binary;

let SOL_TAU: f32 = 6.28318530718;
let SOL_PI: f32 = 3.14159265359;
let SOL_FRAC_PI_2: f32 = 1.57079632679;

let MAT_ALLOY: f32 = 0.0;
let MAT_ENAMEL: f32 = 1.0;
let MAT_DISPLAY: f32 = 2.0;
let MAT_GLASS: f32 = 3.0;
let MAT_SHADOW: f32 = 4.0;

struct Rgb {
    r: f32,
    g: f32,
    b: f32,
}

fn rgb_hex(c: u32) -> Rgb {
    Rgb {
        r: ((c >> 16) & 255) / 255.0,
        g: ((c >> 8) & 255) / 255.0,
        b: (c & 255) / 255.0,
    }
}

struct Mat4 {
    m: f32[16],
}

fn mat4_identity() -> Mat4 {
    Mat4 { m: [1.0,0.0,0.0,0.0, 0.0,1.0,0.0,0.0, 0.0,0.0,1.0,0.0, 0.0,0.0,0.0,1.0] }
}

fn mat4_translate(x: f32, y: f32, z: f32) -> Mat4 {
    Mat4 { m: [1.0,0.0,0.0,0.0, 0.0,1.0,0.0,0.0, 0.0,0.0,1.0,0.0, x,y,z,1.0] }
}

fn mat4_rot_x(a: f32) -> Mat4 {
    let s = sin(a as f64) as f32;
    let c = cos(a as f64) as f32;
    Mat4 { m: [1.0,0.0,0.0,0.0, 0.0,c,s,0.0, 0.0,-s,c,0.0, 0.0,0.0,0.0,1.0] }
}

fn mat4_rot_y(a: f32) -> Mat4 {
    let s = sin(a as f64) as f32;
    let c = cos(a as f64) as f32;
    Mat4 { m: [c,0.0,-s,0.0, 0.0,1.0,0.0,0.0, s,0.0,c,0.0, 0.0,0.0,0.0,1.0] }
}

fn mat4_rot_z(a: f32) -> Mat4 {
    let s = sin(a as f64) as f32;
    let c = cos(a as f64) as f32;
    Mat4 { m: [c,s,0.0,0.0, -s,c,0.0,0.0, 0.0,0.0,1.0,0.0, 0.0,0.0,0.0,1.0] }
}

fn mat4_mul(a: Mat4, b: Mat4) -> Mat4 {
    var out: f32[16] = [0.0; 16];
    for col in 0..4 {
        for row in 0..4 {
            out[col * 4 + row] =
                a.m[row] * b.m[col * 4] +
                a.m[4 + row] * b.m[col * 4 + 1] +
                a.m[8 + row] * b.m[col * 4 + 2] +
                a.m[12 + row] * b.m[col * 4 + 3];
        }
    }
    Mat4 { m: out }
}

struct ContourPt {
    x: f32,
    y: f32,
    nx: f32,
    ny: f32,
}

root struct MeshBuf {
    verts: f32[>..] = [],
    idx: u16[>..] = [],
    has_xform: bool = false,
    xform: Mat4 = mat4_identity(),
}

fn mb_clear(mb: MeshBuf&) {
    mb.verts.resize(0);
    mb.idx.resize(0);
    mb.has_xform = false;
    mb.xform = mat4_identity();
}

fn mb_push_v(mb: MeshBuf&, px: f32, py: f32, pz: f32, nx: f32, ny: f32, nz: f32, col: Rgb, mat: f32) -> u16 {
    var x = px;
    var y = py;
    var z = pz;
    var rx = nx;
    var ry = ny;
    var rz = nz;
    if mb.has_xform {
        let m = mb.xform.m;
        x = m[0]*px + m[4]*py + m[8]*pz + m[12];
        y = m[1]*px + m[5]*py + m[9]*pz + m[13];
        z = m[2]*px + m[6]*py + m[10]*pz + m[14];
        let tx = m[0]*nx + m[4]*ny + m[8]*nz;
        let ty = m[1]*nx + m[5]*ny + m[9]*nz;
        let tz = m[2]*nx + m[6]*ny + m[10]*nz;
        let ln = sqrt((tx*tx + ty*ty + tz*tz) as f64) as f32;
        let d = if ln > 0.000001 { ln } else { 0.000001 };
        rx = tx / d;
        ry = ty / d;
        rz = tz / d;
    }
    let id = (mb.verts.len / 10) as! u16;
    mb.verts.push(x);
    mb.verts.push(y);
    mb.verts.push(z);
    mb.verts.push(rx);
    mb.verts.push(ry);
    mb.verts.push(rz);
    mb.verts.push(col.r);
    mb.verts.push(col.g);
    mb.verts.push(col.b);
    mb.verts.push(mat);
    id
}

fn mb_tri(mb: MeshBuf&, a: u16, b: u16, c: u16) {
    mb.idx.push(a);
    mb.idx.push(b);
    mb.idx.push(c);
}

fn mb_quad(mb: MeshBuf&, a: u16, b: u16, c: u16, d: u16) {
    mb.idx.push(a);
    mb.idx.push(b);
    mb.idx.push(c);
    mb.idx.push(a);
    mb.idx.push(c);
    mb.idx.push(d);
}

fn build_rounded_contour(w: f32, h: f32, r: f32, segs: i64, out: ContourPt[>..]&) {
    out.resize(0);
    var rr = r;
    if rr > w * 0.499 { rr = w * 0.499; }
    if rr > h * 0.499 { rr = h * 0.499; }
    if rr < 0.002 { rr = 0.002; }
    let hx = max(0.0, w * 0.5 - rr);
    let hy = max(0.0, h * 0.5 - rr);
    let cxs: f32[4] = [hx, -hx, -hx, hx];
    let cys: f32[4] = [hy, hy, -hy, -hy];
    let a0s: f32[4] = [0.0, SOL_TAU * 0.25, SOL_TAU * 0.5, SOL_TAU * 0.75];
    for ci in 0..4 {
        for s in 0..(segs + 1) {
            let a = a0s[ci] + ((s as f32) / segs) * (SOL_TAU * 0.25);
            let sn = sin(a as f64) as f32;
            let cs = cos(a as f64) as f32;
            out.push(ContourPt { x: cxs[ci] + cs * rr, y: cys[ci] + sn * rr, nx: cs, ny: sn });
        }
    }
}

fn mb_bevel_box(mb: MeshBuf&, cx: f32, cy: f32, cz: f32, w: f32, h: f32, d: f32, r: f32, bevel: f32, col: Rgb, mat: f32) {
    var b = bevel;
    if b > d * 0.45 { b = d * 0.45; }
    if b > w * 0.22 { b = w * 0.22; }
    if b > h * 0.22 { b = h * 0.22; }
    if b < 0.004 { b = 0.004; }
    var contour: ContourPt[>..] = [];
    build_rounded_contour(w - 2.0 * b, h - 2.0 * b, max(0.002, r - b), 5, contour);
    let n = contour.len;
    let hz = d * 0.5;
    let r_out: f32[6] = [0.0, b * 0.55, b, b, b * 0.55, 0.0];
    let r_z: f32[6] = [hz, hz - b * 0.22, hz - b, -hz + b, -hz + b * 0.22, -hz];
    let r_nz: f32[6] = [1.0, 0.82, 0.0, 0.0, -0.82, -1.0];
    var ring_ids: u16[6] = [0; 6];
    for ri in 0..6 {
        let out_d = r_out[ri];
        let rz = r_z[ri];
        let nz = r_nz[ri];
        let xy_w = sqrt(max(0.0, 1.0 - (nz * nz) as f64)) as f32;
        ring_ids[ri] = (mb.verts.len / 10) as! u16;
        for pt in contour {
            let _ = mb_push_v(mb, cx + pt.x + pt.nx * out_d, cy + pt.y + pt.ny * out_d, cz + rz, pt.nx * xy_w, pt.ny * xy_w, nz, col, mat);
        }
    }
    for ri in 0..5 {
        let r0 = ring_ids[ri];
        let r1 = ring_ids[ri + 1];
        for i in 0..n {
            let ni = (i + 1) % n;
            mb_quad(mb, (r0 + i as! u16), (r1 + i as! u16), (r1 + ni as! u16), (r0 + ni as! u16));
        }
    }
    let fc = mb_push_v(mb, cx, cy, cz + hz, 0.0, 0.0, 1.0, col, mat);
    let rf = ring_ids[0];
    for i in 0..n {
        let ni = (i + 1) % n;
        mb_tri(mb, fc, rf + i as! u16, rf + ni as! u16);
    }
    let bc = mb_push_v(mb, cx, cy, cz - hz, 0.0, 0.0, -1.0, col, mat);
    let rb = ring_ids[5];
    for i in 0..n {
        let ni = (i + 1) % n;
        mb_tri(mb, bc, rb + ni as! u16, rb + i as! u16);
    }
}

fn mb_bevel_disc(mb: MeshBuf&, cx: f32, cy: f32, cz: f32, radius: f32, d: f32, bevel: f32, col: Rgb, mat: f32) {
    var b = bevel;
    if b > d * 0.45 { b = d * 0.45; }
    if b > radius * 0.35 { b = radius * 0.35; }
    if b < 0.003 { b = 0.003; }
    let n: i64 = 28;
    let inner_r = max(0.004, radius - b);
    let hz = d * 0.5;
    let r_out: f32[6] = [0.0, b * 0.55, b, b, b * 0.55, 0.0];
    let r_z: f32[6] = [hz, hz - b * 0.22, hz - b, -hz + b, -hz + b * 0.22, -hz];
    let r_nz: f32[6] = [1.0, 0.82, 0.0, 0.0, -0.82, -1.0];
    var ring_ids: u16[6] = [0; 6];
    for ri in 0..6 {
        let out_d = r_out[ri];
        let rz = r_z[ri];
        let nz = r_nz[ri];
        let xy_w = sqrt(max(0.0, 1.0 - (nz * nz) as f64)) as f32;
        ring_ids[ri] = (mb.verts.len / 10) as! u16;
        for i in 0..n {
            let a = ((i as f32) / n) * SOL_TAU;
            let sn = sin(a as f64) as f32;
            let cs = cos(a as f64) as f32;
            let rr = inner_r + out_d;
            let _ = mb_push_v(mb, cx + cs * rr, cy + sn * rr, cz + rz, cs * xy_w, sn * xy_w, nz, col, mat);
        }
    }
    for ri in 0..5 {
        let r0 = ring_ids[ri];
        let r1 = ring_ids[ri + 1];
        for i in 0..n {
            let ni = (i + 1) % n;
            mb_quad(mb, r0 + i as! u16, r1 + i as! u16, r1 + ni as! u16, r0 + ni as! u16);
        }
    }
    let fc = mb_push_v(mb, cx, cy, cz + hz, 0.0, 0.0, 1.0, col, mat);
    let rf = ring_ids[0];
    for i in 0..n { mb_tri(mb, fc, rf + i as! u16, rf + ((i + 1) % n) as! u16); }
    let bc = mb_push_v(mb, cx, cy, cz - hz, 0.0, 0.0, -1.0, col, mat);
    let rb = ring_ids[5];
    for i in 0..n { mb_tri(mb, bc, rb + ((i + 1) % n) as! u16, rb + i as! u16); }
}

fn mb_hollow_frame(mb: MeshBuf&, cx: f32, cy: f32, cz: f32, outer_w: f32, outer_h: f32, outer_r: f32, thickness: f32, d: f32, col: Rgb, mat: f32) {
    var outer: ContourPt[>..] = [];
    var inner: ContourPt[>..] = [];
    build_rounded_contour(outer_w, outer_h, outer_r, 6, outer);
    build_rounded_contour(max(0.04, outer_w - 2.0 * thickness), max(0.04, outer_h - 2.0 * thickness), max(0.01, outer_r - thickness), 6, inner);
    let n = outer.len;
    let hz = d * 0.5;
    let f_out = (mb.verts.len / 10) as! u16;
    for pt in outer { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz + hz, pt.nx * 0.35, pt.ny * 0.35, 0.94, col, mat); }
    let f_in = (mb.verts.len / 10) as! u16;
    for pt in inner { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz + hz, -pt.nx * 0.35, -pt.ny * 0.35, 0.94, col, mat); }
    let b_out = (mb.verts.len / 10) as! u16;
    for pt in outer { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz - hz, pt.nx * 0.35, pt.ny * 0.35, -0.94, col, mat); }
    let b_in = (mb.verts.len / 10) as! u16;
    for pt in inner { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz - hz, -pt.nx * 0.35, -pt.ny * 0.35, -0.94, col, mat); }
    let sf_out = (mb.verts.len / 10) as! u16;
    for pt in outer { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz + hz, pt.nx, pt.ny, 0.0, col, mat); }
    let sb_out = (mb.verts.len / 10) as! u16;
    for pt in outer { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz - hz, pt.nx, pt.ny, 0.0, col, mat); }
    let sf_in = (mb.verts.len / 10) as! u16;
    for pt in inner { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz + hz, -pt.nx, -pt.ny, 0.0, col, mat); }
    let sb_in = (mb.verts.len / 10) as! u16;
    for pt in inner { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz - hz, -pt.nx, -pt.ny, 0.0, col, mat); }
    for i in 0..n {
        let ni = (i + 1) % n;
        let iu = i as! u16;
        let niu = ni as! u16;
        mb_quad(mb, f_in + iu, f_out + iu, f_out + niu, f_in + niu);
        mb_quad(mb, b_out + iu, b_in + iu, b_in + niu, b_out + niu);
        mb_quad(mb, sf_out + iu, sb_out + iu, sb_out + niu, sf_out + niu);
        mb_quad(mb, sb_in + iu, sf_in + iu, sf_in + niu, sb_in + niu);
    }
}

fn mb_decal(mb: MeshBuf&, cx: f32, cy: f32, cz: f32, w: f32, h: f32, r: f32, col: Rgb, mat: f32) {
    var contour: ContourPt[>..] = [];
    build_rounded_contour(w, h, r, 4, contour);
    let n = contour.len;
    let center = mb_push_v(mb, cx, cy, cz, 0.0, 0.0, 1.0, col, mat);
    let base = (mb.verts.len / 10) as! u16;
    for pt in contour { let _ = mb_push_v(mb, cx + pt.x, cy + pt.y, cz, 0.0, 0.0, 1.0, col, mat); }
    for i in 0..n { mb_tri(mb, center, base + i as! u16, base + ((i + 1) % n) as! u16); }
}

fn mb_u_shackle(mb: MeshBuf&, cx: f32, cy: f32, cz: f32, arch_r: f32, leg_h: f32, tube_r: f32, col: Rgb, mat: f32) {
    var sp_x: f32[>..] = [];
    var sp_y: f32[>..] = [];
    var sp_nx: f32[>..] = [];
    var sp_ny: f32[>..] = [];
    sp_x.push(-arch_r); sp_y.push(-leg_h); sp_nx.push(-1.0); sp_ny.push(0.0);
    let steps: i64 = 16;
    for s in 0..(steps + 1) {
        let a = SOL_PI * (1.0 - (s as f32) / steps);
        let sn = sin(a as f64) as f32;
        let cs = cos(a as f64) as f32;
        sp_x.push(cs * arch_r); sp_y.push(sn * arch_r); sp_nx.push(cs); sp_ny.push(sn);
    }
    sp_x.push(arch_r); sp_y.push(-leg_h); sp_nx.push(1.0); sp_ny.push(0.0);

    let ring_n: i64 = 14;
    var rings: u16[>..] = [];
    for s in 0..sp_x.len {
        let base = (mb.verts.len / 10) as! u16;
        for j in 0..ring_n {
            let phi = ((j as f32) / ring_n) * SOL_TAU;
            let sp = sin(phi as f64) as f32;
            let cp = cos(phi as f64) as f32;
            let nx = sp_nx[s] * cp;
            let ny = sp_ny[s] * cp;
            let nz = sp;
            let _ = mb_push_v(mb, cx + sp_x[s] + nx * tube_r, cy + sp_y[s] + ny * tube_r, cz + nz * tube_r, nx, ny, nz, col, mat);
        }
        rings.push(base);
    }
    for s in 0..(rings.len - 1) {
        let r0 = rings[s];
        let r1 = rings[s + 1];
        for j in 0..ring_n {
            let nj = (j + 1) % ring_n;
            mb_quad(mb, r0 + j as! u16, r0 + nj as! u16, r1 + nj as! u16, r1 + j as! u16);
        }
    }
}

fn mb_verified_medallion(mb: MeshBuf&, cx: f32, cy: f32, cz: f32, r: f32) {
    let emerald = rgb_hex(0x10b981);
    let paper = rgb_hex(0xffffff);
    mb_bevel_disc(mb, cx, cy, cz, r, r * 0.42, r * 0.09, emerald, MAT_ENAMEL);
    mb_bevel_disc(mb, cx, cy, cz + r * 0.16, r * 0.74, r * 0.14, r * 0.04, paper, MAT_ENAMEL);
    let prev_has = mb.has_xform;
    let prev_m = mb.xform;
    let m1 = mat4_mul(mat4_translate(cx - r * 0.14, cy - r * 0.05, cz + r * 0.25), mat4_rot_z(-0.78));
    mb.xform = if prev_has { mat4_mul(prev_m, m1) } else { m1 };
    mb.has_xform = true;
    mb_bevel_box(mb, 0.0, 0.0, 0.0, r * 0.34, r * 0.13, r * 0.08, r * 0.05, 0.01, emerald, MAT_ENAMEL);
    let m2 = mat4_mul(mat4_translate(cx + r * 0.11, cy + r * 0.04, cz + r * 0.25), mat4_rot_z(0.78));
    mb.xform = if prev_has { mat4_mul(prev_m, m2) } else { m2 };
    mb_bevel_box(mb, 0.0, 0.0, 0.0, r * 0.58, r * 0.13, r * 0.08, r * 0.05, 0.01, emerald, MAT_ENAMEL);
    mb.has_xform = prev_has;
    mb.xform = prev_m;
}

fn mb_ground_shadow(mb: MeshBuf&, y: f32, rx: f32, rz: f32) {
    let a = mb_push_v(mb, -rx, y, -rz, 0.0, 1.0, 0.0, Rgb { r: -1.0, g: -1.0, b: 0.0 }, MAT_SHADOW);
    let b = mb_push_v(mb, -rx, y, rz, 0.0, 1.0, 0.0, Rgb { r: -1.0, g: 1.0, b: 0.0 }, MAT_SHADOW);
    let c = mb_push_v(mb, rx, y, rz, 0.0, 1.0, 0.0, Rgb { r: 1.0, g: 1.0, b: 0.0 }, MAT_SHADOW);
    let d = mb_push_v(mb, rx, y, -rz, 0.0, 1.0, 0.0, Rgb { r: 1.0, g: -1.0, b: 0.0 }, MAT_SHADOW);
    mb_quad(mb, a, b, c, d);
}

fn mb_kui_eyes(mb: MeshBuf&, total_w: f32, depth: f32, col: Rgb) {
    let bar_w = total_w * (5.0 / 19.0);
    let bar_h = total_w * (11.0 / 19.0);
    let hw = bar_w * 0.5;
    let hh = bar_h * 0.5;
    let hz = depth * 0.5;
    let skew = 0.1228 * hh;
    let cxs: f32[2] = [-total_w * (7.0 / 19.0), total_w * (7.0 / 19.0)];
    for cx in cxs {
        let xs: f32[4] = [cx - hw - skew, cx + hw - skew, cx + hw + skew, cx - hw + skew];
        let ys: f32[4] = [-hh, -hh, hh, hh];
        let f0 = mb_push_v(mb, xs[0], ys[0], hz, 0.0, 0.0, 1.0, col, MAT_DISPLAY);
        let f1 = mb_push_v(mb, xs[1], ys[1], hz, 0.0, 0.0, 1.0, col, MAT_DISPLAY);
        let f2 = mb_push_v(mb, xs[2], ys[2], hz, 0.0, 0.0, 1.0, col, MAT_DISPLAY);
        let f3 = mb_push_v(mb, xs[3], ys[3], hz, 0.0, 0.0, 1.0, col, MAT_DISPLAY);
        mb_quad(mb, f0, f1, f2, f3);
        for i in 0..4 {
            let ni = (i + 1) % 4;
            let dx = xs[ni] - xs[i];
            let dy = ys[ni] - ys[i];
            let ln = max(0.00001, sqrt((dx*dx + dy*dy) as f64)) as f32;
            let nx = dy / ln;
            let ny = -dx / ln;
            let s0 = mb_push_v(mb, xs[i], ys[i], hz, nx, ny, 0.18, col, MAT_DISPLAY);
            let s1 = mb_push_v(mb, xs[i], ys[i], -hz, nx, ny, 0.18, col, MAT_DISPLAY);
            let s2 = mb_push_v(mb, xs[ni], ys[ni], -hz, nx, ny, 0.18, col, MAT_DISPLAY);
            let s3 = mb_push_v(mb, xs[ni], ys[ni], hz, nx, ny, 0.18, col, MAT_DISPLAY);
            mb_quad(mb, s0, s1, s2, s3);
        }
    }
}

fn write_mesh_part(out: u8[>..]&, mb: const MeshBuf&) {
    binary::write_u32le(out, mb.verts.len as! u32);
    binary::write_u32le(out, mb.idx.len as! u32);
    for v in mb.verts {
        binary::write_f32le(out, v);
    }
    for ix in mb.idx {
        binary::write_u16le(out, ix);
    }
    if (mb.idx.len & 1) != 0 {
        binary::write_u16le(out, 0);
    }
}

fn write_scene_hdr(out: u8[>..]&, part_count: u32, host_part_idx: u32, ax: f32, ay: f32, az: f32, world_w: f32, eye_w: f32) {
    binary::write_u32le(out, part_count);
    binary::write_u32le(out, host_part_idx);
    binary::write_f32le(out, ax);
    binary::write_f32le(out, ay);
    binary::write_f32le(out, az);
    binary::write_f32le(out, world_w);
    binary::write_f32le(out, eye_w);
}

fn export_solids_bin(out: u8[>..]&) {
    let SILVER = rgb_hex(0xdce1ea);
    let SILVER_DEEP = rgb_hex(0xbcc4d2);
    let GRAPHITE = rgb_hex(0x232730);
    let OBSIDIAN = rgb_hex(0x14171d);
    let KEYCAP = rgb_hex(0x1e222b);
    let PORCELAIN = rgb_hex(0xf6f7fa);
    let PAPER = rgb_hex(0xffffff);
    let UI_MUTED = rgb_hex(0xe8ecf3);
    let UI_LINE = rgb_hex(0xcbd3e1);
    let UI_INK = rgb_hex(0x1e2430);
    let SAPPHIRE = rgb_hex(0x2563eb);
    let SKY_COBALT = rgb_hex(0x60a5fa);
    let NAVY_PLATE = rgb_hex(0x1e3a8a);
    let EMERALD = rgb_hex(0x10b981);
    let MINT = rgb_hex(0x6ee7b7);
    let AMBER = rgb_hex(0xf59e0b);
    let CORAL = rgb_hex(0xf87171);
    let CRIMSON = rgb_hex(0xe11d48);
    let EMERALD_DEEP = rgb_hex(0x059669);
    let TEAL = rgb_hex(0x14b8a6);
    let VIOLET = rgb_hex(0x7c3aed);
    let SLATE = rgb_hex(0x64748b);

    // Header: magic "KSOL", version 1, 11 scenes
    out.push('K'); out.push('S'); out.push('O'); out.push('L');
    binary::write_u32le(out, 1);
    binary::write_u32le(out, 11);

    var mb = MeshBuf { .. };

    // === Scene 0: Runtime (KStack Compute Blade + USB-C Key Module + Verified Medallion) ===
    write_scene_hdr(out, 3, 1, -1.66, 0.04, 0.172, 0.92, 0.38);
    mb_clear(mb); mb_ground_shadow(mb, -1.32, 2.55, 1.25); write_mesh_part(out, mb);
    // part 0: blade
    mb_clear(mb);
    mb_bevel_box(mb, 0.28, 0.04, 0.0, 3.08, 1.98, 0.34, 0.22, 0.045, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, 0.28, 0.04, 0.14, 2.80, 1.70, 0.10, 0.15, 0.02, OBSIDIAN, MAT_ENAMEL);
    let r_bx: f32[4] = [-1.08, 1.64, -1.08, 1.64];
    let r_by: f32[4] = [0.78, 0.78, -0.70, -0.70];
    for i in 0..4 { mb_bevel_disc(mb, r_bx[i], r_by[i], 0.18, 0.055, 0.05, 0.015, SILVER_DEEP, MAT_ALLOY); }
    for i in 0..5 { mb_bevel_box(mb, 1.83, -0.44 + i * 0.24, 0.0, 0.05, 0.13, 0.20, 0.02, 0.008, GRAPHITE, MAT_ENAMEL); }
    mb_decal(mb, 0.28, 0.04, 0.194, 2.58, 1.48, 0.10, PORCELAIN, MAT_DISPLAY);
    mb_decal(mb, 0.28, 0.56, 0.198, 2.32, 0.24, 0.06, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.72, 0.56, 0.202, 0.10, 0.10, 0.05, EMERALD, MAT_DISPLAY);
    mb_decal(mb, -0.24, 0.56, 0.202, 0.68, 0.065, 0.03, UI_INK, MAT_DISPLAY);
    mb_decal(mb, 1.18, 0.56, 0.202, 0.36, 0.13, 0.065, MINT, MAT_DISPLAY);
    let fills: f32[8] = [0.46, 0.54, 0.38, 0.56, 0.48, 0.52, 0.30, 0.22];
    for i in 0..8 {
        let bx = -0.72 + i * 0.285;
        mb_decal(mb, bx, 0.02, 0.198, 0.19, 0.62, 0.045, UI_MUTED, MAT_DISPLAY);
        let col = if i < 4 { SAPPHIRE } else if i < 6 { EMERALD } else { UI_LINE };
        mb_decal(mb, bx, 0.02 - (0.62 - fills[i]) * 0.5, 0.202, 0.19, fills[i], 0.045, col, MAT_DISPLAY);
    }
    mb_decal(mb, 0.28, -0.49, 0.198, 2.32, 0.22, 0.06, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.42, -0.49, 0.202, 0.78, 0.055, 0.025, UI_LINE, MAT_DISPLAY);
    mb_decal(mb, 1.06, -0.49, 0.202, 0.58, 0.13, 0.065, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, 0.28, 0.04, 0.206, 2.58, 1.48, 0.10, PAPER, MAT_GLASS);
    write_mesh_part(out, mb);
    // part 1: keyMod
    mb_clear(mb);
    mb_bevel_box(mb, -1.18, 0.04, 0.02, 0.46, 0.44, 0.12, 0.04, 0.015, SILVER_DEEP, MAT_ALLOY);
    let k_dys: f32[3] = [-0.11, 0.0, 0.11];
    for dy in k_dys { mb_bevel_box(mb, -1.08, 0.04 + dy, 0.09, 0.22, 0.055, 0.03, 0.02, 0.006, AMBER, MAT_ENAMEL); }
    mb_bevel_box(mb, -1.68, 0.04, 0.04, 0.92, 0.74, 0.24, 0.14, 0.035, SAPPHIRE, MAT_ENAMEL);
    mb_hollow_frame(mb, -2.22, 0.04, 0.04, 0.34, 0.42, 0.16, 0.075, 0.10, SILVER, MAT_ALLOY);
    write_mesh_part(out, mb);
    // part 2: medallion
    mb_clear(mb); mb_verified_medallion(mb, 1.68, 0.86, 0.42, 0.38); write_mesh_part(out, mb);
    // host symbols & eyes
    mb_clear(mb);
    mb_decal(mb, 0.04, 0.09, 0.0, 0.46, 0.08, 0.04, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.04, -0.09, 0.0, 0.30, 0.06, 0.03, SKY_COBALT, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.38, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 1: UI (Laptop + Smartphone + Floating Twin Frames) ===
    write_scene_hdr(out, 3, 1, 0.0, 0.28, 0.112, 0.86, 0.36);
    mb_clear(mb); mb_ground_shadow(mb, -1.38, 2.65, 1.35); write_mesh_part(out, mb);
    // part 0: laptop
    mb_clear(mb);
    mb.has_xform = true;
    mb.xform = mat4_translate(-0.48, 0.30, -0.18);
    mb_bevel_box(mb, 0.0, 0.0, 0.0, 3.24, 2.08, 0.14, 0.16, 0.03, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, 0.0, 0.0, 0.055, 3.04, 1.88, 0.05, 0.11, 0.01, OBSIDIAN, MAT_ENAMEL);
    mb_decal(mb, 0.0, 0.0, 0.085, 2.86, 1.70, 0.08, PORCELAIN, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.74, 0.089, 2.86, 0.22, 0.05, PAPER, MAT_DISPLAY);
    let dots: Rgb[3] = [CORAL, AMBER, EMERALD];
    for i in 0..3 { mb_decal(mb, -1.26 + i * 0.11, 0.74, 0.093, 0.058, 0.058, 0.029, dots[i], MAT_DISPLAY); }
    mb_decal(mb, 0.0, 0.74, 0.093, 0.62, 0.05, 0.025, UI_LINE, MAT_DISPLAY);
    mb_decal(mb, -1.08, -0.11, 0.089, 0.70, 1.48, 0.04, UI_MUTED, MAT_DISPLAY);
    for r in 0..5 {
        let ry = 0.42 - r * 0.22;
        if r == 0 {
            mb_decal(mb, -1.08, ry, 0.092, 0.58, 0.15, 0.04, PAPER, MAT_DISPLAY);
            mb_decal(mb, -1.28, ry, 0.095, 0.06, 0.06, 0.02, SAPPHIRE, MAT_DISPLAY);
            mb_decal(mb, -1.00, ry, 0.095, 0.34, 0.045, 0.02, UI_INK, MAT_DISPLAY);
        } else {
            mb_decal(mb, -1.12, ry, 0.093, 0.42, 0.042, 0.02, UI_LINE, MAT_DISPLAY);
        }
    }
    mb_decal(mb, 0.34, -0.06, 0.090, 1.92, 1.24, 0.09, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.34, 0.38, 0.094, 1.64, 0.18, 0.09, UI_MUTED, MAT_DISPLAY);
    mb_decal(mb, -0.18, 0.38, 0.097, 0.54, 0.13, 0.065, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.10, 0.10, 0.094, 0.78, 0.055, 0.025, UI_INK, MAT_DISPLAY);
    mb_decal(mb, 0.02, -0.08, 0.094, 1.02, 0.045, 0.02, UI_LINE, MAT_DISPLAY);
    mb_decal(mb, -0.28, -0.40, 0.094, 0.32, 0.15, 0.075, EMERALD, MAT_DISPLAY);
    mb_decal(mb, -0.20, -0.40, 0.097, 0.11, 0.11, 0.055, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.78, -0.40, 0.095, 0.68, 0.20, 0.06, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, 0.78, -0.40, 0.099, 0.38, 0.045, 0.02, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.0, 0.102, 2.86, 1.70, 0.08, PAPER, MAT_GLASS);
    mb.xform = mat4_mul(mat4_translate(-0.48, -0.74, -0.12), mat4_rot_y(SOL_FRAC_PI_2));
    mb_bevel_disc(mb, 0.0, 0.0, 0.0, 0.085, 2.60, 0.02, SILVER_DEEP, MAT_ALLOY);
    mb.xform = mat4_mul(mat4_translate(-0.48, -0.74, -0.10), mat4_rot_x(-1.16));
    mb_bevel_box(mb, 0.0, -0.84, 0.0, 3.30, 1.68, 0.12, 0.14, 0.03, SILVER, MAT_ALLOY);
    mb_decal(mb, 0.0, -0.62, 0.063, 2.86, 0.84, 0.05, GRAPHITE, MAT_ENAMEL);
    for row in 0..3 {
        for col in 0..10 {
            mb_bevel_box(mb, -1.24 + col * 0.275, -0.34 - row * 0.26, 0.075, 0.22, 0.19, 0.04, 0.03, 0.008, KEYCAP, MAT_ENAMEL);
        }
    }
    mb_decal(mb, 0.0, -1.32, 0.064, 0.96, 0.42, 0.05, SILVER_DEEP, MAT_ALLOY);
    mb.has_xform = false;
    write_mesh_part(out, mb);
    // part 1: phone
    mb_clear(mb);
    mb_bevel_box(mb, 0.0, 0.0, 0.0, 1.12, 2.20, 0.18, 0.20, 0.035, OBSIDIAN, MAT_ENAMEL);
    mb_bevel_box(mb, 0.57, 0.36, 0.0, 0.04, 0.28, 0.08, 0.015, 0.005, SILVER_DEEP, MAT_ALLOY);
    mb_decal(mb, 0.0, 0.0, 0.094, 0.96, 2.02, 0.14, PORCELAIN, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.86, 0.098, 0.30, 0.075, 0.037, OBSIDIAN, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.28, 0.098, 0.80, 0.68, 0.08, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.0, -0.36, 0.099, 0.78, 0.22, 0.07, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, 0.0, -0.36, 0.103, 0.38, 0.045, 0.02, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.0, -0.88, 0.098, 0.34, 0.032, 0.016, UI_INK, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.0, 0.106, 0.96, 2.02, 0.14, PAPER, MAT_GLASS);
    write_mesh_part(out, mb);
    // part 2: badge
    mb_clear(mb);
    mb_hollow_frame(mb, -0.13, 0.11, -0.05, 0.48, 0.48, 0.14, 0.105, 0.11, SKY_COBALT, MAT_ENAMEL);
    mb_hollow_frame(mb, 0.13, -0.11, 0.05, 0.48, 0.48, 0.14, 0.105, 0.11, SAPPHIRE, MAT_ENAMEL);
    write_mesh_part(out, mb);
    // host symbols & eyes
    mb_clear(mb);
    mb_decal(mb, -0.08, 0.16, 0.0, 0.46, 0.055, 0.025, UI_INK, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.0, 0.0, 0.62, 0.045, 0.02, UI_LINE, MAT_DISPLAY);
    mb_decal(mb, -0.18, -0.20, 0.0, 0.24, 0.11, 0.055, EMERALD, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.36, 0.024, OBSIDIAN); write_mesh_part(out, mb);

    // === Scene 2: Agent (KWork Folio Dock + 3 Staggered Task Cards + Verified Medallion) ===
    write_scene_hdr(out, 5, 0, 0.0, -0.48, 0.398, 1.24, 0.36);
    mb_clear(mb); mb_ground_shadow(mb, -1.34, 2.50, 1.25); write_mesh_part(out, mb);
    // part 0: dock
    mb_clear(mb);
    mb_bevel_box(mb, 0.0, -0.04, -0.34, 3.44, 2.08, 0.15, 0.20, 0.035, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, -1.02, 0.16, 0.22, 1.26, 0.42, 0.18, 0.12, 0.03, PORCELAIN, MAT_ENAMEL);
    mb_bevel_box(mb, 0.0, -0.48, 0.24, 3.48, 1.24, 0.20, 0.18, 0.04, PORCELAIN, MAT_ENAMEL);
    mb_bevel_disc(mb, -1.46, -0.06, 0.35, 0.048, 0.05, 0.015, SILVER_DEEP, MAT_ALLOY);
    mb_bevel_disc(mb, 1.46, -0.06, 0.35, 0.048, 0.05, 0.015, SILVER_DEEP, MAT_ALLOY);
    mb_bevel_box(mb, 0.0, -0.48, 0.35, 1.56, 0.48, 0.08, 0.13, 0.02, OBSIDIAN, MAT_ENAMEL);
    write_mesh_part(out, mb);
    // parts 1..3: 3 cards
    let c_xs: f32[3] = [-1.06, 0.0, 1.06];
    let c_ys: f32[3] = [0.24, 0.44, 0.18];
    let c_zs: f32[3] = [-0.12, -0.02, -0.12];
    let c_bg: Rgb[3] = [PAPER, SAPPHIRE, PAPER];
    let c_pill: Rgb[3] = [TEAL, PAPER, VIOLET];
    let c_l1: Rgb[3] = [UI_INK, PAPER, UI_INK];
    let c_l2: Rgb[3] = [UI_LINE, SKY_COBALT, UI_LINE];
    for i in 0..3 {
        mb_clear(mb);
        let cx = c_xs[i]; let cy = c_ys[i]; let cz = c_zs[i];
        mb_bevel_box(mb, cx, cy, cz, 1.04, 1.76, 0.12, 0.14, 0.025, c_bg[i], MAT_ENAMEL);
        mb_decal(mb, cx - 0.18, cy + 0.62, cz + 0.065, 0.44, 0.12, 0.06, c_pill[i], MAT_DISPLAY);
        mb_decal(mb, cx - 0.06, cy + 0.34, cz + 0.065, 0.68, 0.06, 0.03, c_l1[i], MAT_DISPLAY);
        mb_decal(mb, cx - 0.12, cy + 0.16, cz + 0.065, 0.56, 0.05, 0.025, c_l2[i], MAT_DISPLAY);
        mb_decal(mb, cx - 0.08, cy - 0.02, cz + 0.065, 0.64, 0.05, 0.025, c_l2[i], MAT_DISPLAY);
        write_mesh_part(out, mb);
    }
    // part 4: medallion
    mb_clear(mb); mb_verified_medallion(mb, 1.66, -0.78, 0.50, 0.35); write_mesh_part(out, mb);
    // host symbols & eyes
    mb_clear(mb);
    mb_decal(mb, -0.54, 0.0, 0.0, 0.09, 0.09, 0.045, EMERALD, MAT_DISPLAY);
    mb_decal(mb, 0.08, 0.0, 0.0, 0.86, 0.06, 0.03, PAPER, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.36, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 3: ClayVault (Gate + Key + Verified Ticket) ===
    write_scene_hdr(out, 3, 2, 1.14, 0.24, 0.158, 1.06, 0.42);
    mb_clear(mb); mb_ground_shadow(mb, -1.06, 2.05, 0.95); write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 0.0, 0.02, 0.0, 0.82, 1.72, 0.42, 0.20, 0.045, PORCELAIN, MAT_ENAMEL);
    mb_bevel_box(mb, 0.0, -0.06, 0.18, 0.26, 0.82, 0.10, 0.08, 0.015, OBSIDIAN, MAT_ENAMEL);
    mb_bevel_disc(mb, 0.0, 0.56, 0.20, 0.13, 0.08, 0.02, VIOLET, MAT_ENAMEL);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_hollow_frame(mb, -1.42, 0.02, 0.04, 0.72, 0.72, 0.36, 0.16, 0.18, GRAPHITE, MAT_ALLOY);
    mb_bevel_box(mb, -0.78, 0.02, 0.04, 0.72, 0.17, 0.15, 0.05, 0.02, GRAPHITE, MAT_ALLOY);
    mb_bevel_box(mb, -0.62, -0.14, 0.04, 0.13, 0.18, 0.14, 0.03, 0.015, AMBER, MAT_ENAMEL);
    mb_bevel_box(mb, -0.44, -0.11, 0.04, 0.12, 0.13, 0.14, 0.03, 0.015, AMBER, MAT_ENAMEL);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 1.18, 0.02, 0.06, 1.12, 1.38, 0.18, 0.16, 0.035, PAPER, MAT_ENAMEL);
    mb_verified_medallion(mb, 1.42, -0.36, 0.18, 0.26);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_decal(mb, -0.12, 0.20, 0.0, 0.56, 0.13, 0.065, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, 0.0, -0.06, 0.0, 0.78, 0.06, 0.03, UI_INK, MAT_DISPLAY);
    mb_decal(mb, -0.08, -0.24, 0.0, 0.62, 0.05, 0.025, UI_LINE, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.42, 0.024, OBSIDIAN); write_mesh_part(out, mb);

    // === Scene 4: ClayShield (Padlock Body + U-Shackle) ===
    write_scene_hdr(out, 2, 0, 0.0, -0.24, 0.256, 1.24, 0.44);
    mb_clear(mb); mb_ground_shadow(mb, -1.08, 1.55, 0.90); write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 0.0, -0.24, 0.0, 1.66, 1.32, 0.44, 0.24, 0.05, PORCELAIN, MAT_ENAMEL);
    mb_bevel_box(mb, 0.0, -0.24, 0.18, 1.28, 0.96, 0.12, 0.16, 0.025, NAVY_PLATE, MAT_ENAMEL);
    let s_bx: f32[4] = [-0.62, 0.62, -0.62, 0.62];
    let s_by: f32[4] = [0.22, 0.22, -0.70, -0.70];
    for i in 0..4 { mb_bevel_disc(mb, s_bx[i], s_by[i], 0.22, 0.05, 0.05, 0.015, SILVER, MAT_ALLOY); }
    write_mesh_part(out, mb);
    mb_clear(mb); mb_u_shackle(mb, 0.0, 0.46, -0.02, 0.46, 0.34, 0.115, GRAPHITE, MAT_ALLOY); write_mesh_part(out, mb);
    mb_clear(mb); mb_verified_medallion(mb, 0.0, 0.0, 0.0, 0.32); write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.44, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 5: ClayRelease (Console Deck + Active Tile + Fader Knob) ===
    write_scene_hdr(out, 3, 1, 0.0, 0.28, 0.298, 0.76, 0.36);
    mb_clear(mb); mb_ground_shadow(mb, -1.06, 1.95, 0.95); write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 0.0, -0.04, 0.0, 2.58, 1.52, 0.28, 0.22, 0.045, PORCELAIN, MAT_ENAMEL);
    mb_bevel_box(mb, -0.78, 0.22, 0.14, 0.58, 0.62, 0.12, 0.10, 0.02, SLATE, MAT_ENAMEL);
    mb_decal(mb, -0.78, 0.34, 0.205, 0.34, 0.06, 0.03, PAPER, MAT_DISPLAY);
    mb_bevel_box(mb, 0.78, 0.22, 0.14, 0.58, 0.62, 0.12, 0.10, 0.02, EMERALD, MAT_ENAMEL);
    mb_decal(mb, 0.78, 0.34, 0.205, 0.34, 0.06, 0.03, PAPER, MAT_DISPLAY);
    mb_bevel_box(mb, 0.0, -0.44, 0.12, 1.96, 0.20, 0.08, 0.10, 0.015, OBSIDIAN, MAT_ENAMEL);
    for t in 0..5 { mb_decal(mb, -0.76 + t * 0.38, -0.64, 0.145, 0.03, 0.09, 0.015, UI_LINE, MAT_DISPLAY); }
    write_mesh_part(out, mb);
    mb_clear(mb); mb_bevel_box(mb, 0.0, 0.28, 0.20, 0.72, 0.76, 0.18, 0.13, 0.028, SAPPHIRE, MAT_ENAMEL); write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 0.0, -0.44, 0.20, 0.40, 0.32, 0.18, 0.10, 0.03, SILVER, MAT_ALLOY);
    mb_decal(mb, 0.0, -0.44, 0.295, 0.08, 0.16, 0.04, SAPPHIRE, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_decal(mb, 0.0, 0.12, 0.0, 0.40, 0.07, 0.035, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.0, -0.08, 0.0, 0.28, 0.05, 0.025, SKY_COBALT, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.36, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 6: ClayRust (Desktop Display + Mobile/Web + Sapphire Core Bridge) ===
    write_scene_hdr(out, 3, 2, 0.0, 0.0, 0.108, 0.84, 0.36);
    mb_clear(mb); mb_ground_shadow(mb, -1.08, 2.05, 0.95); write_mesh_part(out, mb);
    mb_clear(mb);
    mb.has_xform = true;
    mb.xform = mat4_mul(mat4_translate(-0.66, 0.12, -0.06), mat4_rot_y(0.10));
    mb_bevel_box(mb, 0.0, 0.0, 0.0, 1.72, 1.18, 0.16, 0.14, 0.03, PORCELAIN, MAT_ENAMEL);
    mb_bevel_box(mb, 0.0, -0.68, -0.02, 0.28, 0.28, 0.10, 0.04, 0.015, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, 0.0, -0.82, 0.02, 0.74, 0.08, 0.28, 0.04, 0.015, SILVER, MAT_ALLOY);
    mb_decal(mb, 0.0, 0.0, 0.085, 1.50, 0.96, 0.07, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.54, 0.0, 0.089, 0.34, 0.84, 0.04, UI_MUTED, MAT_DISPLAY);
    mb_decal(mb, 0.18, 0.16, 0.089, 0.92, 0.34, 0.05, UI_MUTED, MAT_DISPLAY);
    mb_decal(mb, 0.18, -0.22, 0.091, 0.72, 0.20, 0.06, SAPPHIRE, MAT_DISPLAY);
    mb.has_xform = false;
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb.has_xform = true;
    mb.xform = mat4_mul(mat4_translate(0.96, -0.02, 0.12), mat4_rot_y(-0.14));
    mb_bevel_box(mb, 0.0, 0.0, 0.0, 0.92, 1.48, 0.16, 0.16, 0.03, OBSIDIAN, MAT_ENAMEL);
    mb_decal(mb, 0.0, 0.0, 0.085, 0.76, 1.30, 0.10, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.52, 0.089, 0.26, 0.06, 0.03, OBSIDIAN, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.14, 0.089, 0.60, 0.42, 0.06, UI_MUTED, MAT_DISPLAY);
    mb_decal(mb, 0.0, -0.28, 0.091, 0.58, 0.18, 0.06, SAPPHIRE, MAT_DISPLAY);
    mb.has_xform = false;
    write_mesh_part(out, mb);
    mb_clear(mb); mb_bevel_box(mb, 0.0, 0.0, 0.0, 0.84, 0.62, 0.20, 0.16, 0.035, SAPPHIRE, MAT_ENAMEL); write_mesh_part(out, mb);
    mb_clear(mb);
    mb_hollow_frame(mb, 0.0, 0.0, 0.0, 0.42, 0.42, 0.12, 0.075, 0.04, PAPER, MAT_ENAMEL);
    mb_bevel_disc(mb, 0.0, 0.0, 0.02, 0.095, 0.05, 0.015, AMBER, MAT_ENAMEL);
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.36, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 7: Studio (Command Display + Mac Studio Node + Linux Workstation Tower) ===
    write_scene_hdr(out, 3, 0, 0.34, 0.12, 0.078, 1.38, 0.40);
    mb_clear(mb); mb_ground_shadow(mb, -1.34, 2.75, 1.32); write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 0.0, 0.22, -0.08, 2.72, 1.76, 0.18, 0.18, 0.035, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, 0.0, -0.78, -0.10, 0.38, 0.36, 0.12, 0.05, 0.015, SILVER_DEEP, MAT_ALLOY);
    mb_bevel_box(mb, 0.0, -0.96, -0.02, 1.04, 0.10, 0.42, 0.05, 0.018, SILVER, MAT_ALLOY);
    mb_decal(mb, 0.0, 0.22, 0.016, 2.48, 1.52, 0.10, PORCELAIN, MAT_DISPLAY);
    mb_decal(mb, 0.0, 0.82, 0.020, 2.48, 0.22, 0.06, PAPER, MAT_DISPLAY);
    for i in 0..3 { mb_decal(mb, -1.06 + i * 0.11, 0.82, 0.024, 0.055, 0.055, 0.027, dots[i], MAT_DISPLAY); }
    mb_decal(mb, 0.86, 0.82, 0.024, 0.46, 0.11, 0.055, MINT, MAT_DISPLAY);
    mb_decal(mb, -0.82, 0.12, 0.020, 0.62, 1.02, 0.06, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.82, 0.44, 0.024, 0.44, 0.06, 0.03, UI_INK, MAT_DISPLAY);
    mb_decal(mb, -0.82, 0.24, 0.024, 0.44, 0.18, 0.04, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, -0.82, -0.08, 0.024, 0.44, 0.18, 0.04, EMERALD, MAT_DISPLAY);
    mb_bevel_box(mb, 0.34, 0.12, 0.030, 1.46, 1.02, 0.08, 0.11, 0.02, NAVY_PLATE, MAT_ENAMEL);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, -1.64, -0.44, 0.34, 0.92, 0.62, 0.72, 0.16, 0.035, SILVER, MAT_ALLOY);
    mb_decal(mb, -1.42, -0.58, 0.705, 0.16, 0.05, 0.025, OBSIDIAN, MAT_DISPLAY);
    mb_decal(mb, -1.84, -0.58, 0.705, 0.055, 0.055, 0.027, EMERALD, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 1.68, -0.22, 0.30, 0.78, 1.18, 0.68, 0.14, 0.032, GRAPHITE, MAT_ENAMEL);
    mb_decal(mb, 1.68, 0.14, 0.645, 0.48, 0.07, 0.035, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, 1.68, -0.04, 0.645, 0.48, 0.07, 0.035, EMERALD, MAT_DISPLAY);
    mb_verified_medallion(mb, 1.88, 0.52, 0.56, 0.30);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_decal(mb, -0.24, 0.16, 0.0, 0.62, 0.075, 0.035, EMERALD, MAT_DISPLAY);
    mb_decal(mb, -0.08, -0.02, 0.0, 0.94, 0.06, 0.03, SKY_COBALT, MAT_DISPLAY);
    mb_decal(mb, -0.18, -0.18, 0.0, 0.74, 0.055, 0.028, PAPER, MAT_DISPLAY);
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.40, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 8: Klang (K Compiler Slate + Anodized K Core Tile + Cordis Ring & Medallion) ===
    write_scene_hdr(out, 3, 1, -1.46, -0.20, 0.392, 0.92, 0.38);
    mb_clear(mb); mb_ground_shadow(mb, -1.34, 2.62, 1.30); write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, 0.26, 0.06, -0.04, 3.12, 1.98, 0.28, 0.20, 0.04, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, 0.26, 0.06, 0.09, 2.86, 1.72, 0.08, 0.14, 0.02, OBSIDIAN, MAT_ENAMEL);
    let k_bx: f32[4] = [-1.08, 1.60, -1.08, 1.60];
    let k_by: f32[4] = [0.80, 0.80, -0.68, -0.68];
    for i in 0..4 { mb_bevel_disc(mb, k_bx[i], k_by[i], 0.125, 0.05, 0.045, 0.014, SILVER_DEEP, MAT_ALLOY); }
    mb_decal(mb, 0.26, 0.06, 0.134, 2.66, 1.52, 0.10, PORCELAIN, MAT_DISPLAY);
    mb_decal(mb, 0.26, 0.62, 0.138, 2.42, 0.22, 0.06, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.78, 0.62, 0.142, 0.09, 0.09, 0.045, OBSIDIAN, MAT_DISPLAY);
    mb_decal(mb, -0.30, 0.62, 0.142, 0.66, 0.06, 0.03, UI_INK, MAT_DISPLAY);
    mb_decal(mb, 1.18, 0.62, 0.142, 0.42, 0.12, 0.06, MINT, MAT_DISPLAY);
    mb_decal(mb, -0.34, -0.12, 0.138, 1.22, 1.08, 0.07, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.80, -0.12, 0.142, 0.04, 0.78, 0.02, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, -0.46, 0.24, 0.142, 0.46, 0.06, 0.03, VIOLET, MAT_DISPLAY);
    mb_decal(mb, -0.34, 0.06, 0.142, 0.72, 0.055, 0.025, UI_INK, MAT_DISPLAY);
    mb_decal(mb, -0.38, -0.12, 0.142, 0.62, 0.055, 0.025, UI_LINE, MAT_DISPLAY);
    mb_decal(mb, -0.30, -0.30, 0.142, 0.78, 0.055, 0.025, TEAL, MAT_DISPLAY);
    mb_decal(mb, -0.52, -0.48, 0.142, 0.34, 0.11, 0.055, EMERALD, MAT_DISPLAY);
    let k_acc: Rgb[3] = [SAPPHIRE, TEAL, AMBER];
    for idx in 0..3 {
        let ty = 0.22 - idx * 0.34;
        mb_decal(mb, 0.96, ty, 0.138, 1.04, 0.28, 0.06, PAPER, MAT_DISPLAY);
        mb_decal(mb, 0.58, ty, 0.142, 0.16, 0.12, 0.05, k_acc[idx], MAT_DISPLAY);
        mb_decal(mb, 0.98, ty + 0.04, 0.142, 0.48, 0.05, 0.025, UI_INK, MAT_DISPLAY);
        mb_decal(mb, 0.94, ty - 0.05, 0.142, 0.40, 0.04, 0.02, UI_LINE, MAT_DISPLAY);
        mb_decal(mb, 1.36, ty, 0.142, 0.065, 0.065, 0.032, EMERALD, MAT_DISPLAY);
    }
    mb_decal(mb, 0.26, 0.06, 0.146, 2.66, 1.52, 0.10, PAPER, MAT_GLASS);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_bevel_box(mb, -1.46, -0.20, 0.18, 1.06, 1.06, 0.20, 0.20, 0.035, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, -1.46, -0.20, 0.28, 0.92, 0.92, 0.20, 0.18, 0.035, OBSIDIAN, MAT_ENAMEL);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_hollow_frame(mb, 1.58, 0.80, 0.32, 0.48, 0.48, 0.14, 0.10, 0.12, SAPPHIRE, MAT_ENAMEL);
    mb_verified_medallion(mb, 1.74, -0.62, 0.38, 0.35);
    write_mesh_part(out, mb);
    mb_clear(mb);
    mb_decal(mb, -0.15, 0.0, 0.0, 0.11, 0.46, 0.03, PAPER, MAT_DISPLAY);
    mb.has_xform = true;
    mb.xform = mat4_mul(mat4_translate(0.06, 0.105, 0.0), mat4_rot_z(0.76));
    mb_decal(mb, 0.0, 0.0, 0.0, 0.32, 0.105, 0.03, SILVER_DEEP, MAT_DISPLAY);
    mb.xform = mat4_mul(mat4_translate(0.06, -0.105, 0.0), mat4_rot_z(-0.76));
    mb_decal(mb, 0.0, 0.0, 0.0, 0.32, 0.105, 0.03, PAPER, MAT_DISPLAY);
    mb.has_xform = false;
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.38, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 9: Krun (MicroVM Host Chassis + Crimson MicroVM Core Tile + Formal Guard) ===
    write_scene_hdr(out, 3, 1, 1.46, -0.20, 0.392, 0.92, 0.38);
    mb_clear(mb); mb_ground_shadow(mb, -1.34, 2.62, 1.30); write_mesh_part(out, mb);
    // part 0: slate
    mb_clear(mb);
    mb_bevel_box(mb, -0.26, 0.06, -0.04, 3.12, 1.98, 0.28, 0.20, 0.04, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, -0.26, 0.06, 0.09, 2.86, 1.72, 0.08, 0.14, 0.02, OBSIDIAN, MAT_ENAMEL);
    let kr_bx: f32[4] = [-1.60, 1.08, -1.60, 1.08];
    let kr_by: f32[4] = [0.80, 0.80, -0.68, -0.68];
    for i in 0..4 { mb_bevel_disc(mb, kr_bx[i], kr_by[i], 0.125, 0.05, 0.045, 0.014, SILVER_DEEP, MAT_ALLOY); }
    mb_decal(mb, -0.26, 0.06, 0.134, 2.66, 1.52, 0.10, PORCELAIN, MAT_DISPLAY);
    mb_decal(mb, -0.26, 0.62, 0.138, 2.42, 0.22, 0.06, PAPER, MAT_DISPLAY);
    mb_decal(mb, -1.22, 0.62, 0.142, 0.28, 0.11, 0.05, SAPPHIRE, MAT_DISPLAY);
    mb_decal(mb, -0.88, 0.62, 0.142, 0.28, 0.11, 0.05, OBSIDIAN, MAT_DISPLAY);
    mb_decal(mb, -0.54, 0.62, 0.142, 0.28, 0.11, 0.05, AMBER, MAT_DISPLAY);
    mb_decal(mb, 0.66, 0.62, 0.142, 0.44, 0.12, 0.06, MINT, MAT_DISPLAY);
    mb_decal(mb, -0.86, -0.12, 0.138, 1.22, 1.08, 0.07, PAPER, MAT_DISPLAY);
    for row in 0..4 {
        for col in 0..4 {
            let sx = -1.24 + (col as f32) * 0.255;
            let sy = 0.20 - (row as f32) * 0.215;
            let tone = if (row == 0 && col == 0) || (row == 0 && col == 1) || (row == 1 && col == 0) || (row == 2 && col == 2) {
                EMERALD
            } else if (row == 0 && col == 2) || (row == 1 && col == 2) || (row == 2 && col == 0) {
                CORAL
            } else if (row == 1 && col == 1) || (row == 2 && col == 1) || (row == 3 && col == 0) {
                MINT
            } else {
                UI_MUTED
            };
            mb_decal(mb, sx, sy, 0.142, 0.19, 0.145, 0.04, tone, MAT_DISPLAY);
        }
    }
    let kr_acc: Rgb[3] = [CRIMSON, TEAL, SAPPHIRE];
    for idx in 0..3 {
        let ty = 0.22 - (idx as f32) * 0.34;
        mb_decal(mb, 0.44, ty, 0.138, 1.04, 0.28, 0.06, PAPER, MAT_DISPLAY);
        mb_decal(mb, 0.06, ty, 0.142, 0.16, 0.12, 0.05, kr_acc[idx], MAT_DISPLAY);
        mb_decal(mb, 0.48, ty + 0.04, 0.142, 0.52, 0.05, 0.025, UI_INK, MAT_DISPLAY);
        mb_decal(mb, 0.42, ty - 0.05, 0.142, 0.40, 0.04, 0.02, UI_LINE, MAT_DISPLAY);
        mb_decal(mb, 0.84, ty, 0.142, 0.065, 0.065, 0.032, EMERALD, MAT_DISPLAY);
    }
    mb_decal(mb, -0.26, 0.06, 0.146, 2.66, 1.52, 0.10, PAPER, MAT_GLASS);
    write_mesh_part(out, mb);
    // part 1: core_tile
    mb_clear(mb);
    mb_bevel_box(mb, 1.46, -0.20, 0.18, 1.06, 1.06, 0.20, 0.20, 0.035, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, 1.46, -0.20, 0.28, 0.92, 0.92, 0.20, 0.18, 0.035, CRIMSON, MAT_ENAMEL);
    write_mesh_part(out, mb);
    // part 2: guard
    mb_clear(mb);
    mb_hollow_frame(mb, -1.58, 0.80, 0.32, 0.48, 0.48, 0.14, 0.10, 0.12, CORAL, MAT_ENAMEL);
    mb_verified_medallion(mb, -1.74, -0.62, 0.38, 0.35);
    write_mesh_part(out, mb);
    // host symbols & eyes
    mb_clear(mb);
    mb.has_xform = true;
    mb.xform = mat4_mul(mat4_translate(-0.08, 0.095, 0.0), mat4_rot_z(-0.72));
    mb_decal(mb, 0.0, 0.0, 0.0, 0.28, 0.09, 0.03, PAPER, MAT_DISPLAY);
    mb.xform = mat4_mul(mat4_translate(-0.08, -0.095, 0.0), mat4_rot_z(0.72));
    mb_decal(mb, 0.0, 0.0, 0.0, 0.28, 0.09, 0.03, PAPER, MAT_DISPLAY);
    mb.xform = mat4_mul(mat4_translate(0.14, 0.095, 0.0), mat4_rot_z(-0.72));
    mb_decal(mb, 0.0, 0.0, 0.0, 0.28, 0.09, 0.03, PORCELAIN, MAT_DISPLAY);
    mb.xform = mat4_mul(mat4_translate(0.14, -0.095, 0.0), mat4_rot_z(0.72));
    mb_decal(mb, 0.0, 0.0, 0.0, 0.28, 0.09, 0.03, PORCELAIN, MAT_DISPLAY);
    mb.has_xform = false;
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.38, 0.024, PAPER); write_mesh_part(out, mb);

    // === Scene 10: Kfik (Edge AI Gateway Appliance + Emerald Gateway Core + Control Ring) ===
    write_scene_hdr(out, 3, 1, -1.46, -0.20, 0.392, 0.92, 0.38);
    mb_clear(mb); mb_ground_shadow(mb, -1.34, 2.62, 1.30); write_mesh_part(out, mb);
    // part 0: slate
    mb_clear(mb);
    mb_bevel_box(mb, 0.26, 0.06, -0.04, 3.12, 1.98, 0.28, 0.20, 0.04, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, 0.26, 0.06, 0.09, 2.86, 1.72, 0.08, 0.14, 0.02, OBSIDIAN, MAT_ENAMEL);
    let kf_bx: f32[4] = [-1.08, 1.60, -1.08, 1.60];
    let kf_by: f32[4] = [0.80, 0.80, -0.68, -0.68];
    for i in 0..4 { mb_bevel_disc(mb, kf_bx[i], kf_by[i], 0.125, 0.05, 0.045, 0.014, SILVER_DEEP, MAT_ALLOY); }
    mb_decal(mb, 0.26, 0.06, 0.134, 2.66, 1.52, 0.10, PORCELAIN, MAT_DISPLAY);
    mb_decal(mb, 0.26, 0.62, 0.138, 2.42, 0.22, 0.06, PAPER, MAT_DISPLAY);
    mb_decal(mb, -0.78, 0.62, 0.142, 0.10, 0.10, 0.05, EMERALD, MAT_DISPLAY);
    mb_decal(mb, -0.28, 0.62, 0.142, 0.68, 0.06, 0.03, UI_INK, MAT_DISPLAY);
    mb_decal(mb, 1.18, 0.62, 0.142, 0.44, 0.12, 0.06, MINT, MAT_DISPLAY);
    mb_decal(mb, -0.34, -0.12, 0.138, 1.22, 1.08, 0.07, PAPER, MAT_DISPLAY);
    let kf_acc: Rgb[4] = [EMERALD, SAPPHIRE, TEAL, VIOLET];
    for idx in 0..4 {
        let ry = 0.26 - (idx as f32) * 0.245;
        mb_decal(mb, -0.76, ry, 0.142, 0.20, 0.11, 0.045, kf_acc[idx], MAT_DISPLAY);
        mb_decal(mb, -0.26, ry, 0.142, 0.64, 0.055, 0.025, UI_LINE, MAT_DISPLAY);
        mb_decal(mb, 0.14, ry, 0.142, 0.07, 0.07, 0.035, EMERALD, MAT_DISPLAY);
    }
    let kf_bars: f32[3] = [0.64, 0.48, 0.56];
    for idx in 0..3 {
        let ty = 0.22 - (idx as f32) * 0.34;
        let bar_w = kf_bars[idx];
        mb_decal(mb, 0.96, ty, 0.138, 1.04, 0.28, 0.06, PAPER, MAT_DISPLAY);
        mb_decal(mb, 0.56, ty, 0.142, 0.12, 0.12, 0.06, EMERALD, MAT_DISPLAY);
        mb_decal(mb, 0.70 + bar_w * 0.5, ty + 0.04, 0.142, bar_w, 0.05, 0.025, UI_INK, MAT_DISPLAY);
        mb_decal(mb, 0.94, ty - 0.05, 0.142, 0.44, 0.04, 0.02, MINT, MAT_DISPLAY);
    }
    mb_decal(mb, 0.26, 0.06, 0.146, 2.66, 1.52, 0.10, PAPER, MAT_GLASS);
    write_mesh_part(out, mb);
    // part 1: core_tile
    mb_clear(mb);
    mb_bevel_box(mb, -1.46, -0.20, 0.18, 1.06, 1.06, 0.20, 0.20, 0.035, SILVER, MAT_ALLOY);
    mb_bevel_box(mb, -1.46, -0.20, 0.28, 0.92, 0.92, 0.20, 0.18, 0.035, EMERALD_DEEP, MAT_ENAMEL);
    write_mesh_part(out, mb);
    // part 2: control
    mb_clear(mb);
    mb_hollow_frame(mb, 1.58, 0.80, 0.32, 0.48, 0.48, 0.14, 0.10, 0.12, EMERALD, MAT_ENAMEL);
    mb_verified_medallion(mb, 1.74, -0.62, 0.38, 0.35);
    write_mesh_part(out, mb);
    // host symbols & eyes
    mb_clear(mb);
    mb_decal(mb, -0.22, 0.0, 0.0, 0.09, 0.44, 0.03, PAPER, MAT_DISPLAY);
    mb_decal(mb, 0.22, 0.0, 0.0, 0.09, 0.44, 0.03, PAPER, MAT_DISPLAY);
    mb.has_xform = true;
    mb.xform = mat4_rot_z(0.785);
    mb_decal(mb, 0.0, 0.0, 0.0, 0.22, 0.22, 0.04, MINT, MAT_DISPLAY);
    mb.has_xform = false;
    write_mesh_part(out, mb);
    mb_clear(mb); mb_kui_eyes(mb, 0.38, 0.024, PAPER); write_mesh_part(out, mb);
}
