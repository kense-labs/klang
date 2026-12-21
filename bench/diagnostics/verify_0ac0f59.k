// Replay 0ac0f59, --extended, --07922e1, --linux-1cfbfc0, --linux-00b6430 or --portable.
// The roster is independent of the measured rows, so a missing build
// or an entire missing case fails too.
// The input is the experiment's unquoted ASCII CSV with LF line endings.
import std;
import os;
import math;
import linux_medium;
import sha256 from "../../src/k";

var log_sum = 0.0;
var wins = 0;
var cases = 0;
let B = 2000;
let MAX_BUILDS = 52;
// Two rotations of 29 candidates are the longest schedule for counts 1..52.
let MAX_ROUNDS = 58;
var resampled_logs: f64[B] = [0.0; B];
var seed:           u64    = 3419;
var extended = false;
var matched_linux = false;
var selected: u8[>..] = [];
var lower_above_one = 0;
var upper_below_one = 0;
var output_dir: u8[>..] = [];

// The expanded roster drives all three replays in the same order.
let PLATFORM_CASES = 16;
var platform = -1;
var fixed_candidate: u8[>..] = [];
var ratios: f64[PLATFORM_CASES][3] = [[0.0; PLATFORM_CASES]; 3];
var uncertain: bool[PLATFORM_CASES] = [false; PLATFORM_CASES];
var labels: u8[>..] = [];

fn select_focus(focus: const u8[:]) {
    if focus == "sexp-matched" { selected.append("sexp"); }
    else if focus == "words-step" { selected.append("words"); }
    else if focus == "push-write" || focus == "push-block" || focus == "push-matched" { selected.append("push"); }
    else if focus.len > 0 { selected.append(focus); }
}

fn platform_check(mac: const u8[:], linux: const u8[:], windows: const u8[:], staged: bool, list_count: i64, focus: const u8[:], local_graph: bool = false) {
    let paths = [mac, linux, windows];
    // A preselected workload uses the original expanded roster, without a focus override.
    let single = selected.len > 0;
    let case_count = if single || staged || focus.len > 0 || list_count > 5 { 1 } else { PLATFORM_CASES };
    let count = if local_graph { 52 } else if staged { 51 }
                else if focus == "lru" { 34 }
                else if focus == "words-step" { 12 }
                else if focus == "words" { 9 }
                else if focus == "tree" || focus == "bintrees" { 10 }
                else if focus == "push-write" { 12 }
                else if focus == "push" { 14 }
                else if focus == "push-block" { 15 }
                else if focus == "push-matched" { 19 }
                else if focus == "sexp-matched" { 11 }
                else if focus == "respond" || focus == "scene" || focus == "sexp" { 7 }
                else if focus == "calc" || focus == "records" { 6 }
                else { list_count };
    let rounds = ((30 + count - 1) / count) * count;
    let line_count = if case_count == 1 { rounds * count + 2 } else { 5882 };
    select_focus(focus);
    if staged { selected.append("graph"); }
    if list_count > 5 { selected.append("strlist"); }
    extended = true;
    matched_linux = true;
    var hashes: u8[>..] = [];
    var local_blocking = false;
    for p in 3 {
        platform = p;
        cases = 0;
        seed = 3419;
        var input: u8[>..] = [];
        if local_graph {
            let blocking = read_local_graph(paths[p], input);
            if p == 0 { local_blocking = blocking; }
            else if blocking != local_blocking { print("mixed wait modes"); exit(2); }
        } else if !read_file(paths[p], input) { exit(2); }
        var digest: u8[>..] = [];
        sh_sha256_hex(input[..], digest);
        if digest.len != 64 { exit(2); }
        for j in p {
            if hashes[j * 64..j * 64 + 64] == digest[..] {
                print("duplicate timing data");
                exit(2);
            }
        }
        hashes.append(digest[..]);
        let lines = split(input[..], '\n');
        // check() consumes exactly rounds * roster.len rows for the selected case.
        // The final cursor and case count reject extra rows and unknown names.
        require_row((single || lines.len == line_count) && lines[0] == "case,N,round,slot,variant,ms,sha256", 1);
        let end = linux_medium(lines, true, false, false, if staged { count } else { 14 }, true, focus == "push-write", list_count, focus);
        require_row(end + 1 == lines.len && lines[end].len == 0 && cases == case_count, end);
    }
    report_platforms(case_count);
}

fn report_platforms(case_count: i64) {
    let names = split(labels[..], ',');
    var failures = 0;
    var pending = 0;
    print("case,macOS,Linux,Windows,spread,slower,over_limit,retest");
    for i in case_count {
        let a = ratios[0][i];
        let b = ratios[1][i];
        let c = ratios[2][i];
        var lo = a;
        var hi = a;
        if b < lo { lo = b; }
        if c < lo { lo = c; }
        if b > hi { hi = b; }
        if c > hi { hi = c; }
        let span = hi / lo;
        let slower = lo < 1.0;
        let wide = span > 1.10;
        if slower || wide { failures++; }
        if uncertain[i] { pending++; }
        print(names[i], ",", a, ",", b, ",", c, ",", span - 1.0, ",", slower, ",", wide, ",", uncertain[i]);
    }
    print("failed ", failures, "/", case_count, ", retest ", pending, "/", case_count);
    if failures > 0 { exit(1); }
    if pending > 0 { exit(3); }
}

// Reuse the fixed Linux roster and digests, independently of any timing CSV.
fn check_output(dir: const u8[:], name: const u8[:], expected: const u8[:]) {
    var path: u8[>..] = [];
    path.append(dir);
    path.append("/k_");
    path.append(name[2..name.len - 2]);
    path.append(".out");
    var data: u8[>..] = [];
    if !read_file(path[..], data) {
        print("cannot read ", path[..]);
        exit(1);
    }
    var digest: u8[>..] = [];
    sh_sha256_hex(data[..], digest);
    if digest[..] != expected {
        print("output mismatch ", path[..]);
        exit(1);
    }
}

fn sample_index(n: i64) -> i64 {
    seed ^= seed << 13;
    seed ^= seed >> 7;
    seed ^= seed << 17;
    return (seed % n as u64) as i64;
}

// Keep legacy replay exit codes. The directory-based graph report reserves 1 for a performance failure.
var graph_directory = false;
fn require_row(ok: bool, line: i64) {
    if !ok {
        print("invalid measurement at line ", line);
        exit(if graph_directory { 2 } else { 1 });
    }
}

fn index_field(s: u8[:], expected: i64) -> bool {
    let n, ok = parse_int(s);
    return ok && n == expected;
}

// A single copied workload must fail even if the rest of the file differs.
var matrix_mode = false;
var matrix_hashes: u8[>..] = [];
fn matrix_case(lines: (const u8[:])[:], name: const u8[:]) {
    var data: u8[>..] = [];
    for row in lines { data.append(row); data.push(10); }
    var hash: u8[>..] = [];
    sh_sha256_hex(data[..], hash);
    if hash.len != 64 { exit(2); }
    for p in platform {
        let off = (p * PLATFORM_CASES + cases) * 64;
        if matrix_hashes[off..off + 64] == hash[..] {
            print("duplicate timing data ", name);
            exit(2);
        }
    }
    matrix_hashes.append(hash[..]);
}

fn matrix_read(dir: const u8[:], leaf: const u8[:], data: u8[>..]&) {
    var path: u8[>..] = [];
    path.append(dir); path.push('/'); path.append(leaf);
    if !read_file(path[..], data) { print("missing ", path[..]); exit(2); }
}

fn matrix_blocking(dir: const u8[:]) -> bool {
    var marker: u8[>..] = [];
    marker.append(dir); marker.append("/wait-mode.txt");
    if !file_exists(marker[..]) { return false; }
    var wait_mode: u8[>..] = [];
    matrix_read(dir, "wait-mode.txt", wait_mode);
    if wait_mode[..] != "blocking\n" { exit(2); }
    return true;
}

fn matrix_check(mac: const u8[:], linux: const u8[:], windows: const u8[:], single: bool = false) {
    let dirs = [mac, linux, windows];
    matrix_mode = true;
    extended = true;
    matched_linux = true;
    var blocking = false;
    if single { print("case,N,rounds,K,K_ms,Rust,Rust_ms,Rust_over_K,lower95,upper95"); }
    for p in (if single { 1 } else { 3 }) {
        var manifest: u8[>..] = [];
        matrix_read(dirs[p], "inputs.csv", manifest);
        var hash: u8[>..] = [];
        sh_sha256_hex(manifest[..], hash);
        if hash[..] != MATRIX_INPUTS { print("matrix source mismatch ", dirs[p]); exit(2); }
        let mode = matrix_blocking(dirs[p]);
        if p > 0 && mode != blocking { print("mixed wait modes"); exit(2); }
        blocking = mode;
        var data: u8[>..] = [];
        matrix_read(dirs[p], "matrix.csv", data);
        let lines = split(data[..], '\n');
        require_row(lines.len == MATRIX_ROWS + 2 && lines[0] == "case,N,round,slot,variant,ms,sha256", 1);
        platform = if single { -1 } else { p };
        cases = 0;
        let end = matrix_medium(lines);
        require_row(end + 1 == lines.len && lines[end].len == 0 && cases == PLATFORM_CASES, end);
    }
    if !single { report_platforms(PLATFORM_CASES); }
}
// Retain the original matrix sample and two complete independent reruns.
// Each batch keeps its own rotation and contributes equally to every draw.
let RETEST_BATCHES = 3;
var retesting = false;
var matrix_sources: u8[>..] = [];
var subset_sources: u8[>..] = [];

fn verify_subset_sources(names: (const u8[:])[:]) {
    let rows = split(matrix_sources[..], '\n');
    var expected: u8[>..] = [];
    for i in 3 { expected.append(rows[i]); expected.push(10); }
    for label in names {
        if label.starts_with("thin/") { continue; }
        let file = label[find(label, "/") + 1..];
        var found = false;
        for row in rows {
            if row.len > file.len && row[..file.len] == file && row[file.len] == ',' {
                expected.append(row); expected.push(10);
                found = true;
                break;
            }
        }
        if !found { exit(2); }
    }
    if expected[..] != subset_sources[..] { print("retest source mismatch"); exit(2); }
}

fn matrix_retest(workload: const u8[:], original: const u8[:], first: const u8[:], second: const u8[:]) {
    if workload.len == 0 { exit(2); }
    let roots = [original, first, second];
    let systems = ["macos", "linux", "windows"];
    let header = "case,N,round,slot,variant,ms,sha256";
    selected.append(workload);
    retesting = true;
    extended = true;
    matched_linux = true;
    var digests: u8[>..] = [];
    var blocking = false;
    for p in 3 {
        var combined: u8[>..] = [];
        combined.append(header); combined.push(10);
        var batch_len = 0;
        for batch in RETEST_BATCHES {
            var dir: u8[>..] = [];
            dir.append(roots[batch]); dir.push('/'); dir.append(systems[p]);
            var manifest: u8[>..] = [];
            matrix_read(dir[..], "inputs.csv", manifest);
            if batch == 0 {
                var hash: u8[>..] = [];
                sh_sha256_hex(manifest[..], hash);
                if hash[..] != MATRIX_INPUTS { exit(2); }
                if p == 0 { matrix_sources.append(manifest[..]); }
            } else if subset_sources.len == 0 {
                if manifest.len == 0 { exit(2); }
                subset_sources.append(manifest[..]);
            } else if subset_sources[..] != manifest[..] { exit(2); }
            let mode = matrix_blocking(dir[..]);
            if p == 0 && batch == 0 { blocking = mode; }
            if blocking != mode { print("mixed wait modes"); exit(2); }
            var raw: u8[>..] = [];
            matrix_read(dir[..], if batch == 0 { "matrix.csv" } else { "partial.csv" }, raw);
            let rows = split(raw[..], '\n');
            require_row(rows.len >= 3 && rows[0] == header && rows[rows.len - 1].len == 0, 1);
            if batch == 0 { require_row(rows.len == MATRIX_ROWS + 2, 1); }
            let start = combined.len;
            var n = 0;
            for i in 1..rows.len - 1 {
                let row = rows[i];
                if batch == 0 && (row.len <= workload.len || row[..workload.len] != workload ||
                                  row[workload.len] != ',') { continue; }
                combined.append(row); combined.push(10);
                n++;
            }
            if batch == 0 { batch_len = n; }
            require_row(n > 0 && n == batch_len, n);
            var hash: u8[>..] = [];
            sh_sha256_hex(combined[start..], hash);
            if hash.len != 64 { exit(2); }
            for i in p * RETEST_BATCHES + batch {
                if digests[i*64..i*64+64] == hash[..] { print("duplicate retest"); exit(2); }
            }
            digests.append(hash[..]);
        }
        platform = p;
        cases = 0;
        seed = 3419;
        let lines = split(combined[..], '\n');
        let end = matrix_medium(lines);
        require_row(end + 1 == lines.len && cases == 1, end);
    }
    report_platforms(1);
}
fn check(lines: (const u8[:])[:], start: i64, workload: u8[:], size: u8[:],
         roster: u8[:], expected: u8[:]) -> i64 {
    if selected.len > 0 && selected[..] != workload { return start; }
    let names = split(roster, ' ');
    if output_dir.len > 0 {
        var checked = start;
        for name in names {
            if name.starts_with("K/") {
                check_output(output_dir[..], name, expected);
                checked++;
            }
        }
        return checked;
    }
    let count = names.len;
    require_row(count > 0, start + 1);
    let batch_rounds = ((30 + count - 1) / count) * count;
    if retesting { verify_subset_sources(names[..]); }
    let rounds = if retesting { batch_rounds * RETEST_BATCHES } else { batch_rounds };
    require_row(count <= MAX_BUILDS && batch_rounds <= MAX_ROUNDS, start + 1);
    var times:     f64[MAX_ROUNDS * RETEST_BATCHES][MAX_BUILDS] = [[0.0; MAX_ROUNDS * RETEST_BATCHES]; MAX_BUILDS];
    var positions: i64[MAX_BUILDS][MAX_BUILDS] = [[0; MAX_BUILDS]; MAX_BUILDS];
    var first_order: i64[MAX_BUILDS] = [0; MAX_BUILDS];
    var pos = start;
    for round_no in rounds {
        var seen: bool[MAX_BUILDS] = [false; MAX_BUILDS];
        for slot in count {
            require_row(pos < lines.len, pos + 1);
            let row = split(lines[pos], ',');
            pos++;
            require_row(row.len == 7, pos);
            require_row(row[0] == workload && row[1] == size, pos);
            require_row(index_field(row[2], round_no % batch_rounds) && index_field(row[3], slot), pos);
            var id = 0;
            while id < count && row[4] != names[id] { id++; }
            require_row(id < count && !seen[id], pos);
            if workload == "graph" && count == 52 {
                if round_no == 0 { first_order[slot] = id; }
                else { require_row(first_order[(round_no + slot) % count] == id, pos); }
            }
            seen[id] = true;
            // Every complete rotation visits every position exactly once.
            require_row(positions[id][slot] == round_no / count, pos);
            positions[id][slot]++;
            let ms, valid = parse_flt(row[5]);
            require_row(valid && is_finite(ms) && ms > 0.0, pos);
            times[id][round_no] = ms;
            require_row(row[6] == expected, pos);
        }
    }
    if matrix_mode {
        seed = 3419;
        if platform >= 0 { matrix_case(lines[start..pos], workload); }
    }
    // All variants in a paired draw share the same round indices.
    // Select the fastest median in each language again on every draw.
    var samples: f64[B] = [0.0; B];
    var best_k_id = 0;
    var best_rust_id = 0;
    var best_k = 0.0;
    var best_rust = 0.0;
    let draws = if extended { B + 1 } else { 1 };
    for draw in draws {
        var indices: i64[MAX_ROUNDS * RETEST_BATCHES] = [0; MAX_ROUNDS * RETEST_BATCHES];
        for j in rounds { indices[j] = if draw == 0 { j } else { (j / batch_rounds) * batch_rounds + sample_index(batch_rounds) }; }
        var k_min = 0.0;
        var rust_min = 0.0;
        for id in count {
            var copy: f64[MAX_ROUNDS * RETEST_BATCHES] = [0.0; MAX_ROUNDS * RETEST_BATCHES];
            for j in rounds { copy[j] = times[id][indices[j]]; }
            sort(copy[..rounds]);
            let mid = rounds / 2;
            let t = if rounds % 2 == 1 { copy[mid] }
                    else { copy[mid - 1] * 0.5 + copy[mid] * 0.5 };
            if names[id].starts_with("K/") {
                // The complete roster was checked above. Optionally keep
                // the same K implementation in every bootstrap draw.
                if fixed_candidate.len > 0 && names[id] != fixed_candidate[..] { continue; }
                if k_min == 0.0 || t < k_min {
                    k_min = t;
                    if draw == 0 { best_k_id = id; }
                }
            } else {
                if rust_min == 0.0 || t < rust_min {
                    rust_min = t;
                    if draw == 0 { best_rust_id = id; }
                }
            }
        }
        let value = rust_min / k_min;
        require_row(is_finite(value) && value > 0.0, pos);
        if draw == 0 {
            best_k = k_min;
            best_rust = rust_min;
        } else {
            samples[draw - 1] = value;
            if workload != "nbody" { resampled_logs[draw - 1] += log(value); }
        }
    }
    if extended { sort(samples[..]); }
    let ratio = best_rust / best_k;
    require_row(is_finite(ratio) && ratio > 0.0, pos);
    if platform >= 0 {
        if retesting || graph_directory {
            let systems = ["macos", "linux", "windows"];
            print(systems[platform], ", rounds ", rounds, ", ", names[best_k_id], ", ", best_k,
                  ", ", names[best_rust_id], ", ", best_rust, ", ", ratio, ", ", samples[49], ", ", samples[1949]);
        }
        require_row(cases < PLATFORM_CASES, pos);
        ratios[platform][cases] = ratio;
        if samples[49] <= 1.0 && samples[1949] >= 1.0 { uncertain[cases] = true; }
        if platform == 0 { labels.append(workload); labels.push(','); }
        cases++;
        return pos;
    }
    if workload != "nbody" {
        log_sum += log(ratio);
        cases++;
        if ratio > 1.0 { wins++; }
    }
    if matched_linux {
        if samples[49] > 1.0 { lower_above_one++; }
        if samples[1949] < 1.0 { upper_below_one++; }
        print(workload, ",", size, ",", rounds, ",", names[best_k_id], ",", best_k,
              ",", names[best_rust_id], ",", best_rust, ",", ratio, ",", samples[49], ",", samples[1949]);
    } else if extended {
        print(workload, ",", size, ",", best_k, ",", best_rust, ",", ratio, ",", samples[49], ",", samples[1949]);
    } else {
        print(workload, ",", size, ",", best_k, ",", best_rust, ",", ratio);
    }
    return pos;
}

fn select_scene(mode: const u8[:]) {
    if mode == "--stride" { fixed_candidate.append("K/scene_stride.k"); }
    else if mode == "--fused" { fixed_candidate.append("K/scene_fused.k"); }
    else { exit(2); }
}

// Replay the most complete digest-bearing snapshots. Independent runs and
// compiler configurations make this a progress report, never a release gate.
fn history_case(root: const u8[:], folder: const u8[:], workload: const u8[:],
                focus: const u8[:] = "", suffix: const u8[:] = "") {
    let systems = ["macos", "linux", "windows"];
    let idx = cases;
    selected.clear();
    selected.append(workload);
    var hashes: u8[>..] = [];
    for p in 3 {
        var path: u8[>..] = [];
        path.append(root); path.push('/'); path.append(folder); path.push('/');
        path.append(systems[p]); path.append(suffix); path.append(".csv");
        var raw: u8[>..] = [];
        if !read_file(path[..], raw) { print("missing ", path[..]); exit(2); }
        var subset: u8[>..] = [];
        if folder == "platforms/688aff5" {
            let rows = split(raw[..], '\n');
            require_row(rows.len == 5882 && rows[5881].len == 0, 1);
            subset.append(rows[0]); subset.push('\n');
            for i in 1..5881 {
                let row = rows[i];
                if row.len > workload.len && row.starts_with(workload) && row[workload.len] == ',' {
                    subset.append(row); subset.push('\n');
                }
            }
        } else { subset.append(raw[..]); }
        var digest: u8[>..] = [];
        sh_sha256_hex(subset[..], digest);
        if digest.len != 64 { exit(2); }
        for j in p {
            if hashes[j * 64..j * 64 + 64] == digest[..] {
                print("duplicate timing data ", workload);
                exit(2);
            }
        }
        hashes.append(digest[..]);
        let lines = split(subset[..], '\n');
        require_row(lines.len > 1 && lines[0] == "case,N,round,slot,variant,ms,sha256", 1);
        platform = p;
        cases = idx;
        seed = 3419;
        let end = linux_medium(lines, true, false, false, if workload == "graph" { 51 } else { 14 },
                               true, false, if workload == "strlist" { 7 } else { 5 }, focus);
        require_row(end + 1 == lines.len && lines[end].len == 0 && cases == idx + 1, end);
    }
}

fn history(root: const u8[:]) {
    extended = true;
    matched_linux = true;
    history_case(root, "sum-toolchain/repeat", "sum");
    history_case(root, "push-matched", "push", "push-matched", "-repeat");
    history_case(root, "strlist-offsets", "strlist");
    history_case(root, "records-layout", "records", "records");
    history_case(root, "tree-leaf", "tree", "tree");
    history_case(root, "platforms/688aff5", "interp");
    history_case(root, "graph-51", "graph");
    history_case(root, "words-step", "words", "words-step");
    history_case(root, "platforms/688aff5", "particles");
    history_case(root, "sexp-matched", "sexp", "sexp-matched");
    history_case(root, "lru-window", "lru", "lru");
    history_case(root, "scene", "scene", "scene");
    history_case(root, "calc-table/repeat", "calc", "calc");
    history_case(root, "bintrees", "bintrees", "bintrees");
    history_case(root, "respond-reuse", "respond", "respond");
    history_case(root, "gcc-alias", "blur");
    require_row(cases == PLATFORM_CASES, cases);
    report_platforms(PLATFORM_CASES);
}
fn main() {
    let argv = args();
    if argv.len == 6 && argv[1] == "--matrix-retest" {
        matrix_retest(argv[2], argv[3], argv[4], argv[5]); return;
    }
    if argv.len == 3 && argv[1] == "--matrix-report" {
        matrix_check(argv[2], "", "", true); return;
    }
    if argv.len == 5 && argv[1] == "--matrix-platforms" {
        matrix_check(argv[2], argv[3], argv[4]); return;
    }
    if argv.len == 3 && argv[1] == "--history" { history(argv[2][..]); return; }
    if argv.len == 5 && (argv[1] == "--graph-local-platforms" || argv[1] == "--graph-local-best" || argv[1] == "--graph-local-baseline") {
        if argv[1] == "--graph-local-platforms" { fixed_candidate.append("K/row64.k"); }
        if argv[1] == "--graph-local-baseline" { fixed_candidate.append("K/graph_slice.k"); }
        platform_check(argv[2][..], argv[3][..], argv[4][..], true, 5, "", true);
        return;
    }
    if argv.len == 6 && argv[1] == "--case-platforms" {
        if argv[2].len == 0 { exit(2); }
        selected.append(argv[2][..]);
        platform_check(argv[3][..], argv[4][..], argv[5][..], false, 5, "");
        return;
    }
    if argv.len == 6 && argv[1] == "--scene-platforms" { select_scene(argv[5]); }
    if argv.len == 6 && argv[5] == "--fixed" {
        if argv[1] == "--push-block-platforms" { fixed_candidate.append("K/push_block.k"); }
        if argv[1] == "--push-matched-platforms" { fixed_candidate.append("K/push_block.k"); }
        if argv[1] == "--tree-platforms" { fixed_candidate.append("K/tree_leaf.k"); }
        if argv[1] == "--bintrees-platforms" { fixed_candidate.append("K/bintrees_bottom.k"); }
        if argv[1] == "--words-platforms" { fixed_candidate.append("K/words_pair.k"); }
        if argv[1] == "--words-step-platforms" { fixed_candidate.append("K/words_step.k"); }
        if argv[1] == "--lru-platforms" { fixed_candidate.append("K/lru_window.k"); }
        if argv[1] == "--offset-platforms" { fixed_candidate.append("K/strlist_offsets.k"); }
        if argv[1] == "--records-platforms" { fixed_candidate.append("K/records_compact.k"); }
        if argv[1] == "--respond-platforms" { fixed_candidate.append("K/respond_reuse.k"); }
        if argv[1] == "--sexp-platforms" || argv[1] == "--sexp-matched-platforms" { fixed_candidate.append("K/sexp_roots.k"); }
        if argv[1] == "--calc-platforms" { fixed_candidate.append("K/calc_table.k"); }
    }
    if fixed_candidate.len > 0 || (argv.len == 5 && (argv[1] == "--platforms" || argv[1] == "--graph-platforms" ||
                         argv[1] == "--strlist-platforms" || argv[1] == "--offset-platforms" ||
                         argv[1] == "--calc-platforms" || argv[1] == "--scene-platforms" || argv[1] == "--sexp-platforms" || argv[1] == "--sexp-matched-platforms" ||
                         argv[1] == "--respond-platforms" || argv[1] == "--records-platforms" ||
                         argv[1] == "--words-step-platforms" || argv[1] == "--words-platforms" || argv[1] == "--push-platforms" || argv[1] == "--push-split-platforms" || argv[1] == "--push-block-platforms" || argv[1] == "--push-matched-platforms" || argv[1] == "--bintrees-platforms" || argv[1] == "--tree-platforms" || argv[1] == "--lru-platforms")) {
        platform_check(argv[2][..], argv[3][..], argv[4][..], argv[1] == "--graph-platforms",
                       if argv[1] == "--strlist-platforms" { 6 } else if argv[1] == "--offset-platforms" { 7 } else { 5 },
                       if argv[1] == "--scene-platforms" { "scene" } else if argv[1] == "--sexp-platforms" { "sexp" }
                       else if argv[1] == "--sexp-matched-platforms" { "sexp-matched" }
                       else if argv[1] == "--respond-platforms" { "respond" }
                       else if argv[1] == "--records-platforms" { "records" }
                       else if argv[1] == "--lru-platforms" { "lru" }
                       else if argv[1] == "--push-platforms" { "push-write" }
                       else if argv[1] == "--push-split-platforms" { "push" }
                       else if argv[1] == "--push-block-platforms" { "push-block" }
                       else if argv[1] == "--push-matched-platforms" { "push-matched" }
                       else if argv[1] == "--tree-platforms" { "tree" }
                       else if argv[1] == "--bintrees-platforms" { "bintrees" }
                       else if argv[1] == "--words-platforms" { "words" }
                       else if argv[1] == "--words-step-platforms" { "words-step" }
                       else if argv[1] == "--calc-platforms" { "calc" } else { "" });
        return;
    }
    if argv.len == 3 && argv[1] == "--linux-outputs" {
        if argv[2].len == 0 { exit(2); }
        output_dir.append(argv[2]);
        var empty: (const u8[:])[>..] = [];
        let checked = linux_medium(empty[..], false, false, true, 0, false);
        if checked != 26 { exit(1); }
        print("verified ", checked, " outputs");
        return;
    }
    let packed = argv.len == 3 && argv[2] == "--07922e1";
    if argv.len == 5 && argv[3] == "--only" && argv[4].len > 0 {
        selected.append(argv[4][..]);
    }
    let list_count = if argv.len == 3 && argv[2] == "--strlist-borrow" { 6 }
                     else if argv.len == 3 && argv[2] == "--strlist-offsets" { 7 } else { 5 };
    if list_count > 5 { selected.append("strlist"); }
    let fixed_scene = argv.len == 4 && argv[2] == "--scene-update";
    if fixed_scene { select_scene(argv[3]); }
    let window = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--lru-window";
    if window && argv.len == 4 { fixed_candidate.append("K/lru_window.k"); }
    let records = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--records-layout";
    if records && argv.len == 4 { fixed_candidate.append("K/records_compact.k"); }
    let reuse = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--respond-reuse";
    if reuse && argv.len == 4 { fixed_candidate.append("K/respond_reuse.k"); }
    let fixed_sexp = argv.len == 4 && argv[2] == "--sexp-roots" && argv[3] == "--fixed";
    let matched_sexp = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--sexp-matched";
    if fixed_sexp || (matched_sexp && argv.len == 4) { fixed_candidate.append("K/sexp_roots.k"); }
    let bottom = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--bintrees-bottom";
    let word_pair = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--words-pair";
    let word_step = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--words-step";
    if bottom && argv.len == 4 { fixed_candidate.append("K/bintrees_bottom.k"); }
    if word_pair && argv.len == 4 { fixed_candidate.append("K/words_pair.k"); }
    if word_step && argv.len == 4 { fixed_candidate.append("K/words_step.k"); }
    let tree_leaf = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--tree-leaf";
    if tree_leaf && argv.len == 4 { fixed_candidate.append("K/tree_leaf.k"); }
    let push_block = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--push-block";
    let push_matched = (argv.len == 3 || (argv.len == 4 && argv[3] == "--fixed")) && argv[2] == "--push-matched";
    if (push_block || push_matched) && argv.len == 4 { fixed_candidate.append("K/push_block.k"); }
    let fixed_calc = argv.len == 4 && argv[2] == "--calc-table" && argv[3] == "--fixed";
    if fixed_calc { fixed_candidate.append("K/calc_table.k"); }
    let focus = if fixed_calc || (argv.len == 3 && argv[2] == "--calc-table") { "calc" }
                else if argv.len == 3 && argv[2] == "--push-split" { "push" }
                else if push_block { "push-block" }
                else if push_matched { "push-matched" }
                else if tree_leaf { "tree" }
                else if bottom { "bintrees" }
                else if word_pair { "words" }
                else if word_step { "words-step" }
                else if window { "lru" }
                else if records { "records" }
                else if reuse { "respond" }
                else if matched_sexp { "sexp-matched" }
                else if fixed_sexp || (argv.len == 3 && argv[2] == "--sexp-roots") { "sexp" }
                else if fixed_scene || (argv.len == 3 && argv[2] == "--scene-update") { "scene" } else { "" };
    select_focus(focus);
    let grouped_write = argv.len == 3 && argv[2] == "--push-write";
    if grouped_write { selected.append("push"); }
    let local_graph = argv.len == 3 && argv[2] == "--graph-local";
    let staged = local_graph || (argv.len == 3 && argv[2] == "--graph-stage");
    if staged { selected.append("graph"); }
    let profile = argv.len == 3 || selected.len > 0;
    let legacy = profile && argv[2] == "--portable-frontier";
    let rows = profile && argv[2] == "--portable-rows";
    let first = profile && argv[2] == "--portable-first";
    let graph_count = if local_graph { 52 } else if staged { 51 } else if legacy { 11 } else if rows { 12 } else if first { 13 } else { 14 };
    let portable = legacy || rows || first || (profile && argv[2] == "--portable");
    let expanded = staged || (profile && argv[2] == "--linux-ffd7a64");
    matched_linux = focus.len > 0 || list_count > 5 || grouped_write || expanded || portable || (profile && argv[2] == "--linux-00b6430");
    let linux_run = matched_linux || (argv.len == 3 && argv[2] == "--linux-1cfbfc0");
    extended = linux_run || packed || (argv.len == 3 && argv[2] == "--extended");
    if argv.len != 2 && !extended { exit(2); }
    var input: u8[>..] = [];
    if local_graph { read_local_graph(argv[1], input); } else if !read_file(argv[1], input) { exit(2); }
    let lines = split(input[..], '\n');
    require_row(lines[0] == "case,N,round,slot,variant,ms,sha256", 1);
    let pos = if linux_run { linux_medium(lines, matched_linux, portable, false, graph_count, expanded, grouped_write, list_count, focus) } else { mac_runs(lines, packed) };
    require_row(pos + 1 == lines.len && lines[pos].len == 0, pos + 1);
    if selected.len > 0 {
        require_row(cases == 1, pos);
        print("verified single case ", selected[..], ", rows ", pos - 1);
        return;
    }
    require_row(cases == 16, pos);
    if matched_linux {
        print("intervals above 1: ", lower_above_one, ", below 1: ", upper_below_one);
    }
    if extended {
        sort(resampled_logs[..]);
        print("95% ", exp(resampled_logs[49] / 16.0), " ", exp(resampled_logs[1949] / 16.0));
    }
    print("verified rows ", pos - 1, ", K wins ", wins, "/16, Rust/K ", exp(log_sum / 16.0));
}

fn mac_runs(lines: (const u8[:])[:], packed: bool) -> i64 {
    var pos = 1;
    pos = check(lines, pos, "sum", "1000000",
        "K/sum.k fat/sum.rs thin/sum.rs",
        "c2c376232d4fec2dbccd9d43b90fc92947edf9248e59e8026043bdf75b5ee3ad");
    pos = check(lines, pos, "push", "1000000",
        if packed { "K/push.k K/push_packed.k K/push_grouped.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs fat/ppush.rs thin/ppush.rs fat/plocal.rs thin/plocal.rs" }
        else if extended { "K/push.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs" }
        else { "K/push.k fat/push.rs thin/push.rs" },
        "9bf79534e8ac9debd5868a3e9673ba35fb82be01640d66edf080f8f2f73a03d8");
    pos = check(lines, pos, "strlist", "200000",
        "K/strlist.k fat/strlist_owned.rs thin/strlist_owned.rs fat/strlist_borrowed.rs thin/strlist_borrowed.rs",
        "8d0fc12b7e3ee1891ea37344a59f242d5db82fdb203ded3c81398c3f804400e0");
    pos = check(lines, pos, "records", "500000",
        "K/records_var.k fat/records.rs thin/records.rs",
        "3f7769f0a85a58f5c45547628999d8858ede13f469812d37ab5828a102b539d8");
    pos = check(lines, pos, "tree", "16",
        "K/tree.k fat/tree_box.rs thin/tree_box.rs fat/tree_arena.rs thin/tree_arena.rs",
        "fa3b33736e8cf6d0aeab12238da00066467564db07d721ea630236c6fb5514df");
    pos = check(lines, pos, "interp", "16",
        "K/interp.k fat/interp_box.rs thin/interp_box.rs fat/interp_arena.rs thin/interp_arena.rs",
        "a821a95680e2d4c222717c5a4bd2753e5d359d3d8e6995bd942184d55a4420f7");
    pos = check(lines, pos, "graph", "100000",
        "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs",
        "9746bc884018c3118f4ff5d6df5fd6fc5a023051ac08b3111589a863d70cab39");
    pos = check(lines, pos, "words", "500000",
        "K/words.k K/words_dictionary.k fat/words_hashmap.rs thin/words_hashmap.rs fat/words_open.rs thin/words_open.rs",
        "ef38243a9f7eb462f3146c74332a55022e3e6266f1bb84b85f340c4c45885208");
    pos = check(lines, pos, "particles", "100000",
        "K/particles.k K/particles_scalar.k fat/particles.rs thin/particles.rs fat/particles_scalar.rs thin/particles_scalar.rs",
        "b1e787d3e975d5f092a3a313468e5afe71cef5c25cfe4b94c459458a99dd0de6");
    pos = check(lines, pos, "sexp", "20000",
        "K/sexp.k K/sexp_links.k fat/sexp_box.rs thin/sexp_box.rs fat/sexp_arena.rs thin/sexp_arena.rs",
        "e96daf3ba30f90ffec8f3a4330cb0f4767a61f21bfa46a1581adc3bb2c0d6278");
    pos = check(lines, pos, "lru", "2000000",
        if extended { "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs fat/dense.rs thin/dense.rs" }
        else { "K/lru.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs" },
        "a79e9fb8eeaf5e70b61aeed35a37eeadf12dba639a4949352b05b3c188dee515");
    pos = check(lines, pos, "scene", "12",
        "K/scene.k fat/scene_box.rs thin/scene_box.rs fat/scene_arena.rs thin/scene_arena.rs",
        "eb8e7f97943c14ece4d1529b499c7dd79272587c2da3d9e81006897aa06a3044");
    pos = check(lines, pos, "calc", "100000",
        "K/calc.k fat/calc_box.rs thin/calc_box.rs fat/calc_arena.rs thin/calc_arena.rs",
        "255ad81cf1a453e1acba127ebf7fc6cc842f675bb81fb4f94e4ec6a2684e799a");
    pos = check(lines, pos, "bintrees", "15",
        "K/bintrees.k fat/bintrees_box.rs thin/bintrees_box.rs fat/bintrees_arena.rs thin/bintrees_arena.rs",
        "afe24a41f2cac20693b1a04e12b3916f3bf98eeae1f887f2e2b3e2eb37e1ab0f");
    pos = check(lines, pos, "respond", "100000",
        "K/respond.k K/respond_stream.k fat/respond_dto.rs thin/respond_dto.rs fat/respond_stream.rs thin/respond_stream.rs",
        "31cf964fda3ec45e70a0614d130236fd98abbda993f5b77d02d560046979cc7d");
    pos = check(lines, pos, "blur", "1024",
        if extended { "K/blur.k K/blur_rows.k K/blur_four.k fat/blur_index.rs thin/blur_index.rs fat/blur_windows.rs thin/blur_windows.rs fat/blur_four.rs thin/blur_four.rs" }
        else { "K/blur.k K/blur_rows.k fat/blur_index.rs thin/blur_index.rs fat/blur_windows.rs thin/blur_windows.rs" },
        "d76e514f8f1ce0a558e0f896f74210ac08a937f7ce0df4d157156d2beb0c3268");
    let orbits = if packed { "K/k1 K/k2 thin/1.rs fat/1.rs thin/2.rs fat/2.rs thin/3.rs fat/3.rs K/wave thin/wave.rs fat/wave.rs K/axis thin/axis.rs fat/axis.rs" }
        else { "K/k1 K/k2 thin/1.rs fat/1.rs thin/2.rs fat/2.rs thin/3.rs fat/3.rs" };
    pos = check(lines, pos, "nbody", "500000",
        orbits,
        "7fee18aa4de449f07aa173bae7a37df103ff0317ed8055566e6f3c9358c09b2c");
    pos = check(lines, pos, "nbody", "5000000",
        orbits,
        "a209785651d3f855b56ffcac6bce1eda49dff67124f34418aedd4ddb91c384c8");
    return pos;
}

fn read_local_graph(dir: const u8[:], data: u8[>..]&) -> bool {
    graph_directory = true;
    var inputs: u8[>..] = [];
    matrix_read(dir, "inputs.csv", inputs);
    var digest: u8[>..] = [];
    sh_sha256_hex(inputs[..], digest);
    if digest[..] != "125f992742c9e110475b23685ecdd21b880ef39f515adb81f8000442146fbf2f" {
        print("graph input mismatch");
        exit(2);
    }
    matrix_read(dir, "partial.csv", data);
    return matrix_blocking(dir);
}
