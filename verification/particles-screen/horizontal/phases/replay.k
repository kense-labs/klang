import std;
import os;

fn number(s: const u8[:]) -> i64 {
    let v, ok = parse_int(s);
    if !ok || v < 0 || str(v)[..] != s { exit(1); }
    return v;
}

fn main() {
    let av = args();
    var data: u8[>..] = [];
    if av.len != 2 || !read_file(av[1], data) { exit(1); }
    let lines = split(data[..], '\n');
    if lines.len != 61 || lines[60].len > 0 { exit(1); }
    let names = ["linear-time.exe", "pg20-time.exe"];
    var times: i64[30][6][2] = [[[0; 30]; 6]; 2];
    var long: i64[6][2] = [[0; 6]; 2];
    var last = 0;
    for i in 60 {
        let r = i / 2;
        let slot = i % 2;
        let id = (r + slot) % 2;
        let row = split(lines[i], ',');
        if row.len != 9 || row[0] != names[id] ||
           number(row[1]) != r || number(row[2]) != slot { exit(1); }
        let start = number(row[3]);
        let end = number(row[4]);
        if start < last || end <= start || end - start > 180000000000 { exit(1); }
        var prev = start;
        for j in 6 {
            let next = if j < 4 { number(row[5 + j]) } else { end };
            if next < prev || next > end { exit(1); }
            let ns = next - (if j == 5 { start } else { prev });
            times[id][j][r] = ns;
            if ns >= 1000000000 { long[id][j]++; }
            prev = next;
        }
        last = end;
    }
    print("name,phase,median_ms,max_ms,at_least_1s");
    let fields = ["entry", "init", "simulation", "checksum_output", "exit_wait", "total"];
    for id in 2 {
        for j in 6 {
            sort(times[id][j][..]);
            let mid = times[id][j][14] + times[id][j][15];
            print(names[id], ",", fields[j], ",", mid / 2000000.0, ",",
                  times[id][j][29] / 1000000.0, ",", long[id][j]);
        }
    }
}
