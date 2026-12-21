// Replays raw CSVs for all 6 pure-K candidate verification sets plus the 6d57c58
// baseline matrix report, enforcing verification/platforms/rules.md without relaxing
// any threshold or deducting any latency.
import std;
import os;

var seed: u64 = 3419;
fn sample_index(n: i64) -> i64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (seed % n as u64) as i64;
}

fn fail_row(msg: const u8[:], line: i64) {
    print("invalid measurement: ", msg, " at line ", line);
    exit(2);
}

fn check_int(s: const u8[:], expected: i64) -> bool {
    let n, ok = parse_int(s);
    return ok && n == expected;
}

// Replays a 4-column compare.k CSV (program,round,slot,ns) and returns
// (ratio_med, lower95, upper95) for fixed K candidate `k_idx` against the
// fastest Rust candidate in `rust_lo..count` (inclusive/exclusive).
fn eval_screen_csv(path: const u8[:], roster: const u8[:], k_idx: i64, rust_lo: i64, rust_hi: i64) -> f64, f64, f64 {
    seed = 3419;
    let names = split(roster, ' ');
    let count = names.len;
    if count <= 0 || count > 10 || k_idx < 0 || k_idx >= count || rust_lo < 0 || rust_hi > count || rust_lo >= rust_hi {
        fail_row("bad roster config", 0);
    }
    var data: u8[>..] = [];
    if !read_file(path, data) { fail_row(path, 0); }
    let lines = split(data[..], '\n');
    let rounds = count * 5;
    let rows = count * rounds;
    if lines.len != rows + 1 || lines[rows].len != 0 { fail_row(path, rows + 1); }
    var times: f64[50][10] = [[0.0; 50]; 10];
    for r in rounds {
        for slot in count {
            let idx = count * r + slot;
            let row = split(lines[idx], ',');
            let id = (slot + r) % count;
            if row.len != 4 || row[0] != names[id] || !check_int(row[1], r) || !check_int(row[2], slot) {
                fail_row(path, idx + 1);
            }
            let ns, ok = parse_int(row[3]);
            if !ok || ns <= 0 { fail_row(path, idx + 1); }
            times[id][r] = ns / 1000000.0;
        }
    }
    var ratios: f64[2000] = [0.0; 2000];
    var base_ratio = 0.0;
    for draw in 2001 {
        var indices: i64[50] = [0; 50];
        for j in rounds { indices[j] = if draw == 0 { j } else { sample_index(rounds) }; }
        var copy: f64[50] = [0.0; 50];
        for j in rounds { copy[j] = times[k_idx][indices[j]]; }
        sort(copy[..rounds]);
        let k_ms = (copy[(rounds - 1) / 2] + copy[rounds / 2]) * 0.5;
        var r_ms = 0.0;
        for id in rust_lo..rust_hi {
            for j in rounds { copy[j] = times[id][indices[j]]; }
            sort(copy[..rounds]);
            let ms = (copy[(rounds - 1) / 2] + copy[rounds / 2]) * 0.5;
            if r_ms == 0.0 || ms < r_ms { r_ms = ms; }
        }
        if draw == 0 { base_ratio = r_ms / k_ms; }
        else { ratios[draw - 1] = r_ms / k_ms; }
    }
    sort(ratios[..]);
    return base_ratio, ratios[49], ratios[1949];
}

fn emit_case(label: const u8[:], a: f64, la: f64, b: f64, lb: f64, c: f64, lc: f64, fails: i64&, retests: i64&) {
    var lo = a;
    var hi = a;
    if b < lo { lo = b; }
    if c < lo { lo = c; }
    if b > hi { hi = b; }
    if c > hi { hi = c; }
    let spread = hi / lo - 1.0;
    let slower = lo < 1.0;
    let over = spread > 0.10;
    let retest = la <= 1.0 || lb <= 1.0 || lc <= 1.0;
    if slower || over { fails++; }
    if retest { retests++; }
    print(label, ",", a, ",", b, ",", c, ",", spread, ",", slower, ",", over, ",", retest);
}

fn main() {
    let av = args();
    var root: u8[>..] = [];
    if av.len == 2 { root.append(av[1][..]); }
    else if av.len == 1 { root.append("verification"); }
    else { fail_row("usage: check [verification_dir]", 0); }

    var p0: u8[>..] = []; var p1: u8[>..] = []; var p2: u8[>..] = [];
    var fails = 0;
    var retests = 0;
    print("candidate,macOS,Linux,Windows,spread,slower,over_limit,retest");

    // 1. sexp_inline vs orig Rust (slots 4..6) and vs all Rust (slots 2..6)
    let sx_mac = "./sexp_inline ../macsx11/K_sexp_roots.k.bin ./fat_rsexp_inline ./thin_rsexp_inline ../macsx11/fat_sexp_arena_roots.rs.bin ../macsx11/thin_sexp_arena_roots.rs.bin";
    let sx_lin = "./sexp_inline ../linux688/sx11/K_sexp_roots.k.bin ./fat_rsexp_inline ./thin_rsexp_inline ../linux688/sx11/fat_sexp_arena_roots.rs.bin ../linux688/sx11/thin_sexp_arena_roots.rs.bin";
    let sx_win = "sexp_inline.exe ..\\..\\sx11\\K_sexp_roots.k.exe fat_rsexp_inline.exe thin_rsexp_inline.exe ..\\..\\sx11\\fat_sexp_arena_roots.rs.exe ..\\..\\sx11\\thin_sexp_arena_roots.rs.exe";
    p0.clear(); p0.append(root[..]); p0.append("/sexp-inline/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/sexp-inline/linux.csv");
    p2.clear(); p2.append(root[..]); p2.append("/sexp-inline/windows.csv");
    let a1, la1, _ = eval_screen_csv(p0[..], sx_mac, 0, 4, 6);
    let b1, lb1, _ = eval_screen_csv(p1[..], sx_lin, 0, 4, 6);
    let c1, lc1, _ = eval_screen_csv(p2[..], sx_win, 0, 4, 6);
    emit_case("sexp_inline_vs_orig", a1, la1, b1, lb1, c1, lc1, fails, retests);
    let a1m, la1m, _ = eval_screen_csv(p0[..], sx_mac, 0, 2, 6);
    let b1m, lb1m, _ = eval_screen_csv(p1[..], sx_lin, 0, 2, 6);
    let c1m, lc1m, _ = eval_screen_csv(p2[..], sx_win, 0, 2, 6);
    emit_case("sexp_inline_vs_all", a1m, la1m, b1m, lb1m, c1m, lc1m, fails, retests);

    // 2. particles_vec (clang-float-vec) vs orig Rust (slots 4..6) and vs all Rust (slots 2..6)
    let pv_u = "./knew_pvec ./kold_pvec ./fat_rptabs32 ./thin_rptabs32 ./fat_particles_scalar ./thin_particles_scalar";
    let pv_w = "knew_pvec.exe kold_pvec.exe fat_rptabs32.exe thin_rptabs32.exe fat_particles_scalar.exe thin_particles_scalar.exe";
    p0.clear(); p0.append(root[..]); p0.append("/clang-float-vec/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/clang-float-vec/linux-clang.csv");
    p2.clear(); p2.append(root[..]); p2.append("/clang-float-vec/windows.csv");
    let a2, la2, _ = eval_screen_csv(p0[..], pv_u, 0, 4, 6);
    let b2, lb2, _ = eval_screen_csv(p1[..], pv_u, 0, 4, 6);
    let c2, lc2, _ = eval_screen_csv(p2[..], pv_w, 0, 4, 6);
    emit_case("particles_vec_clang_vs_orig", a2, la2, b2, lb2, c2, lc2, fails, retests);
    let a2m, la2m, _ = eval_screen_csv(p0[..], pv_u, 0, 2, 6);
    let b2m, lb2m, _ = eval_screen_csv(p1[..], pv_u, 0, 2, 6);
    let c2m, lc2m, _ = eval_screen_csv(p2[..], pv_w, 0, 2, 6);
    emit_case("particles_vec_clang_vs_all", a2m, la2m, b2m, lb2m, c2m, lc2m, fails, retests);

    // 3. interp_eval8 vs all Rust (slots 2..6) and vs orig Rust (slots 4..6)
    let ie_u = "./interp_eval8 ./k_interp_orig ./fat_rinterp_eval8 ./thin_rinterp_eval8 ./fat_interp_arena ./thin_interp_arena";
    let ie_w = "interp_eval8.exe k_interp_orig.exe fat_rinterp_eval8.exe thin_rinterp_eval8.exe fat_interp_arena.exe thin_interp_arena.exe";
    p0.clear(); p0.append(root[..]); p0.append("/interp-eval8/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/interp-eval8/linux.csv");
    p2.clear(); p2.append(root[..]); p2.append("/interp-eval8/windows.csv");
    let a3m, la3m, _ = eval_screen_csv(p0[..], ie_u, 0, 2, 6);
    let b3m, lb3m, _ = eval_screen_csv(p1[..], ie_u, 0, 2, 6);
    let c3m, lc3m, _ = eval_screen_csv(p2[..], ie_w, 0, 2, 6);
    emit_case("interp_eval8_vs_all", a3m, la3m, b3m, lb3m, c3m, lc3m, fails, retests);
    let a3, la3, _ = eval_screen_csv(p0[..], ie_u, 0, 4, 6);
    let b3, lb3, _ = eval_screen_csv(p1[..], ie_u, 0, 4, 6);
    let c3, lc3, _ = eval_screen_csv(p2[..], ie_w, 0, 4, 6);
    emit_case("interp_eval8_vs_orig", a3, la3, b3, lb3, c3, lc3, fails, retests);

    // 4. words carry vs all 6 Rust controls (slots 3..9)
    let wc_u = "./carry ./masked ./baseline ./bits32fat ./bits32thin ./bits64fat ./bits64thin ./basefat ./basethin";
    let wc_w = "carry.exe masked.exe baseline.exe bits32fat.exe bits32thin.exe bits64fat.exe bits64thin.exe basefat.exe basethin.exe";
    p0.clear(); p0.append(root[..]); p0.append("/words-step/carry/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/words-step/carry/linux.csv");
    p2.clear(); p2.append(root[..]); p2.append("/words-step/carry/windows.csv");
    let a4, la4, _ = eval_screen_csv(p0[..], wc_u, 0, 3, 9);
    let b4, lb4, _ = eval_screen_csv(p1[..], wc_u, 0, 3, 9);
    let c4, lc4, _ = eval_screen_csv(p2[..], wc_w, 0, 3, 9);
    emit_case("words_carry_vs_all", a4, la4, b4, lb4, c4, lc4, fails, retests);

    // 5. graph_msbfs vs orig Rust (slots 5..9)
    let gm_mac = "./graph_msbfs ./stageraw32 ./mac/K_graph_stage.k.bin ./fat_rmsbfs ./thin_rmsbfs ./mac/fat_r75.rs.bin ./mac/thin_r75.rs.bin ./mac/fat_rslice.rs.bin ./mac/thin_rslice.rs.bin";
    let gm_lin = "./graph_msbfs ./stageraw32 ../lg52/K_graph_stage.k.bin ./fat_rmsbfs ./thin_rmsbfs ../lg52/fat_r75.rs.bin ../lg52/thin_r75.rs.bin ../lg52/fat_rslice.rs.bin ../lg52/thin_rslice.rs.bin";
    let gm_win = "graph_msbfs.exe stageraw32.exe ..\\wg52\\K_graph_stage.k.exe fat_rmsbfs.exe thin_rmsbfs.exe ..\\wg52\\fat_r75.rs.exe ..\\wg52\\thin_r75.rs.exe ..\\wg52\\fat_rslice.rs.exe ..\\wg52\\thin_rslice.rs.exe";
    p0.clear(); p0.append(root[..]); p0.append("/graph-msbfs/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/graph-msbfs/linux.csv");
    p2.clear(); p2.append(root[..]); p2.append("/graph-msbfs/windows.csv");
    let a5, la5, _ = eval_screen_csv(p0[..], gm_mac, 0, 5, 9);
    let b5, lb5, _ = eval_screen_csv(p1[..], gm_lin, 0, 5, 9);
    let c5, lc5, _ = eval_screen_csv(p2[..], gm_win, 0, 5, 9);
    emit_case("graph_msbfs_vs_orig", a5, la5, b5, lb5, c5, lc5, fails, retests);

    // 6. lru_log vs orig Rust (slots 5..7)
    let lr_mac = "./lru_log_safe ./K_lru_window.k.bin ./K_lru_tail.k.bin ./fat_rlog32 ./thin_rlog32 ./fat_revheap.rs.bin ./thin_revheap.rs.bin";
    let lr_lin = "./lru_log_safe ../llr342/K_lru_window.k.bin ../llr342/K_lru_tail.k.bin ./fat_rlog32 ./thin_rlog32 ../llr342/fat_revheap.rs.bin ../llr342/thin_revheap.rs.bin";
    let lr_win = "lru_log_safe.exe ..\\wlr342\\K_lru_window.k.exe ..\\wlr342\\K_lru_tail.k.exe fat_rlog32.exe thin_rlog32.exe ..\\wlr342\\fat_revheap.rs.exe ..\\wlr342\\thin_revheap.rs.exe";
    p0.clear(); p0.append(root[..]); p0.append("/lru-log/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/lru-log/linux.csv");
    p2.clear(); p2.append(root[..]); p2.append("/lru-log/windows.csv");
    let a6, la6, _ = eval_screen_csv(p0[..], lr_mac, 0, 5, 7);
    let b6, lb6, _ = eval_screen_csv(p1[..], lr_lin, 0, 5, 7);
    let c6, lc6, _ = eval_screen_csv(p2[..], lr_win, 0, 5, 7);
    emit_case("lru_log_vs_orig", a6, la6, b6, lb6, c6, lc6, fails, retests);

    // 7. push-clean (push_block v2) vs orig Rust (slots 5..7) and vs all Rust (slots 1..7)
    let pc_u = "./push_block ./fat_prstop ./thin_prstop ./fat_plocal ./thin_plocal ./fat_push ./thin_push";
    let pc_w = "push_block.exe fat_prstop.exe thin_prstop.exe fat_plocal.exe thin_plocal.exe fat_push.exe thin_push.exe";
    p0.clear(); p0.append(root[..]); p0.append("/push-clean/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/push-clean/linux.csv");
    p2.clear(); p2.append(root[..]); p2.append("/push-clean/windows.csv");
    let a7, la7, _ = eval_screen_csv(p0[..], pc_u, 0, 5, 7);
    let b7, lb7, _ = eval_screen_csv(p1[..], pc_u, 0, 5, 7);
    let c7, lc7, _ = eval_screen_csv(p2[..], pc_w, 0, 5, 7);
    emit_case("push_clean_vs_orig", a7, la7, b7, lb7, c7, lc7, fails, retests);
    let a7m, la7m, _ = eval_screen_csv(p0[..], pc_u, 0, 1, 7);
    let b7m, lb7m, _ = eval_screen_csv(p1[..], pc_u, 0, 1, 7);
    let c7m, lc7m, _ = eval_screen_csv(p2[..], pc_w, 0, 1, 7);
    emit_case("push_clean_vs_all", a7m, la7m, b7m, lb7m, c7m, lc7m, fails, retests);

    // 8. particles-v2 (Linux default GCC 15.2 with -fno-trapping-math) vs orig Rust (slots 4..6)
    let p2_u = "./particles_vec ./particles_scalar ./fat_rptabs32 ./thin_rptabs32 ./fat_particles_scalar ./thin_particles_scalar";
    let p2_w = "particles_vec.exe particles_scalar.exe fat_rptabs32.exe thin_rptabs32.exe fat_particles_scalar.exe thin_particles_scalar.exe";
    p0.clear(); p0.append(root[..]); p0.append("/particles-v2/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/particles-v2/linux-gcc.csv");
    p2.clear(); p2.append(root[..]); p2.append("/particles-v2/windows.csv");
    let a8, la8, _ = eval_screen_csv(p0[..], p2_u, 0, 4, 6);
    let b8, lb8, _ = eval_screen_csv(p1[..], p2_u, 0, 4, 6);
    let c8, lc8, _ = eval_screen_csv(p2[..], p2_w, 0, 4, 6);
    emit_case("particles_v2_gcc_vs_orig", a8, la8, b8, lb8, c8, lc8, fails, retests);

    // 9. graph-msbfs-v2 vs orig Rust (slots 4..6) and vs all Rust (slots 2..6)
    let g2_u = "./graph_msbfs ./graph_stage ./fat_rmsbfs ./thin_rmsbfs ./fat_graph_csr ./thin_graph_csr";
    let g2_w = "graph_msbfs.exe graph_stage.exe fat_rmsbfs.exe thin_rmsbfs.exe fat_graph_csr.exe thin_graph_csr.exe";
    p0.clear(); p0.append(root[..]); p0.append("/graph-msbfs-v2/macos.csv");
    p1.clear(); p1.append(root[..]); p1.append("/graph-msbfs-v2/linux.csv");
    p2.clear(); p2.append(root[..]); p2.append("/graph-msbfs-v2/windows.csv");
    let a9, la9, _ = eval_screen_csv(p0[..], g2_u, 0, 4, 6);
    let b9, lb9, _ = eval_screen_csv(p1[..], g2_u, 0, 4, 6);
    let c9, lc9, _ = eval_screen_csv(p2[..], g2_w, 0, 4, 6);
    emit_case("graph_v2_vs_orig", a9, la9, b9, lb9, c9, lc9, fails, retests);
    let a9m, la9m, _ = eval_screen_csv(p0[..], g2_u, 0, 2, 6);
    let b9m, lb9m, _ = eval_screen_csv(p1[..], g2_u, 0, 2, 6);
    let c9m, lc9m, _ = eval_screen_csv(p2[..], g2_w, 0, 2, 6);
    emit_case("graph_v2_vs_all", a9m, la9m, b9m, lb9m, c9m, lc9m, fails, retests);

    print("candidates_failed ", fails, "/14, candidates_retest ", retests, "/14");
    if fails > 0 { exit(1); }
    if retests > 0 { exit(3); }
}
