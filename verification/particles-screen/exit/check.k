import std;
import os;
fn number(s: const u8[:]) -> i64 {
    let n, ok = parse_int(s);
    if !ok || n < 0 || str(n)[..] != s { exit(1); }
    return n;
}

fn median(values: f64[:]) -> f64 {
    sort(values);
    return (values[3] + values[4]) / 2.0;
}

fn main() {
    let av = args();
    var data: u8[>..] = [];
    if av.len != 2 || !read_file(av[1], data) { exit(2); }
    let lines = split(data[..], '\n');
    if lines.len != 66 || lines[65].len != 0 { exit(1); }
    let system = lines[0] == "round,slot,name,start_us,read_us,exit_us,wait_us,cpu_us";
    if !system && lines[0] != "round,slot,program,spawn_ns,ready_ns,total_ns" { exit(1); }
    let names = ["scale0", "rscl0", "scale50", "rscl50", "pg16", "ptabs16fat", "scale400", "rscl400"];
    let units = if system { 1000 } else { 1000000 };
    let fields = if system { 8 } else { 6 };
    var ready: f64[8][8] = [[0.0; 8]; 8];
    var gap: f64[8][8] = [[0.0; 8]; 8];
    var cpu: f64[8][8] = [[0.0; 8]; 8];
    for i in 64 {
        let r = i / 8;
        let s = i % 8;
        let id = (r + s) % 8;
        let row = split(lines[i + 1], ',');
        var name: u8[>..] = [];
        name.append(names[id]);
        if !system { name.append(".exe"); }
        if row.len != fields || number(row[0]) != r || number(row[1]) != s ||
           row[2] != name[..] { exit(1); }
        let launch = number(row[3]);
        let read = number(row[4]);
        let end = number(row[5]);
        let wait_end = if system { number(row[6]) } else { end };
        // ExitTime can precede the parent's first observation of complete output.
        if read == 0 || launch > read || read > wait_end || end == 0 ||
           end > wait_end || wait_end >= 180000 * units { exit(1); }
        ready[id][r] = read / (units as f64);
        gap[id][r] = (end - read) / (units as f64);
        if system { cpu[id][r] = number(row[7]) / 1000.0; }
    }
    print("program,read_ms,gap_ms,over_1900ms,cpu_ms");
    for id in 8 {
        var delayed = 0;
        for v in gap[id] { if v > 1900.0 { delayed++; } }
        let cpu_text = str(median(cpu[id][..]));
        print(names[id], ",", median(ready[id][..]), ",", median(gap[id][..]), ",", delayed,
              ",", if system { cpu_text[..] } else { "NA" });
    }
}
