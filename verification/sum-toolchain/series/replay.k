import std;
import os;
import sha256 from "../../../src/k";

fn number(s: const u8[:]) -> i64 {
    let value, ok = parse_int(s);
    if !ok || value < 0 || str(value)[..] != s { exit(1); }
    return value;
}

fn check(dir: const u8[:], name: const u8[:], variant: const u8[:]) {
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
    trial.append("../"); trial.append(variant); trial.append("/");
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

fn check_manifest(dir: const u8[:], variant: const u8[:]) {
    let expected = if variant == "ts2" {
        "7590d85736b9df6c2542a3018144935fdf33b32086334675b34830191e3e7c56"
    } else {
        "1e422a057e7ee29359455cdcc5a2a207bd53260723689ec07f408ae87f848b29"
    };
    var path: u8[>..] = [];
    path.append(dir);
    path.append("/binaries.sha256");
    var data: u8[>..] = [];
    if !read_file(path[..], data) { exit(1); }
    var digest: u8[>..] = [];
    sh_sha256_hex(data[..], digest);
    if digest[..] != expected { exit(1); }
}
fn main() {
    let av = args();
    if av.len != 2 && av.len != 3 { exit(1); }
    let variant = if av.len == 2 { "ts" } else { av[2][..] };
    if av.len == 3 && variant != "ts2" && variant != "ts3" { exit(1); }
    if av.len == 3 { check_manifest(av[1], variant); }
    print("workload,base_ms,candidate_ms,change_percent,wins");
    for name in ["sum", "push", "push_grouped", "graph_index", "lru_tail",
                 "calc", "words", "scene", "tree", "particles_scalar"] {
        // Skip only the byte-identical executables listed in binaries.sha256.
        if variant != "ts" && (name == "push" || name == "push_grouped") { continue; }
        if variant == "ts3" && name == "particles_scalar" { continue; }
        check(av[1], name, variant);
    }
}
