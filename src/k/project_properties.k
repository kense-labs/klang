// Independent bounded oracles against the production functions.
import std;
import .project_graph;
import .lsp_rpc;
import .project_manifest;
import .cli_project;
import .builtin;
import .compiler.parser;
import .buildfile;

fn version(i: i64) -> u8[>..] { return str(i / 9, ".", (i / 3) % 3, ".", i % 3); }
fn ranges() {
    for i in 27 {
        let floor = version(i);
        let ceiling = if i >= 9 { 9 * (i / 9 + 1) } else if i >= 3 { 3 * (i / 3 + 1) } else { i + 1 };
        for j in 27 {
            let actual = version(j);
            for op in ["<", "<=", "=", ">=", ">", "~", "^"] {
                let rule = str(op, floor);
                let expected = if op == "<" { j < i } else if op == "<=" { j <= i } else if op == "=" { j == i } else if op == ">=" { j >= i } else if op == ">" { j > i } else if op == "~" { j >= i && j / 3 == i / 3 } else { j >= i && j < ceiling };
                if kp_accept(rule, actual) != expected { print(rule, " vs ", actual); assert(false); }
            }
        }
    }
    assert(kp_accept("^0.0.1-alpha", "0.0.1"));
    assert(!kp_accept("^1.0.0-alpha", "1.0.1-alpha"));
    assert(!kp_accept("*", "1.0.1-rc"));
    assert(kp_accept("=1.2.3", "1.2.3+demo"));
    assert(!kp_valid("01.0.0") && !kp_valid("1.0.0-01"));
}
fn declarations() {
    for a in ["x", "y", "z"] { for b in ["x", "y", "z"] { for cross in [false, true] {
        let manifest = str("package {name=\"p\" version=\"1.0.0\"} dependencies {", a, "={path=\"a\"}", if cross { "} dev_dependencies {" } else { " " }, b, "={path=\"b\"}}");
        var m = KpMeta { .. }; var deps: KpDep[>..] = []; var members: KpMember[>..] = []; var err = str("");
        assert(kp_parse(manifest, m, deps, members, err) == (a != b));
    } } }
}
fn graphs() {
    var nodes: KpNode[>..<] = [];
    for i in 3 { var n = KpNode { .. }; let p = str(i); n.path = p[..]; nodes.push(n); }
    for mask in 19683 {
        var edges: KpEdge[>..<] = []; var x = mask;
        var reach: bool[9]      = [false; 9];
        for i in 9 {
            let state = x % 3; x /= 3;
            if state > 0 { edges.push(KpEdge { i / 3, i % 3, state == 2, "" }); reach[i] = true; }
        }
        for k in 3 { for i in 3 { for j in 3 { if reach[3 * i + k] && reach[3 * k + j] { reach[3 * i + j] = true; } } } }
        if kp_cyclic(nodes, edges) != (reach[0] || reach[4] || reach[8]) { print("cycle mask ", mask); assert(false); }
        for test in [false, true] {
            kp_expose(nodes[..], edges, "0", test);
            var first: bool[3] = [true, false, false];
            for e in edges { if e.parent == 0 && (test || !e.dev) { first[e.child] = true; } }
            // Three vertices require at most two hops on a simple path.
            for i in 3 {
                var visible = first[i]; for e in edges { if first[e.parent] && !e.dev && e.child == i { visible = true; } }
                if visible != nodes[i].visible { print("visibility mask ", mask, " node ", i, " test ", test); assert(false); }
            }
        }
    }
}
fn decisions() {
    for i in 32 {
        let a = (i & 1) != 0; let b = (i & 2) != 0; let c = (i & 4) != 0; let d = (i & 8) != 0; let f = (i & 16) != 0;
        let mode = KpMode { offline: a, strict: b, write: c, .. };
        assert(kp_may_query(mode) == (i % 4 == 0));
        assert(kp_can_publish(d, f, mode) == (i == 28 || i == 29));
        var left = KpNode { path: "a", source: "s", .. };
        var right = KpNode { path: if a { "a" } else { "b" }, source: if b { "s" } else { "t" }, commit: if c { "id" } else { "" }, version: if d { "1.0.0" } else { "2.0.0" }, .. };
        let expected = if f { a && !c } else { b && c };
        assert(kp_same_source(f, left, right) == expected);
        var dep = KpDep { rule: "^1.0.0", .. }; assert(kp_satisfies(dep, right) == d);
    }
}
fn main() { ranges(); declarations(); decisions(); graphs(); print("PASS ranges=5103 declarations=18 decisions=32 graphs=19683 visibility=39366"); }
