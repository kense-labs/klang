// Stage-1 self-hosted K implementation of the DAP debug map loader (`<exe>.debug.json`)
// and JSON serialization helpers for `k dap` (formerly in `src/dap.h`).

import std;
import json;
import os;
import .strutil;

struct DapSpan {
    off: i64 = 0,
    len: i64 = 0,
}

fn dap_pool_add(pool: u8[>..<]&, s: const u8[:]) -> DapSpan {
    let off = pool.len;
    pool.append(s);
    return DapSpan { off: off, len: s.len };
}

fn dap_pool_get(pool: const u8[:], sp: DapSpan) -> const u8[:] {
    if sp.len <= 0 { return ""; }
    return pool[sp.off..sp.off + sp.len];
}

// --- JSON helpers over stdlib/json.k ----------------------------------------

fn dap_j_i64(n: json::Node?, dflt: i64) -> i64 {
    guard n else { return dflt; }
    match n.val {
        Int i => { return i.v; },
        Num x => { return x.v as! i64; },
        _ => { return dflt; },
    }
}

fn dap_j_bool(n: json::Node?, dflt: bool) -> bool {
    guard n else { return dflt; }
    match n.val {
        Bool b => { return b.v; },
        _ => { return dflt; },
    }
}

fn dap_j_str(n: json::Node?) -> const u8[:] {
    let s, ok = json::as_string(n);
    if ok { return s; }
    return "";
}

fn dap_j_member_str(obj: json::Node?, key: const u8[:]) -> const u8[:] {
    return dap_j_str(json::member(obj, key));
}

fn dap_j_member_i64(obj: json::Node?, key: const u8[:], dflt: i64) -> i64 {
    return dap_j_i64(json::member(obj, key), dflt);
}

fn dap_j_member_bool(obj: json::Node?, key: const u8[:], dflt: bool) -> bool {
    return dap_j_bool(json::member(obj, key), dflt);
}

fn dap_j_is_obj(n: json::Node?) -> bool {
    guard n else { return false; }
    match n.val {
        Obj => { return true; },
        _ => { return false; },
    }
}

fn dap_j_is_arr(n: json::Node?) -> bool {
    guard n else { return false; }
    match n.val {
        Arr => { return true; },
        _ => { return false; },
    }
}

fn dap_j_obj_first(n: json::Node?) -> json::Node? {
    guard n else { return null; }
    match n.val {
        Obj => { return n.first; },
        _ => { return null; },
    }
}

fn dap_j_arr_first(n: json::Node?) -> json::Node? {
    guard n else { return null; }
    match n.val {
        Arr => { return n.first; },
        _ => { return null; },
    }
}

fn dap_j_is_null(n: json::Node?) -> bool {
    guard n else { return true; }
    match n.val {
        Null => { return true; },
        _ => { return false; },
    }
}

fn dap_fmt_f64_g(out: u8[>..]&, v: f64) {
    var tmp: u8[>..] = [];
    format(tmp, v);
    var has_e = false;
    for i in tmp.len {
        if tmp[i] == 'e' || tmp[i] == 'E' { has_e = true; break; }
    }
    if !has_e && tmp.len >= 2 && tmp[tmp.len - 2] == '.' && tmp[tmp.len - 1] == '0' {
        out.append(tmp[..tmp.len - 2]);
    } else {
        out.append(tmp[..]);
    }
}

fn dap_fmt_f32_g(out: u8[>..]&, v: f32) {
    var tmp: u8[>..] = [];
    format(tmp, v);
    var has_e = false;
    for i in tmp.len {
        if tmp[i] == 'e' || tmp[i] == 'E' { has_e = true; break; }
    }
    if !has_e && tmp.len >= 2 && tmp[tmp.len - 2] == '.' && tmp[tmp.len - 1] == '0' {
        out.append(tmp[..tmp.len - 2]);
    } else {
        out.append(tmp[..]);
    }
}

// Serializes a parsed json::Node back to compact JSON text.
recursive fn dap_j_write_node(out: u8[>..]&, n: json::Node?) {
    guard n else { out.append("null"); return; }
    match n.val {
        Null => { out.append("null"); },
        Bool b => { json::format_bool(out, b.v); },
        Int i => { format(out, i.v); },
        Num x => {
            let v = x.v;
            if v >= -9007199254740992.0 && v <= 9007199254740992.0 && (v as! i64) == v {
                format(out, v as! i64);
            } else {
                dap_fmt_f64_g(out, v);
            }
        },
        Str s => { sh_append_json_quoted(out, s.s); },
        Arr => {
            out.push('[');
            var first = true;
            var c = n.first;
            while c {
                if !first { out.push(','); }
                first = false;
                dap_j_write_node(out, c);
                c .= c.next;
            }
            out.push(']');
        },
        Obj => {
            out.push('{');
            var first = true;
            var c = n.first;
            while c {
                if !first { out.push(','); }
                first = false;
                sh_append_json_quoted(out, c.key);
                out.push(':');
                dap_j_write_node(out, c);
                c .= c.next;
            }
            out.push('}');
        },
    }
}

// Appends all members of object `obj` whose keys do not match `skip1`..`skip4`,
// returning whether any member was written (for comma placement).
fn dap_j_write_obj_members_except(out: u8[>..]&, obj: json::Node?,
                                  skip1: const u8[:], skip2: const u8[:],
                                  skip3: const u8[:], skip4: const u8[:]) -> bool {
    guard obj else { return false; }
    if !dap_j_is_obj(obj) { return false; }
    var wrote = false;
    var c = obj.first;
    while c {
        let k = c.key;
        if !(skip1.len > 0 && k == skip1) &&
            !(skip2.len > 0 && k == skip2) &&
            !(skip3.len > 0 && k == skip3) &&
            !(skip4.len > 0 && k == skip4) {
            if wrote { out.push(','); }
            wrote = true;
            sh_append_json_quoted(out, k);
            out.push(':');
            dap_j_write_node(out, c);
        }
        c .= c.next;
    }
    return wrote;
}

fn dap_j_comma(out: u8[>..]&, wrote: bool&) {
    if wrote { out.push(','); }
    wrote = true;
}

fn dap_j_kv_str(out: u8[>..]&, wrote: bool&, k: const u8[:], v: const u8[:]) {
    dap_j_comma(out, wrote);
    sh_append_json_quoted(out, k);
    out.push(':');
    sh_append_json_quoted(out, v);
}

fn dap_j_kv_i64(out: u8[>..]&, wrote: bool&, k: const u8[:], v: i64) {
    dap_j_comma(out, wrote);
    sh_append_json_quoted(out, k);
    out.push(':');
    format(out, v);
}

fn dap_j_kv_bool(out: u8[>..]&, wrote: bool&, k: const u8[:], v: bool) {
    dap_j_comma(out, wrote);
    sh_append_json_quoted(out, k);
    out.push(':');
    json::format_bool(out, v);
}

fn dap_j_kv_raw(out: u8[>..]&, wrote: bool&, k: const u8[:], raw: const u8[:]) {
    dap_j_comma(out, wrote);
    sh_append_json_quoted(out, k);
    out.push(':');
    out.append(raw);
}

fn dap_j_kv_node(out: u8[>..]&, wrote: bool&, k: const u8[:], n: json::Node?) {
    dap_j_comma(out, wrote);
    sh_append_json_quoted(out, k);
    out.push(':');
    dap_j_write_node(out, n);
}

// --- Debug Map data model ---------------------------------------------------

struct DapField {
    name:       DapSpan = DapSpan {},
    type_id:    DapSpan = DapSpan {},
    offset:     i64     = 0,
    pad_before: i64     = 0,
    root_ref:   bool    = false,
    fat:        bool    = false,
}

struct DapVariant {
    name:       DapSpan = DapSpan {},
    tag:        i64     = 0,
    fields_off: i64     = 0,
    fields_len: i64     = 0,
}

struct DapType {
    id:           DapSpan = DapSpan {},
    kind:         DapSpan = DapSpan {},
    kname:        DapSpan = DapSpan {},
    sname:        DapSpan = DapSpan {},
    ename:        DapSpan = DapSpan {},
    elem:         DapSpan = DapSpan {},
    akind:        DapSpan = DapSpan {},
    target:       DapSpan = DapSpan {},
    pool:         DapSpan = DapSpan {},
    pool_storage: DapSpan = DapSpan {},
    bits:         i64     = 0,
    len_bits:     i64     = 0,
    rel_bits:     i64     = 0,
    size:         i64     = -1,
    elem_size:    i64     = -1,
    count:        i64     = 0,
    cap:          i64     = 0,
    data_offset:  i64     = 0,
    tag_size:     i64     = 1,
    is_signed:    bool    = false,
    is_u8:        bool    = false,
    elem_bytes:   bool    = false,
    bytes:        bool    = false,
    len_varint:   bool    = false,
    frameobj:     bool    = false,
    root:         bool    = false,
    optional:     bool    = false,
    fat:          bool    = false,
    target_bytes: bool    = false,
    rel_varint:   bool    = false,
    fields_off:   i64     = 0,
    fields_len:   i64     = 0,
    variants_off: i64     = 0,
    variants_len: i64     = 0,
}

struct DapLocal {
    kname:                DapSpan = DapSpan {},
    cname:                DapSpan = DapSpan {},
    alias_global:         DapSpan = DapSpan {},
    alias_global_storage: DapSpan = DapSpan {},
    type_id:              DapSpan = DapSpan {},
    decl_line:            i64     = 0,
    end_line:             i64     = 0,
    param:                bool    = false,
    captured:             bool    = false,
    indirect:             bool    = false,
    direct_pointee:       bool    = false,
    for_binder:           bool    = false,
}

struct DapFn {
    cname:      DapSpan = DapSpan {},
    kname:      DapSpan = DapSpan {},
    file:       DapSpan = DapSpan {},
    line:       i64     = 0,
    end_line:   i64     = 0,
    locals_off: i64     = 0,
    locals_len: i64     = 0,
}

struct DapGlobal {
    kname:   DapSpan = DapSpan {},
    cname:   DapSpan = DapSpan {},
    storage: DapSpan = DapSpan {},
    type_id: DapSpan = DapSpan {},
}

var g_dap_pointer_bytes: i64              = 8;
var g_dap_map_loaded:    bool             = false;
var g_dap_map_strs:      u8[>..<]         = [];
var g_dap_fields:        DapField[>..<]   = [];
var g_dap_variants:      DapVariant[>..<] = [];
var g_dap_types:         DapType[>..<]    = [];
var g_dap_locals:        DapLocal[>..<]   = [];
var g_dap_fns:           DapFn[>..<]      = [];
var g_dap_globals:       DapGlobal[>..<]  = [];

fn dap_mstr(sp: DapSpan) -> const u8[:] {
    return dap_pool_get(g_dap_map_strs[..], sp);
}

fn dap_map_clear() {
    g_dap_pointer_bytes = 8;
    g_dap_map_loaded = false;
    g_dap_map_strs.clear();
    g_dap_fields.clear();
    g_dap_variants.clear();
    g_dap_types.clear();
    g_dap_locals.clear();
    g_dap_fns.clear();
    g_dap_globals.clear();
}

fn dap_map_find_type(id: const u8[:]) -> i64 {
    if id.len == 0 { return -1; }
    for i in g_dap_types.len {
        if dap_mstr(g_dap_types[i].id) == id { return i; }
    }
    return -1;
}

fn dap_map_find_fn(cname: const u8[:]) -> i64 {
    if cname.len == 0 { return -1; }
    for i in g_dap_fns.len {
        if dap_mstr(g_dap_fns[i].cname) == cname { return i; }
    }
    return -1;
}

fn dap_map_parse_fields(arr: json::Node?) -> i64, i64 {
    let off = g_dap_fields.len;
    guard arr else { return off, 0; }
    if !dap_j_is_arr(arr) { return off, 0; }
    var c = arr.first;
    while c {
        g_dap_fields.push(DapField {
            name:       dap_pool_add(g_dap_map_strs, dap_j_member_str(c, "name")),
            type_id:    dap_pool_add(g_dap_map_strs, dap_j_member_str(c, "type")),
            offset:     dap_j_member_i64(c, "offset", 0),
            pad_before: dap_j_member_i64(c, "pad_before", 0),
            root_ref:   dap_j_member_bool(c, "root_ref", false),
            fat:        dap_j_member_bool(c, "fat", false),
        });
        c .= c.next;
    }
    return off, g_dap_fields.len - off;
}

fn dap_map_load_text(raw: const u8[:]) -> bool {
    var text: u8[>..] = [];
    text.append(raw);
    var doc:     json::Node[>..] = [];
    var decoded: u8[>..]         = [];
    let root, err = json::parse(text[..], doc, decoded);
    if err.len > 0 || !dap_j_is_obj(root) { return false; }

    g_dap_pointer_bytes = dap_j_member_i64(root, "pointer_bytes", 8);
    g_dap_map_strs.clear();
    g_dap_fields.clear();
    g_dap_variants.clear();
    g_dap_types.clear();
    g_dap_locals.clear();
    g_dap_fns.clear();
    g_dap_globals.clear();

    let ts = json::member(root, "types");
    var tv = dap_j_obj_first(ts);
    while tv {
        let f_off, f_len = dap_map_parse_fields(json::member(tv, "fields"));
        let v_off = g_dap_variants.len;
        var vc = dap_j_arr_first(json::member(tv, "variants"));
        while vc {
            let vf_off, vf_len = dap_map_parse_fields(json::member(vc, "fields"));
            g_dap_variants.push(DapVariant {
                name:       dap_pool_add(g_dap_map_strs, dap_j_member_str(vc, "name")),
                tag:        dap_j_member_i64(vc, "tag", 0),
                fields_off: vf_off,
                fields_len: vf_len,
            });
            vc .= vc.next;
        }
        let v_len = g_dap_variants.len - v_off;
        g_dap_types.push(DapType {
            id:           dap_pool_add(g_dap_map_strs, tv.key),
            kind:         dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "kind")),
            kname:        dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "kname")),
            sname:        dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "sname")),
            ename:        dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "ename")),
            elem:         dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "elem")),
            akind:        dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "akind")),
            target:       dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "target")),
            pool:         dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "pool")),
            pool_storage: dap_pool_add(g_dap_map_strs, dap_j_member_str(tv, "pool_storage")),
            bits:         dap_j_member_i64(tv, "bits", 0),
            len_bits:     dap_j_member_i64(tv, "len_bits", 0),
            rel_bits:     dap_j_member_i64(tv, "rel_bits", 0),
            size:         dap_j_member_i64(tv, "size", -1),
            elem_size:    dap_j_member_i64(tv, "elem_size", -1),
            count:        dap_j_member_i64(tv, "count", 0),
            cap:          dap_j_member_i64(tv, "cap", 0),
            data_offset:  dap_j_member_i64(tv, "data_offset", 0),
            tag_size:     dap_j_member_i64(tv, "tag_size", 1),
            is_signed:    dap_j_member_bool(tv, "signed", false),
            is_u8:        dap_j_member_bool(tv, "is_u8", false),
            elem_bytes:   dap_j_member_bool(tv, "elem_bytes", false),
            bytes:        dap_j_member_bool(tv, "bytes", false),
            len_varint:   dap_j_member_bool(tv, "len_varint", false),
            frameobj:     dap_j_member_bool(tv, "frameobj", false),
            root:         dap_j_member_bool(tv, "root", false),
            optional:     dap_j_member_bool(tv, "optional", false),
            fat:          dap_j_member_bool(tv, "fat", false),
            target_bytes: dap_j_member_bool(tv, "target_bytes", false),
            rel_varint:   dap_j_member_bool(tv, "rel_varint", false),
            fields_off:   f_off,
            fields_len:   f_len,
            variants_off: v_off,
            variants_len: v_len,
        });
        tv .= tv.next;
    }

    var fv = dap_j_obj_first(json::member(root, "functions"));
    while fv {
        let l_off = g_dap_locals.len;
        var lc = dap_j_arr_first(json::member(fv, "locals"));
        while lc {
            g_dap_locals.push(DapLocal {
                kname:                dap_pool_add(g_dap_map_strs, dap_j_member_str(lc, "kname")),
                cname:                dap_pool_add(g_dap_map_strs, dap_j_member_str(lc, "cname")),
                alias_global:         dap_pool_add(g_dap_map_strs, dap_j_member_str(lc, "alias_global")),
                alias_global_storage: dap_pool_add(g_dap_map_strs, dap_j_member_str(lc, "alias_global_storage")),
                type_id:              dap_pool_add(g_dap_map_strs, dap_j_member_str(lc, "type")),
                decl_line:            dap_j_member_i64(lc, "decl_line", 0),
                end_line:             dap_j_member_i64(lc, "end_line", 0),
                param:                dap_j_member_bool(lc, "param", false),
                captured:             dap_j_member_bool(lc, "captured", false),
                indirect:             dap_j_member_bool(lc, "indirect", false),
                direct_pointee:       dap_j_member_bool(lc, "direct_pointee", false),
                for_binder:           dap_j_member_bool(lc, "for_binder", false),
            });
            lc .= lc.next;
        }
        let l_len = g_dap_locals.len - l_off;
        g_dap_fns.push(DapFn {
            cname:      dap_pool_add(g_dap_map_strs, fv.key),
            kname:      dap_pool_add(g_dap_map_strs, dap_j_member_str(fv, "kname")),
            file:       dap_pool_add(g_dap_map_strs, dap_j_member_str(fv, "file")),
            line:       dap_j_member_i64(fv, "line", 0),
            end_line:   dap_j_member_i64(fv, "end", 0),
            locals_off: l_off,
            locals_len: l_len,
        });
        fv .= fv.next;
    }

    var gc = dap_j_arr_first(json::member(root, "globals"));
    while gc {
        g_dap_globals.push(DapGlobal {
            kname:   dap_pool_add(g_dap_map_strs, dap_j_member_str(gc, "kname")),
            cname:   dap_pool_add(g_dap_map_strs, dap_j_member_str(gc, "cname")),
            storage: dap_pool_add(g_dap_map_strs, dap_j_member_str(gc, "storage")),
            type_id: dap_pool_add(g_dap_map_strs, dap_j_member_str(gc, "type")),
        });
        gc .= gc.next;
    }

    g_dap_map_loaded = true;
    return true;
}

fn dap_map_load_file(path: const u8[:]) -> bool {
    var raw: u8[>..] = [];
    if !read_file(path, raw) { return false; }
    return dap_map_load_text(raw[..]);
}
