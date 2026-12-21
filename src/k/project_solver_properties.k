import std;
import .project_graph;
import .lsp_rpc;
import .project_manifest;
import .cli_project;
import .builtin;
import .compiler.parser;
import .buildfile;

// Membership is hand-tabulated, independent of parsing, sorting and kp_accept.
// Bit positions denote 1.0.0, 1.1.0 and 2.0.0 in increasing order.
fn release_sets() {
    let rules = ["*", "^1.0.0", "~1.0.0", ">=1.1.0", "2.0.0", "=1.1.0", ">2.0.0"];
    let allowed: i64[7] = [7, 3, 1, 6, 4, 2, 0];
    let versions = ["1.0.0", "1.1.0", "2.0.0"];
    let hashes = ["aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", "cccccccccccccccccccccccccccccccccccccccc"];
    for available in 8 {
        for rotation in 3 {
            var refs = str("");
            for j in 3 {
                let k = (j + rotation) % 3;
                if (available & (1 << k)) != 0 { format(refs, hashes[k], "\trefs/tags/v", versions[k], "\n"); }
            }
            for first in rules.len {
                for second in rules.len {
                    let feasible = available & allowed[first] & allowed[second];
                    let want = if (feasible & 4) != 0 { 2 } else if (feasible & 2) != 0 { 1 } else if (feasible & 1) != 0 { 0 } else { -1 };
                    var primary = KpDep { rule: rules[first], .. };
                    var additional = KpDep { rule: rules[second], .. };
                    var choices: KpChoice[>..<] = []; choices.push(KpChoice { .. });
                    var selected = KpNode { .. }; var err = str(""); var found = false;
                    for attempt in 4 {
                        if !kp_select(primary, selected, refs, choices[0], err) { break; }
                        if kp_satisfies(additional, selected) { found = true; break; }
                        if !kp_next(choices) { break; }
                    }
                    assert(found == (want >= 0));
                    if found { assert(selected.version[..] == versions[want] && selected.commit[..] == hashes[want]); }
                }
            }
        }
    }
}
fn search_product() {
    // Two packages, each with three candidate versions. For each compatibility
    // relation the oracle chooses the first set bit in descending release order.
    for matrix in 512 {
        var expected = -1;
        for bit in 9 { if expected < 0 && (matrix & (1 << bit)) != 0 { expected = bit; } }
        var got = -1; var choices: KpChoice[>..<] = [];
        for attempt in 9 {
            while choices.len < 2 { choices.push(KpChoice { count: 3, .. }); }
            let index = choices[0].index * 3 + choices[1].index;
            assert(index == attempt);
            if (matrix & (1 << index)) != 0 { got = index; break; }
            if !kp_next(choices) { break; }
        }
        assert(got == expected);
        if matrix == 0 { assert(choices.len == 0); }
    }
}
fn identity() {
    var pin = KpDep { pin: "1.0.0", .. }; var escaped = KpDep { pin: "@1.0.0", .. }; var exact = KpDep { rule: "1.0.0", .. };
    let x = kp_request_key(pin); let y = kp_request_key(escaped); let z = kp_request_key(exact);
    assert(x[..] != y[..] && x[..] != z[..] && y[..] != z[..]);
    var n = KpNode { version: "1.0.0", request: z[..], .. }; assert(!kp_satisfies(pin, n));
    let aliases = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\trefs/tags/1.0.0\nbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\trefs/tags/1.0.0^{}\ncccccccccccccccccccccccccccccccccccccccc\trefs/tags/v1.0.0\n";
    var err = str(""); var ch = KpChoice { .. };
    assert(!kp_select(exact, n, aliases, ch, err) && find(err, "ambiguous release") >= 0);
}
fn main() { release_sets(); search_product(); identity(); print("PASS release sets=1176 compatibility matrices=512 ref identity=3"); }
