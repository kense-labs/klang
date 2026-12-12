// Stable CSR with FIFO breadth-first search. Snapshot the queue end at
// each depth so newly discovered vertices wait until the next layer.
import std;

let V = 3;
let E = 4;

var refdist: i64[>..] = [];
var seen: u8[>..] = [];
type Vertex = u32 in seen;
var out: Vertex[>..] = [];
type EdgeEnd = u32 upto out;

fn bfs(src: Vertex, start: EdgeEnd[>..]&, q: Vertex[>..<]&) -> i64 {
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
            assert(refdist[u] == depth);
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
    let ne = E;
    for v in V { seen.push(0); }
    let zero = 0 as Vertex;
    for e in ne { out.push(zero); }
    let no_edges = 0 as EdgeEnd;
    var esrc: i32[>..] = [];
    var edst: Vertex[>..] = [];
    var start: EdgeEnd[>..] = [];
    for v in V + 1 { start.push(no_edges); }
    var replay: EdgeEnd[>..] = [];
    for v in V + 1 { replay.push(no_edges); }
    var q: Vertex[>..<] = [];
    for i in V { refdist.push(0); }
    var cases = 1;
    for i in E { cases *= V * V; }
    for code in cases {
        var x = code;
        fill(start, no_edges);
        esrc.clear();
        edst.clear();
        for e in ne {
            let u = x % V;
            x /= V;
            esrc.push(u as i32);
            edst.push((x % V) as Vertex);
            x /= V;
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
        // Replay the same ordered edges. Check each write against the
        // reverse fill and then compare every row boundary.
        fill(replay, no_edges);
        for j in ne {
            let row = esrc[j] + 1;
            replay[row] = (replay[row] + 1) as EdgeEnd;
        }
        var offset = 0;
        for row in 1..V + 1 {
            let size = replay[row];
            replay[row] = offset as EdgeEnd;
            offset += size;
        }
        assert(offset == ne);
        for j in ne {
            let row = esrc[j] + 1;
            let dest = replay[row];
            assert(dest >= start[row - 1] && dest < start[row]);
            assert(out[dest] == edst[j]);
            replay[row] = (dest + 1) as EdgeEnd;
        }
        for row in V + 1 { assert(replay[row] == start[row]); }
        var pos = 0;
        for v in V {
            assert(start[v] == pos);
            for j in E {
                if esrc[j] == v {
                    assert(out[pos] == edst[j]);
                    pos++;
                }
            }
        }
        assert(start[V] == pos && pos == E);
        for src in V {
            fill(refdist, V);
            refdist[src] = 0;
            for pass in V {
                for j in E {
                    let d = refdist[esrc[j]] + 1;
                    if d < refdist[edst[j]] { refdist[edst[j]] = d; }
                }
            }
            var sum = 0;
            var reached = 0;
            for j in V {
                if refdist[j] < V {
                    reached++;
                    sum += refdist[j];
                }
            }
            fill(seen, 0);
            assert(bfs(src as Vertex, start, q) == sum);
            assert(q.len == reached);
            for j in q.len {
                let v = q[j];
                assert(seen[v] == 1 && refdist[v] < V);
                if j > 0 { assert(refdist[q[j-1]] <= refdist[v]); }
                seen[v] = 0;
            }
        }
    }
    print(cases * V);
}
