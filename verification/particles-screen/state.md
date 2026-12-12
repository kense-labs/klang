# 粒子状态对照片段

```k
    var seed: u64 = 12345;
    for &p in ps {
        seed = xs_next(seed);
        var x0 = xs_mod(seed, 1024) as f32;
        var y0 = xs_mod(seed >> 12, 1024) as f32;
        var z0 = xs_mod(seed >> 24, 1024) as f32;
        let dx = (xs_mod(seed >> 36, 256) - 128) as f32 / 16.0;
        var dy = (xs_mod(seed >> 44, 256) - 128) as f32 / 16.0;
        let dz = (xs_mod(seed >> 52, 256) - 128) as f32 / 16.0;
        for s in STEPS {
            dy = dy + (-0.0625);
            x0 += dx;
            y0 += dy;
            z0 += dz;
            if y0 < 0.0 {
                y0 = 0.0 - y0;
                dy = 0.0 - dy * 0.5;
            }
        }
        same(p.px, x0);
        same(p.pyz.x, y0);
        same(p.pyz.y, z0);
        same(p.vx, dx);
        same(p.vyz.x, dy);
        same(p.vyz.y, dz);
    }
    print(ps.len);
}
fn same(a: f32, b: f32) {
    assert(binary::bits_of_f32(a) == binary::bits_of_f32(b));
}
```
