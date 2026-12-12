// Replay 0ac0f59, --extended, --07922e1, --linux-1cfbfc0 or --linux-00b6430.
// The roster is independent of the
// measured rows, so a missing build or an entire missing case fails too.
// The input is the experiment's unquoted ASCII CSV with LF line endings.
import std;
import os;
import math;
import sha256 from "../../src/k";

var log_sum = 0.0;
var wins = 0;
var cases = 0;
let B = 2000;
let MAX_BUILDS = 28;
let MAX_ROUNDS = 56;
var resampled_logs: f64[B] = [0.0; B];
var seed: u64 = 3419;
var extended = false;
var matched_linux = false;
var lower_above_one = 0;
var upper_below_one = 0;
var output_dir: u8[>..] = [];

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

fn check(lines: (const u8[:])[:], start: i64, workload: u8[:], size: u8[:],
         roster: u8[:], expected: u8[:]) -> i64 {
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
    let rounds = ((30 + count - 1) / count) * count;
    require_row(count <= MAX_BUILDS && rounds <= MAX_ROUNDS, start + 1);
    var times: f64[MAX_ROUNDS][MAX_BUILDS] = [[0.0; MAX_ROUNDS]; MAX_BUILDS];
    var positions: i64[MAX_BUILDS][MAX_BUILDS] = [[0; MAX_BUILDS]; MAX_BUILDS];
    var pos = start;
    for round_no in rounds {
        var seen: bool[MAX_BUILDS] = [false; MAX_BUILDS];
        for slot in count {
            require_row(pos < lines.len, pos + 1);
            let row = split(lines[pos], ',');
            pos++;
            require_row(row.len == 7, pos);
            require_row(row[0] == workload && row[1] == size, pos);
            require_row(index_field(row[2], round_no) && index_field(row[3], slot), pos);
            var id = 0;
            while id < count && row[4] != names[id] { id++; }
            require_row(id < count && !seen[id], pos);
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
    // All variants in a paired draw share the same round indices.
    // Select the fastest median in each language again on every draw.
    var samples: f64[B] = [0.0; B];
    var best_k_id = 0;
    var best_rust_id = 0;
    var best_k = 0.0;
    var best_rust = 0.0;
    let draws = if extended { B + 1 } else { 1 };
    for draw in draws {
        var indices: i64[MAX_ROUNDS] = [0; MAX_ROUNDS];
        for j in rounds { indices[j] = if draw == 0 { j } else { sample_index(rounds) }; }
        var k_min = 0.0;
        var rust_min = 0.0;
        for id in count {
            var copy: f64[MAX_ROUNDS] = [0.0; MAX_ROUNDS];
            for j in rounds { copy[j] = times[id][indices[j]]; }
            sort(copy[..rounds]);
            let mid = rounds / 2;
            let t = if rounds % 2 == 1 { copy[mid] }
                    else { copy[mid - 1] * 0.5 + copy[mid] * 0.5 };
            if names[id].starts_with("K/") {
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

fn linux_medium(lines: (const u8[:])[:]) -> i64 {
    var pos = if output_dir.len > 0 { 0 } else { 1 };
    pos = check(lines, pos, "sum", "16000000",
        "K/sum.k fat/sum.rs thin/sum.rs",
        "2885487f0bab49ed64d165bce5f7368a7f3b18c376d258751dfd4ecee4e0f4a9");
    pos = check(lines, pos, "push", "16000000",
        "K/push.k K/push_packed.k K/push_grouped.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs fat/ppush.rs thin/ppush.rs fat/plocal.rs thin/plocal.rs",
        "840820d12c69572aadd14362cadbb7ff850afc2d872d5dda9d0615dd27c4681b");
    pos = check(lines, pos, "strlist", "2000000",
        "K/strlist.k fat/strlist_owned.rs thin/strlist_owned.rs fat/strlist_borrowed.rs thin/strlist_borrowed.rs",
        "10d0bb7abd9e09b46f72038e958bbce8c6ea09dea62f9becd0c50ef1d9f4615d");
    pos = check(lines, pos, "records", "4000000",
        "K/records_var.k fat/records.rs thin/records.rs",
        "5177f6ca1737db00359080f3373bffe1838f0c3cfc54b96254a7a85c0932d184");
    pos = check(lines, pos, "tree", "20",
        "K/tree.k fat/tree_box.rs thin/tree_box.rs fat/tree_arena.rs thin/tree_arena.rs",
        "0b5bc7d81fb07a1f2cbadebcca90d854179d15b38a2fbb0c2a1aaa6f02f543a2");
    pos = check(lines, pos, "interp", "20",
        "K/interp.k fat/interp_box.rs thin/interp_box.rs fat/interp_arena.rs thin/interp_arena.rs",
        "3245b940c23378367c6270fdc3dbc487d628f92683a34168dd072ae704bb20c3");
    pos = check(lines, pos, "graph", "500000",
        if matched_linux {
            "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs K/graph_layers.k K/graph_replay.k fat/rlevel.rs thin/rlevel.rs fat/rrev.rs thin/rrev.rs fat/rfused.rs thin/rfused.rs fat/rreplay.rs thin/rreplay.rs"
        } else {
            "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs"
        },
        "06b3555337d0a1ac1923cc01e3a523a19a4df374565435fb001f9f44dc225f9c");
    pos = check(lines, pos, "words", "4000000",
        "K/words.k K/words_dictionary.k fat/words_hashmap.rs thin/words_hashmap.rs fat/words_open.rs thin/words_open.rs",
        "86f100a1d9f53b4695d42bb07981c266c569881f92ef7815c5c2ccfde7bb1144");
    pos = check(lines, pos, "particles", "1000000",
        "K/particles.k K/particles_scalar.k fat/particles.rs thin/particles.rs fat/particles_scalar.rs thin/particles_scalar.rs",
        "89f150fba813ddf47c6258a5f8a432e21d02285109f67ca01327422d317ee022");
    pos = check(lines, pos, "sexp", "100000",
        "K/sexp.k K/sexp_links.k fat/sexp_box.rs thin/sexp_box.rs fat/sexp_arena.rs thin/sexp_arena.rs",
        "4eb9865d1ea5026bbc7c38a675f496929d193cfd1210115af945950799a3da85");
    pos = check(lines, pos, "lru", "8000000",
        if matched_linux {
            "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs fat/dense.rs thin/dense.rs K/lru_columns.k K/lru_batch.k K/lru_bidirectional.k K/lru_heap.k fat/rflat.rs thin/rflat.rs fat/rbatch.rs thin/rbatch.rs fat/rwalk.rs thin/rwalk.rs fat/rbi.rs thin/rbi.rs fat/rheap.rs thin/rheap.rs fat/rlinks.rs thin/rlinks.rs fat/rnext.rs thin/rnext.rs fat/rprev.rs thin/rprev.rs"
        } else {
            "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs fat/dense.rs thin/dense.rs"
        },
        "c4d31e25c1ddf44c2da4c7c774e094e33ff2878de9dbb6c6e5c5415089dcfd91");
    pos = check(lines, pos, "scene", "14",
        "K/scene.k fat/scene_box.rs thin/scene_box.rs fat/scene_arena.rs thin/scene_arena.rs",
        "2725ce984d7d1b60afac4cc2524f51bc9ff13f06e943d63d34479a22f7994e8f");
    pos = check(lines, pos, "calc", "400000",
        "K/calc.k fat/calc_box.rs thin/calc_box.rs fat/calc_arena.rs thin/calc_arena.rs",
        "bfe792f085be1473fb18429eada295cec8facba92ea57ac866af6b1f81362969");
    pos = check(lines, pos, "bintrees", "17",
        "K/bintrees.k fat/bintrees_box.rs thin/bintrees_box.rs fat/bintrees_arena.rs thin/bintrees_arena.rs",
        "f71d35e1d6cfeff9e67d1bb0a56407ec53c80059a74b1efff440ca935dafc13e");
    pos = check(lines, pos, "respond", "400000",
        "K/respond.k K/respond_stream.k fat/respond_dto.rs thin/respond_dto.rs fat/respond_stream.rs thin/respond_stream.rs",
        "dd00439dccd2e13fa6f3961bc3a1e89249c5911e3eaf42ae98decfe209199a9f");
    pos = check(lines, pos, "blur", "2048",
        "K/blur.k K/blur_rows.k K/blur_four.k fat/blur_index.rs thin/blur_index.rs fat/blur_windows.rs thin/blur_windows.rs fat/blur_four.rs thin/blur_four.rs",
        "ffb41c5f54a3e5f67a740d2adb548b87f3dc6b635d86bd3fd6d705e89a517676");
    return pos;
}

fn main() {
    let argv = args();
    if argv.len == 3 && argv[1] == "--linux-outputs" {
        if argv[2].len == 0 { exit(2); }
        output_dir.append(argv[2]);
        var empty: (const u8[:])[>..] = [];
        let checked = linux_medium(empty[..]);
        if checked != 26 { exit(1); }
        print("verified ", checked, " outputs");
        return;
    }
    let packed = argv.len == 3 && argv[2] == "--07922e1";
    matched_linux = argv.len == 3 && argv[2] == "--linux-00b6430";
    let linux_run = matched_linux || (argv.len == 3 && argv[2] == "--linux-1cfbfc0");
    extended = linux_run || packed || (argv.len == 3 && argv[2] == "--extended");
    if argv.len != 2 && !extended { exit(2); }
    var input: u8[>..] = [];
    if !read_file(argv[1], input) { exit(2); }
    let lines = split(input[..], '\n');
    require_row(lines[0] == "case,N,round,slot,variant,ms,sha256", 1);
    let pos = if linux_run { linux_medium(lines) } else { mac_runs(lines, packed) };
    require_row(pos + 1 == lines.len && lines[pos].len == 0, pos + 1);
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
