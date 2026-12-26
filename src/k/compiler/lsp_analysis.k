// Pure-K LSP — compact per-root snapshot pools and pre-typecheck source indexer
// (`src/lsp_analysis.h`).

import os;
import strutil;
import fsutil;
import .token;
import .ast;
import .builtins;
import .program;
import .resolve;
import .clone;
import .tc_state;
import .tc_types;
import .lsp_builtins;
import lsp_rpc;
import lsp_features;
import lsp_io;

var g_lsp_exe:         u8[>..] = [];
var g_lsp_extra_sdirs: u8[>..] = [];
var g_lsp_capture_mode = false;
var g_lsp_captured_nul: u8[>..] = [];

fn lsp_host_now_ms() -> i64 {
    clock_ns() / 1000000
}

fn lsp_host_send(json_body: const u8[:]) {
    if g_lsp_capture_mode {
        g_lsp_captured_nul.append(json_body);
        g_lsp_captured_nul.push(0);
    } else {
        lsp_io_send_stdout(json_body);
    }
}

fn lsp_host_set_cancel_active(active: i64) {
    lsp_io_set_cancel_active(active);
}

fn lsp_host_ext_call(op: i64, a: const u8[:], b: const u8[:], reply_out: u8[>..]&) -> i64 {
    lsp_io_ext_call(op, a, b, reply_out)
}

fn lsp_host_stdlib_dirs(stdlib: const u8[:], out: u8[>..]&) {
    out.clear();
    fs_stdlib_dirs(stdlib, g_lsp_exe[..], g_lsp_extra_sdirs[..], out);
}

// Writes CanonicalPath(path) into `canon_out` and PathKey(path) into `key_out`.
fn lsp_host_canon_and_key(path: const u8[:], canon_out: u8[>..]&, key_out: u8[>..]&) {
    canon_out.clear();
    key_out.clear();
    fs_abs_path(path, canon_out);
    if fs_is_win() {
        for i in 0..canon_out.len { key_out.push(sh_to_lower(canon_out[i])); }
    } else {
        key_out.append(canon_out[..]);
    }
}

// Occurrence kinds (matching src/lsp_analysis.h Occurrence::Kind)
const LO_IDENT:   u8 = 0;
const LO_DOT:     u8 = 1;
const LO_TYPE:    u8 = 2;
const LO_INIT:    u8 = 3;
const LO_FN:      u8 = 4;
const LO_STRUCT:  u8 = 5;
const LO_ENUM:    u8 = 6;
const LO_ALIAS:   u8 = 7;
const LO_GLOBAL:  u8 = 8;
const LO_LOCAL:   u8 = 9;
const LO_FIELD:   u8 = 10;
const LO_VARIANT: u8 = 11;
const LO_PARAM:   u8 = 12;
const LO_GENERIC: u8 = 13;
const LO_BINDER:  u8 = 14;

// LSP SymbolKind
const LSK_NAMESPACE:     u8 = 3;
const LSK_FIELD:         u8 = 8;
const LSK_ENUM:          u8 = 10;
const LSK_FUNCTION:      u8 = 12;
const LSK_VARIABLE:      u8 = 13;
const LSK_CONSTANT:      u8 = 14;
const LSK_ENUMMEMBER:    u8 = 22;
const LSK_STRUCT:        u8 = 23;
const LSK_TYPEPARAMETER: u8 = 26;

// LSP SemanticToken types & modifiers
const LST_NAMESPACE:     i8 = 0;
const LST_TYPE:          i8 = 1;
const LST_STRUCT:        i8 = 2;
const LST_ENUM:          i8 = 3;
const LST_ENUMMEMBER:    i8 = 4;
const LST_TYPEPARAMETER: i8 = 5;
const LST_PARAMETER:     i8 = 6;
const LST_VARIABLE:      i8 = 7;
const LST_PROPERTY:      i8 = 8;
const LST_FUNCTION:      i8 = 9;
const LST_METHOD:        i8 = 10;

const LSM_DECLARATION:    u8 = 1;
const LSM_READONLY:       u8 = 2;
const LSM_DEFAULTLIBRARY: u8 = 4;

// LSP CompletionItemKind
const LCK_METHOD:        u8 = 2;
const LCK_FUNCTION:      u8 = 3;
const LCK_FIELD:         u8 = 5;
const LCK_VARIABLE:      u8 = 6;
const LCK_MODULE:        u8 = 9;
const LCK_PROPERTY:      u8 = 10;
const LCK_ENUM:          u8 = 13;
const LCK_KEYWORD:       u8 = 14;
const LCK_ENUMMEMBER:    u8 = 20;
const LCK_CONSTANT:      u8 = 21;
const LCK_STRUCT:        u8 = 22;
const LCK_TYPEPARAMETER: u8 = 25;

// LSP InlayHintKind
const LIH_TYPE:      u8 = 1;
const LIH_PARAMETER: u8 = 2;

// ============================================================================
// Compact Per-Root Snapshot Flat Pools (`g_ls_*`)
// ============================================================================

struct LspStr {
    off: u32 = 0,
    len: u32 = 0,
}

struct LspPlace {
    fileidx: i32 = -1,
    start:   u32 = 0,
    len:     u32 = 0,
}

struct LspOcc {
    kind:           u8     = 0,
    callee:         bool   = false,
    is_decl:        bool   = false,
    is_var:         bool   = false,
    is_builtin_use: bool   = false,
    sem_type:       i8     = -1,
    sem_mods:       u8     = 0,
    start:          u32    = 0,
    len:            u32    = 0,
    name:           LspStr = LspStr {},
    def_file:       i32    = -1,
    def_start:      u32    = 0,
    def_len:        u32    = 0,
    hover_hdr:      LspStr = LspStr {},
    hover_extra:    LspStr = LspStr {},
    hover_doc:      LspStr = LspStr {},
}

struct LspSig {
    label:      LspStr = LspStr {},
    doc:        LspStr = LspStr {},
    params_off: u32    = 0,
    params_len: u16    = 0,
    minargs:    i16    = 0,
    maxargs:    i16    = 0,
    variadic:   bool   = false,
    is_builtin: bool   = false,
}

struct LspCall {
    start:        u32  = 0,
    end:          u32  = 0,
    ufcs:         bool = false,
    written_args: u16  = 0,
    sigs_off:     u32  = 0,
    sigs_len:     u16  = 0,
    active_sig:   i16  = 0,
    builtin_base: i16  = -1,
    dyn_builtin:  bool = false,
}

struct LspSpan {
    start:     u32 = 0,
    end:       u32 = 0,
    mem_group: i32 = -1, // Index into g_ls_type_mems (-1 = unknown/untyped)
}

struct LspDSym {
    name:      LspStr = LspStr {},
    kind:      u8     = 0,
    start:     u32    = 0,
    end:       u32    = 0,
    sel_start: u32    = 0,
    sel_len:   u32    = 0,
    has_sel:   bool   = false,
    parent:    i32    = -1, // Index within same file's dsyms slice (-1 = top-level)
}

struct LspWSym {
    name:    LspStr = LspStr {},
    ns:      LspStr = LspStr {},
    kind:    u8     = 0,
    fileidx: i32    = -1,
    start:   u32    = 0,
    len:     u32    = 0,
}

struct LspFnExt {
    fileidx:    i32    = -1,
    start:      u32    = 0,
    end:        u32    = 0,
    name_start: u32    = 0,
    name_len:   u32    = 0,
    has_name:   bool   = false,
    name:       LspStr = LspStr {},
    header:     LspStr = LspStr {},
}

struct LspInlayHint {
    offset:    u32    = 0,
    label:     LspStr = LspStr {},
    kind:      u8     = LIH_TYPE,
    pad_right: bool   = false,
}

struct LspCodeLens {
    start:         u32    = 0,
    len:           u32    = 0,
    qname:         LspStr = LspStr {},
    is_main:       bool   = false,
    is_gen:        bool   = false,
    is_checkfree:  bool   = false,
    is_abortfree:  bool   = false,
    is_total:      bool   = false,
    is_nowrap:     bool   = false,
    is_may_abort:  bool   = false,
    is_pure:       bool   = false,
    is_spec:       bool   = false,
    is_proof:      bool   = false,
    is_opaque:     bool   = false,
    is_broadcast:  bool   = false,
    contracts_len: u32    = 0,
    lines_off:     u32    = 0,
    lines_len:     u32    = 0,
}

struct LspImportRec {
    fileidx: i32    = -1,
    start:   u32    = 0,
    end:     u32    = 0,
    key:     LspStr = LspStr {},
    uri:     LspStr = LspStr {},
}

struct LspScopeEntry {
    scope_start: u32    = 0,
    scope_end:   u32    = 0,
    avail_from:  u32    = 0,
    kind:        u8     = LCK_VARIABLE,
    label:       LspStr = LspStr {},
    detail:      LspStr = LspStr {},
    doc:         LspStr = LspStr {},
    fn_ns:       LspStr = LspStr {}, // Non-empty for enclosing function markers (label empty)
}

struct LspCompItem {
    label:  LspStr = LspStr {},
    ns:     LspStr = LspStr {}, // Used by ns_decls
    detail: LspStr = LspStr {},
    doc:    LspStr = LspStr {},
    kind:   u8     = LCK_VARIABLE,
    group:  u8     = 0,
}

struct LspTypeMem {
    items_off: u32 = 0,
    items_len: u32 = 0,
}

struct LspNsAliasRec {
    fileidx: i32    = -1,
    alias:   LspStr = LspStr {},
    target:  LspStr = LspStr {},
}

struct LspFile {
    fileidx:     i32    = 0,
    uri:         LspStr = LspStr {},
    path:        LspStr = LspStr {},
    key:         LspStr = LspStr {},
    text:        LspStr = LspStr {},
    filens:      LspStr = LspStr {},
    lstarts_off: u32    = 0,
    lstarts_len: u32    = 0,
    occs_off:    u32    = 0,
    occs_len:    u32    = 0,
    calls_off:   u32    = 0,
    calls_len:   u32    = 0,
    spans_off:   u32    = 0,
    spans_len:   u32    = 0,
    folds_off:   u32    = 0,
    folds_len:   u32    = 0,
    dsyms_off:   u32    = 0,
    dsyms_len:   u32    = 0,
    ihints_off:  u32    = 0,
    ihints_len:  u32    = 0,
    clenses_off: u32    = 0,
    clenses_len: u32    = 0,
    scopes_off:  u32    = 0,
    scopes_len:  u32    = 0,
}

struct LspSnap {
    alive:           bool = false,
    parsed:          bool = false,
    files_off:       u32  = 0,
    files_len:       u32  = 0,
    wsyms_off:       u32  = 0,
    wsyms_len:       u32  = 0,
    fn_exts_off:     u32  = 0,
    fn_exts_len:     u32  = 0,
    imports_off:     u32  = 0,
    imports_len:     u32  = 0,
    ns_decls_off:    u32  = 0,
    ns_decls_len:    u32  = 0,
    ns_aliases_off:  u32  = 0,
    ns_aliases_len:  u32  = 0,
    all_fields_off:  u32  = 0,
    all_fields_len:  u32  = 0,
    all_methods_off: u32  = 0,
    all_methods_len: u32  = 0,
}

// Persistent snapshot pools (live across LSP queries; reset when 0 active snapshots)
var g_ls_text:       u8[>..<]            = [];
var g_ls_snaps:      LspSnap[>..<]       = [];
var g_ls_files:      LspFile[>..<]       = [];
var g_ls_lstarts:    i64[>..<]           = [];
var g_ls_occs:       LspOcc[>..<]        = [];
var g_ls_calls:      LspCall[>..<]       = [];
var g_ls_sigs:       LspSig[>..<]        = [];
var g_ls_sig_params: LspStr[>..<]        = [];
var g_ls_spans:      LspSpan[>..<]       = [];
var g_ls_folds:      i64[>..<]           = [];
var g_ls_dsyms:      LspDSym[>..<]       = [];
var g_ls_wsyms:      LspWSym[>..<]       = [];
var g_ls_fn_exts:    LspFnExt[>..<]      = [];
var g_ls_ihints:     LspInlayHint[>..<]  = [];
var g_ls_clenses:    LspCodeLens[>..<]   = [];
var g_ls_cl_lines:   LspStr[>..<]        = [];
var g_ls_imports:    LspImportRec[>..<]  = [];
var g_ls_scopes:     LspScopeEntry[>..<] = [];
var g_ls_ns_decls:   LspCompItem[>..<]   = [];
var g_ls_ns_aliases: LspNsAliasRec[>..<] = [];
var g_ls_type_mems:  LspTypeMem[>..<]    = [];
var g_ls_mem_items:  LspCompItem[>..<]   = [];
var g_ls_all_fields: LspCompItem[>..<]   = [];
var g_ls_all_meths:  LspCompItem[>..<]   = [];

fn lsp_pools_clear_all() {
    g_ls_text.clear();
    g_ls_snaps.clear();
    g_ls_files.clear();
    g_ls_lstarts.clear();
    g_ls_occs.clear();
    g_ls_calls.clear();
    g_ls_sigs.clear();
    g_ls_sig_params.clear();
    g_ls_spans.clear();
    g_ls_folds.clear();
    g_ls_dsyms.clear();
    g_ls_wsyms.clear();
    g_ls_fn_exts.clear();
    g_ls_ihints.clear();
    g_ls_clenses.clear();
    g_ls_cl_lines.clear();
    g_ls_imports.clear();
    g_ls_scopes.clear();
    g_ls_ns_decls.clear();
    g_ls_ns_aliases.clear();
    g_ls_type_mems.clear();
    g_ls_mem_items.clear();
    g_ls_all_fields.clear();
    g_ls_all_meths.clear();
}

fn lsp_str_add(s: const u8[:]) -> LspStr {
    if s.len == 0 { return LspStr {}; }
    let off = g_ls_text.len as u32;
    g_ls_text.append(s);
    return LspStr { off: off, len: s.len as u32 };
}

fn lsp_str(sp: LspStr) -> const u8[:] {
    if sp.len == 0 { return ""; }
    let o = sp.off as i64;
    let e = o + sp.len;
    if o < 0 || e > g_ls_text.len { return ""; }
    return g_ls_text[o..e];
}

fn lsp_str_eq(a: LspStr, b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    if a.len == 0 { return true; }
    return sh_bytes_eq(lsp_str(a), b);
}

fn lsp_str_eq_sp(a: LspStr, b: LspStr) -> bool {
    if a.len != b.len { return false; }
    if a.len == 0 { return true; }
    return sh_bytes_eq(lsp_str(a), lsp_str(b));
}

// ============================================================================
// Text, Path, and Identifier Helpers
// ============================================================================

fn lsp_leaf_of(s: const u8[:]) -> const u8[:] {
    var i = s.len;
    while i >= 2 {
        if s[i - 2] == ':' && s[i - 1] == ':' { return s[i..s.len]; }
        i -= 1;
    }
    return s;
}

fn lsp_global_leaf_of(s: const u8[:]) -> const u8[:] {
    if s.len >= 2 && s[0] == ':' && s[1] == ':' { return s[2..s.len]; }
    return s;
}

fn lsp_normalize_path_into(path: const u8[:], out: u8[>..]&) {
    // Normalize slashes and collapse `.` / `..` segments cleanly.
    var p: u8[>..] = [];
    var i: i64     = 0;
    while i < path.len {
        let c = path[i];
        p.push(if c == '\\' { '/' } else { c });
        i += 1;
    }
    let abs = p.len > 0 && p[0] == '/';
    let has_drive = p.len >= 2 && sh_is_alpha(p[0]) && p[1] == ':';
    var seg_s: i64[>..] = [];
    var seg_e: i64[>..] = [];
    var pos:   i64      = 0;
    if has_drive {
        pos = 2;
        if pos < p.len && p[pos] == '/' { pos += 1; }
    }
    while pos < p.len {
        while pos < p.len && p[pos] == '/' { pos += 1; }
        if pos >= p.len { break; }
        var end = pos;
        while end < p.len && p[end] != '/' { end += 1; }
        let seg = p[pos..end];
        if seg.len == 1 && seg[0] == '.' {
            // drop
        } else if seg.len == 2 && seg[0] == '.' && seg[1] == '.' {
            if seg_s.len > 0 {
                let ps = seg_s[seg_s.len - 1];
                let pe = seg_e[seg_e.len - 1];
                if !(pe - ps == 2 && p[ps] == '.' && p[ps + 1] == '.') {
                    seg_s.pop();
                    seg_e.pop();
                } else if !abs && !has_drive {
                    seg_s.push(pos);
                    seg_e.push(end);
                }
            } else if !abs && !has_drive {
                seg_s.push(pos);
                seg_e.push(end);
            }
        } else {
            seg_s.push(pos);
            seg_e.push(end);
        }
        pos = end;
    }
    if has_drive {
        out.push(sh_to_lower(p[0]));
        out.push(':');
        out.push('/');
    } else if abs {
        out.push('/');
    }
    var si: i64 = 0;
    while si < seg_s.len {
        if si > 0 { out.push('/'); }
        out.append(p[seg_s[si]..seg_e[si]]);
        si += 1;
    }
}

fn lsp_offset_of(text: const u8[:], starts: const i64[:], line: u32, col: u32) -> i64 {
    if line == 0 { return -1; }
    let li = (line as i64) - 1;
    if li < 0 || li >= starts.len { return -1; }
    let ls, le = sh_lsp_line_bounds(text, starts, li);
    let c = if col > 0 { (col as i64) - 1 } else { 0 };
    var off = ls + c;
    if off > le { off = le; }
    return off;
}

fn lsp_offset_of_pos(text: const u8[:], starts: const i64[:], line: i64, ch: i64, utf8_mode: bool) -> i64 {
    if starts.len == 0 { return 0; }
    if line < 0 { return 0; }
    if line >= starts.len { return text.len; }
    let ls, le = sh_lsp_line_bounds(text, starts, line);
    let bcol = sh_lsp_byte_col(text[ls..le], ch, utf8_mode);
    return ls + bcol;
}

fn lsp_file_line_starts(f: LspFile) -> const i64[:] {
    let o = f.lstarts_off as i64;
    let e = o + f.lstarts_len;
    return g_ls_lstarts[o..e];
}

// Skips whitespace, line comments, block comments, string/char literals forward from `pos`.
fn lsp_skip_ws_and_comments(text: const u8[:], pos_in: i64, lim: i64) -> i64 {
    var i = pos_in;
    while i < lim {
        let c = text[i];
        if c == ' ' || c == '\t' || c == '\r' || c == '\n' {
            i += 1;
        } else if i + 1 < lim && c == '/' && text[i + 1] == '/' {
            i += 2;
            while i < lim && text[i] != '\n' { i += 1; }
        } else if i + 1 < lim && c == '/' && text[i + 1] == '*' {
            var nest: i32 = 1;
            i += 2;
            while i + 1 < lim && nest > 0 {
                if text[i] == '/' && text[i + 1] == '*' { nest += 1; i += 2; }
                else if text[i] == '*' && text[i + 1] == '/' { nest -= 1; i += 2; }
                else { i += 1; }
            }
        } else {
            break;
        }
    }
    return i;
}

// Scans forward in `text[from..lim]` skipping comments & strings to find the first
// exact identifier token matching `target` (optionally requiring a keyword like
// `fn`/`struct`/`enum`/`type` to be passed first).
fn lsp_scan_ident_in(text: const u8[:], from: i64, lim_in: i64, target: const u8[:], after_kw: const u8[:] = "") -> i64 {
    if target.len == 0 || from < 0 || from >= text.len { return -1; }
    var lim = lim_in;
    if lim <= from || lim > text.len { lim = text.len; }
    var saw_kw = after_kw.len == 0;
    var i = from;
    while i < lim {
        i = lsp_skip_ws_and_comments(text, i, lim);
        if i >= lim { break; }
        let c = text[i];
        if i + 2 < lim && c == '"' && text[i + 1] == '"' && text[i + 2] == '"' {
            i += 3;
            while i + 2 < lim {
                if text[i] == '"' && text[i + 1] == '"' && text[i + 2] == '"' { i += 3; break; }
                i += 1;
            }
            continue;
        }
        if c == '"' || c == '\'' {
            let q = c;
            i += 1;
            while i < lim && text[i] != q {
                if text[i] == '\\' && i + 1 < lim { i += 2; } else { i += 1; }
            }
            if i < lim { i += 1; }
            continue;
        }
        if sh_is_ident_start(c) {
            let s = i;
            i += 1;
            while i < lim && sh_is_ident_cont(text[i]) { i += 1; }
            let tok = text[s..i];
            if !saw_kw {
                if sh_bytes_eq(tok, after_kw) ||
                   (sh_bytes_eq(after_kw, "fn") && sh_bytes_eq(tok, "thread_fn")) ||
                   (sh_bytes_eq(after_kw, "struct") && sh_bytes_eq(tok, "decorator")) {
                    saw_kw = true;
                }
            } else if sh_bytes_eq(tok, target) {
                return s;
            }
            continue;
        }
        i += 1;
    }
    return -1;
}

// Scans backward from `before` across whitespace/comments for `sep` (`:` or `=>`),
// then backward across whitespace/comments for an identifier equal to `target`.
fn lsp_scan_ident_before_sep(text: const u8[:], before: i64, sep0: u8, sep1: u8, target: const u8[:]) -> i64 {
    if target.len == 0 || before <= 0 || before > text.len { return -1; }
    var i = before;
    // Skip whitespace backward
    while i > 0 && (text[i - 1] == ' ' || text[i - 1] == '\t' || text[i - 1] == '\r' || text[i - 1] == '\n') {
        i -= 1;
    }
    // Check separator
    if sep1 != 0 {
        if i < 2 || text[i - 2] != sep0 || text[i - 1] != sep1 { return -1; }
        i -= 2;
    } else {
        if i < 1 || text[i - 1] != sep0 { return -1; }
        i -= 1;
    }
    while i > 0 && (text[i - 1] == ' ' || text[i - 1] == '\t' || text[i - 1] == '\r' || text[i - 1] == '\n') {
        i -= 1;
    }
    let e = i;
    while i > 0 && sh_is_ident_cont(text[i - 1]) { i -= 1; }
    if e - i == target.len && sh_bytes_eq(text[i..e], target) { return i; }
    return -1;
}

// ============================================================================
// Temporary Pre-TC Source Index (`g_lb_*`, cleared right after finalization)
// ============================================================================

struct LspBuildFile {
    fileidx:     i32     = 0,
    src_sp:      AstSpan = AstSpan {},
    uri:         LspStr  = LspStr {},
    path:        LspStr  = LspStr {},
    key:         LspStr  = LspStr {},
    lstarts_off: u32     = 0,
    lstarts_len: u32     = 0,
    occs_off:    u32     = 0,
    occs_len:    u32     = 0,
    calls_off:   u32     = 0,
    calls_len:   u32     = 0,
    spans_off:   u32     = 0,
    spans_len:   u32     = 0,
    folds_off:   u32     = 0,
    folds_len:   u32     = 0,
    scopes_off:  u32     = 0,
    scopes_len:  u32     = 0,
}

struct LspRawOcc {
    kind:     u8      = 0,
    fileidx:  i32     = 0,
    start:    u32     = 0,
    len:      u32     = 0,
    name:     AstSpan = AstSpan {},
    nid:      u32     = NO_ID,  // IDENT, DOT, INIT, GLOBAL, LOCAL, BINDER
    tid:      u32     = NO_ID,  // TYPE
    decl_id:  u32     = NO_ID,  // FN(fn_id), STRUCT(st_id), ENUM/VARIANT(en_id), ALIAS(al_id), PARAM(fn_id), FIELD(field_idx)
    sub_id:   u32     = NO_ID,  // VARIANT(var_idx), PARAM(param_idx), GENERIC(gparam_idx)
    index:    i32     = 0,      // GLOBAL/LOCAL/INIT/BINDER index
    callee:   bool    = false,
    is_var:   bool    = false,
    call_nid: u32     = NO_ID, // For callee IDENT/DOT: enclosing NK_CALL NodeId
}

struct LspRawCall {
    fileidx:      i32 = 0,
    start:        u32 = 0,
    end:          u32 = 0,
    call_nid:     u32 = NO_ID,
    written_args: u16 = 0,
}

struct LspRawSpan {
    fileidx: i32  = 0,
    start:   u32  = 0,
    end:     u32  = 0,
    nid:     u32  = NO_ID,
    is_fold: bool = false,
}

struct LspRawScope {
    fileidx:     i32     = 0,
    scope_start: u32     = 0,
    scope_end:   u32     = 0,
    avail_from:  u32     = 0,
    kind:        u8      = LCK_VARIABLE,
    label:       AstSpan = AstSpan {},
    detail:      AstSpan = AstSpan {},
    doc:         AstSpan = AstSpan {},
    fn_ns:       AstSpan = AstSpan {},
}

struct LspFunValMap {
    body_nid: u32 = NO_ID,
    fv_nid:   u32 = NO_ID,
}

struct LspCloneLink {
    clone_nid: u32  = NO_ID,
    exemplar:  bool = false,
    next:      i32  = -1,
}

struct LspRawFnExt {
    fn_id:      u32  = NO_ID,
    fndecl_nid: u32  = NO_ID,
    fileidx:    i32  = -1,
    start:      u32  = 0,
    end:        u32  = 0,
    name_start: u32  = 0,
    name_len:   u32  = 0,
    has_name:   bool = false,
}

var g_lb_indexed:     bool               = false;
var g_lb_files:       LspBuildFile[>..<] = [];
var g_lb_lstarts:     i64[>..<]          = [];
var g_lb_occs:        LspRawOcc[>..<]    = [];
var g_lb_calls:       LspRawCall[>..<]   = [];
var g_lb_spans:       LspRawSpan[>..<]   = [];
var g_lb_scopes:      LspRawScope[>..<]  = [];
var g_lb_funvals:     LspFunValMap[>..<] = [];
var g_lb_fn_exts:     LspRawFnExt[>..<]  = [];
var g_lb_clone_head:  i32[>..<]          = [];
var g_lb_clone_tail:  i32[>..<]          = [];
var g_lb_clones:      LspCloneLink[>..<] = [];
var g_lb_mark_seen:   u8[>..<]           = [];   // Indexed by clone NodeId (bit 1 = normal, bit 2 = exemplar)
var g_lb_def_place:   LspPlace[>..<]     = [];   // Indexed by VarId
var g_lb_var_decl:    u32[>..<]          = [];   // Indexed by VarId -> orig VarDecl NodeId
var g_lb_pat_enum:    u32[>..<]          = [];   // Indexed by orig NodeId
var g_lb_pat_vi:      u32[>..<]          = [];   // Indexed by orig NodeId
var g_lb_node_start:  i64[>..<]          = [];   // Indexed by orig NodeId (pre-TC earliest token offset)
var g_lb_node_end:    i64[>..<]          = [];   // Indexed by orig NodeId
var g_lb_tmp:         u8[>..<]           = [];
var g_lb_tmp2:        u8[>..<]           = [];
var g_lb_tmp3:        u8[>..<]           = [];
var g_lb_canon_cb_id: i64                = 0;

fn lsp_build_reset() {
    g_lb_indexed = false;
    g_lb_files.clear();
    g_lb_lstarts.clear();
    g_lb_occs.clear();
    g_lb_calls.clear();
    g_lb_spans.clear();
    g_lb_scopes.clear();
    g_lb_funvals.clear();
    g_lb_fn_exts.clear();
    g_lb_clone_head.clear();
    g_lb_clone_tail.clear();
    g_lb_clones.clear();
    g_lb_mark_seen.clear();
    g_lb_def_place.clear();
    g_lb_var_decl.clear();
    g_lb_pat_enum.clear();
    g_lb_pat_vi.clear();
    g_lb_node_start.clear();
    g_lb_node_end.clear();
}

fn lsp_lb_src(fileidx: i32) -> const u8[:] {
    if fileidx < 0 || fileidx >= g_lb_files.len { return ""; }
    return ast_str(g_lb_files[fileidx as i64].src_sp);
}

fn lsp_lb_starts(fileidx: i32) -> const i64[:] {
    let bf = g_lb_files[fileidx as i64];
    let o = bf.lstarts_off as i64;
    let e = o + bf.lstarts_len;
    return g_lb_lstarts[o..e];
}

fn lsp_lb_offset_of(fileidx: i32, line: u32, col: u32) -> i64 {
    if fileidx < 0 || fileidx >= g_lb_files.len || line == 0 { return -1; }
    return lsp_offset_of(lsp_lb_src(fileidx), lsp_lb_starts(fileidx), line, col);
}

fn lsp_lb_extent_in(fileidx: i32, line: u32, col: u32, end_line: u32, end_col: u32) -> i64, i64 {
    let s = lsp_lb_offset_of(fileidx, line, col);
    if s < 0 { return -1, -1; }
    var e = s;
    if end_line > 0 {
        let eo = lsp_lb_offset_of(fileidx, end_line, end_col);
        if eo > e { e = eo; }
    }
    return s, e;
}

fn lsp_lb_place_of_line(fileidx: i32, line: u32, col: u32, name_len: u32) -> LspPlace {
    let off = lsp_lb_offset_of(fileidx, line, col);
    if off < 0 { return LspPlace {}; }
    var l = name_len;
    if l == 0 {
        let nl = sh_lsp_name_length_at(lsp_lb_src(fileidx), off);
        l = if nl > 0 { nl as u32 } else { 1 };
    }
    return LspPlace { fileidx: fileidx, start: off as u32, len: l };
}

fn lsp_lb_place_of_decl(fileidx: i32, line: u32, col: u32, end_line: u32, end_col: u32,
                        name: const u8[:], after_kw: const u8[:]) -> LspPlace {
    if fileidx < 0 || fileidx >= g_lb_files.len || name.len == 0 { return LspPlace {}; }
    let s, e = lsp_lb_extent_in(fileidx, line, col, end_line, end_col);
    if s < 0 { return LspPlace {}; }
    let src = lsp_lb_src(fileidx);
    let lim = if e > s { e } else { src.len };
    let off = lsp_scan_ident_in(src, s, lim, name, after_kw);
    if off >= 0 {
        return LspPlace { fileidx: fileidx, start: off as u32, len: name.len as u32 };
    }
    return lsp_lb_place_of_line(fileidx, line, col, name.len as u32);
}

fn lsp_lb_place_of_fn(fn_id: u32) -> LspPlace {
    let sf = g_ast_fns[fn_id as i64];
    let nm = if (sf.flags & FNF_ASYNC_MAIN) != 0 { "main" } else { ast_str(sf.name) };
    return lsp_lb_place_of_decl(sf.fileidx, sf.line, sf.col, sf.end_line, sf.end_col, nm, "fn");
}

fn lsp_lb_place_of_struct(st_id: u32) -> LspPlace {
    let st = g_ast_structs[st_id as i64];
    return lsp_lb_place_of_decl(st.fileidx, st.line, st.col, st.end_line, st.end_col, ast_str(st.name), "struct");
}

fn lsp_lb_place_of_enum(en_id: u32) -> LspPlace {
    let en = g_ast_enums[en_id as i64];
    return lsp_lb_place_of_decl(en.fileidx, en.line, en.col, en.end_line, en.end_col, ast_str(en.name), "enum");
}

fn lsp_lb_place_of_alias(al_id: u32) -> LspPlace {
    let al = g_ast_aliases[al_id as i64];
    return lsp_lb_place_of_decl(al.fileidx, al.line, al.col, al.end_line, al.end_col, ast_str(al.name), "type");
}

fn lsp_lb_place_of_vardecl_name(nid: u32, idx: i32) -> LspPlace {
    let n = g_ast_nodes[nid as i64];
    let vd = g_ast_vardecls[n.b as i64];
    if idx < 0 || (idx as u32) >= vd.names_len || n.fileidx < 0 || n.fileidx >= g_lb_files.len {
        return LspPlace {};
    }
    let s, e = lsp_lb_extent_in(n.fileidx, n.line, n.col, n.end_line, n.end_col);
    if s < 0 { return LspPlace {}; }
    let src = lsp_lb_src(n.fileidx);
    let lim = if e > s { e } else { src.len };
    let kw = if (n.flags & NF_FLAG2) != 0 { "const" } else if (n.flags & NF_FLAG1) != 0 { "var" } else { "let" };
    var cur = s;
    var i: i32 = 0;
    while i <= idx {
        let nm = ast_str(g_ast_spans[(vd.names_off + (i as u32)) as i64]);
        let found = lsp_scan_ident_in(src, cur, lim, nm, if i == 0 { kw } else { "" });
        if found < 0 { return LspPlace {}; }
        if i == idx {
            return LspPlace { fileidx: n.fileidx, start: found as u32, len: nm.len as u32 };
        }
        cur = found + nm.len;
        i += 1;
    }
    return LspPlace {};
}

fn lsp_lb_place_of_for_var(nid: u32, is_idx: bool) -> LspPlace {
    let n = g_ast_nodes[nid as i64];
    let fd = g_ast_fors[n.b as i64];
    if n.fileidx < 0 || n.fileidx >= g_lb_files.len { return LspPlace {}; }
    let s, e = lsp_lb_extent_in(n.fileidx, n.line, n.col, n.end_line, n.end_col);
    if s < 0 { return LspPlace {}; }
    let src = lsp_lb_src(n.fileidx);
    let lim = if e > s { e } else { src.len };
    let vnm = ast_str(fd.var_name);
    let p0 = lsp_scan_ident_in(src, s, lim, vnm, "for");
    if !is_idx {
        if p0 < 0 { return LspPlace {}; }
        return LspPlace { fileidx: n.fileidx, start: p0 as u32, len: vnm.len as u32 };
    }
    let inm = ast_str(fd.idx_name);
    if inm.len == 0 || p0 < 0 { return LspPlace {}; }
    let p1 = lsp_scan_ident_in(src, p0 + vnm.len, lim, inm, "");
    if p1 < 0 { return LspPlace {}; }
    return LspPlace { fileidx: n.fileidx, start: p1 as u32, len: inm.len as u32 };
}

fn lsp_lb_place_of_arm_binder(fileidx: i32, arm: AstMatchArm) -> LspPlace {
    if arm.binder.len == 0 || arm.body == NO_ID || fileidx < 0 || fileidx >= g_lb_files.len {
        return LspPlace {};
    }
    let bn = g_ast_nodes[arm.body as i64];
    let bs = if arm.body < g_lb_node_start.len && g_lb_node_start[arm.body as i64] >= 0 {
        g_lb_node_start[arm.body as i64]
    } else {
        lsp_lb_offset_of(fileidx, bn.line, bn.col)
    };
    if bs < 0 { return LspPlace {}; }
    let src = lsp_lb_src(fileidx);
    let bnm = ast_str(arm.binder);
    let off = lsp_scan_ident_before_sep(src, bs, '=', '>', bnm);
    if off < 0 { return LspPlace {}; }
    return LspPlace { fileidx: fileidx, start: off as u32, len: bnm.len as u32 };
}

fn lsp_lb_place_of_field_init(fileidx: i32, fi: AstFieldInit) -> LspPlace {
    if fi.name.len == 0 || fi.val == NO_ID || fileidx < 0 || fileidx >= g_lb_files.len {
        return LspPlace {};
    }
    let vn = g_ast_nodes[fi.val as i64];
    var vs: i64 = -1;
    if fi.val < g_lb_node_start.len && g_lb_node_start[fi.val as i64] >= 0 {
        vs = g_lb_node_start[fi.val as i64];
    } else {
        vs = lsp_lb_offset_of(fileidx, vn.line, vn.col);
    }
    if vs < 0 { return LspPlace {}; }
    let src = lsp_lb_src(fileidx);
    let fnm = ast_str(fi.name);
    let off = lsp_scan_ident_before_sep(src, vs, ':', 0, fnm);
    if off < 0 { return LspPlace {}; }
    return LspPlace { fileidx: fileidx, start: off as u32, len: fnm.len as u32 };
}

// ============================================================================
// IndexFiles + IndexSource (Pre-TC)
// ============================================================================

fn lsp_index_files_only() {
    g_lb_files.clear();
    g_lb_lstarts.clear();
    var i:    i64     = 0;
    var cbuf: u8[>..] = [];
    var kbuf: u8[>..] = [];
    var ubuf: u8[>..] = [];
    while i < g_prog_files.len {
        let fpath = ast_str(g_prog_files[i].path);
        let src_sp = if i < g_prog_file_srcs.len { g_prog_file_srcs[i] } else { AstSpan {} };
        let src = ast_str(src_sp);
        lsp_host_canon_and_key(fpath, cbuf, kbuf);
        let path_sp = lsp_str_add(cbuf[..]);
        let key_sp = lsp_str_add(kbuf[..]);
        ubuf.clear();
        sh_lsp_uri_of_path(cbuf[..], ubuf);
        let uri_sp = lsp_str_add(ubuf[..]);
        let loff = g_lb_lstarts.len as u32;
        var ls_tmp: i64[>..] = [];
        sh_lsp_build_linestarts(src, ls_tmp);
        var lsi: i64 = 0;
        while lsi < ls_tmp.len { g_lb_lstarts.push(ls_tmp[lsi]); lsi += 1; }
        let llen = (g_lb_lstarts.len as u32) - loff;
        g_lb_files.push(LspBuildFile {
            fileidx:     i as i32,
            src_sp:      src_sp,
            uri:         uri_sp,
            path:        path_sp,
            key:         key_sp,
            lstarts_off: loff,
            lstarts_len: llen,
        });
        i += 1;
    }
}

fn lsp_lb_add_occ(o: LspRawOcc) {
    if o.fileidx < 0 || o.fileidx >= g_lb_files.len || o.len == 0 { return; }
    g_lb_occs.push(o);
}

fn lsp_lb_index_generics(fileidx: i32, goff: u32, glen: u32) {
    var i: u32 = 0;
    while i < glen {
        let g = g_ast_gparams[(goff + i) as i64];
        let p = lsp_lb_place_of_line(fileidx, g.line, g.col, g.name.len);
        if p.fileidx >= 0 {
            lsp_lb_add_occ(LspRawOcc {
                kind:    LO_GENERIC,
                fileidx: fileidx,
                start:   p.start,
                len:     p.len,
                name:    g.name,
                sub_id:  goff + i,
            });
        }
        i += 1;
    }
}

fn lsp_lb_index_fields(fileidx: i32, foff: u32, flen: u32) {
    var i: u32 = 0;
    while i < flen {
        let f = g_ast_fields[(foff + i) as i64];
        if !f.is_pad {
            let p = lsp_lb_place_of_line(fileidx, f.line, f.col, f.name.len);
            if p.fileidx >= 0 {
                lsp_lb_add_occ(LspRawOcc {
                    kind:    LO_FIELD,
                    fileidx: fileidx,
                    start:   p.start,
                    len:     p.len,
                    name:    f.name,
                    decl_id: foff + i,
                    is_var:  !f.is_const,
                });
            }
        }
        i += 1;
    }
}

fn lsp_lb_node_record_bounds(nid: u32, s: i64, e: i64) {
    let idx = nid as i64;
    while g_lb_node_start.len <= idx {
        g_lb_node_start.push(-1);
        g_lb_node_end.push(-1);
    }
    g_lb_node_start[idx] = s;
    g_lb_node_end[idx] = e;
}

recursive fn lsp_lb_visit_node(nid: u32, callee: bool, call_nid: u32) -> i64 {
    if nid == NO_ID || nid >= g_ast_nodes.len { return -1; }
    let n = g_ast_nodes[nid as i64];
    let fidx = n.fileidx;
    let k = n.kind;
    let in_file = fidx >= 0 && fidx < g_lb_files.len;
    var start: i64 = if in_file && n.line > 0 { lsp_lb_offset_of(fidx, n.line, n.col) } else { -1 };

    // Record occurrence for this node
    if k == NK_IDENT {
        var spelled = n.text;
        let nm = ast_str(n.text);
        if sh_find_sub(nm, 0, "::") >= 0 {
            spelled = AstSpan {};
            if in_file && start >= 0 {
                let src = lsp_lb_src(fidx);
                let nl = sh_lsp_name_length_at(src, start);
                if nl > 0 {
                    let written = src[start..(start + nl)];
                    if sh_bytes_eq(lsp_leaf_of(written), lsp_leaf_of(nm)) {
                        spelled = ast_text_add(written);
                    }
                }
            }
        }
        if start >= 0 && spelled.len > 0 {
            lsp_lb_add_occ(LspRawOcc {
                kind:     LO_IDENT,
                fileidx:  fidx,
                start:    start as u32,
                len:      spelled.len,
                name:     spelled,
                nid:      nid,
                callee:   callee,
                call_nid: call_nid,
            });
        }
    } else if k == NK_DOT {
        if in_file && n.end_line > 0 && n.text.len > 0 {
            let eoff = lsp_lb_offset_of(fidx, n.end_line, n.end_col);
            let nlen = n.text.len as i64;
            if eoff >= nlen {
                lsp_lb_add_occ(LspRawOcc {
                    kind:     LO_DOT,
                    fileidx:  fidx,
                    start:    (eoff - nlen) as u32,
                    len:      n.text.len,
                    name:     n.text,
                    nid:      nid,
                    callee:   callee,
                    call_nid: call_nid,
                });
            }
        }
    } else if k == NK_VARDECL {
        // Local non-synthetic VarDecl
        if (n.flags & NF_FLAG3) == 0 && (n.flags & NF_FLAG4) == 0 && (n.flags & NF_FLAG5) == 0 {
            let vd = g_ast_vardecls[n.b as i64];
            let is_v = (n.flags & NF_FLAG1) != 0;
            var i: u32 = 0;
            while i < vd.names_len {
                let p = lsp_lb_place_of_vardecl_name(nid, i as i32);
                if p.fileidx >= 0 {
                    lsp_lb_add_occ(LspRawOcc {
                        kind:    LO_LOCAL,
                        fileidx: fidx,
                        start:   p.start,
                        len:     p.len,
                        name:    g_ast_spans[(vd.names_off + i) as i64],
                        nid:     nid,
                        index:   i as i32,
                        is_var:  is_v,
                    });
                }
                i += 1;
            }
        }
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        let byref = (n.flags & NF_FLAG0) != 0;
        let p0 = lsp_lb_place_of_for_var(nid, false);
        if p0.fileidx >= 0 {
            lsp_lb_add_occ(LspRawOcc {
                kind:    LO_BINDER,
                fileidx: fidx,
                start:   p0.start,
                len:     p0.len,
                name:    fd.var_name,
                nid:     nid,
                index:   0,
                is_var:  byref,
            });
        }
        if fd.idx_name.len > 0 {
            let p1 = lsp_lb_place_of_for_var(nid, true);
            if p1.fileidx >= 0 {
                lsp_lb_add_occ(LspRawOcc {
                    kind:    LO_BINDER,
                    fileidx: fidx,
                    start:   p1.start,
                    len:     p1.len,
                    name:    fd.idx_name,
                    nid:     nid,
                    index:   1,
                    is_var:  byref,
                });
            }
        }
    } else if k == NK_FUNVAL {
        let fv = g_ast_funvals[n.b as i64];
        if fv.body != NO_ID {
            g_lb_funvals.push(LspFunValMap { body_nid: fv.body, fv_nid: nid });
        }
        var i: u32 = 0;
        while i < fv.params_len {
            let pm = g_ast_params[(fv.params_off + i) as i64];
            let p = lsp_lb_place_of_line(fidx, pm.line, pm.col, pm.name.len);
            if p.fileidx >= 0 {
                lsp_lb_add_occ(LspRawOcc {
                    kind:    LO_BINDER,
                    fileidx: fidx,
                    start:   p.start,
                    len:     p.len,
                    name:    pm.name,
                    nid:     nid,
                    index:   i as i32,
                    is_var:  pm.is_var,
                });
            }
            i += 1;
        }
    }

    // Visit children & compute earliest start token offset
    fn visit_ch(ch: u32, is_c: bool, cnid: u32, pfidx: i32, start: i64&) {
        if ch == NO_ID { return; }
        let cs = lsp_lb_visit_node(ch, is_c, cnid);
        if cs >= 0 && g_ast_nodes[ch as i64].fileidx == pfidx && (start < 0 || cs < start) {
            start = cs;
        }
    }

    if k == NK_CALL {
        let cd = g_ast_calls[n.b as i64];
        if start >= 0 && in_file && n.end_line > 0 {
            let eoff = lsp_lb_offset_of(fidx, n.end_line, n.end_col);
            if eoff >= start {
                g_lb_calls.push(LspRawCall {
                    fileidx:      fidx,
                    start:        start as u32,
                    end:          eoff as u32,
                    call_nid:     nid,
                    written_args: cd.args_len as u16,
                });
            }
        }
        visit_ch(n.a, true, nid, fidx, start);
        var i: u32 = 0;
        while i < cd.args_len {
            visit_ch(g_ast_node_ids[(cd.args_off + i) as i64], false, NO_ID, fidx, start);
            i += 1;
        }
        visit_ch(cd.trailing, false, NO_ID, fidx, start);
    } else if k == NK_ARRAYLIT {
        if (n.flags & NF_FLAG1) != 0 {
            visit_ch(n.c, false, NO_ID, fidx, start);
        } else if (n.flags & NF_FLAG0) != 0 {
            visit_ch(n.a, false, NO_ID, fidx, start);
            visit_ch(n.b, false, NO_ID, fidx, start);
        } else {
            var i: u32 = 0;
            while i < n.b {
                visit_ch(g_ast_node_ids[(n.a + i) as i64], false, NO_ID, fidx, start);
                i += 1;
            }
        }
    } else if k == NK_STRUCTLIT {
        let sd = g_ast_slits[n.b as i64];
        let is_closure = sd.type_id != NO_ID && g_ast_types[sd.type_id as i64].kind == TY_STRUCT &&
                         g_ast_structs[g_ast_types[sd.type_id as i64].sub as i64].closure_fn != NO_ID;
        var i: u32 = 0;
        while i < sd.inits_len {
            let fi = g_ast_inits[(sd.inits_off + i) as i64];
            visit_ch(fi.val, false, NO_ID, fidx, start);
            if !is_closure && fi.name.len > 0 {
                let p = lsp_lb_place_of_field_init(fidx, fi);
                if p.fileidx >= 0 {
                    lsp_lb_add_occ(LspRawOcc {
                        kind:    LO_INIT,
                        fileidx: fidx,
                        start:   p.start,
                        len:     p.len,
                        name:    fi.name,
                        nid:     nid,
                        index:   i as i32,
                    });
                }
            }
            i += 1;
        }
        visit_ch(sd.spread, false, NO_ID, fidx, start);
    } else if k == NK_UNARY || k == NK_EARLYBLOCK || k == NK_LOOPEXPR ||
              k == NK_BREAK || k == NK_DEFER || k == NK_INCDEC || k == NK_DOT || k == NK_ASCAST {
        visit_ch(n.a, false, NO_ID, fidx, start);
    } else if k == NK_BINARY || k == NK_INDEX || k == NK_RANGEEXPR ||
              k == NK_WHILE || k == NK_ASSIGN {
        visit_ch(n.a, false, NO_ID, fidx, start);
        visit_ch(n.b, false, NO_ID, fidx, start);
    } else if k == NK_SLICEEXPR || k == NK_IFEXPR {
        visit_ch(n.a, false, NO_ID, fidx, start);
        visit_ch(n.b, false, NO_ID, fidx, start);
        visit_ch(n.c, false, NO_ID, fidx, start);
    } else if k == NK_BLOCK {
        var i: u32 = 0;
        while i < n.b {
            visit_ch(g_ast_node_ids[(n.a + i) as i64], false, NO_ID, fidx, start);
            i += 1;
        }
        visit_ch(n.c, false, NO_ID, fidx, start);
    } else if k == NK_MATCHEXPR {
        visit_ch(n.a, false, NO_ID, fidx, start);
        var i: u32 = 0;
        while i < n.c {
            let arm = g_ast_arms[(n.b + i) as i64];
            if arm.expansion != NO_ID {
                visit_ch(arm.expansion, false, NO_ID, fidx, start);
            } else {
                var pi: u32 = 0;
                while pi < arm.items_len {
                    let it = g_ast_patitems[(arm.items_off + pi) as i64];
                    visit_ch(it.lo, false, NO_ID, fidx, start);
                    visit_ch(it.hi, false, NO_ID, fidx, start);
                    pi += 1;
                }
                visit_ch(arm.body, false, NO_ID, fidx, start);
                if arm.binder.len > 0 {
                    let bp = lsp_lb_place_of_arm_binder(fidx, arm);
                    if bp.fileidx >= 0 {
                        lsp_lb_add_occ(LspRawOcc {
                            kind:    LO_BINDER,
                            fileidx: fidx,
                            start:   bp.start,
                            len:     bp.len,
                            name:    arm.binder,
                            nid:     nid,
                            index:   i as i32,
                            is_var:  arm.byref,
                        });
                    }
                }
            }
            i += 1;
        }
    } else if k == NK_FORLOOP {
        let fd = g_ast_fors[n.b as i64];
        visit_ch(fd.iter, false, NO_ID, fidx, start);
        visit_ch(fd.body, false, NO_ID, fidx, start);
    } else if k == NK_RETURN {
        var i: u32 = 0;
        while i < n.b {
            visit_ch(g_ast_node_ids[(n.a + i) as i64], false, NO_ID, fidx, start);
            i += 1;
        }
    } else if k == NK_FUNVAL {
        let fv = g_ast_funvals[n.b as i64];
        visit_ch(fv.body, false, NO_ID, fidx, start);
    } else if k == NK_VARDECL {
        let vd = g_ast_vardecls[n.b as i64];
        var i: u32 = 0;
        while i < vd.inits_len {
            visit_ch(g_ast_node_ids[(vd.inits_off + i) as i64], false, NO_ID, fidx, start);
            i += 1;
        }
    } else if k == NK_FNDECL {
        let sf = g_ast_fns[n.a as i64];
        if sf.body != NO_ID { visit_ch(sf.body, false, NO_ID, fidx, start); }
    } else if k == NK_CONSTFOR {
        let cf = g_ast_cfs[n.b as i64];
        var i: u32 = 0;
        while i < cf.constants_len {
            visit_ch(g_ast_node_ids[(cf.constants_off + i) as i64], false, NO_ID, fidx, start);
            i += 1;
        }
        visit_ch(cf.body, false, NO_ID, fidx, start);
        i = 0;
        while i < cf.inits_len {
            visit_ch(g_ast_inits[(cf.inits_off + i) as i64].val, false, NO_ID, fidx, start);
            i += 1;
        }
        i = 0;
        while i < cf.arms_len {
            let arm = g_ast_arms[(cf.arms_off + i) as i64];
            var pi: u32 = 0;
            while pi < arm.items_len {
                let it = g_ast_patitems[(arm.items_off + pi) as i64];
                visit_ch(it.lo, false, NO_ID, fidx, start);
                visit_ch(it.hi, false, NO_ID, fidx, start);
                pi += 1;
            }
            visit_ch(arm.body, false, NO_ID, fidx, start);
            if arm.binder.len > 0 {
                let bp = lsp_lb_place_of_arm_binder(fidx, arm);
                if bp.fileidx >= 0 {
                    lsp_lb_add_occ(LspRawOcc {
                        kind:    LO_BINDER,
                        fileidx: fidx,
                        start:   bp.start,
                        len:     bp.len,
                        name:    arm.binder,
                        nid:     nid,
                        index:   i as i32,
                        is_var:  arm.byref,
                    });
                }
            }
            i += 1;
        }
    } else if k == NK_CONSTIF {
        var idx_ci: i32 = 0;
        var bi:     u32 = 0;
        while bi < n.b {
            let br = g_ast_cibr[(n.a + bi) as i64];
            visit_ch(br.cond, false, NO_ID, fidx, start);
            visit_ch(br.body, false, NO_ID, fidx, start);
            var ii: u32 = 0;
            while ii < br.inits_len {
                visit_ch(g_ast_inits[(br.inits_off + ii) as i64].val, false, NO_ID, fidx, start);
                ii += 1;
            }
            var ai: u32 = 0;
            while ai < br.arms_len {
                let arm = g_ast_arms[(br.arms_off + ai) as i64];
                var pi: u32 = 0;
                while pi < arm.items_len {
                    let it = g_ast_patitems[(arm.items_off + pi) as i64];
                    visit_ch(it.lo, false, NO_ID, fidx, start);
                    visit_ch(it.hi, false, NO_ID, fidx, start);
                    pi += 1;
                }
                visit_ch(arm.body, false, NO_ID, fidx, start);
                if arm.binder.len > 0 {
                    let bp = lsp_lb_place_of_arm_binder(fidx, arm);
                    if bp.fileidx >= 0 {
                        lsp_lb_add_occ(LspRawOcc {
                            kind:    LO_BINDER,
                            fileidx: fidx,
                            start:   bp.start,
                            len:     bp.len,
                            name:    arm.binder,
                            nid:     nid,
                            index:   idx_ci,
                            is_var:  arm.byref,
                        });
                    }
                }
                idx_ci += 1;
                ai += 1;
            }
            bi += 1;
        }
    }

    var eoff: i64 = -1;
    if start >= 0 && in_file && n.end_line > 0 {
        eoff = lsp_lb_offset_of(fidx, n.end_line, n.end_col);
        if eoff >= start {
            let fold = k == NK_BLOCK || k == NK_MATCHEXPR || k == NK_STRUCTLIT ||
                       k == NK_FNDECL || k == NK_STRUCTDECL || k == NK_ENUMDECL;
            g_lb_spans.push(LspRawSpan {
                fileidx: fidx,
                start:   start as u32,
                end:     eoff as u32,
                nid:     nid,
                is_fold: fold,
            });
        }
    }
    lsp_lb_node_record_bounds(nid, start, eoff);
    return start;
}

fn lsp_index_source() {
    if g_lb_indexed { return; }
    g_lb_indexed = true;
    if g_lb_files.len != g_prog_files.len { lsp_index_files_only(); }

    // 1. Functions & parameters & generics
    var fi: i64 = 0;
    while fi < g_ast_fns.len {
        let sf = g_ast_fns[fi];
        if (sf.flags2 & (FNF2_TASK_JOIN | FNF2_TASK_STAGE)) == 0 {
            if sf.closure_body == NO_ID {
                let p = lsp_lb_place_of_fn(fi as u32);
                if p.fileidx >= 0 {
                    lsp_lb_add_occ(LspRawOcc {
                        kind:    LO_FN,
                        fileidx: p.fileidx,
                        start:   p.start,
                        len:     p.len,
                        name:    if (sf.flags & FNF_ASYNC_MAIN) != 0 { ast_text_add("main") } else { sf.name },
                        decl_id: fi as u32,
                    });
                }
                lsp_lb_index_generics(sf.fileidx, sf.generics_off, sf.generics_len);
            }
            var pi: u32 = 0;
            while pi < sf.params_len {
                let pm = g_ast_params[(sf.params_off + pi) as i64];
                if !ast_span_eq_str(pm.name, "__closure_env") {
                    let p = lsp_lb_place_of_line(sf.fileidx, pm.line, pm.col, pm.name.len);
                    if p.fileidx >= 0 {
                        lsp_lb_add_occ(LspRawOcc {
                            kind:    LO_PARAM,
                            fileidx: sf.fileidx,
                            start:   p.start,
                            len:     p.len,
                            name:    pm.name,
                            decl_id: fi as u32,
                            sub_id:  pi,
                            is_var:  pm.is_var,
                        });
                    }
                }
                pi += 1;
            }
        }
        fi += 1;
    }

    // 2. Structs, fields, generics
    var si: i64 = 0;
    while si < g_ast_structs.len {
        let st = g_ast_structs[si];
        if st.closure_fn == NO_ID && !st.task_frame && st.callable_arity < 0 && !st.is_unknown {
            let p = lsp_lb_place_of_struct(si as u32);
            if p.fileidx >= 0 {
                lsp_lb_add_occ(LspRawOcc {
                    kind:    LO_STRUCT,
                    fileidx: p.fileidx,
                    start:   p.start,
                    len:     p.len,
                    name:    st.name,
                    decl_id: si as u32,
                });
            }
            lsp_lb_index_generics(st.fileidx, st.generics_off, st.generics_len);
            lsp_lb_index_fields(st.fileidx, st.fields_off, st.fields_len);
        }
        si += 1;
    }

    // 3. Enums, variants, variant fields, generics
    var ei: i64 = 0;
    while ei < g_ast_enums.len {
        let en = g_ast_enums[ei];
        let p = lsp_lb_place_of_enum(ei as u32);
        if p.fileidx >= 0 {
            lsp_lb_add_occ(LspRawOcc {
                kind:    LO_ENUM,
                fileidx: p.fileidx,
                start:   p.start,
                len:     p.len,
                name:    en.name,
                decl_id: ei as u32,
            });
        }
        lsp_lb_index_generics(en.fileidx, en.generics_off, en.generics_len);
        var vi: u32 = 0;
        while vi < en.vars_len {
            let v = g_ast_variants[(en.vars_off + vi) as i64];
            let vp = lsp_lb_place_of_line(en.fileidx, v.line, v.col, v.name.len);
            if vp.fileidx >= 0 {
                lsp_lb_add_occ(LspRawOcc {
                    kind:    LO_VARIANT,
                    fileidx: en.fileidx,
                    start:   vp.start,
                    len:     vp.len,
                    name:    v.name,
                    decl_id: ei as u32,
                    sub_id:  vi,
                });
            }
            lsp_lb_index_fields(en.fileidx, v.fields_off, v.fields_len);
            vi += 1;
        }
        ei += 1;
    }

    // 4. Aliases
    var ai: i64 = 0;
    while ai < g_ast_aliases.len {
        let al = g_ast_aliases[ai];
        let p = lsp_lb_place_of_alias(ai as u32);
        if p.fileidx >= 0 {
            lsp_lb_add_occ(LspRawOcc {
                kind:    LO_ALIAS,
                fileidx: p.fileidx,
                start:   p.start,
                len:     p.len,
                name:    al.name,
                decl_id: ai as u32,
            });
        }
        ai += 1;
    }

    // 5. Globals
    var gi: i64 = 0;
    while gi < g_prog_globals.len {
        let gnid = g_prog_globals[gi];
        let gn = g_ast_nodes[gnid as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        let is_v = (gn.flags & NF_FLAG1) != 0;
        var ni: u32 = 0;
        while ni < vd.names_len {
            let p = lsp_lb_place_of_vardecl_name(gnid, ni as i32);
            if p.fileidx >= 0 {
                lsp_lb_add_occ(LspRawOcc {
                    kind:    LO_GLOBAL,
                    fileidx: gn.fileidx,
                    start:   p.start,
                    len:     p.len,
                    name:    g_ast_spans[(vd.names_off + ni) as i64],
                    nid:     gnid,
                    index:   ni as i32,
                    is_var:  is_v,
                });
            }
            ni += 1;
        }
        gi += 1;
    }

    // 6. Type names as written (pre-TC g_ast_types)
    var ti: i64 = 0;
    while ti < g_ast_types.len {
        let t = g_ast_types[ti];
        let fidx = t.fileidx as i32;
        if t.line > 0 && fidx >= 0 && fidx < g_lb_files.len {
            var leaf_sp = AstSpan {};
            if t.kind == TY_STRUCT && t.sub < g_ast_structs.len {
                leaf_sp = g_ast_structs[t.sub as i64].name;
            } else if t.kind == TY_ENUM && t.sub < g_ast_enums.len {
                leaf_sp = g_ast_enums[t.sub as i64].name;
            } else if t.kind == TY_GENERIC {
                leaf_sp = t.name;
            } else if t.kind == TY_VARIANT {
                leaf_sp = t.name;
            }
            if leaf_sp.len > 0 {
                let leaf = ast_str(leaf_sp);
                let src = lsp_lb_src(fidx);
                var s = lsp_lb_offset_of(fidx, t.line, t.col);
                if s >= 0 {
                    if t.kind == TY_VARIANT && s < src.len && src[s] == '.' { s += 1; }
                    let nl = sh_lsp_name_length_at(src, s);
                    if nl > 0 {
                        let written = src[s..(s + nl)];
                        if sh_bytes_eq(lsp_leaf_of(written), leaf) {
                            lsp_lb_add_occ(LspRawOcc {
                                kind:    LO_TYPE,
                                fileidx: fidx,
                                start:   s as u32,
                                len:     nl as u32,
                                name:    ast_text_add(written),
                                tid:     ti as u32,
                            });
                        }
                    }
                }
            }
        }
        ti += 1;
    }

    // 7. Walk function bodies, param defaults, field defaults, global inits
    fi = 0;
    while fi < g_ast_fns.len {
        let sf = g_ast_fns[fi];
        let src_body = if sf.deco_written != NO_ID { sf.deco_written } else { sf.body };
        let body = if sf.async_body != NO_ID { sf.async_body } else { src_body };
        if body != NO_ID { let _ = lsp_lb_visit_node(body, false, NO_ID); }
        var pi: u32 = 0;
        while pi < sf.params_len {
            let dv = g_ast_params[(sf.params_off + pi) as i64].default_val;
            if dv != NO_ID { let _ = lsp_lb_visit_node(dv, false, NO_ID); }
            pi += 1;
        }
        fi += 1;
    }
    si = 0;
    while si < g_ast_structs.len {
        let st = g_ast_structs[si];
        var fli: u32 = 0;
        while fli < st.fields_len {
            let dv = g_ast_fields[(st.fields_off + fli) as i64].default_val;
            if dv != NO_ID { let _ = lsp_lb_visit_node(dv, false, NO_ID); }
            fli += 1;
        }
        si += 1;
    }
    ei = 0;
    while ei < g_ast_enums.len {
        let en = g_ast_enums[ei];
        var vi: u32 = 0;
        while vi < en.vars_len {
            let v = g_ast_variants[(en.vars_off + vi) as i64];
            var fli: u32 = 0;
            while fli < v.fields_len {
                let dv = g_ast_fields[(v.fields_off + fli) as i64].default_val;
                if dv != NO_ID { let _ = lsp_lb_visit_node(dv, false, NO_ID); }
                fli += 1;
            }
            vi += 1;
        }
        ei += 1;
    }
    gi = 0;
    while gi < g_prog_globals.len {
        let gn = g_ast_nodes[g_prog_globals[gi] as i64];
        let vd = g_ast_vardecls[gn.b as i64];
        var ii: u32 = 0;
        while ii < vd.inits_len {
            let _ = lsp_lb_visit_node(g_ast_node_ids[(vd.inits_off + ii) as i64], false, NO_ID);
            ii += 1;
        }
        gi += 1;
    }

    // 8. Top-level declaration extents (outermost spans)
    var di: i64 = 0;
    while di < g_ast_topdecls.len {
        let dnid = g_ast_topdecls[di];
        let dn = g_ast_nodes[dnid as i64];
        let fidx = dn.fileidx;
        if fidx >= 0 && fidx < g_lb_files.len && dn.line > 0 && dn.end_line > 0 {
            let s, e = lsp_lb_extent_in(fidx, dn.line, dn.col, dn.end_line, dn.end_col);
            if s >= 0 && e >= s {
                let fold = dn.kind == NK_FNDECL || dn.kind == NK_STRUCTDECL || dn.kind == NK_ENUMDECL;
                g_lb_spans.push(LspRawSpan {
                    fileidx: fidx,
                    start:   s as u32,
                    end:     e as u32,
                    nid:     dnid,
                    is_fold: fold,
                });
                lsp_lb_node_record_bounds(dnid, s, e);
            }
        }
        di += 1;
    }
}
