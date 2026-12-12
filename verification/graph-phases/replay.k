import std;
import os;

fn number(s: const u8[:]) -> i64 {
    let value, ok = parse_int(s);
    if !ok || value < 0 || str(value)[..] != s { exit(1); }
    return value;
}

fn median(values: i64[:]) -> f64 {
    sort(values);
    return (values[14] + values[15]) / 2000000.0;
}

fn check(path: u8[:]) {
    var data: u8[>..] = [];
    if !read_file(path, data) { exit(1); }
    let lines = split(data[..], '\n');
    if lines.len != 182 || lines[181].len > 0 ||
        lines[0] != "round,slot,program,pipe,launch_ns,total_ns" { exit(1); }
    var launch: i64[30][6] = [[0; 30]; 6];
    var elapsed: i64[30][6] = [[0; 30]; 6];
    var after: i64[30][6] = [[0; 30]; 6];
    for i in 180 {
        let r = i / 6;
        let s = i % 6;
        let id = (r + s) % 6;
        let row = split(lines[i + 1], ',');
        if row.len != 6 || number(row[0]) != r || number(row[1]) != s ||
            number(row[2]) != id % 3 || number(row[3]) != id / 3 { exit(1); }
        let a = number(row[4]);
        let b = number(row[5]);
        if a == 0 || a >= b || b > 180000000000 { exit(1); }
        launch[id][r] = a;
        elapsed[id][r] = b;
        after[id][r] = b - a;
    }
    for id in 6 {
        print(path, ",", id % 3, ",", id / 3, ",", median(launch[id][..]), ",",
              median(after[id][..]), ",", median(elapsed[id][..]));
    }
}

fn main() {
    let av = args();
    if av.len < 2 { exit(2); }
    print("file,program,pipe,launch_ms,after_ms,total_ms");
    for i in 1..av.len { check(av[i][..]); }
}
