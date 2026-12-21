// Emit a specialised K advance loop, or a bitwise differential test.
// The reference program supplies the exact pair arithmetic and inputs.
import os;
import std;

var next: i64[5] = [0; 5];
var left: i64[10] = [0; 10];
var right: i64[10] = [0; 10];
var schedules = 0;
var target = 0;
var cut = 0;
var early = false;
var check = false;
var source: u8[>..] = [];
var test: u8[>..] = [];

fn partner(i: i64) -> i64 {
    let n = next[i];
    if n < i { return n; }
    return n + 1;
}

fn move(i: i64) {
    print("        p[", i, "].x += DT * p[", i, "].vx;");
    print("        p[", i, "].y += DT * p[", i, "].vy;");
    print("        p[", i, "].z += DT * p[", i, "].vz;");
}

fn segment(start: i64, end: i64) {
    var count: i64[5] = [0; 5];
    for t in 10 {
        let i = left[t];
        let j = right[t];
        if t < start || t >= end {
            count[i]++;
            count[j]++;
            continue;
        }
        print("        pair(p, ", i, ", ", j, ");");
        count[i]++;
        count[j]++;
        if early && count[i] == 4 { move(i); }
        if early && count[j] == 4 { move(j); }
    }
    for i in 5 {
        assert(count[i] == 4);
    }
}

fn emit() {
    let s = source[..];
    let begin = find(s, "fn advance(");
    let end = find(s, "fn print_energy(");
    let a = find(s, "let dx = p[i].x");
    let b = find(s, "p[j].vz += dz * mi;");
    assert(begin > 0 && begin < a && a < b && b < end);
    if check {
        print("import binary;");
        print(s[..end]);
    } else {
        print(s[..begin]);
    }
    print("fn pair(p: Body[5]&, i: i64, j: i64) {");
    print(s[a..b + "p[j].vz += dz * mi;".len]);
    print("}");
    if check {
        print("fn scheduled(b: Body[5]&, steps: i64) {");
    } else {
        print("fn advance(b: Body[5]&, steps: i64) {");
    }
    print("    var p = b;");
    if cut > 0 {
        print("    if steps <= 0 { return; }");
        segment(0, cut);
        print("    for s in steps - 1 {");
        segment(cut, 10);
        segment(0, cut);
    } else {
        print("    for s in steps {");
        segment(0, 10);
    }
    if !early {
        print("        for &q in p {");
        print("            q.x += DT * q.vx;");
        print("            q.y += DT * q.vy;");
        print("            q.z += DT * q.vz;");
        print("        }");
    }
    print("    }");
    if cut > 0 { segment(cut, 10); }
    print("    b = p;");
    print("}");
    if check { print(test); } else { print(s[end..]); }
}

recursive fn visit(depth: i64) {
    if depth == 10 {
        if schedules == target { emit(); }
        schedules++;
        return;
    }
    for i in 5 {
        let j = partner(i);
        if j <= i || j >= 5 || partner(j) != i { continue; }
        left[depth] = i;
        right[depth] = j;
        next[i]++;
        next[j]++;
        visit(depth + 1);
        next[i]--;
        next[j]--;
    }
}

fn main() {
    let argv = args();
    if argv.len != 4 && argv.len != 5 { exit(2); }
    let index, ok = parse_int(argv[1]);
    if !ok || index < 0 || index >= 12 { exit(2); }
    target = index;
    early = argv[2] == "early";
    if argv.len == 5 {
        let n, valid = parse_int(argv[4]);
        if !early || !valid || n < 1 || n > 9 { exit(2); }
        cut = n;
    }
    check = argv[3] == "check";
    if !early && argv[2] != "late" { exit(2); }
    if !check && argv[3] != "bench" { exit(2); }
    if !read_file("bench/plb/nbody/1.k", source) { exit(1); }
    if check && !read_file("verification/nbody/compare.inc.k", test) { exit(1); }
    visit(0);
    assert(schedules == 12);
}
