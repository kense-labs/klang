// Benchmark runner, in K. Drives the compiler and the built programs with
// os.spawn, measures each program's whole-process wall clock from the
// parent, and prints one TSV row per (benchmark, implementation, size,
// repetition). Every program's stdout is captured to a file and read back,
// so a checksum can be compared across implementations; a program that
// exits nonzero or whose output differs from another implementation's is a
// failure, not a result.
//
// The manifest is a TSV: benchmark name, implementation label, source path,
// three sizes (0 skips a size), and an optional variant number for C++
// sources that take -DVARIANT. Several rows with the same name are
// implementations of one benchmark, and they are run interleaved (A, B, A,
// B, ...), so a drift in the machine over the run does not favor whichever
// implementation happened to run first. The compiler path is the first
// argument. The report goes to stdout; the runner never edits a saved
// report.
//
//   k run bench_run.k -- <k-exe> <manifest.tsv> [--reps N] [--warmup N] [--only name]
//                       [--cpp-compiler path] [--rustc path] [--exe-b path]
//                       [--report-md path]
//
// Columns: benchmark, implementation, size, rep, milliseconds, exit status,
// checksum. Checksum is FNV-1a over stdout.

import std;
import os;

// The manifest is small; a slice of records keeps it simple. The slices
// view the manifest buffer, which stays alive for the whole run.
fn parse_manifest(text: const u8[:], names: const u8[:][>..]&, labels: const u8[:][>..]&,
                  sources: const u8[:][>..]&, sizes: i64[>..]&, variants: i64[>..]&) {
    var pos = 0;
    while pos < text.len {
        var eol = pos;
        while eol < text.len && text[eol] != '\n' { eol += 1; }
        let line = text[pos..eol];
        pos = eol + 1;
        if line.len == 0 || line[0] == '#' { continue; }
        var fields: const u8[:][7] = ["", "", "", "", "", "", ""];
        var nf = 0;
        var start = 0;
        for i in 0..line.len + 1 {
            if i == line.len || line[i] == '\t' {
                if nf < 7 { fields[nf] = line[start..i]; }
                nf += 1;
                start = i + 1;
            }
        }
        if nf < 6 { continue; }
        names.push(fields[0]);
        labels.push(fields[1]);
        sources.push(fields[2]);
        sizes.push(parse_int(fields[3]));
        sizes.push(parse_int(fields[4]));
        sizes.push(parse_int(fields[5]));
        variants.push(if nf > 6 { parse_int(fields[6]) } else { 0 });
    }
}

fn arg(out: u8[>..]&, s: const u8[:]) { out.append(s); out.push(0); }

// One child process, timed from the parent. Returns exit status and ms.
fn run_timed(argv: const u8[:], out_path: const u8[:], timeout_ms: i64, ms: i64&) -> i64 {
    let t0 = clock_ns();
    let id = spawn(argv, out_path, "", timeout_ms);
    if id < 0 { return -1; }
    let status = wait(id as u64);
    let t1 = clock_ns();
    child_close(id as u64);
    ms = (t1 - t0) / 1000000;
    return status;
}

fn fnv1a(data: const u8[:]) -> u64 {
    var h = 0xcbf29ce484222325 as u64;
    for c in data {
        h = (h ^ c) * 0x100000001b3;
    }
    return h
}

// Whether a source is built by k, by rustc, or by the C compiler, from its
// suffix.
fn is_k_source(path: const u8[:]) -> bool {
    path.len >= 2 && path[path.len - 2..] == ".k"
}

fn is_rust_source(path: const u8[:]) -> bool {
    path.len >= 3 && path[path.len - 3..] == ".rs"
}

// A copy of a K source with the number on its `// BENCH_N` line replaced,
// the same rule bench/run_bench.py's write_sized applies. C and C++ take
// the size as -DBENCH_N instead. Returns false when the marker is absent,
// so a manifest cannot silently benchmark an unchanged default size.
fn write_sized(src: const u8[:], dst: const u8[:], n: i64) -> bool {
    var text: u8[>..] = [];
    if !read_file(src, text) { return false; }
    var out: u8[>..] = [];
    var hit = false;
    var pos = 0;
    while pos < text.len {
        var eol = pos;
        while eol < text.len && text[eol] != '\n' { eol += 1; }
        let line = text[pos..eol];
        var replaced = false;
        if !hit {
            let marker = "// BENCH_N";
            var at = -1;
            var i = 0;
            while i + marker.len <= line.len {
                if line[i..i + marker.len] == marker { at = i; break; }
                i += 1;
            }
            if at >= 0 {
                // Find the numeric literal before the marker; it ends at
                // the ';' and starts after the '='.
                var semi = at;
                while semi > 0 && line[semi] != ';' { semi -= 1; }
                var eq = semi;
                while eq > 0 && line[eq] != '=' { eq -= 1; }
                if semi > 0 && eq > 0 {
                    out.append(line[..eq + 1]);
                    format_int(out, n, 10, 0, ' ');
                    out.append(line[semi..]);
                    replaced = true;
                    hit = true;
                }
            }
        }
        if !replaced { out.append(line); }
        if eol < text.len { out.append("\n"); }
        pos = eol + 1;
    }
    if !hit { return false; }
    return write_file(dst, out[..]);
}

// The path of a sized K source copy. It sits beside the original source so
// that its relative imports resolve the same way; a copy in the build
// directory would not find the benchmark's rng module. The name is unique
// per benchmark, implementation and size.
fn sized_path(bench: const u8[:], label: const u8[:], si: i64, src: const u8[:]) -> u8[>..] {
    var p: u8[>..] = [];
    var slash = src.len;
    while slash > 0 && src[slash - 1] != '/' { slash -= 1; }
    p.append(src[..slash]);           // the original source's directory
    p.append("_bench_");
    p.append(bench);
    p.append("_");
    p.append(label);
    p.append("_");
    format_int(p, si, 10, 0, ' ');
    p.append(".k");
    return copy(p);
}

// The built program's path, fresh each time. The caller copies it into its
// argument buffer immediately, so the returned value need not outlive it.
fn exe_path(bench: const u8[:], label: const u8[:], si: i64) -> u8[>..] {
    var p: u8[>..] = [];
    p.append("build/bench_run/");
    p.append(bench);
    p.append("_");
    p.append(label);
    p.append("_");
    format_int(p, si, 10, 0, ' ');
    return copy(p);
}

// The median of a small sample, sorting a copy so the caller keeps its
// order. An even count takes the lower of the two middle values, which is
// what a discrete time measurement reports.
fn median(xs: const i64[>..]&) -> i64 {
    var v: i64[>..] = [];
    for x in xs { v.push(x); }
    for i in 1..v.len {
        let x = v[i];
        var j = i - 1;
        while j >= 0 && v[j] > x {
            v[j + 1] = v[j];
            j -= 1;
        }
        v[j + 1] = x;
    }
    if v.len == 0 { return 0; }
    return v[v.len / 2];
}

// The measured samples of one cell, recorded by the interleaved run. They
// live in a flat array keyed by (benchmark row, size, repetition); the
// runner fills it as it prints each row, so this is a lookup, not a re-run.
var cell_data: i64[>..] = [];
var cell_keys: i64[>..] = [];

fn cell_key(bench: const u8[:], label: const u8[:], si: i64, rep: i64) -> i64 {
    var h = 0 as i64;
    for c in bench { h = h * 131 + c; }
    for c in label { h = h * 131 + c; }
    return h * 100 + si * 10 + rep;
}

fn cell_ms(bench: const u8[:], label: const u8[:], si: i64, rep: i64) -> i64 {
    let key = cell_key(bench, label, si, rep);
    for i in 0..cell_keys.len {
        if cell_keys[i] == key { return cell_data[i]; }
    }
    return -1;
}

fn cell_record(bench: const u8[:], label: const u8[:], si: i64, rep: i64, ms: i64) {
    cell_keys.push(cell_key(bench, label, si, rep));
    cell_data.push(ms);
}

// A ratio printed as an exact decimal with three places, without floating
// point rounding modes entering the report.
fn append_ratio(out: u8[>..]&, num: i64, den: i64) {
    if den <= 0 { out.append("n/a"); return; }
    let whole = num / den;
    let rem = (num % den) * 1000;
    let frac = rem / den;
    format_int(out, whole, 10, 0, ' ');
    out.append(".");
    format_int(out, frac / 100, 10, 0, ' ');
    format_int(out, frac / 10 % 10, 10, 0, ' ');
    format_int(out, frac % 10, 10, 0, ' ');
}

fn main() {
    let a = args();
    if a.len < 3 {
        write_stderr("usage: bench_run.k -- <k-exe> <manifest.tsv> [--reps N] [--warmup N] [--only name] [--cpp-compiler path] [--rustc path] [--exe-b path] [--report-md path]\n");
        exit(2);
    }
    let kexe = a[1][..];
    var manifest_text: u8[>..] = [];
    if !read_file(a[2][..], manifest_text) {
        write_stderr("bench_run: cannot read manifest\n");
        exit(2);
    }
    var reps = 3;
    var warmup = 2;
    var only: const u8[:] = "";
    var cpp: const u8[:] = "c++";
    // --rustc PATH: build .rs sources with it. Rust takes the size as a
    // source edit too (`const N: i64 = ...;`), and gets the same
    // interleaved, checksum-checked rows as K and C++.
    var rustc: const u8[:] = "";
    // --exe-b PATH: a second K compiler. K sources whose implementation
    // label ends in "@b" build with it instead of the default compiler,
    // which turns a K-vs-K comparison into the same interleaved,
    // checksum-checked measurement as a K-vs-C++ one. This is how a
    // compiler change is attributed: same source, same sizes, both
    // compilers, alternating runs.
    var exe_b: const u8[:] = "";
    // --report-md PATH: also write a Markdown report, one section per
    // benchmark, with the measured medians and the paired ratios. The TSV
    // on stdout is unchanged; the file is the report, not a saved state.
    var report_md: const u8[:] = "";
    var i = 3;
    while i < a.len {
        if a[i][..] == "--reps" && i + 1 < a.len { reps = parse_int(a[i + 1][..]); i += 1; }
        else if a[i][..] == "--warmup" && i + 1 < a.len { warmup = parse_int(a[i + 1][..]); i += 1; }
        else if a[i][..] == "--only" && i + 1 < a.len { only = a[i + 1][..]; i += 1; }
        else if a[i][..] == "--cpp-compiler" && i + 1 < a.len { cpp = a[i + 1][..]; i += 1; }
        else if a[i][..] == "--exe-b" && i + 1 < a.len { exe_b = a[i + 1][..]; i += 1; }
        else if a[i][..] == "--rustc" && i + 1 < a.len { rustc = a[i + 1][..]; i += 1; }
        else if a[i][..] == "--report-md" && i + 1 < a.len { report_md = a[i + 1][..]; i += 1; }
        i += 1;
    }

    var names: const u8[:][>..] = [];
    var labels: const u8[:][>..] = [];
    var sources: const u8[:][>..] = [];
    var sizes: i64[>..] = [];
    var variants: i64[>..] = [];
    parse_manifest(manifest_text[..], names, labels, sources, sizes, variants);

    print("benchmark\timplementation\tsize\trep\tms\tstatus\tchecksum\n");
    var failures = 0;
    // One benchmark at a time. `first` is the index of its first manifest
    // row; rows with the same name follow it. Paths are rebuilt on use
    // rather than cached, because a resizable value cannot be an array
    // element (§3.4), and rebuilding a short path is cheaper than a child.
    var first = 0;
    while first < names.len {
        let bench = names[first];
        var last = first + 1;
        while last < names.len && names[last] == bench { last += 1; }
        var selected = only.len == 0 || bench == only;
        if !selected { first = last; continue; }

        for si in 0..3 {
            // Build every implementation once; a failed build is recorded,
            // not run.
            var built: i64[>..] = [];   // exit status per row in [first, last)
            var any = false;
            for c in first..last {
                let n = sizes[c * 3 + si];
                if n == 0 { built.push(-2); continue; }
                var cmd: u8[>..] = [];
                var source: u8[>..] = [];
                source.append(sources[c]);
                if is_k_source(sources[c]) || is_rust_source(sources[c]) {
                    // K and Rust have no -D: the size is baked into a source
                    // copy. The copy sits beside the original so relative
                    // imports and `mod bench;` resolve the same way.
                    source = sized_path(bench, labels[c], si, sources[c]);
                    if !write_sized(sources[c], source[..], n) {
                        print(bench, "\t", labels[c], "\t", si, "\tsize\t-\t-1\t-\n");
                        failures += 1;
                        built.push(-1);
                        continue;
                    }
                }
                if is_k_source(sources[c]) {
                    // A label ending in "@b" selects the second compiler.
                    let l = labels[c];
                    let use_b = exe_b.len > 0 && l.len >= 2 && l[l.len - 2..] == "@b";
                    arg(cmd, if use_b { exe_b } else { kexe });
                    arg(cmd, "build");
                } else if is_rust_source(sources[c]) {
                    // rustc may be a wrapper command with arguments, e.g.
                    // "rustup run 1.98.1 rustc" on a rustup install whose
                    // default toolchain is broken. Split on spaces and
                    // pass each token as its own argument.
                    var tok: u8[>..] = [];
                    var ri = 0;
                    while ri <= rustc.len {
                        if ri == rustc.len || rustc[ri] == ' ' {
                            if tok.len > 0 { arg(cmd, tok[..]); tok.clear(); }
                        } else {
                            tok.push(rustc[ri]);
                        }
                        ri += 1;
                    }
                    // A rustup wrapper passes its arguments straight through;
                    // a "--" separator would be treated as an input filename.
                    arg(cmd, "-O");
                    arg(cmd, "-C");
                    arg(cmd, "codegen-units=1");
                } else {
                    arg(cmd, cpp);
                    if variants[c] > 0 {
                        var define: u8[>..] = [];
                        define.append("-DVARIANT=");
                        format_int(define, variants[c], 10, 0, ' ');
                        arg(cmd, define[..]);
                    }
                }
                if !is_rust_source(sources[c]) { arg(cmd, "-O2"); }
                arg(cmd, "-o");
                arg(cmd, exe_path(bench, labels[c], si));
                arg(cmd, source[..]);
                if !is_k_source(sources[c]) && !is_rust_source(sources[c]) {
                    // C/C++ take the same size as a preprocessor define.
                    var define: u8[>..] = [];
                    define.append("-DBENCH_N=");
                    format_int(define, n, 10, 0, ' ');
                    arg(cmd, define[..]);
                }
                cmd.push(0);
                var ms = 0;
                let st = run_timed(cmd[..], "", 120000, ms);
                if st != 0 {
                    print(bench, "\t", labels[c], "\t", si, "\tbuild\t-\t", st, "\t-\n");
                    failures += 1;
                } else {
                    any = true;
                }
                built.push(st);
            }
            if !any { continue; }

            // Interleave the implementations within each repetition: A, B,
            // A, B. A machine that slows down over the run then slows both
            // equally, which a run of all A followed by all B cannot do.
            var first_hash = 0 as u64;
            for rep in 0..warmup + reps {
                for c in first..last {
                    if built[c - first] != 0 { continue; }
                    var argv: u8[>..] = [];
                    argv.append(exe_path(bench, labels[c], si));
                    argv.push(0);
                    argv.push(0);
                    var capture: u8[>..] = [];
                    capture.append("build/bench_run/");
                    capture.append(bench);
                    capture.append("_");
                    capture.append(labels[c]);
                    capture.append(".out");
                    var rms = 0;
                    let st = run_timed(argv[..], capture[..], 60000, rms);
                    var output: u8[>..] = [];
                    read_file(capture[..], output);
                    let h = fnv1a(output[..]);
                    if first_hash == 0 && st == 0 { first_hash = h; }
                    if st != 0 || (first_hash != 0 && h != first_hash) { failures += 1; }
                    if rep >= warmup {
                        cell_record(bench, labels[c], si, rep - warmup, rms);
                        print(bench, "\t", labels[c], "\t", si, "\t", rep - warmup, "\t", rms, "\t", st, "\t", h, "\n");
                    }
                }
            }
        }
        first = last;
    }

    // Sized source copies sit beside the originals so relative imports
    // resolve; they are ours and are removed on every path, including a
    // failed build, so a run never leaves files in the source directories.
    for c in 0..names.len {
        if only.len > 0 && names[c] != only { continue; }
        for si in 0..3 {
            if sizes[c * 3 + si] == 0 { continue; }
            delete_file(sized_path(names[c], labels[c], si, sources[c])[..]);
        }
    }

    // Paired statistics: each benchmark's implementations, interleaved, so
    // the ratio of two medians is the headline and the spread is reported
    // beside it rather than hidden. A ratio whose spread straddles 1 is a
    // tie, not a win; the report says so.
    var report: u8[>..] = [];
    report.append("\n== paired medians (ms) and ratios ==\n");
    var p = 0;
    while p < names.len {
        let bench = names[p];
        var last = p + 1;
        while last < names.len && names[last] == bench { last += 1; }
        if only.len == 0 || bench == only {
            for si in 0..3 {
                for c in p..last {
                    if sizes[c * 3 + si] == 0 { continue; }
                    // Collect the measured samples for this cell.
                    var samples: i64[>..] = [];
                    for rep in 0..reps {
                        let v = cell_ms(bench, labels[c], si, rep);
                        if v >= 0 { samples.push(v); }
                    }
                    if samples.len == 0 { continue; }
                    let med = median(samples);
                    report.append(bench);
                    report.append("\t");
                    report.append(labels[c]);
                    report.append("\t");
                    format_int(report, si, 10, 0, ' ');
                    report.append("\tmedian=");
                    format_int(report, med, 10, 0, ' ');
                    report.append("ms\n");
                }
                // The first implementation is the reference; the others are
                // ratios against it, with min/max over the paired samples.
                if last - p >= 2 && sizes[p * 3 + si] != 0 {
                    var ref: i64[>..] = [];
                    for rep in 0..reps {
                        let v = cell_ms(bench, labels[p], si, rep);
                        if v >= 0 { ref.push(v); }
                    }
                    for c in p + 1..last {
                        if sizes[c * 3 + si] == 0 { continue; }
                        var other: i64[>..] = [];
                        for rep in 0..reps {
                            let v = cell_ms(bench, labels[c], si, rep);
                            if v >= 0 { other.push(v); }
                        }
                        if ref.len == 0 || other.len == 0 { continue; }
                        let rm = median(ref);
                        let om = median(other);
                        if om > 0 {
                            report.append("  ratio ");
                            report.append(labels[p]);
                            report.append("/");
                            report.append(labels[c]);
                            report.append(" = ");
                            append_ratio(report, rm, om);
                            // The paired samples give a range of ratios,
                            // not a single number: each repetition's own
                            // ratio, min to max. A range that includes 1
                            // means the harness has not measured a
                            // difference, and the report says so.
                            var lo = 0 as i64;
                            var hi = 0 as i64;
                            var have = false;
                            for rep in 0..ref.len {
                                if other[rep] <= 0 { continue; }
                                let r = ref[rep] * 1000 / other[rep];
                                if !have { lo = r; hi = r; have = true; }
                                if r < lo { lo = r; }
                                if r > hi { hi = r; }
                            }
                            if have {
                                report.append(" [");
                                append_ratio(report, lo, 1000);
                                report.append(", ");
                                append_ratio(report, hi, 1000);
                                report.append("]");
                                if lo <= 1000 && hi >= 1000 {
                                    report.append(" tie");
                                } else if lo > 1000 {
                                    report.append(" faster");
                                } else {
                                    report.append(" slower");
                                }
                            }
                            report.append("\n");
                        }
                    }
                }
            }
        }
        p = last;
    }
    write_stdout(report[..]);

    if report_md.len > 0 {
        var md: u8[>..] = [];
        md.append("# K benchmark report\n\n");
        md.append("Generated by bench_run.k. Every implementation of a benchmark was\n");
        md.append("built with the same input size and run interleaved; each program's\n");
        md.append("stdout was compared against the others', so a checksum mismatch is\n");
        md.append("a failure, not a result. Times are whole-process wall clock, the\n");
        md.append("median of the measured repetitions.\n");
        var q = 0;
        while q < names.len {
            let bench = names[q];
            var last2 = q + 1;
            while last2 < names.len && names[last2] == bench { last2 += 1; }
            if only.len == 0 || bench == only {
                md.append("\n## ");
                md.append(bench);
                md.append("\n\n| implementation | size 0 | size 1 | size 2 |\n| --- | ---: | ---: | ---: |\n");
                for c in q..last2 {
                    md.append("| ");
                    md.append(labels[c]);
                    md.append(" |");
                    for si in 0..3 {
                        let v = median_cell(bench, labels[c], si, reps);
                        if v < 0 { md.append(" -"); }
                        else {
                            md.append(" ");
                            format_int(md, v, 10, 0, ' ');
                            md.append(" ms");
                        }
                        md.append(" |");
                    }
                    md.append("\n");
                }
                // Paired ratios against the first implementation.
                if last2 - q >= 2 {
                    md.append("\n");
                    for c in q + 1..last2 {
                        for si in 0..3 {
                            let rm = median_cell(bench, labels[q], si, reps);
                            let om = median_cell(bench, labels[c], si, reps);
                            if rm < 0 || om <= 0 { continue; }
                            md.append("- ");
                            md.append(labels[q]);
                            md.append(" / ");
                            md.append(labels[c]);
                            md.append(" size ");
                            format_int(md, si, 10, 0, ' ');
                            md.append(": ");
                            append_ratio(md, rm, om);
                            md.append("\n");
                        }
                    }
                }
            }
            q = last2;
        }
        if !write_file(report_md, md[..]) {
            write_stderr("bench_run: cannot write the Markdown report\n");
            exit(1);
        }
    }
    if failures > 0 {
        write_stderr("bench_run: ");
        write_stderr(str(failures));
        write_stderr(" failure(s)\n");
        exit(1);
    }
}

// The median of a cell's measured samples, or -1 when it has none.
fn median_cell(bench: const u8[:], label: const u8[:], si: i64, reps: i64) -> i64 {
    var samples: i64[>..] = [];
    for rep in 0..reps {
        let v = cell_ms(bench, label, si, rep);
        if v >= 0 { samples.push(v); }
    }
    if samples.len == 0 { return -1; }
    return median(samples);
}

