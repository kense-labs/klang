// Linux and Windows native medium suite. Run from the repository root, with a new
// absolute output directory. The verifier shares only the fixed roster.
import std;
import os;
import linux_medium;
import sha256 from "../../src/k";

var work:     u8[>..] = [];
var compiler: u8[>..] = [];
var extras:   u8[>..] = [];
var only:     u8[>..] = [];
var matrix = false;
var phase = 0;
var blocking = false;
var windows = false;
var rng_state: u64     = 69102;
var csv:       u8[>..] = [];
var inputs:    u8[>..] = [];
var reference: u8[>..] = [];

fn fail(what: const u8[:], detail: const u8[:]) {
    write_stderr(what);
    write_stderr(" ");
    write_stderr(detail);
    write_stderr("\n");
    exit(1);
}

fn path(dir: const u8[:], name: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(dir);
    out.push('/');
    out.append(name);
    return out;
}

fn arg(cmd: u8[>..]&, s: const u8[:]) {
    cmd.append(s);
    cmd.push(0);
}

fn number(out: u8[>..]&, n: i64) { format_int(out, n, 10, 0, ' '); }

fn save(name: const u8[:], data: const u8[:]) {
    let dst = path(work[..], name);
    if !write_file_atomic(dst[..], data) { fail("cannot write", dst[..]); }
}

// Keep the historical comparison tied to the exact sized source inputs.
// The portable profile can also measure locally edited benchmark sources.
fn save_source(name: const u8[:], data: const u8[:]) {
    var hash: u8[>..] = [];
    sh_sha256_hex(data, hash);
    if extras.len > 0 && !matrix {
        var matched = false;
        for row in split(reference[..], '\n') {
            let fields = split(row, ',');
            if fields.len != 5 || fields[2] != name { continue; }
            if matched || fields[4] != hash[..] { fail("source mismatch", name); }
            matched = true;
        }
        if !matched { fail("unknown source", name); }
    }
    inputs.append(name);
    inputs.push(',');
    inputs.append(hash[..]);
    inputs.push('\n');
    save(name, data);
}

fn copy_module(src: const u8[:], name: const u8[:]) {
    var data: u8[>..] = [];
    if !read_file(src, data) { fail("cannot read", src); }
    save_source(name, data[..]);
}

fn prepare(file: const u8[:], size: const u8[:], is_k: bool) {
    let arena = file == "sexp_arena_roots.rs";
    let boxed = file == "sexp_box_roots.rs";
    let original = if arena { "sexp_arena.rs" } else if boxed { "sexp_box.rs" } else { file };
    var src = path(if is_k && file == "row64.k" { "verification/graph-slice/locals" } else if is_k { "bench/klang" } else { "bench/rust" }, original);
    if !is_k && !file_exists(src[..]) && extras.len > 0 {
        src = path(extras[..], file);
    }
    var data: u8[>..] = [];
    if !read_file(src[..], data) { fail("missing source", src[..]); }
    let marker = "// BENCH_N";
    let at = find(data[..], marker);
    if at < 0 || find(data[at + marker.len..], marker) >= 0 { fail("expected one BENCH_N", file); }
    var semi = at;
    while semi > 0 && (data[semi - 1] == ' ' || data[semi - 1] == '\t') { semi--; }
    if semi == 0 || data[semi - 1] != ';' { fail("invalid size", file); }
    semi--;
    var first = semi;
    while first > 0 && data[first - 1] >= '0' && data[first - 1] <= '9' { first--; }
    var eq = first;
    while eq > 0 && (data[eq - 1] == ' ' || data[eq - 1] == '\t') { eq--; }
    if first == semi || eq == 0 || data[eq - 1] != '=' { fail("invalid size", file); }
    var out: u8[>..] = [];
    out.append(data[..first]);
    out.append(size);
    out.append(data[semi..]);
    if arena || boxed {
        // Swap only the two loop headers in a pinned copy of the control.
        var digest: u8[>..] = [];
        sh_sha256_hex(out[..], digest);
        let expected = if arena { "eef4f066cb8440784d4d5695fe57281aed4f894bd23305f47d57315647403a60" }
                       else { "062945be94c745ffbcc1f65732fc7e482b5c9f71cb4166e1920c32d8adac6cb4" };
        if digest[..] != expected { fail("unexpected control", original); }
        let header = "for p in 0..PASSES {";
        let a = find(out[..], header);
        let b = a + header.len;
        let c = b + find(out[b..], "for ");
        let d = c + find(out[c..], "{") + 1;
        var swapped: u8[>..] = [];
        swapped.append(out[..a]);
        swapped.append(out[c..d]);
        swapped.append(out[b..c]);
        swapped.append(out[a..b]);
        swapped.append(out[d..]);
        save_source(file, swapped[..]);
        return;
    }
    save_source(file, out[..]);
}

fn binary(label: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(work[..]);
    out.push('/');
    for c in label { out.push(if c == '/' { '_' } else { c }); }
    out.append(if windows { ".exe" } else { ".bin" });
    return out;
}

fn execute(cmd: u8[>..]&, capture: const u8[:], label: const u8[:]) -> i64 {
    cmd.push(0);
    // Only phase 3 runs after every candidate has passed the output gate.
    // A zero deadline uses blocking waitpid on Linux.
    let timeout_ms = if blocking && phase == 3 { 0 } else { 180000 };
    let begin = clock_ns();
    let id = spawn(cmd[..], capture, "", timeout_ms);
    if id < 0 { fail("cannot launch", label); }
    let status = wait(id as u64);
    let elapsed = clock_ns() - begin;
    child_close(id as u64);
    if status != 0 || elapsed <= 0 { fail("child failed", label); }
    return elapsed;
}

fn build_one(label: const u8[:]) {
    let slash = find(label, "/");
    let file = label[slash + 1..];
    let src = path(work[..], file);
    let exe = binary(label);
    var cmd: u8[>..] = [];
    if label.starts_with("K/") {
        arg(cmd, compiler[..]);
        for flag in ["build", "--offline", "--standalone", "--stdlib", "stdlib", "-O3",
                     "--cpu=native", "--lto", "-D", "K_STACK_RESERVE=2147483648ull"] {
            arg(cmd, flag);
        }
    } else {
        for flag in ["rustc", "-Awarnings", "-Copt-level=3", "-Ctarget-cpu=native",
                     "-Ccodegen-units=1", "-Cpanic=abort"] {
            arg(cmd, flag);
        }
        arg(cmd, if label.starts_with("fat/") { "-Clto=fat" } else { "-Clto=thin" });
    }
    arg(cmd, "-o");
    arg(cmd, exe[..]);
    arg(cmd, src[..]);
    let log = path(work[..], "build.log");
    execute(cmd, log[..], label);
}

fn measure(label: const u8[:], expected: const u8[:]) -> i64 {
    let exe = binary(label);
    let capture = path(work[..], "stdout");
    var cmd: u8[>..] = [];
    arg(cmd, exe[..]);
    let ns = execute(cmd, capture[..], label);
    var data: u8[>..] = [];
    if !read_file(capture[..], data) { fail("cannot read output", label); }
    var digest: u8[>..] = [];
    sh_sha256_hex(data[..], digest);
    if digest[..] != expected { fail("output mismatch", label); }
    return ns;
}

fn shuffle(order: i64[:]) {
    for i in order.len { order[i] = i; }
    var n = order.len;
    while n > 1 {
        rng_state ^= rng_state << 13;
        rng_state ^= rng_state >> 7;
        rng_state ^= rng_state << 17;
        let j = (rng_state % n as u64) as i64;
        n--;
        let tmp = order[n];
        order[n] = order[j];
        order[j] = tmp;
    }
}

// Prepare all inputs before compiling, and check every output before timing.
fn check(lines: (const u8[:])[:], start: i64, workload: u8[:], size: u8[:],
         roster: u8[:], expected: u8[:]) -> i64 {
    if only.len != 0 && only[..] != workload { return start; }
    let names = split(roster, ' ');
    let count = names.len;
    if phase < 3 {
        for label in names {
            if phase == 0 {
                if !label.starts_with("thin/") {
                    prepare(label[find(label, "/") + 1..], size, label.starts_with("K/"));
                }
            } else if phase == 1 {
                build_one(label);
            } else {
                measure(label, expected);
            }
        }
        return start + count;
    }
    var order: i64[>..] = [];
    for i in count { order.push(i); }
    let rounds = ((30 + count - 1) / count) * count;
    for iteration in 0..rounds + 3 {
        let round = iteration - 3;
        if iteration == 0 || round % count == 0 { shuffle(order[..]); }
        for slot in count {
            // Keep even the first warmup (round -3) nonnegative for small rosters.
            let label = names[order[(round + 3 * count + slot) % count]];
            let ns = measure(label, expected);
            if round < 0 { continue; }
            csv.append(workload);
            csv.push(',');
            csv.append(size);
            csv.push(',');
            number(csv, round);
            csv.push(',');
            number(csv, slot);
            csv.push(',');
            csv.append(label);
            csv.push(',');
            number(csv, ns / 1000000);
            csv.push('.');
            format_int(csv, ns % 1000000, 10, 6, '0');
            csv.push(',');
            csv.append(expected);
            csv.push('\n');
        }
    }
    print("measured ", workload, " ", rounds, " rounds");
    return start + rounds * count;
}

fn absolute_output(dir: const u8[:]) -> bool {
    if !windows { return dir.len > 0 && dir[0] == '/'; }
    if dir.len < 3 { return false; }
    let drive = dir[0];
    let letter = (drive >= 'A' && drive <= 'Z') || (drive >= 'a' && drive <= 'z');
    letter && dir[1] == ':' && (dir[2] == '/' || dir[2] == '\\')
}

fn main() {
    var hos: u8[>..] = [];
    windows = host_os(hos) && hos[..] == "windows";
    let a = args();
    if a.len < 3 {
        fail("usage: run_medium NEW_ABSOLUTE_DIR K", "[--matrix RUST_DIR | --full RUST_DIR | --linux-ffd7a64 RUST_DIR | --push-write RUST_DIR | --push-split RUST_DIR | --push-block RUST_DIR | --push-matched RUST_DIR | --words-step RUST_DIR | --words-pair RUST_DIR | --bintrees-bottom RUST_DIR | --tree-leaf RUST_DIR | --lru-window RUST_DIR | --graph-stage RUST_DIR | --graph-local RUST_DIR | --strlist-borrow | --strlist-offsets | --calc-table | --scene-update | --sexp-roots | --sexp-matched | --respond-reuse | --records-layout] [--only CASE] [--check-only] [--blocking]");
    }
    work.append(a[1][..]);
    compiler.append(a[2][..]);
    var expanded = false;
    var grouped_write = false;
    var staged = false;
    var local_graph = false;
    var list_count = 5;
    var focus: u8[>..] = [];
    var check_only = false;
    var i = 3;
    while i < a.len {
        if a[i][..] == "--check-only" {
            check_only = true;
        } else if a[i][..] == "--blocking" {
            blocking = true;
        } else if (a[i][..] == "--strlist-borrow" || a[i][..] == "--strlist-offsets") &&
                  focus.len == 0 && list_count == 5 && extras.len == 0 {
            list_count = if a[i][..] == "--strlist-offsets" { 7 } else { 6 };
        } else if (a[i][..] == "--calc-table" || a[i][..] == "--scene-update" ||
                   a[i][..] == "--sexp-roots" || a[i][..] == "--sexp-matched" || a[i][..] == "--respond-reuse" ||
                   a[i][..] == "--records-layout") &&
                  focus.len == 0 && list_count == 5 && extras.len == 0 {
            focus.append(if a[i][..] == "--records-layout" { "records" }
                         else if a[i][..] == "--respond-reuse" { "respond" }
                         else if a[i][..] == "--sexp-matched" { "sexp-matched" } else if a[i][..] == "--scene-update" { "scene" }
                         else if a[i][..] == "--sexp-roots" { "sexp" } else { "calc" });
        } else if a[i][..] == "--only" && i + 1 < a.len && a[i + 1].len > 0 {
            i++;
            only.append(a[i][..]);
        } else if (a[i][..] == "--matrix" || a[i][..] == "--full" || a[i][..] == "--linux-ffd7a64" ||
                   a[i][..] == "--push-write" || a[i][..] == "--push-split" || a[i][..] == "--push-block" || a[i][..] == "--push-matched" ||
                   a[i][..] == "--words-step" || a[i][..] == "--words-pair" || a[i][..] == "--bintrees-bottom" || a[i][..] == "--tree-leaf" || a[i][..] == "--lru-window" || a[i][..] == "--graph-stage" || a[i][..] == "--graph-local") &&
                  focus.len == 0 && list_count == 5 && extras.len == 0 && i + 1 < a.len && is_dir(a[i + 1][..]) {
            if a[i][..] == "--push-split" { focus.append("push"); }
            if a[i][..] == "--push-block" { focus.append("push-block"); }
            if a[i][..] == "--push-matched" { focus.append("push-matched"); }
            if a[i][..] == "--lru-window" { focus.append("lru"); }
            if a[i][..] == "--tree-leaf" { focus.append("tree"); }
            if a[i][..] == "--bintrees-bottom" { focus.append("bintrees"); }
            if a[i][..] == "--words-pair" { focus.append("words"); }
            if a[i][..] == "--words-step" { focus.append("words-step"); }
            matrix = a[i][..] == "--matrix";
            grouped_write = a[i][..] == "--push-write";
            local_graph = a[i][..] == "--graph-local";
            staged = local_graph || a[i][..] == "--graph-stage";
            expanded = staged || a[i][..] == "--linux-ffd7a64";
            i++;
            extras.append(a[i][..]);
        } else { fail("invalid option", a[i][..]); }
        i++;
    }
    if matrix && only.len > 0 { fail("unexpected --only", only[..]); }
    if grouped_write || staged || list_count > 5 || focus.len > 0 {
        if only.len > 0 { fail("unexpected --only", only[..]); }
        only.append(if staged { "graph" } else if focus[..] == "words-step" { "words" } else if focus[..] == "sexp-matched" { "sexp" } else if focus[..] == "push-block" || focus[..] == "push-matched" { "push" } else if focus.len > 0 { focus[..] }
                    else if list_count > 5 { "strlist" } else { "push" });
    }
    if !absolute_output(work[..]) || is_dir(work[..]) || !make_dir(work[..]) {
        fail("need a new absolute directory", work[..]);
    }
    let manifest = if focus[..] == "lru" { "bench/diagnostics/lru-window-inputs.csv" }
                   else if focus[..] == "tree" { "bench/diagnostics/tree-leaf-inputs.csv" }
                   else if focus[..] == "bintrees" { "bench/diagnostics/bintrees-inputs.csv" }
                   else if focus[..] == "words" { "bench/diagnostics/words-inputs.csv" }
                   else if focus[..] == "words-step" { "bench/diagnostics/words-step-inputs.csv" }
                   else if focus[..] == "push-block" { "bench/diagnostics/push-block-inputs.csv" }
                   else if focus[..] == "push-matched" { "bench/diagnostics/push-matched-inputs.csv" }
                   else if focus[..] == "push" { "bench/diagnostics/push-split-inputs.csv" }
                   else if grouped_write { "bench/diagnostics/push-write-inputs.csv" }
                   else if local_graph { "bench/diagnostics/graph-local-inputs.csv" }
                   else if staged { "bench/diagnostics/graph-stage-inputs.csv" }
                   else if expanded { "bench/diagnostics/linux-inputs-ffd7a64.csv" }
                   else { "bench/diagnostics/linux-inputs-00b6430.csv" };
    if extras.len > 0 && !matrix && !read_file(manifest, reference) {
        fail("cannot read", "historical input manifest");
    }
    inputs.append("source,sha256\n");
    copy_module("bench/klang/rng.k", "rng.k");
    copy_module("bench/rust/bench.rs", "bench.rs");
    var empty: (const u8[:])[>..] = [];
    let portable = extras.len == 0;
    csv.append("case,N,round,slot,variant,ms,sha256\n");
    while phase < 4 {
        let n = if matrix { matrix_medium(empty[..]) - 1 } else { linux_medium(empty[..], true, portable, false, if local_graph { 52 } else if staged { 51 } else { 14 }, expanded,
                             grouped_write, list_count, focus[..]) - 1 };
        if matrix {
            if n != (if phase == 3 { MATRIX_ROWS } else { MATRIX_BUILDS }) { fail("invalid matrix", "count"); }
            if phase == 0 {
                var digest: u8[>..] = [];
                sh_sha256_hex(inputs[..], digest);
                if digest[..] != MATRIX_INPUTS { fail("source mismatch", "matrix inputs"); }
            }
        }
        if n == 0 { fail("unknown case", only[..]); }
        if phase == 0 { save("inputs.csv", inputs[..]); }
        if phase == 2 {
            print("checked ", n, " programs");
            if check_only { return; }
            if blocking {
                save("wait-mode.txt", "blocking\n");
                print("blocking waits for warmup and measurement, no child deadline");
            }
        }
        if phase == 3 {
            let name = if matrix { "matrix.csv" } else if only.len > 0 { "partial.csv" } else if portable { "portable.csv" } else if expanded { "ffd7a64.csv" } else { "full.csv" };
            save(name, csv[..]);
            print("saved ", n, " measurements to ", name);
        }
        phase++;
    }
}
