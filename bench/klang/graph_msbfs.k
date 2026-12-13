// Stable CSR with bit-parallel multi-source BFS (MS-BFS) across all 4 sources.
// Each vertex holds a 4-bit mask (one bit per source) for visited and frontier
// sets, merging overlapping frontiers across sources into sequential scans of out.
// Branchless SIMD-friendly post-pass over seen.len eliminates K_IDX and LUT stalls.
import rng;
import std;

let V = 1000000;                         // BENCH_N
let DEG = 8;
let SOURCES = 4;

var seen: u8[>..] = [];
type Vertex = u32 in seen;
var out: Vertex[>..] = [];
type EdgeEnd = u32;

fn msbfs(srcs: Vertex[4], start: EdgeEnd[>..]&) -> i64 {
    let nv = seen.len;
    assert(nv == V);
    assert(start.len > nv);
    var cur: u8[>..] = [];
    var nxt: u8[>..] = [];
    for v in nv { cur.push(0); }
    for v in nv { nxt.push(0); }
    assert(cur.len == nv && nxt.len == nv);
    var q: Vertex[>..<] = [];
    var qn: Vertex[>..<] = [];
    for s in SOURCES {
        let u = srcs[s];
        let bit = (1 as u8) << (s as u8);
        if cur[u] == 0 {
            q.push(u);
        }
        seen[u] |= bit;
        cur[u] |= bit;
    }

    var total = 0;
    var depth = 0;
    var active = q.len;
    var cur_bits = SOURCES;
    var dense = false;

    while active > 0 {
        total += cur_bits * depth;
        if !dense && active <= nv / 8 {
            qn.clear();
            var next_bits = 0;
            for u in q {
                let m = cur[u];
                cur[u] = 0;
                for w in out[start[u]..start[u as i64 + 1]] {
                    let s = seen[w];
                    let add = m & (s ^ 15);
                    if add != 0 {
                        if nxt[w] == 0 {
                            qn.push(w);
                        }
                        seen[w] = s | add;
                        nxt[w] |= add;
                    }
                }
            }
            q.clear();
            for w in qn {
                let m = nxt[w];
                cur[w] = m;
                nxt[w] = 0;
                next_bits += (m & 1) + ((m >> 1) & 1) + ((m >> 2) & 1) + ((m >> 3) & 1);
                q.push(w);
            }
            active = q.len;
            cur_bits = next_bits;
            if active > nv / 8 {
                dense = true;
            }
        } else {
            var pos: u32 = 0;
            for u in nv {
                let m = cur[u];
                let hi = start[u + 1];
                if m != 0 {
                    for w in out[pos..hi] {
                        nxt[w] |= m;
                    }
                }
                pos = hi;
            }
            var next_active = 0;
            var next_bits = 0;
            for v in nv {
                let s = seen[v];
                let add = nxt[v] & (s ^ 15);
                nxt[v] = 0;
                cur[v] = add;
                seen[v] = s | add;
                next_bits += (add & 1) + ((add >> 1) & 1) + ((add >> 2) & 1) + ((add >> 3) & 1);
                next_active += if add != 0 { 1 } else { 0 };
            }
            active = next_active;
            cur_bits = next_bits;
            if active <= nv / 8 {
                q.clear();
                if active > 0 {
                    for v in nv {
                        if cur[v] != 0 {
                            q.push(v as Vertex);
                        }
                    }
                }
                dense = false;
            }
        }
        depth++;
    }
    return total;
}

fn main() {
    let ne = V * DEG;
    for v in V { seen.push(0); }
    let zero = 0 as Vertex;
    for e in ne + 1 { out.push(zero); }
    let no_edges: EdgeEnd = 0;
    var start: EdgeEnd[>..] = [];
    for v in V + 1 { start.push(no_edges); }
    let initial: u64 = 12345;
    var r = initial;
    for e in ne {
        r = xs_next(r);
        let row = xs_mod(r, V) + 1;
        start[row] = start[row] + 1;
    }
    var offset: u32 = 0;
    for row in 1..V + 1 {
        let size = start[row];
        start[row] = offset;
        offset += size;
    }
    assert(offset == ne);
    r = initial;
    for e in ne {
        r = xs_next(r);
        let row = xs_mod(r, V) + 1;
        let pos = start[row];
        out[pos] = xs_mod(r >> 24, V) as Vertex;
        start[row] = pos + 1;
    }
    var srcs: Vertex[4] = [zero; 4];
    var seed: u64 = 999;
    for s in SOURCES {
        seed = xs_next(seed);
        srcs[s] = xs_mod(seed, V) as Vertex;
    }
    let total = msbfs(srcs, start);
    print(V + ne);
    print(total);
}
