// SPDX-License-Identifier: MIT
// Breadth-first shortest paths on a compact CSR graph using address-stable data stacks.

struct Edge {
    from: i64,
    to:   i64,
}

root struct Graph {
    node_count: i64,
    offsets:    i64[>..],
    targets:    i64[>..],
}

fn build_graph(g: Graph&, node_count: i64, edges: const Edge[:]) {
    g.node_count = node_count;
    var degree: i64[>..] = [];
    degree.resize(node_count, 0);
    for e in edges {
        degree[e.from] += 1;
    }

    g.offsets.resize(node_count + 1, 0);
    var acc: i64 = 0;
    for i in 0..node_count {
        g.offsets[i] = acc;
        acc += degree[i];
    }
    g.offsets[node_count] = acc;

    var cursor: i64[>..] = [];
    cursor.resize(node_count, 0);
    for i in 0..node_count {
        cursor[i] = g.offsets[i];
    }

    g.targets.resize(edges.len, 0);
    for e in edges {
        let pos = cursor[e.from];
        g.targets[pos] = e.to;
        cursor[e.from] = pos + 1;
    }
}

fn bfs_distances(g: const Graph&, start: i64) -> i64[>..] {
    var dist: i64[>..] = [];
    dist.resize(g.node_count, -1);
    var queue: i64[>..] = [];

    dist[start] = 0;
    queue.push(start);
    var head: i64 = 0;

    while head < queue.len {
        let u = queue[head];
        head += 1;
        let lo = g.offsets[u];
        let hi = g.offsets[u + 1];
        for idx in lo..hi {
            let v = g.targets[idx];
            if dist[v] < 0 {
                dist[v] = dist[u] + 1;
                queue.push(v);
            }
        }
    }
    dist
}

fn main() {
    let edges: Edge[5] = [
        Edge { from: 0, to: 1 },
        Edge { from: 0, to: 2 },
        Edge { from: 1, to: 3 },
        Edge { from: 2, to: 3 },
        Edge { from: 3, to: 4 },
    ];
    var g = Graph { node_count: 0, offsets: [], targets: [] };
    build_graph(g, 5, edges[..]);
    let dist = bfs_distances(g, 0);
    assert(dist[0] == 0 && dist[3] == 2 && dist[4] == 3);
}
