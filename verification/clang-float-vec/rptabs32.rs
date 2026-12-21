// Matched safe Rust 32-wide SoA-tiled particle control matching bench/klang/particles_vec.k.
mod bench;
use bench::*;

const N: i64 = 1000000;                   // BENCH_N
const STEPS: i64 = 200;

#[derive(Clone, Copy)]
struct F3 { x: f32, y: f32, z: f32 }

#[derive(Clone, Copy)]
struct P { pos: F3, vel: F3 }

fn main() {
    let mut r: u64 = 12345;
    let mut ps: Vec<P> = Vec::with_capacity(N as usize);
    for _ in 0..N {
        r = xs_next(r);
        ps.push(P {
            pos: F3 { x: xs_mod(r, 1024) as f32,
                      y: xs_mod(r >> 12, 1024) as f32,
                      z: xs_mod(r >> 24, 1024) as f32 },
            vel: F3 { x: (xs_mod(r >> 36, 256) - 128) as f32 / 16.0,
                      y: (xs_mod(r >> 44, 256) - 128) as f32 / 16.0,
                      z: (xs_mod(r >> 52, 256) - 128) as f32 / 16.0 },
        });
    }
    const B: usize = 32;
    let mut x = [0f32; B];
    let mut y = [0f32; B];
    let mut z = [0f32; B];
    let mut u = [0f32; B];
    let mut v = [0f32; B];
    let mut w = [0f32; B];
    for tile in ps.chunks_mut(B) {
        for (i, p) in tile.iter().enumerate() {
            x[i] = p.pos.x; y[i] = p.pos.y; z[i] = p.pos.z;
            u[i] = p.vel.x; v[i] = p.vel.y; w[i] = p.vel.z;
        }
        macro_rules! step { ($n:expr) => {
            for _ in 0..STEPS {
                for i in 0..$n {
                    v[i] -= 0.0625;
                    x[i] += u[i]; y[i] += v[i]; z[i] += w[i];
                    let bounce = y[i] < 0.0;
                    y[i] = y[i].abs();
                    v[i] = if bounce { v[i] * (-0.5) } else { v[i] };
                }
            }
        }}
        if tile.len() == B { step!(B); } else { step!(tile.len()); }
        for (i, p) in tile.iter_mut().enumerate() {
            p.pos = F3 { x: x[i], y: y[i], z: z[i] };
            p.vel.y = v[i];
        }
    }
    let mut total: i64 = 0;
    for p in &ps {
        total += (p.pos.x * 16.0) as i64 + (p.pos.y * 16.0) as i64 + (p.pos.z * 16.0) as i64;
    }
    emit(N);
    emit(total);
}
