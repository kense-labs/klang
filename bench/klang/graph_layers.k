// Stable CSR with FIFO breadth-first search. Snapshot the queue end at
// each depth so newly discovered vertices wait until the next layer.
import rng;
import std;

let V = 1000000;                         // BENCH_N
let DEG = 8;
let SOURCES = 4;

var seen: u8[>..] = [];
type Vertex = u32 in seen;
var out: Vertex[>..] = [];
type EdgeEnd = u32 upto out;

checkfree fn bfs(src: Vertex, start: EdgeEnd[>..]&, q: Vertex[>..<]&) -> i64 {
    assert(start.len > seen.len);
    q.clear();
    seen[src] = 1;
    q.push(src);
    var total = 0;
    var depth = 0;
    var head = 0;
    while head < q.len {
        let end = q.len;
        total += (end - head) * depth;
        while head < end {
            let u = q[head];
            head++;
            for k in start[u]..start[u as i64 + 1] {
                let w = out[k];
                if seen[w] == 0 {
                    seen[w] = 1;
                    q.push(w);
                }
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
    for e in ne { out.push(zero); }
    let no_edges = 0 as EdgeEnd;
    var esrc: i32[>..] = [];
    var edst: Vertex[>..] = [];
    var start: EdgeEnd[>..] = [];
    for v in V + 1 { start.push(no_edges); }
    var r: u64 = 12345;
    for e in ne {
        r = xs_next(r);
        let u = xs_mod(r, V);
        esrc.push(u as i32);
        edst.push(xs_mod(r >> 24, V) as Vertex);
        start[u] = (start[u] + 1) as EdgeEnd;
    }
    // Inclusive prefixes are row ends. Filling backwards turns them
    // into row starts without changing the order of edges in a row.
    for v in 1..V { start[v] = (start[v] + start[v - 1]) as EdgeEnd; }
    start[V] = ne as EdgeEnd;
    var e = ne;
    while e > 0 {
        e--;
        let u = esrc[e];
        let pos = start[u] - 1;
        start[u] = pos as EdgeEnd;
        out[pos] = edst[e];
    }
    var q: Vertex[>..<] = [];
    var total = 0;
    var seed: u64 = 999;
    for s in SOURCES {
        seed = xs_next(seed);
        let src = xs_mod(seed, V);
        fill(seen, 0);
        total += bfs(src as Vertex, start, q);
    }
    print(V + ne);
    print(total);
}
