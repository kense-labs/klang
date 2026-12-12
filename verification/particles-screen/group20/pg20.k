import std;
// The same simulation as particles.k with the vector update written out
// component by component, which is the shape the C++ AoS row has. The two
// K rows differ only in expression style, so the gap between them is what
// elementwise struct math (spec 6.1) costs -- it adds gravity's zero x and z
// components that the written-out form skips.
//
// All the arithmetic is exact in binary32 -- positions are integers, velocities
// and gravity are multiples of 1/16, and the only multiply is by 0.5 -- so
// every implementation must produce a bit-identical checksum whatever the
// backend does with association or FMA.

import rng;
import vec;

let N = 1000000;                          // BENCH_N
let STEPS = 200;
let B = 20;

// Same 24-byte AoS order as float3+float3. The y/z pairs are float2 so the
// step is one vector add; a scalar y then a scalar z makes clang insert a lane.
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
    // Particles do not interact, and each step is binary32-exact, so finishing
    // one cache-sized tile before the next matches a sweep of the whole pool.
    var x: f32[B] = [0.0; B];
    var y: f32[B] = [0.0; B];
    var z: f32[B] = [0.0; B];
    var u: f32[B] = [0.0; B];
    var v: f32[B] = [0.0; B];
    var w: f32[B] = [0.0; B];
    var base = 0;
    while base < ps.len {
        let n = if ps.len - base < B { ps.len - base } else { B };
        for i in n {
            let p = ps[base+i];
            x[i] = p.px;
            y[i] = p.pyz.x;
            z[i] = p.pyz.y;
            u[i] = p.vx;
            v[i] = p.vyz.x;
            w[i] = p.vyz.y;
        }
        if n == B {
        for s in STEPS {
            for i in 0..8 {
                v[i] -= 0.0625;
                x[i] += u[i];
                y[i] += v[i];
                z[i] += w[i];
                let bounce = y[i] < 0.0;
                y[i] = abs(y[i]);
                v[i] = if bounce { v[i] * (-0.5) } else { v[i] };
            }
            for i in 8..16 {
                v[i] -= 0.0625;
                x[i] += u[i];
                y[i] += v[i];
                z[i] += w[i];
                let bounce = y[i] < 0.0;
                y[i] = abs(y[i]);
                v[i] = if bounce { v[i] * (-0.5) } else { v[i] };
            }
            for i in 16..20 {
                v[i] -= 0.0625;
                x[i] += u[i];
                y[i] += v[i];
                z[i] += w[i];
                let bounce = y[i] < 0.0;
                y[i] = abs(y[i]);
                v[i] = if bounce { v[i] * (-0.5) } else { v[i] };
            }
        }
        } else {
        for s in STEPS {
            for i in n {
                v[i] -= 0.0625;
                x[i] += u[i];
                y[i] += v[i];
                z[i] += w[i];
                let bounce = y[i] < 0.0;
                y[i] = abs(y[i]);
                v[i] = if bounce { v[i] * (-0.5) } else { v[i] };
            }
        }
        }
        for i in n {
            ps[base+i].px = x[i];
            ps[base+i].pyz = float2 { y[i], z[i] };
            ps[base+i].vyz.x = v[i];
        }
        base += n;
    }
    var total = 0;
    for &p in ps {
        total += (p.px * 16.0) as i64 + (p.pyz.x * 16.0) as i64
               + (p.pyz.y * 16.0) as i64;
    }
    print(ps.len);
    print(total);
}
