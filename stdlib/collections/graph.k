// The K standard library: `collections.graph`: Arena-backed directed weighted
// graph with BFS shortest path, Dijkstra shortest paths, Kahn topological sort,
// and cycle detection.

namespace graph;

import std;
import heap;

const INF: i64 = 0x3fffffffffffffff;

struct Edge {
    to:     i32 = 0,
    weight: i64 = 1,
    next:   i32 = -1,
}

root struct Graph {
    head:  i32[>..]  = [],
    edges: Edge[>..] = [],
}

// Initialize or reset `g` with `num_nodes >= 0` isolated nodes.
fn init(g: Graph&, num_nodes: i64) -> bool {
    if num_nodes < 0 { return false; }
    g.head.resize(0);
    g.edges.resize(0);
    if num_nodes > 0 { g.head.resize(num_nodes, -1); }
    return true;
}

fn node_count(g: const Graph&) -> i64 { return g.head.len; }
fn edge_count(g: const Graph&) -> i64 { return g.edges.len; }

// Append a new isolated node and return its 0-based index.
fn add_node(g: Graph&) -> i32 {
    let id = g.head.len as! i32;
    g.head.push(-1);
    return id;
}

// Add a directed edge `from -> to` with `weight`. Returns false if either node is out of bounds.
fn add_edge(g: Graph&, from: i32, to: i32, weight: i64) -> bool {
    let n = g.head.len as! i32;
    if from < 0 || from >= n || to < 0 || to >= n { return false; }
    let eidx = g.edges.len as! i32;
    g.edges.push(Edge {
        to:     to,
        weight: weight,
        next:   g.head[from],
    });
    g.head[from] = eidx;
    return true;
}

// Unweighted shortest path from `src` to `dst` using BFS.
// Appends the node sequence `[src, ..., dst]` to `path_out` and returns true if reachable.
fn bfs_shortest_path(g: const Graph&, src: i32, dst: i32, path_out: i32[>..]&) -> bool {
    let n = g.head.len;
    if src < 0 || src >= n || dst < 0 || dst >= n { return false; }
    var parent: i32[>..] = [];
    parent.resize(n, -1);
    var visited: u8[>..] = [];
    visited.resize(n, 0);

    var queue: i32[>..] = [];
    queue.push(src);
    visited[src] = 1;
    var qh: i64 = 0;
    var found = src == dst;

    while qh < queue.len && !found {
        let u = queue[qh];
        qh += 1;
        var e = g.head[u];
        while e >= 0 {
            let v = g.edges[e].to;
            if visited[v] == 0 {
                visited[v] = 1;
                parent[v] = u;
                if v == dst {
                    found = true;
                    break;
                }
                queue.push(v);
            }
            e = g.edges[e].next;
        }
    }
    if !found { return false; }

    var rev: i32[>..] = [];
    var cur = dst;
    while cur >= 0 {
        rev.push(cur);
        if cur == src { break; }
        cur = parent[cur];
    }
    var k = rev.len;
    while k > 0 {
        k -= 1;
        path_out.push(rev[k]);
    }
    return true;
}

// Single-source shortest paths from `src` using Dijkstra's algorithm (`heap.PriorityQueue`).
// Rejects graphs with negative edge weights. Unreachable nodes have distance `INF` and parent `-1`.
fn dijkstra(g: const Graph&, src: i32, dist_out: i64[>..]&, parent_out: i32[>..]&) -> bool {
    let n = g.head.len;
    if src < 0 || src >= n { return false; }
    for i in g.edges.len {
        if g.edges[i].weight < 0 { return false; }
    }
    dist_out.resize(0);
    dist_out.resize(n, INF);
    parent_out.resize(0);
    parent_out.resize(n, -1);

    dist_out[src] = 0;
    var pq = heap::PriorityQueue<i32> { .. };
    heap::pq_push(pq, 0, src);

    while !heap::pq_is_empty(pq) {
        let top = heap::pq_pop(pq);
        let d = top.priority;
        let u = top.value;
        if d > dist_out[u] { continue; }
        var e = g.head[u];
        while e >= 0 {
            let v = g.edges[e].to;
            let w = g.edges[e].weight;
            let nd = d + w;
            if nd < dist_out[v] {
                dist_out[v] = nd;
                parent_out[v] = u;
                heap::pq_push(pq, nd, v);
            }
            e = g.edges[e].next;
        }
    }
    return true;
}

// Topological ordering via Kahn's algorithm.
// Appends all `node_count(g)` node IDs to `order_out` and returns true if `g` is a DAG,
// or returns false (leaving `order_out` unchanged) if `g` contains a cycle.
fn topo_sort(g: const Graph&, order_out: i32[>..]&) -> bool {
    let n = g.head.len;
    var indeg: i32[>..] = [];
    indeg.resize(n, 0);
    for i in g.edges.len {
        indeg[g.edges[i].to] += 1;
    }
    var queue: i32[>..] = [];
    for i in n {
        if indeg[i] == 0 { queue.push(i as! i32); }
    }
    var qh: i64 = 0;
    while qh < queue.len {
        let u = queue[qh];
        qh += 1;
        var e = g.head[u];
        while e >= 0 {
            let v = g.edges[e].to;
            indeg[v] -= 1;
            if indeg[v] == 0 { queue.push(v); }
            e = g.edges[e].next;
        }
    }
    if queue.len != n { return false; }
    if n > 0 { order_out.append(queue[..]); }
    return true;
}

// Return true if the directed graph contains at least one cycle.
fn has_cycle(g: const Graph&) -> bool {
    var order: i32[>..] = [];
    return !topo_sort(g, order);
}
