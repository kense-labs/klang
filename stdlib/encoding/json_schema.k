// The K standard library: `encoding.json_schema` — JSON Schema Draft-2020-12
// subset validator (`type`, `minimum`, `maximum`, `minLength`, `maxLength`,
// `minItems`, `maxItems`, `required`, `properties`, `items`, `enum`).

namespace json_schema;

import std;
import json;

// Formally verified optional min/max bound check (`< 0` disables that bound).
fn len_in_bounds(n: i64, min_len: i64, max_len: i64) -> bool
    ensures ok: result == ((min_len < 0 || n >= min_len) && (max_len < 0 || n <= max_len))
{
    if min_len >= 0 && n < min_len { return false; }
    if max_len >= 0 && n > max_len { return false; }
    return true;
}

fn eq_str(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn node_matches_type(inst: json::Node&, want: const u8[:]) -> bool {
    return match inst.val {
        Null => eq_str(want, "null"),
        Bool => eq_str(want, "boolean"),
        Int => eq_str(want, "integer") || eq_str(want, "number"),
        Num => eq_str(want, "number"),
        Str => eq_str(want, "string"),
        Arr => eq_str(want, "array"),
        Obj => eq_str(want, "object"),
    };
}

fn nodes_equal(a: json::Node&, b: json::Node&) -> bool {
    return match a.val {
        Null => match b.val { Null => true, _ => false },
        Bool av => match b.val { Bool bv => av.v == bv.v, _ => false },
        Int av => match b.val { Int bv => av.v == bv.v, _ => false },
        Num av => match b.val { Num bv => av.v == bv.v, _ => false },
        Str av => match b.val { Str bv => eq_str(av.s, bv.s), _ => false },
        _ => false,
    };
}

recursive fn validate_node(sch: json::Node&, inst: json::Node&, err_out: u8[>..]&) -> bool {
    // 1. `type`
    let t_node = json::member(sch, "type");
    if t_node {
        let want, ok_t = json::as_string(t_node);
        if ok_t && !node_matches_type(inst, want) {
            err_out.append("type mismatch: expected ");
            err_out.append(want);
            return false;
        }
    }

    // 2. `enum`
    let e_node = json::member(sch, "enum");
    if e_node {
        var matched = false;
        var cur = e_node.first;
        while cur {
            if nodes_equal(inst, cur) {
                matched = true;
                break;
            }
            cur .= cur.next;
        }
        if !matched {
            err_out.append("value not in enum");
            return false;
        }
    }

    // 3. Numeric `minimum` / `maximum`
    let val_f, is_num = json::as_f64(inst);
    if is_num {
        let min_n = json::member(sch, "minimum");
        if min_n {
            let mv, ok_m = json::as_f64(min_n);
            if ok_m && val_f < mv {
                err_out.append("number below minimum");
                return false;
            }
        }
        let max_n = json::member(sch, "maximum");
        if max_n {
            let mv, ok_m = json::as_f64(max_n);
            if ok_m && val_f > mv {
                err_out.append("number above maximum");
                return false;
            }
        }
    }

    // 4. String `minLength` / `maxLength`
    let s_val, is_str = json::as_string(inst);
    if is_str {
        var min_l: i64 = -1;
        var max_l: i64 = -1;
        let mn = json::member(sch, "minLength");
        if mn {
            let v, ok = json::as_i64(mn);
            if ok { min_l = v; }
        }
        let mx = json::member(sch, "maxLength");
        if mx {
            let v, ok = json::as_i64(mx);
            if ok { max_l = v; }
        }
        if !len_in_bounds(s_val.len, min_l, max_l) {
            err_out.append("string length out of bounds");
            return false;
        }
    }

    // 5. Array `minItems` / `maxItems` / `items` and Object `required` / `properties`
    match inst.val {
        Arr arr => {
            var min_i: i64 = -1;
            var max_i: i64 = -1;
            let mn = json::member(sch, "minItems");
            if mn {
                let v, ok = json::as_i64(mn);
                if ok { min_i = v; }
            }
            let mx = json::member(sch, "maxItems");
            if mx {
                let v, ok = json::as_i64(mx);
                if ok { max_i = v; }
            }
            if !len_in_bounds(arr.count, min_i, max_i) {
                err_out.append("array length out of bounds");
                return false;
            }
            let item_sch = json::member(sch, "items");
            if item_sch {
                var elem = inst.first;
                while elem {
                    if !validate_node(item_sch, elem, err_out) { return false; }
                    elem .= elem.next;
                }
            }
        },
        Obj => {
            let req_node = json::member(sch, "required");
            if req_node {
                var rk = req_node.first;
                while rk {
                    let kname, ok_k = json::as_string(rk);
                    if ok_k && !json::member(inst, kname) {
                        err_out.append("missing required property: ");
                        err_out.append(kname);
                        return false;
                    }
                    rk .= rk.next;
                }
            }
            let props = json::member(sch, "properties");
            if props {
                var ps = props.first;
                while ps {
                    let iv = json::member(inst, ps.key);
                    if iv {
                        if !validate_node(ps, iv, err_out) { return false; }
                    }
                    ps .= ps.next;
                }
            }
        },
        _ => {},
    }
    return true;
}

// Validate `instance_json` against `schema_json`. Writes a diagnostic reason into `err_out` on failure.
fn validate(schema_json: const u8[:], instance_json: const u8[:], err_out: u8[>..]&) -> bool {
    var sdoc: json::Node[>..] = [];
    var sdec: u8[>..]         = [];
    let sroot, serr = json::parse(schema_json, sdoc, sdec);
    guard sroot else {
        err_out.append("invalid schema: ");
        err_out.append(serr[..]);
        return false;
    }
    var idoc: json::Node[>..] = [];
    var idec: u8[>..]         = [];
    let iroot, ierr = json::parse(instance_json, idoc, idec);
    guard iroot else {
        err_out.append("invalid instance: ");
        err_out.append(ierr[..]);
        return false;
    }
    return validate_node(sroot, iroot, err_out);
}
