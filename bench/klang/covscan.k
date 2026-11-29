// Spec coverage scan, in K: which numbered sections of the language
// specification at least one test cites, and which none does.
//
// The scan reads the section numbers from the headings of the specification
// (`## 5. Title`, `### 5.2. Title`) and every `§N` / `§N.M` citation in the
// sources under the test directory (.k, .py, .c, .cpp). A citation to a
// subsection covers its parent section as well. The report lists every
// section no source cites, so a gap is a line in the output rather than a
// blank, and every citation whose section does not exist, so a renumbered
// specification cannot leave a stale reference behind. A citation preceded
// by a file name (`notes.md §6.10`) also appears in a separate other-document
// tally, but still counts toward the specification like the reference audit.
//
// Strings are kept the way K keeps a flat string list (spec A.1): one byte
// array and a start offset per string, the end being the next start. A
// slice cannot outlive the buffer it views (§9.2) and an array's elements
// cannot be resizable (§3.4), so a list of strings is offsets into one
// pool, and comparing two of them is a byte comparison of two ranges.
//
// The scan is byte-level on purpose: the citation grammar is two characters
// and digits, and a hand-rolled scanner avoids compiling a regex per file.
// bench/coverage_audit.py is the reference; bench/check_covscan.py compares
// this program's counts with it on the same tree.
//
//   k run covscan.k -- [--spec path] [--tests dir] [--missing-only] [--stale-fails]

import std;
import os;

// ---- byte-level predicates ------------------------------------------------------

fn is_digit(c: u8) -> bool { c >= '0' && c <= '9' }

// Whether s is `N` or `N.M` or `N.M.K` of digits and single dots.
fn is_section_number(s: const u8[:]) -> bool {
    if s.len == 0 || !is_digit(s[0]) { return false; }
    var prev_dot = false;
    for i in 1..s.len {
        let c = s[i];
        if c == '.' {
            if prev_dot { return false; }
            prev_dot = true;
        } else if is_digit(c) {
            prev_dot = false;
        } else {
            return false;
        }
    }
    return !prev_dot;
}

// A heading line: `## 5. Title` or `### 5.2. Title`. Returns whether it is
// one, then its level (1 for ##, 2 for ###), its number and its title; the
// slices view `line` while the caller still holds it.
fn parse_heading(line: const u8[:]) -> bool, i64, const u8[:], const u8[:] {
    var i = 0;
    var hashes = 0;
    while i < line.len && line[i] == '#' { hashes += 1; i += 1; }
    if hashes < 2 || hashes > 3 { return false, 0, line[..0], line[..0]; }
    if i >= line.len || line[i] != ' ' { return false, 0, line[..0], line[..0]; }
    while i < line.len && line[i] == ' ' { i += 1; }
    let start = i;
    while i < line.len && (is_digit(line[i]) || line[i] == '.') { i += 1; }
    var end = i;
    if end > start && line[end - 1] == '.' { end -= 1; }
    if end == start { return false, 0, line[..0], line[..0]; }
    let num = line[start..end];
    if !is_section_number(num) { return false, 0, line[..0], line[..0]; }
    if i < line.len && line[i] == '.' { i += 1; }
    while i < line.len && line[i] == ' ' { i += 1; }
    return true, hashes - 1, num, line[i..];
}

// A `§` followed by optional spaces, digits and dots; `len` is the number's
// length without a trailing dot. Returns false when no number follows.
fn citation_len(text: const u8[:], at: i64, len: i64&) -> bool {
    var i = at;
    while i < text.len && text[i] == ' ' { i += 1; }
    if i >= text.len || !is_digit(text[i]) { return false; }
    let start = i;
    while i < text.len && (is_digit(text[i]) || text[i] == '.') { i += 1; }
    var end = i;
    while end > start && text[end - 1] == '.' { end -= 1; }
    if end == start { return false; }
    len = end - start;
    return true;
}

// Whether the word just before `at` ends in `.md` or `.txt`, for the
// supplementary other-document tally. This does not exclude the citation
// from the specification totals.
fn names_other_doc(text: const u8[:], at: i64) -> bool {
    var i = at - 1;
    while i >= 0 && text[i] == ' ' { i -= 1; }
    let end = i + 1;
    while i >= 0 {
        let c = text[i];
        if c == ' ' || c == '\n' || c == '\t' || c == '(' || c == '[' { break; }
        i -= 1;
    }
    let word = text[i + 1..end];
    if word.len >= 3 && word[word.len - 3..] == ".md" { return true; }
    return word.len >= 4 && word[word.len - 4..] == ".txt";
}

fn has_suffix(name: const u8[:], suffix: const u8[:]) -> bool {
    name.len >= suffix.len && name[name.len - suffix.len..] == suffix
}

fn is_source(name: const u8[:]) -> bool {
    has_suffix(name, ".k") || has_suffix(name, ".py") || has_suffix(name, ".c") || has_suffix(name, ".cpp")
}

// ---- the string pool ----------------------------------------------------------------

// One byte array and a start offset per string; the string's end is the next
// start, so the pool ends with one extra offset. A pool is three arrays
// rather than one struct because a struct's resizable tail must be its
// final field (§3.4) and these grow independently.
fn pool_put(bytes: u8[>..]&, starts: i64[>..]&, s: const u8[:]) -> i64 {
    let id = starts.len - 1;
    bytes.append(s);
    starts.push(bytes.len);
    return id;
}

fn pool_len(starts: const i64[>..]&, id: i64) -> i64 { starts[id + 1] - starts[id] }

// Bytewise lexicographic order of two pooled strings, as `memcmp` orders them.
fn pool_cmp(bytes: const u8[>..]&, starts: const i64[>..]&, a: i64, b: i64) -> i64 {
    let sa = starts[a];
    let la = pool_len(starts, a);
    let sb = starts[b];
    let lb = pool_len(starts, b);
    let n = if la < lb { la } else { lb };
    for i in 0..n {
        let ca = bytes[sa + i];
        let cb = bytes[sb + i];
        if ca != cb { return (ca as i64) - cb; }
    }
    return la - lb;
}

// A pooled string against a slice, bytewise.
fn pool_cmp_slice(bytes: const u8[>..]&, starts: const i64[>..]&, a: i64, s: const u8[:]) -> i64 {
    let sa = starts[a];
    let la = pool_len(starts, a);
    let n = if la < s.len { la } else { s.len };
    for i in 0..n {
        let ca = bytes[sa + i];
        let cb = s[i];
        if ca != cb { return (ca as i64) - cb; }
    }
    return la - s.len;
}

// A sorted index of pool ids, bytewise. `find` returns the id's position
// when present, else -1 - the position it belongs at.
fn pool_find(bytes: const u8[>..]&, starts: const i64[>..]&, order: const i64[>..]&, s: const u8[:]) -> i64 {
    var lo = 0;
    var hi = order.len;
    while lo < hi {
        let mid = (lo + hi) / 2;
        let c = pool_cmp_slice(bytes, starts, order[mid], s);
        if c == 0 { return mid; }
        if c < 0 { lo = mid + 1; } else { hi = mid; }
    }
    return -1 - lo;
}

// Add s to the pool if absent; return its id. `order` stays sorted.
fn pool_intern(bytes: u8[>..]&, starts: i64[>..]&, order: i64[>..]&, s: const u8[:]) -> i64 {
    let at = pool_find(bytes, starts, order, s);
    if at >= 0 { return order[at]; }
    let id = pool_put(bytes, starts, s);
    insert_at(order, -1 - at, id);
    return id;
}

// ---- the tree -----------------------------------------------------------------------

// Depth-first walk; `out` receives the source files' paths, each a pooled
// string, so the walk's own path buffers can go away when it returns.
//
// Two phases, as §7.8 requires of a recursive cycle: the listing and the
// paths built from it are locals of a block, and the recursive calls into
// the subdirectories happen after that block, when no resizable local of
// this activation is still in scope. The subdirectory paths wait in a
// pool the caller passes in, which lives as long as the walk does.
recursive fn walk(dir: const u8[:], out_bytes: u8[>..]&, out_starts: i64[>..]&,
                  sub_bytes: u8[>..]&, sub_starts: i64[>..]&, count: i64&) {
    var sub_base = sub_starts.len - 1;
    var sub_end = sub_base;
    {
        var names: u8[>..] = [];
        if !list_dir(dir, names) { return; }
        var pos = 0;
        while pos < names.len {
            var eol = pos;
            while eol < names.len && names[eol] != '\n' { eol += 1; }
            let name = names[pos..eol];
            pos = eol + 1;
            if name.len == 0 { continue; }
            var full: u8[>..] = [];
            full.append(dir);
            full.append("/");
            full.append(name);
            if is_dir(full[..]) {
                pool_put(sub_bytes, sub_starts, full[..]);
            } else if is_source(name) {
                count += 1;
                pool_put(out_bytes, out_starts, full[..]);
            }
        }
        // Only this activation's direct children belong in its recursion
        // loop. Descendants appended by recursive calls extend the shared
        // pool, not this range; each child activation handles its own.
        sub_end = sub_starts.len - 1;
    }
    while sub_base < sub_end {
        let begin = sub_starts[sub_base];
        let end = sub_starts[sub_base + 1];
        sub_base += 1;
        walk(sub_bytes[begin..end], out_bytes, out_starts, sub_bytes, sub_starts, count);
    }
}

// ---- report -------------------------------------------------------------------------

// Sections are numbered below 100 with at most two dots; pack the three
// parts into one integer so 5.10 sorts after 5.9.
fn num_key(s: const u8[:]) -> i64 {
    var parts: i64[3] = [0, 0, 0];
    var p = 0;
    var v = 0;
    for i in 0..s.len {
        let c = s[i];
        if c == '.' { parts[p] = v; p += 1; v = 0; } else { v = v * 10 + c - '0'; }
    }
    parts[p] = v;
    return parts[0] * 1000000 + parts[1] * 1000 + parts[2];
}

// Sort section ids by number: insertion sort, the specification has under
// a hundred sections.
fn sort_sections(bytes: const u8[>..]&, starts: const i64[>..]&, ids: i64[>..]&) {
    for i in 1..ids.len {
        let id = ids[i];
        let key = num_key(bytes[starts[id]..starts[id + 1]]);
        var j = i - 1;
        while j >= 0 {
            let prev = ids[j];
            let pkey = num_key(bytes[starts[prev]..starts[prev + 1]]);
            if pkey <= key { break; }
            ids[j + 1] = prev;
            j -= 1;
        }
        ids[j + 1] = id;
    }
}

fn append_int(out: u8[>..]&, v: i64) { format_int(out, v, 10, 0, ' '); }

fn main() {
    let a = args();
    var spec: const u8[:] = "docs/zh/k_spec.md";
    var tests: const u8[:] = "test";
    var missing_only = false;
    var stale_fails = false;
    var i = 1;
    while i < a.len {
        let arg = a[i][..];
        if arg == "--spec" && i + 1 < a.len { spec = a[i + 1][..]; i += 1; }
        else if arg == "--tests" && i + 1 < a.len { tests = a[i + 1][..]; i += 1; }
        else if arg == "--missing-only" { missing_only = true; }
        else if arg == "--stale-fails" { stale_fails = true; }
        i += 1;
    }

    let t0 = time_ns();

    // The specification's headings, pooled.
    var spec_text: u8[>..] = [];
    if !read_file(spec, spec_text) {
        write_stderr("covscan: cannot read ");
        write_stderr(spec);
        write_stderr("\n");
        exit(2);
    }
    var sb: u8[>..] = [];
    var ss: i64[>..] = [0];
    var sec_ids: i64[>..] = [];      // number id, then level, then title id
    var sec_levels: i64[>..] = [];
    var pos = 0;
    while pos <= spec_text.len {
        var eol = pos;
        while eol < spec_text.len && spec_text[eol] != '\n' { eol += 1; }
        var line = spec_text[pos..eol];
        if line.len > 0 && line[line.len - 1] == '\r' { line = line[..line.len - 1]; }
        let ok, level, num, title = parse_heading(line);
        if ok {
            sec_ids.push(pool_put(sb, ss, num));
            sec_levels.push(level);
            pool_put(sb, ss, title);
        }
        if eol >= spec_text.len { break; }
        pos = eol + 1;
    }
    let nsections = sec_ids.len;
    // Titles are the ids after each number's: sec_ids[k] + 1 when pooled in
    // sequence, which the loop above guarantees (number, then title).
    sort_sections(sb, ss, sec_ids);
    var sec_order: i64[>..] = [];    // number ids sorted bytewise, for lookup
    for id in sec_ids { insert_at(sec_order, 0, id); }
    // Re-sort sec_order bytewise (insert_at above only placed them).
    sort_by_bytes(sb, ss, sec_order);

    var subb: u8[>..] = [];
    var subs: i64[>..] = [0];
    var fb: u8[>..] = [];
    var fs: i64[>..] = [0];
    var nfiles = 0;
    walk(tests, fb, fs, subb, subs, nfiles);

    var cb: u8[>..] = [];            // cited section numbers, pooled
    var cs: i64[>..] = [0];
    var c_order: i64[>..] = [];
    var c_counts: i64[>..] = [];
    var covb: u8[>..] = [];          // covered (with ancestors)
    var covs: i64[>..] = [0];
    var cov_order: i64[>..] = [];
    var stb: u8[>..] = [];           // stale citations
    var sts: i64[>..] = [0];
    var st_order: i64[>..] = [];
    var ob: u8[>..] = [];            // other documents' citations
    var os_: i64[>..] = [0];
    var o_order: i64[>..] = [];
    var o_counts: i64[>..] = [];
    var ncitations = 0;
    var nbytes = 0;

    for f in 0..nfiles {
        var text: u8[>..] = [];
        if !read_file(fb[fs[f]..fs[f + 1]], text) { continue; }
        nbytes += text.len;
        for p in 0..text.len {
            // UTF-8 for § is 0xC2 0xA7.
            if text[p] != 0xC2 || p + 1 >= text.len || text[p + 1] != 0xA7 { continue; }
            var len = 0;
            if !citation_len(text[..], p + 2, len) { continue; }
            ncitations += 1;
            let section = text[p + 2..p + 2 + len];
            if names_other_doc(text[..], p) {
                counted_intern(ob, os_, o_order, o_counts, section);
            }
            if pool_find(sb, ss, sec_order, section) >= 0 {
                counted_intern(cb, cs, c_order, c_counts, section);
                // The section and each of its ancestors are covered.
                var end = len;
                loop {
                    pool_intern(covb, covs, cov_order, section[..end]);
                    var dot = -1;
                    var k = end - 1;
                    while k >= 0 {
                        if section[k] == '.' { dot = k; break; }
                        k -= 1;
                    }
                    if dot < 0 { break; }
                    end = dot;
                }
            } else {
                pool_intern(stb, sts, st_order, section);
            }
        }
    }
    let t1 = time_ns();

    // Which sections are covered, in the specification's own order.
    var ncovered = 0;
    var missing_ids: i64[>..] = [];
    for k in 0..nsections {
        let id = sec_ids[k];
        if pool_find(covb, covs, cov_order, sb[ss[id]..ss[id + 1]]) >= 0 {
            ncovered += 1;
        } else {
            missing_ids.push(k);
        }
    }

    var out: u8[>..] = [];
    if !missing_only {
        out.append("spec: ");
        out.append(spec);
        out.append("  (");
        append_int(out, nsections);
        out.append(" numbered sections)\ntests: ");
        out.append(tests);
        out.append("\ncovered by citation: ");
        append_int(out, ncovered);
        out.append(" / ");
        append_int(out, nsections);
        out.append("  (");
        if nsections > 0 {
            let pct = ncovered * 1000 / nsections;
            append_int(out, pct / 10);
            out.append(".");
            append_int(out, pct % 10);
        }
        out.append("%)\n");
        out.append("scanned ");
        append_int(out, nfiles);
        out.append(" files, ");
        append_int(out, nbytes);
        out.append(" bytes, ");
        append_int(out, ncitations);
        out.append(" citations in ");
        append_int(out, (t1 - t0) / 1000000);
        out.append(" ms\n\n");
    }
    out.append("== sections no test cites (");
    append_int(out, missing_ids.len);
    out.append(") ==\n");
    for k in missing_ids {
        let id = sec_ids[k];
        if sec_levels[k] == 2 { out.append("  "); }
        out.append("§");
        out.append(sb[ss[id]..ss[id + 1]]);
        out.append("  ");
        out.append(sb[ss[id + 1]..ss[id + 2]]);
        out.append("\n");
    }
    out.append("\n== citations to sections that do not exist (");
    append_int(out, st_order.len);
    out.append(") ==\n");
    for p in 0..st_order.len {
        let id = st_order[p];
        out.append("§");
        out.append(stb[sts[id]..sts[id + 1]]);
        out.append("\n");
    }
    if !missing_only && o_order.len > 0 {
        out.append("\n== citations naming another document (");
        append_int(out, o_order.len);
        out.append(" distinct, also included in the specification totals) ==\n");
        for p in 0..o_order.len {
            let id = o_order[p];
            out.append("§");
            out.append(ob[os_[id]..os_[id + 1]]);
            out.append(" x");
            let at = pool_find(ob, os_, o_order, ob[os_[id]..os_[id + 1]]);
            append_int(out, o_counts[at]);
            out.append("\n");
        }
    }
    write_stdout(out[..]);
    if missing_only && missing_ids.len > 0 { exit(1); }
    if stale_fails && st_order.len > 0 { exit(1); }
}

// Intern with a count that increments on repeats. `order` indexes the pool
// ids sorted bytewise; `counts` is parallel to `order`.
fn counted_intern(bytes: u8[>..]&, starts: i64[>..]&, order: i64[>..]&, counts: i64[>..]&,
                  s: const u8[:]) {
    let at = pool_find(bytes, starts, order, s);
    if at >= 0 {
        counts[at] += 1;
        return;
    }
    let id = pool_put(bytes, starts, s);
    let p = -1 - at;
    insert_at(order, p, id);
    insert_at(counts, p, 1);
}

// Insertion sort of pool ids by their bytes.
fn sort_by_bytes(bytes: const u8[>..]&, starts: const i64[>..]&, order: i64[>..]&) {
    for i in 1..order.len {
        let id = order[i];
        var j = i - 1;
        while j >= 0 && pool_cmp(bytes, starts, order[j], id) > 0 {
            order[j + 1] = order[j];
            j -= 1;
        }
        order[j + 1] = id;
    }
}
