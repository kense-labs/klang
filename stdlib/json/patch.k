// The K standard library: `json.patch` — pure-K RFC 7396 JSON Merge Patch
// and atomic RFC 6902 JSON Patch (`add`, `remove`, `replace`, `move`, `copy`, `test`)
// with strict depth and operation-count anti-DoS caps.

namespace json_patch;

import std;
import json;
import json.pointer;

const K_NULL: i32 = 0;
const K_BOOL: i32 = 1;
const K_INT:  i32 = 2;
const K_NUM:  i32 = 3;
const K_STR:  i32 = 4;
const K_ARR:  i32 = 5;
const K_OBJ:  i32 = 6;

struct PNode {
    kind:  i32  = 0,
    bval:  bool = false,
    ival:  i64  = 0,
    fval:  f64  = 0.0,
    s_off: i64  = 0,
    s_len: i64  = 0,
    k_off: i64  = 0,
    k_len: i64  = 0,
    first: i64  = -1,
    next:  i64  = -1,
}

root struct PatchDoc {
    nodes: PNode[>..] = [],
    pool:  u8[>..]    = [],
}

fn push_str(doc: PatchDoc&, s: const u8[:]) -> i64, i64 {
    let off = doc.pool.len;
    doc.pool.append(s);
    return off, s.len;
}

fn node_key(doc: PatchDoc&, id: i64) -> const u8[:] {
    let n = doc.nodes[id];
    return doc.pool[n.k_off..n.k_off + n.k_len];
}

fn node_str(doc: PatchDoc&, id: i64) -> const u8[:] {
    let n = doc.nodes[id];
    return doc.pool[n.s_off..n.s_off + n.s_len];
}

recursive fn import_node(doc: PatchDoc&, src: json::Node?) -> i64 {
    let id = doc.nodes.len;
    doc.nodes.push(PNode { .. });
    guard src else { return id; }
    let ko, kl = push_str(doc, src.key);
    doc.nodes[id].k_off = ko;
    doc.nodes[id].k_len = kl;
    match src.val {
        Null => { doc.nodes[id].kind = K_NULL; },
        Bool b => { doc.nodes[id].kind = K_BOOL; doc.nodes[id].bval = b.v; },
        Int iv => { doc.nodes[id].kind = K_INT; doc.nodes[id].ival = iv.v; },
        Num nv => { doc.nodes[id].kind = K_NUM; doc.nodes[id].fval = nv.v; },
        Str sv => {
            doc.nodes[id].kind = K_STR;
            let so, sl = push_str(doc, sv.s);
            doc.nodes[id].s_off = so;
            doc.nodes[id].s_len = sl;
        },
        Arr => {
            doc.nodes[id].kind = K_ARR;
            var prev: i64         = -1;
            var ch:   json::Node? = src.first;
            while ch {
                let cid = import_node(doc, ch);
                if prev < 0 { doc.nodes[id].first = cid; } else { doc.nodes[prev].next = cid; }
                prev = cid;
                ch .= ch.next;
            }
        },
        Obj => {
            doc.nodes[id].kind = K_OBJ;
            var prev: i64         = -1;
            var ch:   json::Node? = src.first;
            while ch {
                let cid = import_node(doc, ch);
                if prev < 0 { doc.nodes[id].first = cid; } else { doc.nodes[prev].next = cid; }
                prev = cid;
                ch .= ch.next;
            }
        },
    }
    return id;
}

recursive fn clone_node(doc: PatchDoc&, src_id: i64) -> i64 {
    let orig = doc.nodes[src_id];
    let id = doc.nodes.len;
    doc.nodes.push(PNode {
        kind:  orig.kind,
        bval:  orig.bval,
        ival:  orig.ival,
        fval:  orig.fval,
        s_off: orig.s_off,
        s_len: orig.s_len,
        k_off: orig.k_off,
        k_len: orig.k_len,
        first: -1,
        next:  -1,
    });
    if orig.kind == K_ARR || orig.kind == K_OBJ {
        var prev: i64 = -1;
        var cur = orig.first;
        while cur >= 0 {
            let nxt = doc.nodes[cur].next;
            let cid = clone_node(doc, cur);
            if prev < 0 { doc.nodes[id].first = cid; } else { doc.nodes[prev].next = cid; }
            prev = cid;
            cur = nxt;
        }
    }
    return id;
}

fn obj_find(doc: PatchDoc&, obj_id: i64, key: const u8[:]) -> i64, i64 {
    var prev: i64 = -1;
    var cur = doc.nodes[obj_id].first;
    while cur >= 0 {
        if node_key(doc, cur) == key { return cur, prev; }
        prev = cur;
        cur = doc.nodes[cur].next;
    }
    return -1, prev;
}

fn obj_set(doc: PatchDoc&, obj_id: i64, key: const u8[:], val_id: i64) {
    let ko, kl = push_str(doc, key);
    doc.nodes[val_id].k_off = ko;
    doc.nodes[val_id].k_len = kl;
    let found, prev = obj_find(doc, obj_id, key);
    if found >= 0 {
        doc.nodes[val_id].next = doc.nodes[found].next;
        if prev < 0 { doc.nodes[obj_id].first = val_id; } else { doc.nodes[prev].next = val_id; }
    } else {
        doc.nodes[val_id].next = -1;
        if prev < 0 { doc.nodes[obj_id].first = val_id; } else { doc.nodes[prev].next = val_id; }
    }
}

fn obj_remove(doc: PatchDoc&, obj_id: i64, key: const u8[:]) -> i64 {
    let found, prev = obj_find(doc, obj_id, key);
    if found < 0 { return -1; }
    if prev < 0 { doc.nodes[obj_id].first = doc.nodes[found].next; }
    else { doc.nodes[prev].next = doc.nodes[found].next; }
    doc.nodes[found].next = -1;
    return found;
}

fn arr_len(doc: PatchDoc&, arr_id: i64) -> i64 {
    var n: i64 = 0;
    var cur = doc.nodes[arr_id].first;
    while cur >= 0 { n += 1; cur = doc.nodes[cur].next; }
    return n;
}

fn arr_get(doc: PatchDoc&, arr_id: i64, idx: i64) -> i64, i64 {
    var prev: i64 = -1;
    var cur = doc.nodes[arr_id].first;
    var k: i64 = 0;
    while cur >= 0 && k < idx {
        prev = cur;
        cur = doc.nodes[cur].next;
        k += 1;
    }
    return cur, prev;
}

fn arr_insert(doc: PatchDoc&, arr_id: i64, idx: i64, val_id: i64) -> bool {
    let n = arr_len(doc, arr_id);
    if idx < 0 || idx > n { return false; }
    let cur, prev = arr_get(doc, arr_id, idx);
    doc.nodes[val_id].next = cur;
    if prev < 0 { doc.nodes[arr_id].first = val_id; } else { doc.nodes[prev].next = val_id; }
    return true;
}

fn arr_remove(doc: PatchDoc&, arr_id: i64, idx: i64) -> i64 {
    let cur, prev = arr_get(doc, arr_id, idx);
    if cur < 0 { return -1; }
    if prev < 0 { doc.nodes[arr_id].first = doc.nodes[cur].next; }
    else { doc.nodes[prev].next = doc.nodes[cur].next; }
    doc.nodes[cur].next = -1;
    return cur;
}

recursive fn nodes_equal(doc: PatchDoc&, a: i64, b: i64) -> bool {
    let na = doc.nodes[a];
    let nb = doc.nodes[b];
    if na.kind != nb.kind { return false; }
    if na.kind == K_NULL { return true; }
    if na.kind == K_BOOL { return na.bval == nb.bval; }
    if na.kind == K_INT { return na.ival == nb.ival; }
    if na.kind == K_NUM { return na.fval == nb.fval; }
    if na.kind == K_STR { return node_str(doc, a) == node_str(doc, b); }
    if na.kind == K_ARR {
        var ca = na.first;
        var cb = nb.first;
        while ca >= 0 && cb >= 0 {
            if !nodes_equal(doc, ca, cb) { return false; }
            ca = doc.nodes[ca].next;
            cb = doc.nodes[cb].next;
        }
        return ca < 0 && cb < 0;
    }
    // K_OBJ: order-independent member equality
    if arr_len(doc, a) != arr_len(doc, b) { return false; }
    var ca = na.first;
    while ca >= 0 {
        let cb, _ = obj_find(doc, b, node_key(doc, ca));
        if cb < 0 || !nodes_equal(doc, ca, cb) { return false; }
        ca = doc.nodes[ca].next;
    }
    return true;
}

recursive fn emit_node(doc: PatchDoc&, id: i64, out: u8[>..]&) {
    let n = doc.nodes[id];
    if n.kind == K_NULL { out.append("null"); return; }
    if n.kind == K_BOOL { json::format_bool(out, n.bval); return; }
    if n.kind == K_INT { json::format_int(out, n.ival); return; }
    if n.kind == K_NUM { json::format_number(out, n.fval); return; }
    if n.kind == K_STR { json::format_string(out, node_str(doc, id)); return; }
    if n.kind == K_ARR {
        out.push('[');
        var cur = n.first;
        var first = true;
        while cur >= 0 {
            if !first { out.push(','); }
            first = false;
            emit_node(doc, cur, out);
            cur = doc.nodes[cur].next;
        }
        out.push(']');
        return;
    }
    out.push('{');
    var cur = n.first;
    var first = true;
    while cur >= 0 {
        if !first { out.push(','); }
        first = false;
        json::format_key(out, node_key(doc, cur));
        emit_node(doc, cur, out);
        cur = doc.nodes[cur].next;
    }
    out.push('}');
}

// ============================================================================
// RFC 7396 JSON Merge Patch
// ============================================================================
recursive fn merge_rec(doc: PatchDoc&, target: i64, patch: i64, depth: i64, max_depth: i64) -> i64, bool {
    if depth > max_depth { return -1, false; }
    if doc.nodes[patch].kind != K_OBJ { return clone_node(doc, patch), true; }
    var res = target;
    if doc.nodes[res].kind != K_OBJ {
        res = doc.nodes.len;
        doc.nodes.push(PNode { kind: K_OBJ });
    }
    var cur = doc.nodes[patch].first;
    while cur >= 0 {
        let nxt = doc.nodes[cur].next;
        let k_off = doc.nodes[cur].k_off;
        let k_len = doc.nodes[cur].k_len;
        if doc.nodes[cur].kind == K_NULL {
            let _ = obj_remove(doc, res, doc.pool[k_off..k_off + k_len]);
        } else {
            let existing, _ = obj_find(doc, res, doc.pool[k_off..k_off + k_len]);
            var base_id = existing;
            if base_id < 0 {
                base_id = doc.nodes.len;
                doc.nodes.push(PNode { kind: K_NULL });
            }
            let merged, ok = merge_rec(doc, base_id, cur, depth + 1, max_depth);
            if !ok { return -1, false; }
            doc.nodes[merged].k_off = k_off;
            doc.nodes[merged].k_len = k_len;
            let found, prev = obj_find(doc, res, doc.pool[k_off..k_off + k_len]);
            if found >= 0 {
                doc.nodes[merged].next = doc.nodes[found].next;
                if prev < 0 { doc.nodes[res].first = merged; } else { doc.nodes[prev].next = merged; }
            } else {
                doc.nodes[merged].next = -1;
                if prev < 0 { doc.nodes[res].first = merged; } else { doc.nodes[prev].next = merged; }
            }
        }
        cur = nxt;
    }
    return res, true;
}

// Apply an RFC 7396 JSON Merge Patch to `target_json`, writing canonical JSON to `out_json`.
fn merge_patch(target_json: const u8[:], patch_json: const u8[:], out_json: u8[>..]&,
               max_depth: i64 = 32) -> bool {
    if max_depth <= 0 { return false; }
    var t_nodes: json::Node[>..] = [];
    var t_dec:   u8[>..]         = [];
    let t_root, t_err = json::parse(target_json, t_nodes, t_dec);
    if t_err.len > 0 || !t_root { return false; }

    var p_nodes: json::Node[>..] = [];
    var p_dec:   u8[>..]         = [];
    let p_root, p_err = json::parse(patch_json, p_nodes, p_dec);
    if p_err.len > 0 || !p_root { return false; }

    var doc = PatchDoc { .. };
    let tid = import_node(doc, t_root);
    let pid = import_node(doc, p_root);
    let res, ok = merge_rec(doc, tid, pid, 0, max_depth);
    if !ok { return false; }
    out_json.clear();
    emit_node(doc, res, out_json);
    return true;
}

// ============================================================================
// RFC 6902 Atomic JSON Patch (`add`, `remove`, `replace`, `move`, `copy`, `test`)
// ============================================================================
fn resolve_parent(doc: PatchDoc&, root_id: i64, ptr: const u8[:],
                  parent_out: i64&, last_tok_out: u8[>..]&) -> bool {
    last_tok_out.clear();
    if ptr.len == 0 || ptr[0] != '/' { return false; }
    var cur = root_id;
    var i:   i64     = 1;
    var tok: u8[>..] = [];
    loop {
        var end = i;
        while end < ptr.len && ptr[end] != '/' { end += 1; }
        tok.clear();
        if !json_pointer::unescape_token(ptr[i..end], tok) { return false; }
        if end >= ptr.len {
            parent_out = cur;
            last_tok_out.append(tok[..]);
            return true;
        }
        if doc.nodes[cur].kind == K_OBJ {
            let nxt, _ = obj_find(doc, cur, tok[..]);
            if nxt < 0 { return false; }
            cur = nxt;
        } else if doc.nodes[cur].kind == K_ARR {
            var idx: i64 = 0;
            if !json_pointer::parse_array_index(tok[..], idx) { return false; }
            let nxt, _ = arr_get(doc, cur, idx);
            if nxt < 0 { return false; }
            cur = nxt;
        } else {
            return false;
        }
        i = end + 1;
    }
}

fn resolve_exact(doc: PatchDoc&, root_id: i64, ptr: const u8[:]) -> i64 {
    if ptr.len == 0 { return root_id; }
    var parent: i64     = -1;
    var tok:    u8[>..] = [];
    if !resolve_parent(doc, root_id, ptr, parent, tok) { return -1; }
    if doc.nodes[parent].kind == K_OBJ {
        let f, _ = obj_find(doc, parent, tok[..]);
        return f;
    }
    if doc.nodes[parent].kind == K_ARR {
        var idx: i64 = 0;
        if !json_pointer::parse_array_index(tok[..], idx) { return -1; }
        let f, _ = arr_get(doc, parent, idx);
        return f;
    }
    return -1;
}

fn op_add(doc: PatchDoc&, root_id: i64&, ptr: const u8[:], val_id: i64) -> bool {
    if ptr.len == 0 {
        root_id = val_id;
        return true;
    }
    var parent: i64     = -1;
    var tok:    u8[>..] = [];
    if !resolve_parent(doc, root_id, ptr, parent, tok) { return false; }
    if doc.nodes[parent].kind == K_OBJ {
        obj_set(doc, parent, tok[..], val_id);
        return true;
    }
    if doc.nodes[parent].kind == K_ARR {
        if tok[..] == "-" {
            return arr_insert(doc, parent, arr_len(doc, parent), val_id);
        }
        var idx: i64 = 0;
        if !json_pointer::parse_array_index(tok[..], idx) { return false; }
        return arr_insert(doc, parent, idx, val_id);
    }
    return false;
}

fn op_remove(doc: PatchDoc&, root_id: i64, ptr: const u8[:]) -> i64 {
    var parent: i64     = -1;
    var tok:    u8[>..] = [];
    if !resolve_parent(doc, root_id, ptr, parent, tok) { return -1; }
    if doc.nodes[parent].kind == K_OBJ { return obj_remove(doc, parent, tok[..]); }
    if doc.nodes[parent].kind == K_ARR {
        var idx: i64 = 0;
        if !json_pointer::parse_array_index(tok[..], idx) { return -1; }
        return arr_remove(doc, parent, idx);
    }
    return -1;
}

fn op_replace(doc: PatchDoc&, root_id: i64&, ptr: const u8[:], val_id: i64) -> bool {
    if ptr.len == 0 {
        root_id = val_id;
        return true;
    }
    var parent: i64     = -1;
    var tok:    u8[>..] = [];
    if !resolve_parent(doc, root_id, ptr, parent, tok) { return false; }
    if doc.nodes[parent].kind == K_OBJ {
        let found, _ = obj_find(doc, parent, tok[..]);
        if found < 0 { return false; }
        obj_set(doc, parent, tok[..], val_id);
        return true;
    }
    if doc.nodes[parent].kind == K_ARR {
        var idx: i64 = 0;
        if !json_pointer::parse_array_index(tok[..], idx) { return false; }
        let cur, prev = arr_get(doc, parent, idx);
        if cur < 0 { return false; }
        doc.nodes[val_id].next = doc.nodes[cur].next;
        if prev < 0 { doc.nodes[parent].first = val_id; } else { doc.nodes[prev].next = val_id; }
        return true;
    }
    return false;
}

fn str_member(obj: json::Node?, name: const u8[:]) -> const u8[:], bool {
    let m = json::member(obj, name);
    if !m { return "", false; }
    match m.val {
        Str s => { return s.s, true; },
        _ => { return "", false; },
    }
}

fn is_proper_prefix(from_ptr: const u8[:], path_ptr: const u8[:]) -> bool {
    if from_ptr.len == 0 { return path_ptr.len > 0; }
    return path_ptr.len > from_ptr.len &&
           path_ptr[..from_ptr.len] == from_ptr &&
           path_ptr[from_ptr.len] == '/';
}

// Atomically apply an RFC 6902 JSON Patch array to `target_json`.
// On any operation failure, leaves `out_json` untouched and returns `false`.
fn apply_patch(target_json: const u8[:], patch_json: const u8[:], out_json: u8[>..]&,
               max_ops: i64 = 128) -> bool {
    if max_ops <= 0 { return false; }
    var t_nodes: json::Node[>..] = [];
    var t_dec:   u8[>..]         = [];
    let t_root, t_err = json::parse(target_json, t_nodes, t_dec);
    if t_err.len > 0 || !t_root { return false; }

    var p_nodes: json::Node[>..] = [];
    var p_dec:   u8[>..]         = [];
    let p_root, p_err = json::parse(patch_json, p_nodes, p_dec);
    if p_err.len > 0 || !p_root { return false; }
    var is_arr = false;
    match p_root.val {
        Arr => { is_arr = true; },
        _ => {},
    }
    if !is_arr { return false; }

    var doc = PatchDoc { .. };
    var root_id = import_node(doc, t_root);

    var ops: i64         = 0;
    var cur: json::Node? = p_root.first;
    while cur {
        ops += 1;
        if ops > max_ops { return false; }
        let op, ok_op = str_member(cur, "op");
        let path, ok_p = str_member(cur, "path");
        if !ok_op || !ok_p { return false; }

        if op == "add" {
            let vn = json::member(cur, "value");
            if !vn { return false; }
            let vid = import_node(doc, vn);
            if !op_add(doc, root_id, path, vid) { return false; }
        } else if op == "remove" {
            if op_remove(doc, root_id, path) < 0 { return false; }
        } else if op == "replace" {
            let vn = json::member(cur, "value");
            if !vn { return false; }
            let vid = import_node(doc, vn);
            if !op_replace(doc, root_id, path, vid) { return false; }
        } else if op == "move" {
            let from_p, ok_f = str_member(cur, "from");
            if !ok_f || is_proper_prefix(from_p, path) { return false; }
            if from_p != path {
                let moved = op_remove(doc, root_id, from_p);
                if moved < 0 || !op_add(doc, root_id, path, moved) { return false; }
            }
        } else if op == "copy" {
            let from_p, ok_f = str_member(cur, "from");
            if !ok_f { return false; }
            let src_id = resolve_exact(doc, root_id, from_p);
            if src_id < 0 { return false; }
            let dup = clone_node(doc, src_id);
            if !op_add(doc, root_id, path, dup) { return false; }
        } else if op == "test" {
            let vn = json::member(cur, "value");
            if !vn { return false; }
            let target_id = resolve_exact(doc, root_id, path);
            if target_id < 0 { return false; }
            let expected_id = import_node(doc, vn);
            if !nodes_equal(doc, target_id, expected_id) { return false; }
        } else {
            return false;
        }
        cur .= cur.next;
    }

    out_json.clear();
    emit_node(doc, root_id, out_json);
    return true;
}
