// The K standard library: `collections.piece_table` — classic text-editor
// piece table supporting O(pieces) insert/delete/slice without mutating the
// original read-only buffer.

namespace piece_table;

import std;

struct Piece {
    is_add: bool = false,
    start:  i64  = 0,
    len:    i64  = 0,
}

root struct PieceTable {
    orig:      u8[>..]    = [],
    add_buf:   u8[>..]    = [],
    pieces:    Piece[>..] = [],
    total_len: i64        = 0,
}

fn pt_valid_pos(pos: i64, total: i64) -> bool
    ensures iff_valid: result == (0 <= pos && pos <= total)
{
    return pos >= 0 && pos <= total;
}

fn init(pt: PieceTable&, initial: const u8[:]) {
    pt.orig.resize(0);
    pt.add_buf.resize(0);
    pt.pieces.resize(0);
    pt.total_len = initial.len;
    if initial.len > 0 {
        pt.orig.append(initial);
        pt.pieces.push(Piece { is_add: false, start: 0, len: initial.len });
    }
}

fn len(pt: const PieceTable&) -> i64 { return pt.total_len; }
fn piece_count(pt: const PieceTable&) -> i64 { return pt.pieces.len; }

fn insert(pt: PieceTable&, pos: i64, text: const u8[:]) -> bool {
    if !pt_valid_pos(pos, pt.total_len) { return false; }
    if text.len == 0 { return true; }
    let add_off = pt.add_buf.len;
    pt.add_buf.append(text);
    let new_p = Piece { is_add: true, start: add_off, len: text.len };
    var next: Piece[>..] = [];
    var cur:  i64        = 0;
    var inserted = false;
    for i in pt.pieces.len {
        let p = pt.pieces[i];
        if !inserted && pos >= cur && pos <= cur + p.len {
            let split = pos - cur;
            if split > 0 {
                next.push(Piece { is_add: p.is_add, start: p.start, len: split });
            }
            next.push(new_p);
            if split < p.len {
                next.push(Piece { is_add: p.is_add, start: p.start + split, len: p.len - split });
            }
            inserted = true;
        } else {
            next.push(p);
        }
        cur += p.len;
    }
    if !inserted { next.push(new_p); }
    pt.pieces.resize(0);
    pt.pieces.append(next[..]);
    pt.total_len += text.len;
    return true;
}

fn delete_range(pt: PieceTable&, pos: i64, count: i64) -> bool {
    if pos < 0 || count < 0 || pos + count > pt.total_len { return false; }
    if count == 0 { return true; }
    let del_end = pos + count;
    var next: Piece[>..] = [];
    var cur:  i64        = 0;
    for i in pt.pieces.len {
        let p = pt.pieces[i];
        let p_end = cur + p.len;
        if p_end <= pos || cur >= del_end {
            next.push(p);
        } else {
            if cur < pos {
                next.push(Piece { is_add: p.is_add, start: p.start, len: pos - cur });
            }
            if p_end > del_end {
                let keep_off = del_end - cur;
                next.push(Piece { is_add: p.is_add, start: p.start + keep_off, len: p_end - del_end });
            }
        }
        cur = p_end;
    }
    pt.pieces.resize(0);
    if next.len > 0 { pt.pieces.append(next[..]); }
    pt.total_len -= count;
    return true;
}

fn materialize(pt: const PieceTable&, out: u8[>..]&) {
    for i in pt.pieces.len {
        let p = pt.pieces[i];
        if p.is_add {
            out.append(pt.add_buf[p.start..(p.start + p.len)]);
        } else {
            out.append(pt.orig[p.start..(p.start + p.len)]);
        }
    }
}

fn slice(pt: const PieceTable&, pos: i64, count: i64, out: u8[>..]&) -> bool {
    if pos < 0 || count < 0 || pos + count > pt.total_len { return false; }
    if count == 0 { return true; }
    let want_end = pos + count;
    var cur: i64 = 0;
    for i in pt.pieces.len {
        let p = pt.pieces[i];
        let p_end = cur + p.len;
        if p_end > pos && cur < want_end {
            let lo = if pos > cur { pos - cur } else { 0 };
            let hi = if want_end < p_end { want_end - cur } else { p.len };
            if p.is_add {
                out.append(pt.add_buf[(p.start + lo)..(p.start + hi)]);
            } else {
                out.append(pt.orig[(p.start + lo)..(p.start + hi)]);
            }
        }
        cur = p_end;
    }
    return true;
}
