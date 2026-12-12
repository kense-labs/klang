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

fn bfs(src: Vertex, start: EdgeEnd[>..]&, q: Vertex[>..<]&) -> i64 {
    assert(start.len > seen.len);
    var lowers: EdgeEnd[8] = [0 as EdgeEnd; 8];
    var uppers: EdgeEnd[8] = [0 as EdgeEnd; 8];
    var tail = 1;
    seen[src] = 1;
    q[0] = src;
    var total = 0;
    var depth = 0;
    var head = 0;
    while head < tail {
        let end = tail;
        total += (end - head) * depth;
        // Early layers often discover new vertices. Write the spare slot
        // first and advance only on discovery. Later, skip redundant stores.
        if end < V / 2 {
            while end - head >= 8 {
                for t in 8 {
                    let u = q[head + t];
                    lowers[t] = start[u];
                    uppers[t] = start[u as i64 + 1];
                }
                for t in 8 {
                    for k in lowers[t]..uppers[t] {
                        let w = out[k];
                        let fresh = 1 - seen[w];
                        seen[w] = 1;
                        q[tail] = w;
                        tail += fresh;
                    }
                }
                head += 8;
            }
            while head < end {
                let u = q[head];
                head++;
                for k in start[u]..start[u as i64 + 1] {
                    let w = out[k];
                    let fresh = 1 - seen[w];
                    seen[w] = 1;
                    q[tail] = w;
                    tail += fresh;
                }
            }
        } else {
            while end - head >= 8 {
                for t in 8 {
                    let u = q[head + t];
                    lowers[t] = start[u];
                    uppers[t] = start[u as i64 + 1];
                }
                for t in 8 {
                    for k in lowers[t]..uppers[t] {
                        let w = out[k];
                        if seen[w] == 0 {
                            seen[w] = 1;
                            q[tail] = w;
                            tail++;
                        }
                    }
                }
                head += 8;
            }
            while head < end {
                let u = q[head];
                head++;
                for k in start[u]..start[u as i64 + 1] {
                    let w = out[k];
                    if seen[w] == 0 {
                        seen[w] = 1;
                        q[tail] = w;
                        tail++;
                    }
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
    var start: EdgeEnd[>..] = [];
    for v in V + 1 { start.push(no_edges); }
    let initial: u64 = 12345;
    var r = initial;
    for e in ne {
        r = xs_next(r);
        let row = xs_mod(r, V) + 1;
        start[row] = (start[row] + 1) as EdgeEnd;
    }
    // Store each row's first free position one slot to its right.
    // After replay these cursors are the final exclusive row ends.
    var offset = 0;
    for row in 1..V + 1 {
        let size = start[row];
        start[row] = offset as EdgeEnd;
        offset += size;
    }
    assert(offset == ne);
    r = initial;
    for e in ne {
        r = xs_next(r);
        let row = xs_mod(r, V) + 1;
        let pos = start[row];
        out[pos] = xs_mod(r >> 24, V) as Vertex;
        start[row] = (pos + 1) as EdgeEnd;
    }
    var q: Vertex[>..<] = [];
    var total = 0;
    // Index V remains writable even when all vertices are marked.
    for i in V + 1 { q.push(zero); }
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
