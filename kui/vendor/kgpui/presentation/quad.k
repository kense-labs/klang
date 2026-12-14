namespace kgpui;
import math;

fn quad_revision(p: QuadPlan) -> i64 {
    let b = p.brush;
    var h: i64 = match b.kind { Solid => 1, Linear => 2, Slash => 3, Checker => 4 };
    h = h * 2 + (if p.dashed { 1 } else { 0 });
    h = h * 2 + (if b.oklab { 1 } else { 0 });
    for v in [p.bounds.w, p.bounds.h, p.pixels.w, p.pixels.h, p.pixels.x - p.bounds.x, p.pixels.y - p.bounds.y,
        b.direction.x, b.direction.y, b.offset, b.width, b.gap] { h = raster_mix(h, v); }
    if b.kind == BackgroundKind.Linear {
        h = raster_mix(h, (p.pixels.x as i64) & 3);
        h = raster_mix(h, (p.pixels.y as i64) & 3);
    }
    for c in [b.first, b.last, p.border] {
        for v in [c.r, c.g, c.b, c.a] { h = raster_mix(h, v); }
    }
    for i in 4 {
        h = raster_mix(h, p.widths[i]);
        h = raster_mix(h, p.radii[i]);
    }
    h + 4503599627370496
}
fn quad_byte(value: f32) -> u8 { round(clamp(value, 0.0, 1.0) * 255) as u8 }
fn append_quad(scene: Scene&, p: QuadPlan, version: i64) {
    let w = p.pixels.w as i64;
    let h = p.pixels.h as i64;
    let start = scene.begin_raster(version, w * h * 4);
    if start < 0 { return; }
    let dx = p.pixels.x - p.bounds.x + 0.5;
    let dy = p.pixels.y - p.bounds.y + 0.5;
    for y in h {
        for x in w {
            let c = p.quad_sample(dx + x, dy + y);
            let idx = start + 4 * (w * y + x);
            scene.raster_pixel(idx, Color { quad_byte(c.r), quad_byte(c.g), quad_byte(c.b) }, quad_byte(c.a));
        }
    }
    scene.finish_raster(version, start);
}
fn paint_quad(scene: Scene&, mask: Rect, q: PaintQuad, key: i64, scale: f32 = 1, opacity: f32 = 1) -> bool {
    if key <= 0 || key > 9007199254740991 { return false; }
    let p, ok = q.quad_plan(mask, scale, opacity);
    if !ok { return false; }
    let r = p.pixels;
    if r.w <= 0 || r.h <= 0 { return true; }
    let dest = Rect { r.x / scale, r.y / scale, r.w / scale, r.h / scale };
    if p.border.a == 0 && !p.rounded && p.brush.kind == BackgroundKind.Solid && p.brush.first.a == 1 {
        scene.draw(dest, dest, q.background.first.ink, Paint.Fill { 0 });
        return true;
    }
    if r.w > 8192 || r.h > 8192 || r.w * r.h > 4194304 { return false; }
    let w = r.w as i64;
    let h = r.h as i64;
    let version = p.quad_revision();
    var start = scene.bytes.len;
    block {
        let cached = scene.images.get(key);
        if cached {
            if cached.version != version || cached.width != w || cached.height != h { return false; }
            start = cached.start;
        }
    }
    if start == scene.bytes.len {
        scene.append_quad(p, version);
        let added = scene.images.insert(key, ImageRef { version, w, h, start });
    }
    scene.draw(dest, dest, gray(255), Paint.Image { key, version, w, h, start });
    true
}
