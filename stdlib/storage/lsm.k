// The K standard library: `storage.lsm` — pure-K LSM-tree storage core:
// sorted MemTable with tombstones, two-way compaction merge, and binary SSTable
// block encode / binary-search lookup with formally verified indexing invariants.

namespace lsm;

import std;

root struct MemTable {
    keys:   u8[>..]   = [],
    k_offs: i64[>..]  = [],
    k_lens: i64[>..]  = [],
    vals:   u8[>..]   = [],
    v_offs: i64[>..]  = [],
    v_lens: i64[>..]  = [],
    tomb:   bool[>..] = [],
}

fn lsm_valid_slot(idx: i64, count: i64) -> bool
    requires count >= 0
    ensures in_bounds: result == (0 <= idx && idx < count)
{
    return idx >= 0 && idx < count;
}

fn lsm_merge_upper_bound(a_len: i64, b_len: i64) -> i64
    requires 0 <= a_len && a_len <= 1000000 && 0 <= b_len && b_len <= 1000000
    ensures bounded: result == a_len + b_len && result >= a_len && result >= b_len
{
    return a_len + b_len;
}

fn lsm_midpoint(lo: i64, hi: i64) -> i64
    requires 0 <= lo && lo < hi && hi <= 1000000000
    ensures in_range: lo <= result && result < hi
{
    return lo + (hi - lo) / 2;
}

fn cmp_bytes(a: const u8[:], b: const u8[:]) -> i32 {
    let n = if a.len < b.len { a.len } else { b.len };
    for i in n {
        if a[i] < b[i] { return -1; }
        if a[i] > b[i] { return 1; }
    }
    if a.len < b.len { return -1; }
    if a.len > b.len { return 1; }
    return 0;
}

fn entry_key(mt: const MemTable&, idx: i64) -> const u8[:] {
    let off = mt.k_offs[idx];
    return mt.keys[off..off + mt.k_lens[idx]];
}

fn entry_val(mt: const MemTable&, idx: i64) -> const u8[:] {
    let off = mt.v_offs[idx];
    return mt.vals[off..off + mt.v_lens[idx]];
}

fn count(mt: const MemTable&) -> i64 {
    return mt.k_offs.len;
}

// Binary search for the insertion index of `key` in sorted MemTable `mt`.
fn lower_bound(mt: const MemTable&, key: const u8[:]) -> i64 {
    var lo: i64 = 0;
    var hi = mt.k_offs.len;
    while lo < hi {
        let mid = lsm_midpoint(lo, hi);
        if cmp_bytes(entry_key(mt, mid), key) < 0 {
            lo = mid + 1;
        } else {
            hi = mid;
        }
    }
    return lo;
}

fn upsert_entry(mt: MemTable&, key: const u8[:], val: const u8[:], is_tomb: bool) {
    let pos = lower_bound(mt, key);
    let vo = mt.vals.len;
    if val.len > 0 { mt.vals.append(val); }
    if lsm_valid_slot(pos, mt.k_offs.len) && cmp_bytes(entry_key(mt, pos), key) == 0 {
        mt.v_offs[pos] = vo;
        mt.v_lens[pos] = val.len;
        mt.tomb[pos] = is_tomb;
        return;
    }
    let ko = mt.keys.len;
    if key.len > 0 { mt.keys.append(key); }
    mt.k_offs.push(0);
    mt.k_lens.push(0);
    mt.v_offs.push(0);
    mt.v_lens.push(0);
    mt.tomb.push(false);
    var i = mt.k_offs.len - 1;
    while i > pos {
        mt.k_offs[i] = mt.k_offs[i - 1];
        mt.k_lens[i] = mt.k_lens[i - 1];
        mt.v_offs[i] = mt.v_offs[i - 1];
        mt.v_lens[i] = mt.v_lens[i - 1];
        mt.tomb[i] = mt.tomb[i - 1];
        i -= 1;
    }
    mt.k_offs[pos] = ko;
    mt.k_lens[pos] = key.len;
    mt.v_offs[pos] = vo;
    mt.v_lens[pos] = val.len;
    mt.tomb[pos] = is_tomb;
}

fn put(mt: MemTable&, key: const u8[:], val: const u8[:]) {
    upsert_entry(mt, key, val, false);
}

fn del(mt: MemTable&, key: const u8[:]) {
    upsert_entry(mt, key, "", true);
}

// Look up `key`. Returns (value_slice, status): 1 = found, 0 = not found, -1 = tombstone.
fn get(mt: const MemTable&, key: const u8[:]) -> const u8[:], i32 {
    let pos = lower_bound(mt, key);
    if !lsm_valid_slot(pos, mt.k_offs.len) || cmp_bytes(entry_key(mt, pos), key) != 0 {
        return "", 0;
    }
    if mt.tomb[pos] { return "", -1; }
    return entry_val(mt, pos), 1;
}

fn append_sorted(dst: MemTable&, key: const u8[:], val: const u8[:], is_tomb: bool) {
    let ko = dst.keys.len;
    if key.len > 0 { dst.keys.append(key); }
    let vo = dst.vals.len;
    if val.len > 0 { dst.vals.append(val); }
    dst.k_offs.push(ko);
    dst.k_lens.push(key.len);
    dst.v_offs.push(vo);
    dst.v_lens.push(val.len);
    dst.tomb.push(is_tomb);
}

// Merge `newer` over `older` into `out`. If `drop_tombs` is true, tombstones are pruned (bottom compaction).
fn merge(newer: const MemTable&, older: const MemTable&, drop_tombs: bool, out: MemTable&) {
    var i: i64 = 0;
    var j: i64 = 0;
    let na = newer.k_offs.len;
    let nb = older.k_offs.len;
    while i < na && j < nb {
        let ka = entry_key(newer, i);
        let kb = entry_key(older, j);
        let c = cmp_bytes(ka, kb);
        if c < 0 {
            if !drop_tombs || !newer.tomb[i] { append_sorted(out, ka, entry_val(newer, i), newer.tomb[i]); }
            i += 1;
        } else if c > 0 {
            if !drop_tombs || !older.tomb[j] { append_sorted(out, kb, entry_val(older, j), older.tomb[j]); }
            j += 1;
        } else {
            if !drop_tombs || !newer.tomb[i] { append_sorted(out, ka, entry_val(newer, i), newer.tomb[i]); }
            i += 1;
            j += 1;
        }
    }
    while i < na {
        if !drop_tombs || !newer.tomb[i] { append_sorted(out, entry_key(newer, i), entry_val(newer, i), newer.tomb[i]); }
        i += 1;
    }
    while j < nb {
        if !drop_tombs || !older.tomb[j] { append_sorted(out, entry_key(older, j), entry_val(older, j), older.tomb[j]); }
        j += 1;
    }
}

fn push_u32_le(v: u32, out: u8[>..]&) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 24) & 0xff) as! u8);
}

fn read_u32_le(buf: const u8[:], pos: i64) -> u32 {
    return buf[pos] | ((buf[pos + 1] as u32) << 8) |
           ((buf[pos + 2] as u32) << 16) | ((buf[pos + 3] as u32) << 24);
}

// Encode a sorted MemTable into a compact binary SSTable block with offset index footer.
// Format: [entries: u8 tomb, u32 klen, u32 vlen, key, val]... [u32 offset_i]... [u32 count]
fn encode_sstable(mt: const MemTable&, out: u8[>..]&) {
    var offs: u32[>..] = [];
    for i in mt.k_offs.len {
        offs.push(out.len as! u32);
        out.push(if mt.tomb[i] { 1 } else { 0 });
        let k = entry_key(mt, i);
        let v = entry_val(mt, i);
        push_u32_le(k.len as! u32, out);
        push_u32_le(v.len as! u32, out);
        if k.len > 0 { out.append(k); }
        if v.len > 0 { out.append(v); }
    }
    for i in offs.len { push_u32_le(offs[i], out); }
    push_u32_le(offs.len as! u32, out);
}

// Binary-search an encoded SSTable block for `key`. Returns (value_slice, status: 1=found, 0=miss, -1=tombstone).
fn sstable_get(sst: const u8[:], key: const u8[:]) -> const u8[:], i32 {
    if sst.len < 4 { return "", 0; }
    let n = read_u32_le(sst, sst.len - 4) as i64;
    let idx_start = sst.len - 4 - n * 4;
    if n == 0 || idx_start < 0 { return "", 0; }
    var lo: i64 = 0;
    var hi = n;
    while lo < hi {
        let mid = lsm_midpoint(lo, hi);
        let off = read_u32_le(sst, idx_start + mid * 4) as i64;
        let klen = read_u32_le(sst, off + 1) as i64;
        let vlen = read_u32_le(sst, off + 5) as i64;
        let ek = sst[off + 9..off + 9 + klen];
        let c = cmp_bytes(ek, key);
        if c == 0 {
            if sst[off] != 0 { return "", -1; }
            return sst[off + 9 + klen..off + 9 + klen + vlen], 1;
        }
        if c < 0 { lo = mid + 1; } else { hi = mid; }
    }
    return "", 0;
}
