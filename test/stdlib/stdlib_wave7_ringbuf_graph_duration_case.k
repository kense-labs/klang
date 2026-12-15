// Wave 7 stdlib tests: collections.ringbuf, collections.graph, time.duration, text.case.

import std;
import collections.ringbuf;
import collections.graph;
import time.duration;
import text.case;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_ringbuf() {
    var rb = ringbuf::RingBuf { .. };
    assert(!ringbuf::init(rb, 0));
    assert(!ringbuf::init(rb, -5));
    ringbuf::write_overwrite(rb, "noop");
    assert(ringbuf::init(rb, 8));
    assert(ringbuf::capacity(rb) == 8);
    assert(ringbuf::len(rb) == 0);
    assert(ringbuf::free_space(rb) == 8);
    assert(ringbuf::is_empty(rb));
    assert(!ringbuf::is_full(rb));

    assert(ringbuf::write(rb, "abcde") == 5);
    var tmp: u8[3] = [0; 3];
    assert(ringbuf::peek(rb, tmp[..]) == 3 && eq_bytes(tmp[..], "abc"));
    assert(ringbuf::skip(rb, 0) == 0);
    assert(ringbuf::skip(rb, 3) == 3);
    assert(ringbuf::len(rb) == 2);

    // Wraparound write + wraparound read.
    assert(ringbuf::write(rb, "123456789") == 6);
    assert(ringbuf::is_full(rb));
    assert(ringbuf::write(rb, "x") == 0);
    var out8: u8[8] = [0; 8];
    assert(ringbuf::read(rb, out8[..]) == 8 && eq_bytes(out8[..], "de123456"));
    assert(ringbuf::is_empty(rb));
    assert(ringbuf::read(rb, out8[..]) == 0);

    // Overwrite mode: partial eviction & >= cap eviction.
    ringbuf::write_overwrite(rb, "123456");
    ringbuf::write_overwrite(rb, "ABCD");
    assert(ringbuf::read(rb, out8[..]) == 8 && eq_bytes(out8[..], "3456ABCD"));
    ringbuf::write_overwrite(rb, "0123456789XY");
    assert(ringbuf::read(rb, out8[..]) == 8 && eq_bytes(out8[..], "456789XY"));

    ringbuf::write_overwrite(rb, "hi");
    ringbuf::clear(rb);
    assert(ringbuf::is_empty(rb));
    print("ringbuf ok");
}

fn test_graph() {
    var g = graph::Graph { .. };
    assert(!graph::init(g, -1));
    assert(graph::init(g, 0));
    var empty_ord: i32[>..] = [];
    assert(graph::topo_sort(g, empty_ord) && empty_ord.len == 0);

    assert(graph::init(g, 4));
    let n4 = graph::add_node(g);
    assert(n4 == 4 && graph::node_count(g) == 5);
    assert(!graph::add_edge(g, -1, 0, 1));
    assert(!graph::add_edge(g, 0, 9, 1));

    // Weighted DAG:
    // 0 -> 1 (10), 0 -> 2 (3), 2 -> 1 (2), 1 -> 3 (1), 2 -> 3 (8)
    // Node 4 is unreachable from 0.
    assert(graph::add_edge(g, 0, 1, 10));
    assert(graph::add_edge(g, 0, 2, 3));
    assert(graph::add_edge(g, 2, 1, 2));
    assert(graph::add_edge(g, 1, 3, 1));
    assert(graph::add_edge(g, 2, 3, 8));
    assert(graph::edge_count(g) == 5);

    // BFS shortest path (unweighted): 0 -> 1 -> 3 or 0 -> 2 -> 3 (len 3).
    var path: i32[>..] = [];
    assert(!graph::bfs_shortest_path(g, -1, 3, path));
    assert(!graph::bfs_shortest_path(g, 0, 4, path));
    assert(graph::bfs_shortest_path(g, 2, 2, path) && path.len == 1 && path[0] == 2);
    path.resize(0);
    assert(graph::bfs_shortest_path(g, 0, 3, path) && path.len == 3 && path[0] == 0 && path[2] == 3);

    // Dijkstra shortest path: 0 -> 2 (3) -> 1 (5) -> 3 (6).
    var dist:   i64[>..] = [];
    var parent: i32[>..] = [];
    assert(!graph::dijkstra(g, -1, dist, parent));
    assert(graph::dijkstra(g, 0, dist, parent));
    assert(dist[0] == 0 && dist[2] == 3 && dist[1] == 5 && dist[3] == 6 && dist[4] == graph::INF);
    assert(parent[1] == 2 && parent[3] == 1 && parent[4] == -1);

    // Topological sort & cycle detection.
    assert(!graph::has_cycle(g));
    var ord: i32[>..] = [];
    assert(graph::topo_sort(g, ord) && ord.len == 5);

    // Add a cycle (3 -> 0) and a negative weight edge in separate graph.
    assert(graph::add_edge(g, 3, 0, 1));
    assert(graph::has_cycle(g));

    var neg_g = graph::Graph { .. };
    assert(graph::init(neg_g, 2));
    assert(graph::add_edge(neg_g, 0, 1, -5));
    assert(!graph::dijkstra(neg_g, 0, dist, parent));
    print("graph ok");
}

fn test_duration() {
    var ns: i64 = 0;
    assert(duration::parse("0", ns) && ns == 0);
    assert(duration::parse("+0", ns) && ns == 0);
    assert(duration::parse("-0", ns) && ns == 0);
    assert(duration::parse("2d4h30m15s250ms500us100ns", ns));
    let expected = 2 * duration::DAY + 4 * duration::HOUR + 30 * duration::MIN +
                   15 * duration::SEC + 250 * duration::MS + 500 * duration::US + 100;
    assert(ns == expected);

    var fmt_s: u8[>..] = [];
    duration::format(expected, fmt_s);
    assert(eq_bytes(fmt_s[..], "2d4h30m15s250ms500us100ns"));

    fmt_s.resize(0);
    duration::format(0, fmt_s);
    assert(eq_bytes(fmt_s[..], "0s"));
    fmt_s.resize(0);
    duration::format(-15 * duration::MIN, fmt_s);
    assert(eq_bytes(fmt_s[..], "-15m"));

    // Micro sign U+00B5, fractional units, and negative Go durations.
    assert(duration::parse("500µs", ns) && ns == 500 * duration::US);
    assert(duration::parse("1.5s", ns) && ns == 1500 * duration::MS);
    assert(duration::parse("0.25ms", ns) && ns == 250 * duration::US);
    assert(duration::parse("1.0000000005s", ns) && ns == duration::SEC);
    assert(duration::parse("-15m", ns) && ns == -15 * duration::MIN);

    // ISO-8601 parsing & formatting.
    assert(duration::parse("P1DT2H3M4.05S", ns));
    assert(ns == duration::DAY + 2 * duration::HOUR + 3 * duration::MIN + 4 * duration::SEC + 50 * duration::MS);
    fmt_s.resize(0);
    duration::format_iso8601(ns, fmt_s);
    assert(eq_bytes(fmt_s[..], "P1DT2H3M4.05S"));

    fmt_s.resize(0);
    duration::format_iso8601(0, fmt_s);
    assert(eq_bytes(fmt_s[..], "PT0S"));
    fmt_s.resize(0);
    duration::format_iso8601(-2 * duration::DAY, fmt_s);
    assert(eq_bytes(fmt_s[..], "-P2D"));
    fmt_s.resize(0);
    duration::format_iso8601(500 * duration::MS, fmt_s);
    assert(eq_bytes(fmt_s[..], "PT0.5S"));

    // Invalid & overflow rejections.
    assert(!duration::parse("", ns));
    assert(!duration::parse("-", ns));
    assert(!duration::parse("10", ns));
    assert(!duration::parse("10x", ns));
    assert(!duration::parse("abc", ns));
    assert(!duration::parse("P", ns));
    assert(!duration::parse("PT", ns));
    assert(!duration::parse("PTT1S", ns));
    assert(!duration::parse("P1H", ns));
    assert(!duration::parse("PT1D", ns));
    assert(!duration::parse("PT1", ns));
    assert(!duration::parse("PTxS", ns));
    assert(!duration::parse("99999999999999999999ns", ns));
    assert(!duration::parse("999999999999d", ns));
    assert(!duration::parse("P999999999999D", ns));
    assert(!duration::parse("9223372036.9s", ns));
    assert(!duration::parse("100000d100000d", ns));
    print("duration ok");
}

fn test_case() {
    var out: u8[>..] = [];
    text_case::to_snake("", out);
    assert(out.len == 0);
    text_case::to_snake("___", out);
    assert(out.len == 0);

    text_case::to_snake("HTTPServer", out);
    assert(eq_bytes(out[..], "http_server"));

    out.resize(0);
    text_case::to_screaming_snake("userID2Name", out);
    assert(eq_bytes(out[..], "USER_ID2_NAME"));

    out.resize(0);
    text_case::to_kebab("v2APIResponse", out);
    assert(eq_bytes(out[..], "v2-api-response"));

    out.resize(0);
    text_case::to_camel("http_server_url", out);
    assert(eq_bytes(out[..], "httpServerUrl"));

    out.resize(0);
    text_case::to_pascal("  http-server_url  ", out);
    assert(eq_bytes(out[..], "HttpServerUrl"));

    out.resize(0);
    text_case::to_title("HTTPServerURL", out);
    assert(eq_bytes(out[..], "Http Server Url"));
    print("case ok");
}

fn main() {
    test_ringbuf();
    test_graph();
    test_duration();
    test_case();
}
