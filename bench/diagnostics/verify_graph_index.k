// Replay four independent ten-program rotations. Durations are in nanoseconds.
import std;
import os;

var state: u64 = 7121;
fn draw_round() -> i64 {
    state ^= state << 13;
    state ^= state >> 7;
    state ^= state << 17;
    return (state % 40) as i64;
}

fn replay(lines: (const u8[:])[:], base: i64, run: u8[:], cpu: u8[:]) {
    let names = split("k_pre64 k_strictin fat_rpre64 thin_rpre64 fat_rinner thin_rinner fat_rslice thin_rslice fat_rpre32 thin_rpre32", ' ');
    var times: f64[40][10] = [[0.0; 40]; 10];
    var positions: i64[10][10] = [[0; 10]; 10];
    for r in 40 {
        var seen: bool[10] = [false; 10];
        for slot in 10 {
            let row = split(lines[base + r * 10 + slot], ',');
            if row.len != 5 || row[0] != run || row[1] != cpu { exit(1); }
            let round_id, ok = parse_int(row[2]);
            let ns, valid = parse_int(row[4]);
            if !ok || round_id != r + 10 || !valid || ns <= 0 { exit(1); }
            var id = 0;
            while id < 10 && names[id] != row[3] { id++; }
            if id == 10 || seen[id] || positions[id][slot] != r / 10 { exit(1); }
            seen[id] = true;
            positions[id][slot]++;
            times[id][r] = ns;
        }
    }
    state = 7121;
    var gain: f64[2000] = [0.0; 2000];
    var ratio: f64[2000] = [0.0; 2000];
    for draw in 2001 {
        var ix: i64[40] = [0; 40];
        for j in 40 { ix[j] = if draw == 0 { j } else { draw_round() }; }
        var med: f64[10] = [0.0; 10];
        var best = 2;
        for id in 10 {
            var values: f64[40] = [0.0; 40];
            for j in 40 { values[j] = times[id][ix[j]]; }
            sort(values[..]);
            med[id] = (values[19] + values[20]) / 2000000.0;
            if id > 2 && med[id] < med[best] { best = id; }
        }
        if draw == 0 {
            print(run, ",", cpu, ",", med[0], ",", med[1], ",", names[best], ",", med[best]);
        } else {
            gain[draw-1] = med[0] / med[1];
            ratio[draw-1] = med[best] / med[1];
        }
    }
    sort(gain[..]);
    sort(ratio[..]);
    print("old/new ", gain[49], " ", gain[1949], ", rust/new ", ratio[49], " ", ratio[1949]);
}

fn main() {
    let argv = args();
    var data: u8[>..] = [];
    if argv.len != 2 || !read_file(argv[1], data) { exit(2); }
    let lines = split(data[..], '\n');
    if lines.len != 1602 || lines[0] != "seed,cpu,round,variant,ns" || lines[1601].len != 0 { exit(1); }
    replay(lines, 1, "712", "2");
    replay(lines, 401, "712", "8");
    replay(lines, 801, "39871", "8");
    replay(lines, 1201, "39871", "2");
}
