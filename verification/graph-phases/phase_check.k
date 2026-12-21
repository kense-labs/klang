import std;
import os;

fn number(s: const u8[:]) -> i64 {
    let v, ok = parse_int(s);
    if !ok || v < 0 || v > 180000000000 || str(v)[..] != s { exit(1); }
    return v;
}

fn check(system: bool) {
    let names = if system { ["matrix1\\qbulk.exe", "win51\\fat_rpre16.rs.exe", "win51\\thin_rpre16.rs.exe"] }
                else { ["qtime.exe", "rfat.exe", "rthin.exe"] };
    var data: u8[>..] = [];
    if !read_file(if system { "qobs.csv" } else { "qph.csv" }, data) { exit(1); }
    let lines = split(data[..], '\n');
    let skip = if system { 1 } else { 0 };
    if lines.len != 91 + skip || lines[90 + skip].len > 0 { exit(1); }
    if system && lines[0] != "file,round,slot,start_us,out_us,exit_us,wait_us,cpu_us" { exit(1); }
    var times: i64[30][6][3] = [[[0; 30]; 6]; 3];
    for i in 90 {
        let r = i / 3;
        let s = i % 3;
        let id = (r + s) % 3;
        let row = split(lines[i + skip], ',');
        if row.len != 7 + skip || row[0] != names[id] ||
           number(row[1]) != r || number(row[2]) != s { exit(1); }
        let a = number(row[3]);
        let b = number(row[4]);
        let c = number(row[5]);
        let d = number(row[6]);
        if system {
            if a > b || a > c || c > d || b > d { exit(1); }
            times[id][4][r] = number(row[7]);
            times[id][5][r] = c - b;
        } else {
            if b == 0 || c == 0 || d == 0 || a < b + c + d { exit(1); }
            times[id][4][r] = a - b - c - d;
        }
        times[id][0][r] = a;
        times[id][1][r] = b;
        times[id][2][r] = c;
        times[id][3][r] = d;
    }
    for id in 3 {
        print(names[id]);
        for field in 5 + skip {
            sort(times[id][field][..]);
            let pair = times[id][field][14] + times[id][field][15];
            print(pair / (if system { 2000.0 } else { 2000000.0 }));
        }
    }
}

fn main() {
    check(false);
    check(true);
}
