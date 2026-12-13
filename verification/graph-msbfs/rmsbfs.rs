// Matched safe Rust multi-source bit-parallel BFS (MS-BFS) control with
// branchless SIMD-friendly post-pass matching bench/klang/graph_msbfs.k.
mod bench;
use bench::*;

const V: i64 = 500000;                   // BENCH_N
const DEG: i64 = 8;
const SOURCES: usize = 4;

fn main() {
    let nv = V as usize;
    let ne = (V * DEG) as usize;
    let mut r: u64 = 12345;
    let mut start = vec![0u32; nv + 1];
    for _ in 0..ne {
        r = xs_next(r);
        start[xs_mod(r, V) as usize + 1] += 1;
    }
    let mut offset = 0u32;
    for slot in &mut start[1..] {
        let size = *slot;
        *slot = offset;
        offset += size;
    }
    assert_eq!(offset as usize, ne);
    let mut out = vec![0u32; ne + 1];
    r = 12345;
    for _ in 0..ne {
        r = xs_next(r);
        let row = xs_mod(r, V) as usize + 1;
        let pos = start[row] as usize;
        out[pos] = xs_mod(r >> 24, V) as u32;
        start[row] = (pos + 1) as u32;
    }

    let mut seen = vec![0u8; nv];
    let mut cur = vec![0u8; nv];
    let mut nxt = vec![0u8; nv];
    let mut q: Vec<u32> = Vec::with_capacity(nv);
    let mut qn: Vec<u32> = Vec::with_capacity(nv);
    let mut seed: u64 = 999;
    for s in 0..SOURCES {
        seed = xs_next(seed);
        let u = xs_mod(seed, V) as usize;
        let bit = 1u8 << s;
        if cur[u] == 0 {
            q.push(u as u32);
        }
        seen[u] |= bit;
        cur[u] |= bit;
    }

    let mut total: i64 = 0;
    let mut depth: i64 = 0;
    let mut active = q.len();
    let mut cur_bits: i64 = SOURCES as i64;
    let mut dense = false;
    while active > 0 {
        total += cur_bits * depth;
        if !dense && active <= nv / 8 {
            qn.clear();
            let mut next_bits: i64 = 0;
            for &u32v in &q {
                let u = u32v as usize;
                let m = cur[u];
                cur[u] = 0;
                let lo = start[u] as usize;
                let hi = start[u + 1] as usize;
                for &w32 in &out[lo..hi] {
                    let w = w32 as usize;
                    let s = seen[w];
                    let add = m & (s ^ 15);
                    if add != 0 {
                        if nxt[w] == 0 {
                            qn.push(w32);
                        }
                        seen[w] = s | add;
                        nxt[w] |= add;
                    }
                }
            }
            q.clear();
            for &w32 in &qn {
                let w = w32 as usize;
                let m = nxt[w];
                cur[w] = m;
                nxt[w] = 0;
                next_bits += ((m & 1) + ((m >> 1) & 1) + ((m >> 2) & 1) + ((m >> 3) & 1)) as i64;
                q.push(w32);
            }
            active = q.len();
            cur_bits = next_bits;
            if active > nv / 8 {
                dense = true;
            }
        } else {
            let mut pos = 0usize;
            for u in 0..nv {
                let m = cur[u];
                let hi = start[u + 1] as usize;
                if m != 0 {
                    for &w32 in &out[pos..hi] {
                        nxt[w32 as usize] |= m;
                    }
                }
                pos = hi;
            }
            let mut next_active = 0usize;
            let mut next_bits: i64 = 0;
            for v in 0..nv {
                let s = seen[v];
                let add = nxt[v] & (s ^ 15);
                nxt[v] = 0;
                cur[v] = add;
                seen[v] = s | add;
                next_bits += ((add & 1) + ((add >> 1) & 1) + ((add >> 2) & 1) + ((add >> 3) & 1)) as i64;
                next_active += (add != 0) as usize;
            }
            active = next_active;
            cur_bits = next_bits;
            if active <= nv / 8 {
                q.clear();
                if active > 0 {
                    for v in 0..nv {
                        if cur[v] != 0 {
                            q.push(v as u32);
                        }
                    }
                }
                dense = false;
            }
        }
        depth += 1;
    }
    emit(V + ne as i64);
    emit(total);
}
