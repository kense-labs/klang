import std;
import os;

fn elapsed(text: const u8[:]) -> i64 {
    let t, ok = parse_int(text);
    if !ok || t <= 0 || t > 180000000000 || str(t)[..] != text { exit(1); }
    return t;
}

fn main() {
    let av = args();
    if av.len != 3 { exit(2); }
    let labels = if av[1] == "base" { "./tstage ./trow ./rthin16" }
                 else if av[1] == "offset" { "./tstage ./tstageraw ./tstageraw32 ./rthin16" }
                 else { exit(2); "" };
    let names = split(labels, ' ');
    let n = names.len;
    let rounds = n * 10;
    var raw: u8[>..] = [];
    if !read_file(av[2], raw) { exit(2); }
    let lines = split(raw[..], '\n');
    if lines.len != rounds * n + 1 || lines[rounds*n].len != 0 { exit(1); }
    var samples: i64[40][5][4] = [[[0; 40]; 5]; 4];
    for round in rounds {
        for slot in n {
            let id = (round + slot) % n;
            let row = split(lines[round*n + slot], ',');
            if row.len != 7 || row[0] != names[id] || row[1] != str(round)[..] || row[2] != str(slot)[..] { exit(1); }
            let total = elapsed(row[3]);
            let prefix = elapsed(row[4]);
            let fill_time = elapsed(row[5]);
            let search = elapsed(row[6]);
            if total < prefix + fill_time + search { exit(1); }
            samples[id][0][round] = prefix;
            samples[id][1][round] = fill_time;
            samples[id][2][round] = prefix + fill_time;
            samples[id][3][round] = search;
            samples[id][4][round] = total;
        }
    }
    print("program,prefix_ms,fill_ms,build_ms,search_ms,total_ms");
    for id in n {
        var med: f64[5] = [0.0; 5];
        for col in 5 {
            sort(samples[id][col][..rounds]);
            let mid = rounds / 2;
            med[col] = (samples[id][col][mid-1] + samples[id][col][mid]) / 2000000.0;
        }
        print(names[id], ",", med[0], ",", med[1], ",", med[2], ",", med[3], ",", med[4]);
    }
}
