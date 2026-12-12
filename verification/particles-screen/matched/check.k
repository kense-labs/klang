// Exploratory timings only. The four-column screen has no output digest.
import std;
import os;

var seed: u64 = 3419;
fn sample_index(n: i64) -> i64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (seed % n as u64) as i64;
}
fn require_row(ok: bool, line: i64) {
    if !ok {
        print("invalid measurement at line ", line);
        exit(1);
    }
}
fn index_field(s: u8[:], expected: i64) -> bool {
    let n, ok = parse_int(s);
    return ok && n == expected;
}

fn main() {
    let av = args();
    let split_group = av.len == 4 && av[3] == "--split";
    let group20 = av.len == 4 && av[3] == "--group20";
    require_row((av.len == 3 || split_group || group20) && (av[1] == "arm" || av[1] == "windows"), 0);
    let roster = if group20 && av[1] == "windows" {
        "pg20.exe pg16.exe ptgroup20fat.exe ptgroup20thin.exe ptabs20fat.exe ptabs20thin.exe ptabs16fat.exe ptabs16thin.exe"
    } else if group20 {
        "./pg20 ./pg16 ./ptgroup20fat ./ptgroup20thin ./ptabs20fat ./ptabs20thin ./ptabs16fat ./ptabs16thin"
    } else if split_group && av[1] == "windows" {
        "pg16.exe pa12.exe ptgroup16fat.exe ptgroup16thin.exe ptabs16fat.exe ptabs16thin.exe ra12fat.exe ra12thin.exe"
    } else if split_group {
        "./pg16 ./pa12 ./ptgroup16fat ./ptgroup16thin ./ptabs16fat ./ptabs16thin ./ra12fat ./ra12thin"
    } else if av[1] == "windows" {
        "pa8.exe pa12.exe ra8fat.exe ra8thin.exe ra12fat.exe ra12thin.exe pm12fat.exe pm12thin.exe"
    } else {
        "./pa8 ./pa12 ./ra8fat ./ra8thin ./ra12fat ./ra12thin ./pm12fat ./pm12thin"
    };
    let names = split(roster, ' ');
    var data: u8[>..] = [];
    require_row(read_file(av[2][..], data), 0);
    let lines = split(data[..], '\n');
    require_row(lines.len == 321 && lines[320].len == 0, 321);
    var times: f64[40][8] = [[0.0; 40]; 8];
    for r in 40 {
        for slot in 8 {
            let idx = 8 * r + slot;
            let row = split(lines[idx], ',');
            let id = (slot + r) % 8;
            require_row(row.len == 4 && row[0] == names[id] &&
                        index_field(row[1], r) && index_field(row[2], slot), idx + 1);
            let ns, ok = parse_int(row[3]);
            require_row(ok && ns > 0, idx + 1);
            times[id][r] = ns / 1000000.0;
        }
    }
    var ratios: f64[2000] = [0.0; 2000];
    for draw in 2001 {
        var indices: i64[40] = [0; 40];
        for j in 40 { indices[j] = if draw == 0 { j } else { sample_index(40) }; }
        var k = 0.0;
        var rust = 0.0;
        for id in 8 {
            var copy: f64[40] = [0.0; 40];
            for j in 40 { copy[j] = times[id][indices[j]]; }
            sort(copy[..]);
            let ms = (copy[19] + copy[20]) * 0.5;
            if draw == 0 { print(names[id], ",", ms); }
            if id < 2 {
                if k == 0.0 || ms < k { k = ms; }
            } else if rust == 0.0 || ms < rust { rust = ms; }
        }
        if draw == 0 { print("Rust/K,", rust / k); }
        else { ratios[draw-1] = rust / k; }
    }
    sort(ratios[..]);
    print("95%,", ratios[49], ",", ratios[1949]);
}
