// Paired bootstrap CSV verifier for verification/push-clean/ (7 programs x 35 rounds = 245 rows).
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

fn replay(path: const u8[:], roster: const u8[:], rust_lo: i64, rust_hi: i64) {
    seed = 3419;
    let names = split(roster, ' ');
    let count = names.len;
    require_row(count == 7 && rust_lo >= 1 && rust_hi <= count && rust_lo < rust_hi, 0);
    var data: u8[>..] = [];
    require_row(read_file(path, data), 0);
    let lines = split(data[..], '\n');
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
    var base = 0.0;
    for draw in 2001 {
        var indices: i64[50] = [0; 50];
        for j in rounds { indices[j] = if draw == 0 { j } else { sample_index(rounds) }; }
        var copy: f64[50] = [0.0; 50];
        for j in rounds { copy[j] = times[0][indices[j]]; }
        sort(copy[..rounds]);
        let k_ms = (copy[(rounds - 1) / 2] + copy[rounds / 2]) * 0.5;
        if draw == 0 {
            for id in count {
                for j in rounds { copy[j] = times[id][indices[j]]; }
                sort(copy[..rounds]);
                print(names[id], ",", (copy[(rounds - 1) / 2] + copy[rounds / 2]) * 0.5);
            }
        }
        var r_ms = 0.0;
        for id in rust_lo..rust_hi {
            for j in rounds { copy[j] = times[id][indices[j]]; }
            sort(copy[..rounds]);
            let ms = (copy[(rounds - 1) / 2] + copy[rounds / 2]) * 0.5;
            if r_ms == 0.0 || ms < r_ms { r_ms = ms; }
        }
        if draw == 0 { base = r_ms / k_ms; }
        else { ratios[draw - 1] = r_ms / k_ms; }
    }
    sort(ratios[..]);
    print("Rust/K,", base);
    print("95%,", ratios[49], ",", ratios[1949]);
}

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" || av[1] == "linux" {
        "./push_block ./fat_prstop ./thin_prstop ./fat_plocal ./thin_plocal ./fat_push ./thin_push"
    } else if av[1] == "windows" {
        "push_block.exe fat_prstop.exe thin_prstop.exe fat_plocal.exe thin_plocal.exe fat_push.exe thin_push.exe"
    } else { "" };
    print("# vs_all_rust");
    replay(av[2], roster, 1, 7);
    print("# vs_orig_rust");
    replay(av[2], roster, 5, 7);
}
