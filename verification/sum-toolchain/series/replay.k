import std;
import os;

fn number(s: const u8[:]) -> i64 {
    let value, ok = parse_int(s);
    if !ok || value < 0 || str(value)[..] != s { exit(1); }
    return value;
}

fn check(dir: const u8[:], name: const u8[:]) {
    var path: u8[>..] = [];
    path.append(dir);
    path.append("/");
    path.append(name);
    path.append(".csv");
    var original: u8[>..] = [];
    original.append("../full/K_");
    original.append(name);
    original.append(".k.bin");
    var trial: u8[>..] = [];
    trial.append("../ts/");
    trial.append(name);
    var data: u8[>..] = [];
    if !read_file(path[..], data) { exit(1); }
    let lines = split(data[..], '\n');
    if lines.len != 41 || lines[40].len > 0 { exit(1); }
    var times: i64[20][2] = [[0; 20]; 2];
    var wins = 0;
    for r in 20 {
        for slot in 2 {
            let id = (slot + r) % 2;
            let row = split(lines[2*r + slot], ',');
            let expected = if id == 0 { original[..] } else { trial[..] };
            if row.len != 4 || row[0] != expected || number(row[1]) != r ||
               number(row[2]) != slot { exit(1); }
            let ns = number(row[3]);
            if ns == 0 || ns > 180000000000 { exit(1); }
            times[id][r] = ns;
        }
        if times[1][r] < times[0][r] { wins++; }
    }
    for id in 2 { sort(times[id][..]); }
    let a = (times[0][9] + times[0][10]) / 2000000.0;
    let b = (times[1][9] + times[1][10]) / 2000000.0;
    print(name, ",", a, ",", b, ",", (b / a - 1.0) * 100.0, ",", wins);
}

fn main() {
    let av = args();
    if av.len != 2 { exit(1); }
    print("workload,base_ms,candidate_ms,change_percent,wins");
    for name in ["sum", "push", "push_grouped", "graph_index", "lru_tail",
                 "calc", "words", "scene", "tree", "particles_scalar"] {
        check(av[1], name);
    }
}
