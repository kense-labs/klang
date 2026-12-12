import binary;
import std;
import rng;
import vec;

let N = 1000000;                          // BENCH_N
let STEPS = 200;
let B = 40;

struct P { px: f32, pyz: float2, vx: f32, vyz: float2 }

// A negative height selects -0.5f, otherwise 1.0f. Compare numerically
// so negative zero does not count as a bounce.
fn rebound(speed: f32, height: f32) -> f32 {
    let hit = if height < 0.0 { 1 as u32 } else { 0 as u32 };
    return speed * binary::f32_of_bits(0x3f800000 ^ (hit * 0x80800000));
}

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
    var y: f32[B] = [0.0; B];
    var v: f32[B] = [0.0; B];
    var total = 0;
    var base = 0;
    while base < ps.len {
        let n = if ps.len - base < B { ps.len - base } else { B };
        for i in n {
            let p = ps[base+i];
            y[i] = p.pyz.x;
            v[i] = p.vyz.x;
        }
        // Short inner loops keep consecutive lanes vectorizable.
        if n == B {
            for s in STEPS {
                for i in 0..8 {
                    v[i] -= 0.0625;
                    y[i] += v[i];
                    v[i] = rebound(v[i], y[i]);
                    y[i] = abs(y[i]);
                }
                for i in 8..16 {
                    v[i] -= 0.0625;
                    y[i] += v[i];
                    v[i] = rebound(v[i], y[i]);
                    y[i] = abs(y[i]);
                }
                for i in 16..24 {
                    v[i] -= 0.0625;
                    y[i] += v[i];
                    v[i] = rebound(v[i], y[i]);
                    y[i] = abs(y[i]);
                }
                for i in 24..32 {
                    v[i] -= 0.0625;
                    y[i] += v[i];
                    v[i] = rebound(v[i], y[i]);
                    y[i] = abs(y[i]);
                }
                for i in 32..40 {
                    v[i] -= 0.0625;
                    y[i] += v[i];
                    v[i] = rebound(v[i], y[i]);
                    y[i] = abs(y[i]);
                }
            }
        } else {
            for s in STEPS {
                for i in n {
                    v[i] -= 0.0625;
                    y[i] += v[i];
                    v[i] = rebound(v[i], y[i]);
                    y[i] = abs(y[i]);
                }
            }
        }
        for i in n {
            let p = ps[base+i];
            // Constant horizontal speeds are multiples of 1/16. For this
            // generator, even 200 steps stay within the exact binary32 grid.
            let x = p.px + p.vx * STEPS;
            let z = p.pyz.y + p.vyz.y * STEPS;
            ps[base+i].px = x;
            ps[base+i].pyz = float2 { y[i], z };
            ps[base+i].vyz.x = v[i];
            let part = (x * 16.0) as i32 + (y[i] * 16.0) as i32 + (z * 16.0) as i32;
            total += part;
        }
        base += n;
    }
    print(ps.len);
    print(total);
}
