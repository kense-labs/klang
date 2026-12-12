// Generate a coordinate permutation of the scalar reference loop.
// Only independent assignments are permuted. The distance expression,
// pair iteration order and all read-after-write dependencies stay fixed.
import os;
import std;

fn main() {
    let argv = args();
    if argv.len != 4 { exit(2); }
    let order = argv[1];
    let paired = argv[2] == "axis";
    let check = argv[3] == "check";
    if order.len != 3 || (!paired && argv[2] != "body") || (!check && argv[3] != "bench") {
        exit(2);
    }
    var axes: i64[3] = [0; 3];
    var seen: bool[3] = [false; 3];
    for i in 3 {
        let a = find("xyz", order[i..i+1]);
        if a < 0 || a >= 3 || seen[a] { exit(2); }
        seen[a] = true;
        axes[i] = a;
    }
    var data: u8[>..] = [];
    if !read_file("bench/plb/nbody/1.k", data) { exit(1); }
    let s = data[..];
    let start = find(s, "fn advance(");
    let end = find(s, "fn print_energy(");
    assert(start > 0 && end > start);
    let lines = split(s[start..end], '\n');
    // Stop if the reference loop has changed shape.
    assert(lines.len >= 29 && lines[5].starts_with("                let dx = "));
    assert(lines[8].starts_with("                let d2 = "));
    assert(lines[12].starts_with("                p[i].vx -= "));
    assert(lines[15].starts_with("                p[j].vx += "));
    assert(lines[21].starts_with("            q.x += "));
    if check {
        print("import binary;");
        print(s[..end]);
        print("fn scheduled(b: Body[5]&, steps: i64) {");
    } else {
        print(s[..start]);
        print(lines[0]);
    }
    for line in 1..5 { print(lines[line]); }
    for a in axes { print(lines[5 + a]); }
    for line in 8..12 { print(lines[line]); }
    for i in 6 {
        let body = if paired { i % 2 } else { i / 3 };
        let lane = if paired { i / 2 } else { i % 3 };
        print(lines[12 + body * 3 + axes[lane]]);
    }
    for line in 18..21 { print(lines[line]); }
    for a in axes { print(lines[21 + a]); }
    for line in 24..lines.len { print(lines[line]); }
    if check {
        var tests: u8[>..] = [];
        if !read_file("verification/nbody/compare.inc.k", tests) { exit(1); }
        print(tests);
    } else {
        print(s[end..]);
    }
}
