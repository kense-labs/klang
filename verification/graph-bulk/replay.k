import std;
import os;

var seed: u64 = 3419;

fn sample(n: i64) -> i64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (seed % n as u64) as i64;
}

fn check(file: u8[:], roster: u8[:], rust: i64, candidate: i64) {
    seed = 3419;
    var input: u8[>..] = [];
    assert(read_file(file, input));
    let lines = split(input[..], '\n');
    let names = split(roster, ' ');
    let n = names.len;
    let rounds = n * 5;
    assert(n <= 8 && lines.len == n * rounds + 1 && lines[lines.len - 1].len == 0);
    var times: f64[40][8] = [[0.0; 40]; 8];
    for r in rounds {
        for s in n {
            let row = split(lines[r * n + s], ',');
            let id = (r + s) % n;
            assert(row.len == 4 && row[0] == names[id]);
            let round_no, ok = parse_int(row[1]);
            let slot, valid = parse_int(row[2]);
            let ns, positive = parse_int(row[3]);
            assert(ok && valid && positive && r == round_no && slot == s && ns > 0);
            times[id][r] = ns / 1000000.0;
        }
    }
    var ratios: f64[2000] = [0.0; 2000];
    for draw in 2001 {
        var indices: i64[40] = [0; 40];
        for i in rounds { indices[i] = if draw == 0 { i } else { sample(rounds) }; }
        var best = 0.0;
        var k = 0.0;
        for id in n {
            var copy: f64[40] = [0.0; 40];
            for j in rounds { copy[j] = times[id][indices[j]]; }
            sort(copy[..rounds]);
            let mid = (copy[rounds / 2] + copy[(rounds - 1) / 2]) * 0.5;
            if id == candidate { k = mid; }
            if id >= rust && (best == 0.0 || mid < best) { best = mid; }
        }
        if draw == 0 { print(file, " ", k, " ", best, " ", best / k); }
        else { ratios[draw - 1] = best / k; }
    }
    sort(ratios[..]);
    print(ratios[50], " ", ratios[1950]);
}

fn main() {
    check("macos.csv", "../mac51/K_graph_stage.k.bin ../mac51/K_graph_mixed.k.bin ../mac51/K_graph_slice.k.bin ./qstage ./qbulk ../mac51/fat_rslice.rs.bin ../mac51/thin_rslice.rs.bin ../mac51/fat_rpre16.rs.bin", 5, 4);
    check("linux.csv", "../linux51/K_graph_stage.k.bin ../linux51/K_graph_mixed.k.bin ../linux51/K_graph_slice.k.bin ./qstage ./qbulk ../linux51/fat_rslice.rs.bin ../linux51/thin_rslice.rs.bin ../linux51/fat_rpre16.rs.bin", 5, 4);
    check("windows.csv", "..\\win51\\K_graph_stage.k.exe ..\\win51\\K_graph_mixed.k.exe ..\\win51\\K_graph_slice.k.exe qstage.exe qbulk.exe ..\\win51\\fat_rslice.rs.exe ..\\win51\\thin_rslice.rs.exe ..\\win51\\fat_rpre16.rs.exe", 5, 4);
    check("windows16.csv", "..\\win51\\K_graph_index.k.exe ..\\win51\\K_graph_first.k.exe qbulk.exe qbulk16.exe qstage16.exe ..\\win51\\fat_rpre16.rs.exe ..\\win51\\thin_rpre16.rs.exe", 5, 2);
}
