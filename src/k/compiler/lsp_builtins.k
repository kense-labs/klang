// Pure-K LSP — builtin names, documentation, form parser, and formatting (`src/builtins.h`).

import .builtins;

struct LspBuiltinForm {
    text_s:   i64  = 0,
    text_e:   i64  = 0,
    ty_s:     i64  = 0,
    ty_e:     i64  = 0,
    p0_s:     i64  = 0,
    p0_e:     i64  = 0,
    p1_s:     i64  = 0,
    p1_e:     i64  = 0,
    p2_s:     i64  = 0,
    p2_e:     i64  = 0,
    nparams:  i32  = 0,
    minargs:  i32  = 0,
    maxargs:  i32  = 0,
    variadic: bool = false,
    ret_s:    i64  = 0,
    ret_e:    i64  = 0,
}

struct LspBuiltinForms {
    f0:     LspBuiltinForm = LspBuiltinForm {},
    f1:     LspBuiltinForm = LspBuiltinForm {},
    nforms: i32            = 0,
}

fn lsp_builtin_name(k: i8) -> const u8[:] {
    match k {
        B_PRINT => "print",
        B_STR => "str",
        B_FORMAT => "format",
        B_ASSERT => "assert",
        B_PROVE => "prove",
        B_OLD => "old",
        B_DISTINCT => "distinct",
        B_SEQ_EMPTY => "seq_empty",
        B_SEQ_LEN => "seq_len",
        B_SEQ_GET => "seq_get",
        B_SEQ_PUSH => "seq_push",
        B_SEQ_SET => "seq_set",
        B_SEQ_POP => "seq_pop",
        B_MAP_EMPTY => "map_empty",
        B_MAP_CONTAINS => "map_contains",
        B_MAP_GET => "map_get",
        B_MAP_PUT => "map_put",
        B_MAP_REMOVE => "map_remove",
        B_ABORT => "abort",
        B_EXIT => "exit",
        B_HARDWARE_THREADS => "hardware_threads",
        B_THREAD_SPAWN => "thread_spawn",
        B_THREAD_SPAWN_CONTAINED => "thread_spawn_contained",
        B_THREAD_WAIT => "thread_wait",
        B_QPUT => "qput",
        B_QGET => "qget",
        B_QPOLL => "qpoll",
        B_QLIMIT => "qlimit",
        B_DEFAULT => "default",
        B_COPY => "copy",
        B_MOVE_FROM => "move_from",
        B_TO_BYTES => "to_bytes",
        B_BYTES_OF => "bytes_of",
        B_FROM_BYTES => "from_bytes",
        B_EMBED_SHADER => "embed_shader",
        B_EMBED_FILE => "embed_file",
        B_FILE => "src_file",
        B_LINE => "src_line",
        B_LEN => "len",
        B_CAP => "cap",
        B_INDEX_OF => "index_of",
        B_RANGE_INDEX => "range_index",
        B_CHECK_LENGTH => "check_length",
        B_PUSH => "push",
        B_APPEND => "append",
        B_POP => "pop",
        B_POP_N => "pop_n",
        B_RESIZE => "resize",
        B_CLEAR => "clear",
        B_ALLOC_INDEX => "alloc_index",
        B_ALLOC_REF => "alloc_ref",
        B_FREE => "free",
        B_ALLOC_SLICE => "alloc_slice",
        B_REALLOC_SLICE => "realloc_slice",
        B_FREE_SLICE => "free_slice",
        B_C_FN_PTR => "c_fn_ptr",
        _ => "",
    }
}

fn lsp_builtin_forms_str(k: i8) -> const u8[:] {
    match k {
        B_PRINT => "print(values...)",
        B_STR => "str(values...) -> u8[>..]",
        B_FORMAT => "format(out, values...)",
        B_ASSERT => "assert(c)",
        B_PROVE => "prove(c)",
        B_OLD => "old(x: T) -> T",
        B_DISTINCT => "distinct(a, b) -> bool",
        B_SEQ_EMPTY => "seq_empty() -> Seq\nseq_empty<T>() -> Seq<T>",
        B_SEQ_LEN => "seq_len(s: Seq) -> nat",
        B_SEQ_GET => "seq_get(s: Seq, i: int) -> int",
        B_SEQ_PUSH => "seq_push(s: Seq, v: int) -> Seq",
        B_SEQ_SET => "seq_set(s: Seq, i: int, v: int) -> Seq",
        B_SEQ_POP => "seq_pop(s: Seq) -> Seq",
        B_MAP_EMPTY => "map_empty() -> Map\nmap_empty<K, V>() -> Map<K, V>",
        B_MAP_CONTAINS => "map_contains(m: Map, k: int) -> bool",
        B_MAP_GET => "map_get(m: Map, k: int) -> int",
        B_MAP_PUT => "map_put(m: Map, k: int, v: int) -> Map",
        B_MAP_REMOVE => "map_remove(m: Map, k: int) -> Map",
        B_ABORT => "abort(msg: u8[:])",
        B_EXIT => "exit(code: i64)",
        B_HARDWARE_THREADS => "hardware_threads() -> i64",
        B_THREAD_SPAWN => "thread_spawn(worker, args...) -> i64",
        B_THREAD_SPAWN_CONTAINED => "thread_spawn_contained(worker, args...) -> i64",
        B_THREAD_WAIT => "thread_wait(id: i64) -> bool\nthread_wait(id: i64, msg) -> bool",
        B_QPUT => "qput(v: T) -> bool",
        B_QGET => "qget<T>() -> T\nqget<T>(ms: i64) -> T, bool",
        B_QPOLL => "qpoll<T>() -> T, bool",
        B_QLIMIT => "qlimit<T>(n: i64)",
        B_DEFAULT => "default<T>() -> T",
        B_COPY => "copy(x: T) -> T",
        B_MOVE_FROM => "move_from(dst: T[:], src: T[:])",
        B_TO_BYTES => "to_bytes(a) -> u8[>..]\nto_bytes(a, out)",
        B_BYTES_OF => "bytes_of(a) -> const u8[:]",
        B_FROM_BYTES => "from_bytes<A>(b: u8[:]) -> A, bool",
        B_EMBED_SHADER => "embed_shader(path: const u8[:]) -> const u8[:]\nembed_shader(stage: const u8[:], source: const u8[:]...) -> const u8[:]",
        B_EMBED_FILE => "embed_file(path: const u8[:]) -> const u8[:]",
        B_FILE => "src_file() -> const u8[:]",
        B_LINE => "src_line() -> i64",
        B_LEN => "",
        B_CAP => "",
        B_INDEX_OF => "index_of(a, r: T&) -> i64",
        B_RANGE_INDEX => "range_index(a, s: T[:]) -> i64\nrange_index(a, s: T[:], msg: const u8[:]) -> i64",
        B_CHECK_LENGTH => "check_length(a, n: i64) -> i64\ncheck_length(a, n: i64, msg: const u8[:]) -> i64",
        B_PUSH => "push(a, v: T) -> T&",
        B_APPEND => "append(a, src)",
        B_POP => "pop(a) -> T",
        B_POP_N => "pop_n(a, n: i64)",
        B_RESIZE => "resize(a, n: i64)\nresize(a, n: i64, v: T)",
        B_CLEAR => "clear(a)",
        B_ALLOC_INDEX => "alloc_index(a, v: T) -> i64",
        B_ALLOC_REF => "alloc_ref(a, v: T) -> T&",
        B_FREE => "free(a, i: i64)",
        B_ALLOC_SLICE => "alloc_slice(a, n: i64) -> T[:]",
        B_REALLOC_SLICE => "realloc_slice(a, s: T[:], n: i64) -> T[:]",
        B_FREE_SLICE => "free_slice(a, s: T[:])",
        B_C_FN_PTR => "c_fn_ptr(export_fn) -> u64",
        _ => "",
    }
}

fn lsp_builtin_doc(k: i8) -> const u8[:] {
    match k {
        B_PRINT => "Writes the arguments' text and a newline to standard output as a single write.",
        B_STR => "Returns the arguments' text as a fresh `u8[>..]`, built at its destination.",
        B_FORMAT => "Appends the arguments' text to `out`, any growable `u8` array.",
        B_ASSERT => "Aborts unless `c` holds (`bool` or an optional, which it narrows afterwards).",
        B_PROVE => "Compile-time-only BCE check that fails compilation unless `c` is provable from current flow facts. Emits zero runtime code.",
        B_OLD => "References the pre-state entry value of `x` inside an `ensures` contract clause.",
        B_DISTINCT => "Requires that slice/array/reference parameters `a` and `b` do not alias; enforced by BCE and enables C `__restrict`.",
        B_SEQ_EMPTY => "Specification-only empty mathematical sequence `Seq` (length 0, zero runtime code).",
        B_SEQ_LEN => "Specification-only length of mathematical sequence `s` (`nat`, always `>= 0`).",
        B_SEQ_GET => "Specification-only element at index `i` of mathematical sequence `s` (`0 <= i < seq_len(s)`).",
        B_SEQ_PUSH => "Specification-only sequence obtained by appending `v` to mathematical sequence `s`.",
        B_SEQ_SET => "Specification-only sequence obtained by updating index `i` of `s` to `v`.",
        B_SEQ_POP => "Specification-only sequence obtained by dropping the last element of non-empty sequence `s`.",
        B_MAP_EMPTY => "Specification-only empty mathematical map `Map` (contains no keys, zero runtime code).",
        B_MAP_CONTAINS => "Specification-only predicate testing whether key `k` is present in mathematical map `m`.",
        B_MAP_GET => "Specification-only value bound to key `k` in mathematical map `m`.",
        B_MAP_PUT => "Specification-only map obtained by inserting or updating `k -> v` in mathematical map `m`.",
        B_MAP_REMOVE => "Specification-only map obtained by deleting key `k` from mathematical map `m`.",
        B_ABORT => "Aborts with `msg` and ends the program (or the current contained worker). Never returns.",
        B_EXIT => "Ends the program with exit status `code`. Never returns.",
        B_HARDWARE_THREADS => "Returns a sensible worker count, never more than the data stacks allow.",
        B_THREAD_SPAWN => "Starts a `thread_fn` worker with flat copies of `args`; returns its id, never reused.",
        B_THREAD_SPAWN_CONTAINED => "Starts a `thread_fn` worker whose failed checks or `abort` end only that worker; returns its id, never reused.",
        B_THREAD_WAIT => "Blocks until worker `id` has ended and releases its storage; returns `false` if it was contained and aborted, appending its abort message to growable `u8` array `msg` on the first wait.",
        B_QPUT => "Puts flat `v` on the typed queue for `T`; returns `false` at once without queueing when the queue is full.",
        B_QGET => "Takes the next `T` from its typed queue, blocking or waiting at most `ms` milliseconds (returning `T`'s zero value and `false` on timeout).",
        B_QPOLL => "Takes one `T` from its typed queue if available, else returns `T`'s zero value and `false`.",
        B_QLIMIT => "Sets the typed queue for `T` to hold at most `n` messages (`n > 0`).",
        B_DEFAULT => "Returns the value a fixed-size `T` has before anything is written to it, declared field defaults applied.",
        B_COPY => "Returns a fresh copy of the stored value or reference `x` names.",
        B_MOVE_FROM => "Copies fixed-size elements from `src` into equal-length slice `dst` with overlap-safe ordering.",
        B_TO_BYTES => "Builds a framed image of array or slice `a` (a varint byte count then its element region), fresh as `u8[>..]` or appended to growable `u8` array `out`.",
        B_BYTES_OF => "Returns the element region of array or slice `a` alone as a read-only `const u8[:]` view without copying.",
        B_FROM_BYTES => "Verifies untrusted image `b` and copies it into a fresh array `A` (`T[>..]`, `T[>..<]`, or `T[]`), or returns an empty array and `false`.",
        B_EMBED_SHADER => "Compiles GLSL at compile time from file `path` or stage (`\"vert\"`, `\"frag\"`, `\"comp\"`) and `source` strings into a static `const u8[:]` shader blob.",
        B_EMBED_FILE => "Reads file `path` (relative to the calling source file) at compile time into static `const u8[:]` data.",
        B_FILE => "Returns the base file name of the source file containing the call as `const u8[:]` (or of the caller when evaluated as an omitted default).",
        B_LINE => "Returns the 1-based line number of the call (or of the caller when evaluated as an omitted default).",
        B_C_FN_PTR => "Returns the C function pointer address (`u64`) of an `export` or `export raw` function.",
        B_LEN => "The element count of the array or slice.",
        B_CAP => "The capacity of the limited array (`T[..k]` or `T[..]`).",
        B_INDEX_OF => "Returns the index of the element `r` refers to in fixed-stride array `a` (proven rooted in `a`).",
        B_RANGE_INDEX => "Returns the start index in fixed-stride array `a` of contained slice `s` (0 when empty), aborting with `msg` if out of range.",
        B_CHECK_LENGTH => "Validates `n` against a data-stack reservation without changing `a`, returning `n` or aborting with `msg`.",
        B_PUSH => "Constructs element `v` in place at the end of growable array `a` and returns a reference to it.",
        B_APPEND => "Appends the elements of array, slice, or array literal `src` into growable array `a`.",
        B_POP => "Removes and returns the last element of `a`, aborting if empty.",
        B_POP_N => "Drops the last `n` elements of `a`, aborting if fewer than `n` exist.",
        B_RESIZE => "Shrinks `a` to length `n`; with `v`, grows with copies of `v` or shrinks.",
        B_CLEAR => "Empties `a`, setting its length to 0.",
        B_ALLOC_INDEX => "Allocates or reuses a slot in a `reusable` pool with `v` and returns its index. Deprecated: prefer `slot_pool<T>`.",
        B_ALLOC_REF => "Allocates or reuses a slot in a `reusable` pool with `v` and returns a reference to it. Deprecated: prefer `slot_pool<T>`.",
        B_FREE => "Marks slot `i` available for reuse in a `reusable` pool. Deprecated: prefer `slot_pool<T>`.",
        B_ALLOC_SLICE => "Allocates or reuses a default-initialized run of `n` elements in a `reusable[]` pool. Deprecated: prefer `slice_pool<T>`.",
        B_REALLOC_SLICE => "Resizes pool slice `s` to `n` elements in a `reusable[]` pool. Deprecated: prefer `slice_pool<T>`.",
        B_FREE_SLICE => "Marks slice `s` available for reuse in a `reusable[]` pool. Deprecated: prefer `slice_pool<T>`.",
        _ => "",
    }
}

fn lsp_bf_trim(s: const u8[:], lo: i64, hi: i64) -> i64, i64 {
    var a = lo;
    var b = hi;
    while a < b && s[a] == ' ' { a += 1; }
    while b > a && s[b - 1] == ' ' { b -= 1; }
    return a, b;
}

fn lsp_bf_param_span(f: LspBuiltinForm, idx: i32) -> i64, i64 {
    if idx == 0 { return f.p0_s, f.p0_e; }
    if idx == 1 { return f.p1_s, f.p1_e; }
    return f.p2_s, f.p2_e;
}

fn lsp_bf_param_name(src: const u8[:], ps: i64, pe: i64) -> i64, i64 {
    var e = pe;
    var i = ps;
    while i < pe {
        if src[i] == ':' { e = i; break; }
        i += 1;
    }
    if e - ps >= 3 && src[e - 3] == '.' && src[e - 2] == '.' && src[e - 1] == '.' {
        e -= 3;
    }
    return lsp_bf_trim(src, ps, e);
}

fn lsp_parse_one_builtin_form(src: const u8[:], lo: i64, hi: i64, prev_max: i32) -> LspBuiltinForm, bool {
    var f = LspBuiltinForm { text_s: lo, text_e: hi };
    var i = lo;
    while i < hi && src[i] != '<' && src[i] != '(' { i += 1; }
    if i == lo || i == hi { return f, false; }
    if src[i] == '<' {
        let lt = i;
        var angle: i32 = 0;
        var br:    i32 = 0;
        while i < hi {
            let ch = src[i];
            if ch == '[' { br += 1; }
            else if ch == ']' { if br > 0 { br -= 1; } }
            else if br == 0 {
                if ch == '<' { angle += 1; }
                else if ch == '>' {
                    angle -= 1;
                    if angle == 0 { i += 1; break; }
                }
            }
            i += 1;
        }
        if angle != 0 || i == hi || src[i] != '(' { return f, false; }
        f.ty_s = lt;
        f.ty_e = i;
    }
    if i >= hi || src[i] != '(' { return f, false; }
    let lp = i;
    i += 1;
    var paren: i32 = 1;
    var br2:   i32 = 0;
    var rp:    i64 = -1;
    while i < hi {
        let ch = src[i];
        if ch == '[' { br2 += 1; }
        else if ch == ']' { if br2 > 0 { br2 -= 1; } }
        else if ch == '(' { paren += 1; }
        else if ch == ')' {
            paren -= 1;
            if paren == 0 { rp = i; break; }
        }
        i += 1;
    }
    if rp < 0 { return f, false; }
    let is_s, is_e = lsp_bf_trim(src, lp + 1, rp);
    if is_s < is_e {
        var start = is_s;
        var pa: i32 = 0;
        var ba: i32 = 0;
        var aa: i32 = 0;
        var j = is_s;
        while j <= is_e {
            var split = j == is_e;
            if !split {
                let ch = src[j];
                if ch == '[' { ba += 1; }
                else if ch == ']' { if ba > 0 { ba -= 1; } }
                else if ch == '(' { pa += 1; }
                else if ch == ')' { if pa > 0 { pa -= 1; } }
                else if ch == '<' && ba == 0 { aa += 1; }
                else if ch == '>' && ba == 0 && !(j > is_s && src[j - 1] == '-') && aa > 0 { aa -= 1; }
                else if ch == ',' && ba == 0 && pa == 0 && aa == 0 { split = true; }
            }
            if split {
                let ps, pe = lsp_bf_trim(src, start, j);
                if ps >= pe || f.nparams >= 3 { return f, false; }
                if f.nparams == 0 { f.p0_s = ps; f.p0_e = pe; }
                else if f.nparams == 1 { f.p1_s = ps; f.p1_e = pe; }
                else { f.p2_s = ps; f.p2_e = pe; }
                if pe - ps >= 3 && src[pe - 3] == '.' && src[pe - 2] == '.' && src[pe - 1] == '.' {
                    f.variadic = true;
                }
                f.nparams += 1;
                start = j + 1;
            }
            j += 1;
        }
    }
    if rp + 4 < hi && src[rp + 1] == ' ' && src[rp + 2] == '-' && src[rp + 3] == '>' && src[rp + 4] == ' ' {
        let rs, re = lsp_bf_trim(src, rp + 5, hi);
        f.ret_s = rs;
        f.ret_e = re;
    }
    if f.variadic {
        f.minargs = if prev_max >= f.nparams - 1 { f.nparams } else { f.nparams - 1 };
        f.maxargs = 99;
    } else {
        f.minargs = f.nparams;
        f.maxargs = f.nparams;
    }
    return f, true;
}

fn lsp_parse_builtin_forms(k: i8) -> LspBuiltinForms {
    var out = LspBuiltinForms {};
    let s = lsp_builtin_forms_str(k);
    if s.len == 0 { return out; }
    var prev_max: i32 = -1;
    var pos:      i64 = 0;
    while pos <= s.len && out.nforms < 2 {
        var end = pos;
        while end < s.len && s[end] != '\n' { end += 1; }
        let f, ok = lsp_parse_one_builtin_form(s, pos, end, prev_max);
        if !ok { break; }
        prev_max = f.maxargs;
        if out.nforms == 0 { out.f0 = f; } else { out.f1 = f; }
        out.nforms += 1;
        if end >= s.len { break; }
        pos = end + 1;
    }
    return out;
}

fn lsp_match_builtin_form(fs: LspBuiltinForms, nargs: i32) -> i32 {
    if fs.nforms >= 1 && nargs >= fs.f0.minargs && nargs <= fs.f0.maxargs { return 0; }
    if fs.nforms >= 2 && nargs >= fs.f1.minargs && nargs <= fs.f1.maxargs { return 1; }
    return -1;
}

fn lsp_append_builtin_header(out: u8[>..]&, k: i8) {
    let m = comp_builtin_meta(k);
    if (m.flags & BF_PROPERTY) != 0 {
        out.append("builtin .");
        out.append(lsp_builtin_name(k));
        out.append(": i64");
        return;
    }
    let s = lsp_builtin_forms_str(k);
    let fs = lsp_parse_builtin_forms(k);
    if fs.nforms >= 1 {
        out.append("builtin fn ");
        out.append(s[fs.f0.text_s..fs.f0.text_e]);
    }
    if fs.nforms >= 2 {
        out.append("\nbuiltin fn ");
        out.append(s[fs.f1.text_s..fs.f1.text_e]);
    }
}

fn lsp_append_builtin_completion_detail(out: u8[>..]&, k: i8) {
    let m = comp_builtin_meta(k);
    if (m.flags & BF_PROPERTY) != 0 {
        out.append("builtin .");
        out.append(lsp_builtin_name(k));
        out.append(": i64");
        return;
    }
    let s = lsp_builtin_forms_str(k);
    let fs = lsp_parse_builtin_forms(k);
    if fs.nforms >= 1 {
        out.append("builtin fn ");
        out.append(s[fs.f0.text_s..fs.f0.text_e]);
    } else {
        out.append("builtin");
    }
}
