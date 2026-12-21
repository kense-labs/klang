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

// Each roster has its K builds first, then all Rust controls. The raw
// compare.k schedule rotates through five complete cycles after warmup.
fn replay_pairs(path: const u8[:], roster: const u8[:], k_count: i64 = 2, fixed: i64 = -1) {
    seed = 3419;
    let names = split(roster, ' ');
    var data: u8[>..] = [];
    require_row(read_file(path, data), 0);
    let lines = split(data[..], '\n');
    let count = names.len;
    require_row((k_count == 2 && (count == 8 || count == 10)) ||
                (count == 8 && k_count == 4) ||
                ((count == 7 || count == 9) && k_count == 3) ||
                (count == 6 && k_count >= 2 && k_count <= 4), 0);
    require_row(fixed >= -1 && fixed < k_count, 0);
    let rounds = count * 5;
    let rows = count * rounds;
    require_row(lines.len == rows + 1 && lines[rows].len == 0, rows + 1);
    var times: f64[50][10] = [[0.0; 50]; 10];
    for r in rounds {
        for slot in count {
            let idx = count * r + slot;
            let row = split(lines[idx], ',');
            let id = (slot + r) % count;
            require_row(row.len == 4 && row[0] == names[id] &&
                        index_field(row[1], r) && index_field(row[2], slot), idx + 1);
            let ns, ok = parse_int(row[3]);
            require_row(ok && ns > 0, idx + 1);
            times[id][r] = ns / 1000000.0;
        }
    }
    var ratios: f64[2000] = [0.0; 2000];
    for draw in 2001 {
        var indices: i64[50] = [0; 50];
        for j in rounds { indices[j] = if draw == 0 { j } else { sample_index(rounds) }; }
        var k = 0.0;
        var rust = 0.0;
        for id in count {
            var copy: f64[50] = [0.0; 50];
            for j in rounds { copy[j] = times[id][indices[j]]; }
            sort(copy[..rounds]);
            let ms = (copy[(rounds - 1) / 2] + copy[rounds / 2]) * 0.5;
            if draw == 0 { print(names[id], ",", ms); }
            if id < k_count {
                if fixed >= 0 && fixed != id { continue; }
                if k == 0.0 || ms < k { k = ms; }
            } else if rust == 0.0 || ms < rust { rust = ms; }
        }
        if draw == 0 { print("Rust/K,", rust / k); }
        else { ratios[draw-1] = rust / k; }
    }
    sort(ratios[..]);
    print("95%,", ratios[49], ",", ratios[1949]);
}
