// Pure-K RFC 6901 JSON Pointer evaluation and token escaping on `stdlib/json.k` DOM trees.
namespace json_pointer;

import std;
import json;

// RFC 6901 §3: escape `~` -> `~0` and `/` -> `~1`.
fn escape_token(tok: const u8[:], out: u8[>..]&) {
    for i in tok.len {
        let c = tok[i];
        if c == '~' { out.append("~0"); }
        else if c == '/' { out.append("~1"); }
        else { out.push(c); }
    }
}

// RFC 6901 §4: unescape `~1` -> `/` and `~0` -> `~` (rejects invalid `~` sequences).
fn unescape_token(tok: const u8[:], out: u8[>..]&) -> bool {
    var i: i64 = 0;
    while i < tok.len {
        if tok[i] == '~' {
            if i + 1 >= tok.len { return false; }
            let nxt = tok[i + 1];
            if nxt == '0' { out.push('~'); }
            else if nxt == '1' { out.push('/'); }
            else { return false; }
            i += 2;
        } else {
            out.push(tok[i]);
            i += 1;
        }
    }
    return true;
}

// Parse a strict RFC 6901 array index (`0` or `[1-9][0-9]*`; rejects leading zeros and `-`).
fn parse_array_index(tok: const u8[:], idx_out: i64&) -> bool {
    if tok.len == 0 { return false; }
    if tok.len > 1 && tok[0] == '0' { return false; }
    var v: i64 = 0;
    for i in tok.len {
        let c = tok[i];
        if c < '0' || c > '9' { return false; }
        v = v * 10 + (c - '0');
        if v > 1000000000 { return false; }
    }
    idx_out = v;
    return true;
}

// Resolve an RFC 6901 JSON Pointer (e.g. `""`, `"/users/0/name"`, `"/a~1b"`) from `root`.
// Returns null if the pointer syntax is invalid or the target does not exist.
fn resolve(root: json::Node?, pointer: const u8[:]) -> json::Node? {
    guard root else { return null; }
    if pointer.len == 0 { return root; }
    if pointer[0] != '/' { return null; }

    var cur: json::Node? = root;
    var i:   i64         = 1;
    while true {
        var end = i;
        while end < pointer.len && pointer[end] != '/' { end += 1; }
        var tok: u8[>..] = [];
        if !unescape_token(pointer[i..end], tok) { return null; }

        guard cur else { return null; }
        match cur.val {
            Obj => {
                cur .= json::member(cur, tok[..]);
            },
            Arr => {
                var idx: i64 = 0;
                if !parse_array_index(tok[..], idx) { return null; }
                var child: json::Node? = cur.first;
                var k:     i64         = 0;
                while child && k < idx {
                    child .= child.next;
                    k += 1;
                }
                cur .= child;
            },
            _ => {
                return null;
            },
        }
        if end >= pointer.len { break; }
        i = end + 1;
    }
    return cur;
}
