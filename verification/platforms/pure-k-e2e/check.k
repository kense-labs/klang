// Pure-K formal paired-bootstrap verifier for the unified single-commit 16-benchmark
// 3-platform E2E suite. Replays raw CSVs unmodified, checks exact roster/rotation/counts,
// computes 2000-draw paired bootstrap (seed 3419), and enforces rules.md fail-closed.
import std;
import os;
import roster;

var seed: u64 = 3419;

fn next_idx(n: i64) -> i64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (seed % n as u64) as i64;
}

fn require(ok: bool, msg: const u8[:], line: i64) {
    if !ok {
        write_stderr("INVALID: ");
        write_stderr(msg);
        write_stderr(" line=");
        var buf: u8[>..] = [];
        format_int(buf, line, 10, 0, ' ');
        write_stderr(buf[..]);
        write_stderr("\n");
        exit(1);
    }
}

fn eq_int(s: const u8[:], expected: i64) -> bool {
    let v, ok = parse_int(s);
    return ok && v == expected;
}

struct Stat {
    k_ms:    f64 = 0.0,
    rust_ms: f64 = 0.0,
    ratio:   f64 = 0.0,
    lo95:    f64 = 0.0,
    hi95:    f64 = 0.0,
    ge1s:    i64 = 0,
}

fn eval_csv(path: const u8[:], roster_s: const u8[:], rust_lo: i64) -> Stat {
    seed = 3419;
    let names = split(roster_s, ' ');
    let n = names.len;
    let rounds = ((30 + n - 1) / n) * n;
    let rows = n * rounds;
    require(n >= 3 && n <= 10 && rounds <= 50 && rust_lo >= 1 && rust_lo < n, path, 0);

    var data: u8[>..] = [];
    require(read_file(path, data), path, 0);
    let lines = split(data[..], '\n');
    require(lines.len == rows + 1 && lines[rows].len == 0, path, rows + 1);

    var times: f64[50][10] = [[0.0; 50]; 10];
    var ge1s = 0;
    for r in rounds {
        for slot in n {
            let idx = n * r + slot;
            let row = split(lines[idx], ',');
            let id = (slot + r) % n;
            require(row.len == 4 && row[0] == names[id] &&
                    eq_int(row[1], r) && eq_int(row[2], slot), path, idx + 1);
            let ns, ok = parse_int(row[3]);
            require(ok && ns > 0, path, idx + 1);
            if ns >= 1000000000 { ge1s++; }
            times[id][r] = ns / 1000000.0;
        }
    }

    var ratios: f64[2000] = [0.0; 2000];
    var out = Stat { ge1s: ge1s };
    for draw in 2001 {
        var idx: i64[50] = [0; 50];
        for j in rounds { idx[j] = if draw == 0 { j } else { next_idx(rounds) }; }
        var tmp: f64[50] = [0.0; 50];
        for j in rounds { tmp[j] = times[0][idx[j]]; }
        sort(tmp[..rounds]);
        let k_ms = (tmp[(rounds - 1) / 2] + tmp[rounds / 2]) * 0.5;
        var best_rust = 1e30;
        for id in rust_lo..n {
            for j in rounds { tmp[j] = times[id][idx[j]]; }
            sort(tmp[..rounds]);
            let ms = (tmp[(rounds - 1) / 2] + tmp[rounds / 2]) * 0.5;
            if ms < best_rust { best_rust = ms; }
        }
        let ratio = best_rust / k_ms;
        if draw == 0 {
            out.k_ms = k_ms;
            out.rust_ms = best_rust;
            out.ratio = ratio;
        } else {
            ratios[draw - 1] = ratio;
        }
    }
    sort(ratios[..]);
    out.lo95 = ratios[50];
    out.hi95 = ratios[1949];
    return out;
}

fn join_csv(dir: const u8[:], cname: const u8[:]) -> u8[>..] {
    var p: u8[>..] = [];
    p.append(dir);
    p.push('/');
    p.append(cname);
    p.append(".csv");
    return p;
}

fn check_single(os_name: const u8[:], dir: const u8[:]) {
    print("mode,case,os,K_ms,Rust_ms,Rust_over_K,lo95,hi95,ge1s");
    var orig_wins = 0;
    var match_wins = 0;
    var match_total = 0;
    for ci in e2e_case_count() {
        let cname = e2e_case_name(ci);
        let roster_s = e2e_case_roster(ci);
        let orig_lo = e2e_case_orig_start(ci);
        let p = join_csv(dir, cname);
        let so = eval_csv(p[..], roster_s, orig_lo);
        if so.ratio >= 1.0 { orig_wins++; }
        print("orig,", cname, ",", os_name, ",", so.k_ms, ",", so.rust_ms, ",", so.ratio, ",", so.lo95, ",", so.hi95, ",", so.ge1s);
        if orig_lo > 1 {
            let sm = eval_csv(p[..], roster_s, 1);
            match_total++;
            if sm.ratio >= 1.0 { match_wins++; }
            print("all,", cname, ",", os_name, ",", sm.k_ms, ",", sm.rust_ms, ",", sm.ratio, ",", sm.lo95, ",", sm.hi95, ",", sm.ge1s);
        }
    }
    print("SINGLE_SUMMARY ", os_name, " orig_wins=", orig_wins, "/16 all_matched_wins=", match_wins, "/", match_total);
}

fn eval_3plat(mode: const u8[:], cname: const u8[:], s0: Stat, s1: Stat, s2: Stat) -> i64 {
    var lo_r = s0.ratio;
    if s1.ratio < lo_r { lo_r = s1.ratio; }
    if s2.ratio < lo_r { lo_r = s2.ratio; }
    var hi_r = s0.ratio;
    if s1.ratio > hi_r { hi_r = s1.ratio; }
    if s2.ratio > hi_r { hi_r = s2.ratio; }
    let spread = (hi_r / lo_r - 1.0) * 100.0;
    let all_win = s0.ratio >= 1.0 && s1.ratio >= 1.0 && s2.ratio >= 1.0;
    let all_ci = s0.lo95 > 1.0 && s1.lo95 > 1.0 && s2.lo95 > 1.0;
    let spread_ok = spread <= 10.0;
    let verdict = if !all_win || !spread_ok { "FAIL" } else if !all_ci { "RETEST" } else { "PASS" };
    print(mode, ",", cname, ",", s0.ratio, ",", s1.ratio, ",", s2.ratio, ",", spread, ",",
          s0.lo95, ",", s1.lo95, ",", s2.lo95, ",", verdict);
    if verdict == "PASS" { return 0; }
    if verdict == "RETEST" { return 1; }
    return 2;
}

fn main() {
    let av = args();
    if av.len == 4 && av[1] == "--single" {
        check_single(av[2][..], av[3][..]);
        return;
    }
    require(av.len == 4, "usage: check <macos_dir> <linux_dir> <windows_dir>", 0);
    print("mode,case,macos,linux,windows,spread_pct,mac_lo95,lin_lo95,win_lo95,verdict");
    var orig_cells_win = 0;
    var orig_pass = 0;
    var orig_retest = 0;
    var orig_fail = 0;
    var all_cells_win = 0;
    var all_cells_tot = 0;
    var all_pass = 0;
    var all_retest = 0;
    var all_fail = 0;
    for ci in e2e_case_count() {
        let cname = e2e_case_name(ci);
        let roster_s = e2e_case_roster(ci);
        let orig_lo = e2e_case_orig_start(ci);
        let p0 = join_csv(av[1][..], cname);
        let p1 = join_csv(av[2][..], cname);
        let p2 = join_csv(av[3][..], cname);
        let o0 = eval_csv(p0[..], roster_s, orig_lo);
        let o1 = eval_csv(p1[..], roster_s, orig_lo);
        let o2 = eval_csv(p2[..], roster_s, orig_lo);
        if o0.ratio >= 1.0 { orig_cells_win++; }
        if o1.ratio >= 1.0 { orig_cells_win++; }
        if o2.ratio >= 1.0 { orig_cells_win++; }
        let vo = eval_3plat("orig", cname, o0, o1, o2);
        if vo == 0 { orig_pass++; } else if vo == 1 { orig_retest++; } else { orig_fail++; }
        if orig_lo > 1 {
            let m0 = eval_csv(p0[..], roster_s, 1);
            let m1 = eval_csv(p1[..], roster_s, 1);
            let m2 = eval_csv(p2[..], roster_s, 1);
            all_cells_tot += 3;
            if m0.ratio >= 1.0 { all_cells_win++; }
            if m1.ratio >= 1.0 { all_cells_win++; }
            if m2.ratio >= 1.0 { all_cells_win++; }
            let vm = eval_3plat("all", cname, m0, m1, m2);
            if vm == 0 { all_pass++; } else if vm == 1 { all_retest++; } else { all_fail++; }
        }
    }
    print("E2E_ORIG cells_ge_1=", orig_cells_win, "/48 pass=", orig_pass, "/16 retest=", orig_retest, "/16 fail=", orig_fail, "/16");
    print("E2E_ALL_MATCHED cells_ge_1=", all_cells_win, "/", all_cells_tot, " pass=", all_pass, " retest=", all_retest, " fail=", all_fail);
    if orig_fail > 0 || orig_retest > 0 || all_fail > 0 || all_retest > 0 {
        exit(1);
    }
}
