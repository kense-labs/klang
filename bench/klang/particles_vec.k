// Blocked 32-wide SoA particle step matching particles_scalar.k bit-for-bit.
// Keeps the exact particle array layout, RNG initialization, 200-step update,
// writeback, and checksum; uses abs(y) and a single-store select on velocity so
// Clang auto-vectorizes across NEON (ARM64) and AVX-512 (x86-64) once the
// blanket float-zero-cmp `#pragma clang loop vectorize(disable)` is removed.
import std;
import rng;
import vec;

let N = 1000000;                          // BENCH_N
let STEPS = 200;
let B = 32;

struct P { px: f32, pyz: float2, vx: f32, vyz: float2 }

fn main() {
    var ps: P[>..] = [];
    var r: u64 = 12345;
    for i in N {
        r = xs_next(r);
        let px = xs_mod(r, 1024) as f32;
        let py = xs_mod(r >> 12, 1024) as f32;
        let pz = xs_mod(r >> 24, 1024) as f32;
        let vx = (xs_mod(r >> 36, 256) - 128) as f32 / 16.0;
        let vy = (xs_mod(r >> 44, 256) - 128) as f32 / 16.0;
        let vz = (xs_mod(r >> 52, 256) - 128) as f32 / 16.0;
        ps.push(P { px: px, pyz: float2 { py, pz }, vx: vx, vyz: float2 { vy, vz } });
    }
    var x: f32[B] = [0.0; B];
    var y: f32[B] = [0.0; B];
    var z: f32[B] = [0.0; B];
    var u: f32[B] = [0.0; B];
    var v: f32[B] = [0.0; B];
    var w: f32[B] = [0.0; B];
    var total = 0;
    var base = 0;
    while base + B <= ps.len {
        let tile = ps[base..base + B];
        for i in B {
            let p = tile[i];
            x[i] = p.px;
            y[i] = p.pyz.x;
            z[i] = p.pyz.y;
            u[i] = p.vx;
            v[i] = p.vyz.x;
            w[i] = p.vyz.y;
        }
        for s in STEPS {
            for i in B {
                v[i] -= 0.0625;
                x[i] += u[i];
                y[i] += v[i];
                z[i] += w[i];
                let bounce = y[i] < 0.0;
                y[i] = abs(y[i]);
                let vi = v[i];
                let nv = if bounce { vi * (-0.5) } else { vi };
                v[i] = nv;
            }
        }
        for i in B {
            tile[i].px = x[i];
            tile[i].pyz = float2 { y[i], z[i] };
            tile[i].vyz.x = v[i];
            total += (x[i] * 16.0) as i64 + (y[i] * 16.0) as i64 + (z[i] * 16.0) as i64;
        }
        base += B;
    }
    if base < ps.len {
        let n = ps.len - base;
        for i in n {
            let p = ps[base + i];
            x[i] = p.px;
            y[i] = p.pyz.x;
            z[i] = p.pyz.y;
            u[i] = p.vx;
            v[i] = p.vyz.x;
            w[i] = p.vyz.y;
        }
        for s in STEPS {
            for i in n {
                v[i] -= 0.0625;
                x[i] += u[i];
                y[i] += v[i];
                z[i] += w[i];
                let bounce = y[i] < 0.0;
                y[i] = abs(y[i]);
                let vi = v[i];
                let nv = if bounce { vi * (-0.5) } else { vi };
                v[i] = nv;
            }
        }
        for i in n {
            ps[base + i].px = x[i];
            ps[base + i].pyz = float2 { y[i], z[i] };
            ps[base + i].vyz.x = v[i];
            total += (x[i] * 16.0) as i64 + (y[i] * 16.0) as i64 + (z[i] * 16.0) as i64;
        }
    }
    print(ps.len);
    print(total);
}
