// Pure-K unified single-commit end-to-end 16-benchmark runner.
// Run from repository root:
//   run_e2e <compiler> <work_dir> <out_dir> [--windows] [--only <case>]
import std;
import os;
import roster;
import sha256 from "../../../src/k";

var compiler: u8[>..] = [];
var work:     u8[>..] = [];
var outdir:   u8[>..] = [];
var only:     u8[>..] = [];
var windows = false;
var inputs:   u8[>..] = [];

fn fail(what: const u8[:], detail: const u8[:]) {
    write_stderr(what);
    write_stderr(": ");
    write_stderr(detail);
    write_stderr("\n");
    exit(1);
}

fn join2(a: const u8[:], b: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    out.append(a);
    out.push('/');
    out.append(b);
    return out;
}

fn push_arg(cmd: u8[>..]&, s: const u8[:]) {
    cmd.append(s);
    cmd.push(0);
}

fn label_file(label: const u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    for c in label { out.push(if c == '/' { '_' } else { c }); }
    return out;
}

fn exe_path(case_name: const u8[:], label: const u8[:]) -> u8[>..] {
    var base: u8[>..] = [];
    base.append(case_name);
    base.push('_');
    let lf = label_file(label);
    base.append(lf[..]);
    base.append(if windows { ".exe" } else { ".bin" });
    return join2(work[..], base[..]);
}

fn src_path(case_name: const u8[:], rel: const u8[:]) -> u8[>..] {
    var base: u8[>..] = [];
    base.append(case_name);
    base.push('_');
    for c in rel { base.push(if c == '/' { '_' } else { c }); }
    return join2(work[..], base[..]);
}

fn run_cmd(cmd: u8[>..]&, out_cap: const u8[:], err_cap: const u8[:], what: const u8[:]) -> i64 {
    cmd.push(0);
    let t0 = clock_ns();
    let pid = spawn(cmd[..], out_cap, err_cap, 0);
    if pid < 0 { fail("spawn failed", what); }
    let st = wait(pid as u64);
    let dt = clock_ns() - t0;
    child_close(pid as u64);
    if st != 0 || dt <= 0 { fail("command failed", what); }
    return dt;
}

fn prepare_file(case_name: const u8[:], rel: const u8[:], size: const u8[:]) {
    var data: u8[>..] = [];
    if !read_file(rel, data) { fail("missing source", rel); }
    let marker = "// BENCH_N";
    let at = find(data[..], marker);
    if at < 0 || find(data[at + marker.len..], marker) >= 0 {
        fail("expected exactly one BENCH_N", rel);
    }
    var semi = at;
    while semi > 0 && (data[semi - 1] == ' ' || data[semi - 1] == '\t') { semi--; }
    if semi == 0 || data[semi - 1] != ';' { fail("invalid BENCH_N semicolon", rel); }
    semi--;
    var first = semi;
    while first > 0 && data[first - 1] >= '0' && data[first - 1] <= '9' { first--; }
    var eq = first;
    while eq > 0 && (data[eq - 1] == ' ' || data[eq - 1] == '\t') { eq--; }
    if first == semi || eq == 0 || data[eq - 1] != '=' { fail("invalid BENCH_N assign", rel); }
    var out: u8[>..] = [];
    out.append(data[..first]);
    out.append(size);
    out.append(data[semi..]);
    var digest: u8[>..] = [];
    sh_sha256_hex(out[..], digest);
    inputs.append(case_name);
    inputs.push(',');
    inputs.append(rel);
    inputs.push(',');
    inputs.append(size);
    inputs.push(',');
    inputs.append(digest[..]);
    inputs.push('\n');
    let dst = src_path(case_name, rel);
    if !write_file_atomic(dst[..], out[..]) { fail("cannot write prepared source", dst[..]); }
}

fn build_one(case_name: const u8[:], label: const u8[:]) {
    let slash = find(label, "/");
    let rel = label[slash + 1..];
    let src = src_path(case_name, rel);
    let exe = exe_path(case_name, label);
    var cmd: u8[>..] = [];
    if label.starts_with("K/") {
        push_arg(cmd, compiler[..]);
        for flag in ["build", "--offline", "--standalone", "--stdlib", "stdlib", "-O3",
                     "--cpu=native", "--lto", "-D", "K_STACK_RESERVE=2147483648ull"] {
            push_arg(cmd, flag);
        }
    } else {
        for flag in ["rustc", "-Awarnings", "-Copt-level=3", "-Ctarget-cpu=native",
                     "-Ccodegen-units=1", "-Cpanic=abort"] {
            push_arg(cmd, flag);
        }
        push_arg(cmd, if label.starts_with("fat/") { "-Clto=fat" } else { "-Clto=thin" });
    }
    push_arg(cmd, "-o");
    push_arg(cmd, exe[..]);
    push_arg(cmd, src[..]);
    let log = join2(work[..], "build.log");
    let _ = run_cmd(cmd, log[..], log[..], label);
}

fn measure_one(case_name: const u8[:], label: const u8[:], expected_sha: const u8[:]) -> i64 {
    let exe = exe_path(case_name, label);
    let cap = join2(work[..], "stdout.txt");
    var cmd: u8[>..] = [];
    push_arg(cmd, exe[..]);
    let ns = run_cmd(cmd, cap[..], "", label);
    var data: u8[>..] = [];
    if !read_file(cap[..], data) { fail("cannot read stdout", label); }
    var digest: u8[>..] = [];
    sh_sha256_hex(data[..], digest);
    if digest[..] != expected_sha {
        fail("stdout sha256 mismatch", label);
    }
    return ns;
}

fn main() {
    let av = args();
    if av.len < 4 { fail("usage", "run_e2e <compiler> <work_dir> <out_dir> [--windows] [--only <case>]"); }
    compiler.append(av[1][..]);
    work.append(av[2][..]);
    outdir.append(av[3][..]);
    var ai = 4;
    while ai < av.len {
        if av[ai] == "--windows" {
            windows = true;
            ai++;
        } else if av[ai] == "--only" && ai + 1 < av.len {
            only.append(av[ai + 1][..]);
            ai += 2;
        } else {
            fail("unknown arg", av[ai][..]);
        }
    }

    // Copy shared helper modules into work_dir so K and Rust builds find rng.k and bench.rs.
    var rng_data: u8[>..] = [];
    if !read_file("bench/klang/rng.k", rng_data) { fail("missing", "bench/klang/rng.k"); }
    let rng_dst = join2(work[..], "rng.k");
    if !write_file_atomic(rng_dst[..], rng_data[..]) { fail("write", rng_dst[..]); }
    var bench_rs: u8[>..] = [];
    if !read_file("bench/rust/bench.rs", bench_rs) { fail("missing", "bench/rust/bench.rs"); }
    let brs_dst = join2(work[..], "bench.rs");
    if !write_file_atomic(brs_dst[..], bench_rs[..]) { fail("write", brs_dst[..]); }

    let total_cases = e2e_case_count();
    for ci in total_cases {
        let cname = e2e_case_name(ci);
        if only.len > 0 && only[..] != cname { continue; }
        let size = e2e_case_size(ci);
        let expected = e2e_case_sha(ci);
        let roster_s = e2e_case_roster(ci);
        let names = split(roster_s, ' ');
        let n = names.len;

        // Phase 1: prepare sources (skip duplicate thin/ since fat/ already wrote the same file)
        for label in names {
            if !label.starts_with("thin/") {
                let slash = find(label, "/");
                prepare_file(cname, label[slash + 1..], size);
            }
        }
        // Phase 2: build all executables for this case
        for label in names {
            build_one(cname, label);
        }
        // Phase 3: output verification pre-check
        for label in names {
            let _ = measure_one(cname, label, expected);
        }
        // Phase 4: rotating paired wall-clock timing (warm + >=30 exact multiple of n)
        let warm = if n < 3 { 3 } else { n };
        let rounds = ((30 + n - 1) / n) * n;
        var csv: u8[>..] = [];
        for r in 0..(warm + rounds) {
            for slot in n {
                let id = (slot + r) % n;
                let ns = measure_one(cname, names[id], expected);
                if r >= warm {
                    csv.append(names[id]);
                    csv.push(',');
                    format_int(csv, r - warm, 10, 0, ' ');
                    csv.push(',');
                    format_int(csv, slot, 10, 0, ' ');
                    csv.push(',');
                    format_int(csv, ns, 10, 0, ' ');
                    csv.push('\n');
                }
            }
        }
        var fname: u8[>..] = [];
        fname.append(cname);
        fname.append(".csv");
        let csv_path = join2(outdir[..], fname[..]);
        if !write_file_atomic(csv_path[..], csv[..]) { fail("write csv", csv_path[..]); }
        print("DONE ", cname, " n=", n, " rounds=", rounds, " rows=", n * rounds);
    }

    if only.len == 0 {
        let inp_path = join2(outdir[..], "inputs.sha256");
        if !write_file_atomic(inp_path[..], inputs[..]) { fail("write inputs", inp_path[..]); }
    }
}
