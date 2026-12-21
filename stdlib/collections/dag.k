// The K standard library: `collections.dag` — pure-K Directed Acyclic Graph
// with Kahn's topological sort and cycle detection, backed by formally
// verified node, edge, and acyclicity invariants.

namespace dag;

import std;

root struct Dag {
    num_nodes: i64      = 0,
    edge_u:    i64[>..] = [],
    edge_v:    i64[>..] = [],
}

fn dag_valid_node(u: i64, num_nodes: i64) -> bool
    ensures valid: result == (0 <= u && u < num_nodes)
{
    return 0 <= u && u < num_nodes;
}

fn dag_valid_edge(u: i64, v: i64, num_nodes: i64) -> bool
    ensures valid: result == (0 <= u && u < num_nodes && 0 <= v && v < num_nodes && u != v)
{
    return 0 <= u && u < num_nodes && 0 <= v && v < num_nodes && u != v;
}

fn dag_is_acyclic_order(visited: i64, num_nodes: i64) -> bool
    requires 0 <= visited && visited <= num_nodes
    ensures exact: result == (visited == num_nodes)
{
    return visited == num_nodes;
}

fn init(g: Dag&, num_nodes: i64) -> bool {
    if num_nodes < 0 || num_nodes > 100000 { return false; }
    g.num_nodes = num_nodes;
    g.edge_u.clear();
    g.edge_v.clear();
    return true;
}

fn add_edge(g: Dag&, u: i64, v: i64) -> bool {
    if !dag_valid_edge(u, v, g.num_nodes) { return false; }
    g.edge_u.push(u);
    g.edge_v.push(v);
    return true;
}

fn topo_sort(g: const Dag&, order_out: i64[>..]&) -> bool {
    order_out.clear();
    let n = g.num_nodes;
    var indeg: i64[>..] = [];
    indeg.resize(n, 0);
    for e in g.edge_u.len {
        indeg[g.edge_v[e]] += 1;
    }
    var queue: i64[>..] = [];
    for u in n {
        if indeg[u] == 0 { queue.push(u); }
    }
    var qh: i64 = 0;
    while qh < queue.len {
        let u = queue[qh];
        qh += 1;
        order_out.push(u);
        for e in g.edge_u.len {
            if g.edge_u[e] == u {
                let v = g.edge_v[e];
                indeg[v] -= 1;
                if indeg[v] == 0 { queue.push(v); }
            }
        }
    }
    return dag_is_acyclic_order(order_out.len, n);
}

fn has_cycle(g: const Dag&) -> bool {
    var order: i64[>..] = [];
    return !topo_sort(g, order);
}
