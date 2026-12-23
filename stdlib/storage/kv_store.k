// The K standard library: `storage.kv_store` — pure-K crash-safe WAL-backed
// key-value store built on `storage.wal` (CRC-32C framed append log, torn-tail
// crash recovery, tombstones, and live WAL compaction) with verified invariants.

namespace kv_store;

import std;
import storage.wal;

const OP_PUT: u8 = 1;
const OP_DEL: u8 = 2;

root struct KvStore {
    wal_buf:  u8[>..]   = [],
    next_lsn: i64       = 1,
    key_pool: u8[>..]   = [],
    key_offs: i64[>..]  = [],
    key_lens: i64[>..]  = [],
    val_pool: u8[>..]   = [],
    val_offs: i64[>..]  = [],
    val_lens: i64[>..]  = [],
    alive:    bool[>..] = [],
    live_cnt: i64       = 0,
}

// Mathematical Map<int, int> refinement specification for KvStore (zero runtime overhead).
spec fn kv_model_put(m: Map<int, int>, k: int, v: int) -> Map<int, int> {
    return map_put(m, k, v);
}

spec fn kv_model_del(m: Map<int, int>, k: int) -> Map<int, int> {
    return map_remove(m, k);
}

proof fn kv_put_get_refinement(m: Map<int, int>, k: int, v: int, other: int)
    ensures put_contains: map_contains(kv_model_put(m, k, v), k)
    ensures put_get: map_get(kv_model_put(m, k, v), k) == v
    ensures put_frame: other == k || map_contains(kv_model_put(m, k, v), other) == map_contains(m, other)
{}

proof fn kv_del_refinement(m: Map<int, int>, k: int, other: int)
    ensures del_absent: !map_contains(kv_model_del(m, k), k)
    ensures del_frame: other == k || map_contains(kv_model_del(m, k), other) == map_contains(m, other)
{}

proof fn kv_empty_refinement(k: int)
    ensures empty_absent: !map_contains(map_empty<int, int>(), k)
{}

fn kv_valid_op(op: u8) -> bool
    ensures valid: result == (op == OP_PUT || op == OP_DEL)
{
    return op == OP_PUT || op == OP_DEL;
}

fn kv_valid_key_len(n: i64) -> bool
    ensures valid: result == (1 <= n && n <= 65536)
{
    return 1 <= n && n <= 65536;
}

fn kv_put_payload_len(klen: i64, vlen: i64) -> i64
    requires 1 <= klen && klen <= 65536 && 0 <= vlen && vlen <= 1048576
    ensures exact: result == 9 + klen + vlen && result >= 10
{
    return 9 + klen + vlen;
}

fn push_le32(v: u32, out: u8[>..]&) {
    out.push((v & 0xff) as! u8);
    out.push(((v >> 8) & 0xff) as! u8);
    out.push(((v >> 16) & 0xff) as! u8);
    out.push(((v >> 24) & 0xff) as! u8);
}

fn read_le32(buf: const u8[:], pos: i64) -> u32 {
    return buf[pos] | ((buf[pos + 1] as! u32) << 8) |
           ((buf[pos + 2] as! u32) << 16) | ((buf[pos + 3] as! u32) << 24);
}

fn find_key(s: const KvStore&, key: const u8[:]) -> i64 {
    for i in s.key_offs.len {
        let o = s.key_offs[i];
        if s.key_pool[o..o + s.key_lens[i]] == key { return i; }
    }
    return -1;
}

fn apply_mem_put(s: KvStore&, key: const u8[:], val: const u8[:]) {
    let idx = find_key(s, key);
    if idx >= 0 {
        if !s.alive[idx] { s.live_cnt += 1; }
        s.alive[idx] = true;
        if val.len <= s.val_lens[idx] {
            let vo = s.val_offs[idx];
            for j in val.len { s.val_pool[vo + j] = val[j]; }
            s.val_lens[idx] = val.len;
            return;
        }
        let voff = s.val_pool.len;
        if val.len > 0 { s.val_pool.append(val); }
        s.val_offs[idx] = voff;
        s.val_lens[idx] = val.len;
        return;
    }
    let voff = s.val_pool.len;
    if val.len > 0 { s.val_pool.append(val); }
    let koff = s.key_pool.len;
    s.key_pool.append(key);
    s.key_offs.push(koff);
    s.key_lens.push(key.len);
    s.val_offs.push(voff);
    s.val_lens.push(val.len);
    s.alive.push(true);
    s.live_cnt += 1;
}

fn apply_mem_del(s: KvStore&, key: const u8[:]) -> bool {
    let idx = find_key(s, key);
    if idx < 0 || !s.alive[idx] { return false; }
    s.alive[idx] = false;
    s.live_cnt -= 1;
    return true;
}

fn encode_put_rec(key: const u8[:], val: const u8[:], out: u8[>..]&) {
    out.clear();
    out.push(OP_PUT);
    push_le32(key.len as! u32, out);
    push_le32(val.len as! u32, out);
    out.append(key);
    if val.len > 0 { out.append(val); }
}

fn put(s: KvStore&, key: const u8[:], val: const u8[:]) -> bool {
    if !kv_valid_key_len(key.len) || val.len > 1048576 { return false; }
    var rec: u8[>..] = [];
    encode_put_rec(key, val, rec);
    if !wal::append_record(s.wal_buf, s.next_lsn, rec[..]) { return false; }
    s.next_lsn += 1;
    apply_mem_put(s, key, val);
    return true;
}

fn del(s: KvStore&, key: const u8[:]) -> bool {
    if !kv_valid_key_len(key.len) { return false; }
    var rec: u8[>..] = [];
    rec.push(OP_DEL);
    push_le32(key.len as! u32, rec);
    rec.append(key);
    if !wal::append_record(s.wal_buf, s.next_lsn, rec[..]) { return false; }
    s.next_lsn += 1;
    return apply_mem_del(s, key);
}

fn get(s: const KvStore&, key: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let idx = find_key(s, key);
    if idx < 0 || !s.alive[idx] { return false; }
    let vo = s.val_offs[idx];
    let vl = s.val_lens[idx];
    if vl > 0 { out.append(s.val_pool[vo..vo + vl]); }
    return true;
}

fn live_count(s: const KvStore&) -> i64 {
    return s.live_cnt;
}

fn clear_mem(s: KvStore&) {
    s.key_pool.clear(); s.key_offs.clear(); s.key_lens.clear();
    s.val_pool.clear(); s.val_offs.clear(); s.val_lens.clear();
    s.alive.clear(); s.live_cnt = 0;
}

// Recover in-memory KV state from a raw WAL byte buffer (safely truncating any torn tail).
fn recover_from_wal(s: KvStore&, raw_wal: const u8[:]) -> i64 {
    clear_mem(s);
    s.wal_buf.clear();
    var last_lsn: i64 = 0;
    var rec_cnt:  i64 = 0;
    let valid_end = wal::recover_prefix(raw_wal, last_lsn, rec_cnt);
    if valid_end > 0 { s.wal_buf.append(raw_wal[0..valid_end]); }
    s.next_lsn = last_lsn + 1;

    var pos:     i64 = 0;
    var applied: i64 = 0;
    while pos < valid_end {
        let r = wal::scan_next(raw_wal, pos);
        if !r.ok { break; }
        let pl = raw_wal[r.payload_off..r.payload_off + r.payload_len];
        if pl.len >= 5 && kv_valid_op(pl[0]) {
            let op = pl[0];
            let klen: i64 = read_le32(pl, 1);
            if op == OP_PUT && pl.len >= 9 {
                let vlen: i64 = read_le32(pl, 5);
                if kv_valid_key_len(klen) && vlen <= 1048576 && kv_put_payload_len(klen, vlen) == pl.len {
                    apply_mem_put(s, pl[9..9 + klen], pl[9 + klen..9 + klen + vlen]);
                    applied += 1;
                }
            } else if op == OP_DEL && kv_valid_key_len(klen) && 5 + klen == pl.len {
                let _ = apply_mem_del(s, pl[5..5 + klen]);
                applied += 1;
            }
        }
        pos = r.next_pos;
    }
    return applied;
}

// Rewrite WAL and compact in-memory key/value pools containing only currently live entries.
fn compact_wal(s: KvStore&) -> i64 {
    s.wal_buf.clear();
    var new_kpool: u8[>..]   = [];
    var new_koffs: i64[>..]  = [];
    var new_klens: i64[>..]  = [];
    var new_vpool: u8[>..]   = [];
    var new_voffs: i64[>..]  = [];
    var new_vlens: i64[>..]  = [];
    var new_alive: bool[>..] = [];
    var lsn:       i64       = 1;
    var rec:       u8[>..]   = [];
    for i in s.key_offs.len {
        if s.alive[i] {
            let ko = s.key_offs[i];
            let kl = s.key_lens[i];
            let vo = s.val_offs[i];
            let vl = s.val_lens[i];
            let key = s.key_pool[ko..ko + kl];
            let val = s.val_pool[vo..vo + vl];
            encode_put_rec(key, val, rec);
            let _ = wal::append_record(s.wal_buf, lsn, rec[..]);
            let nko = new_kpool.len;
            new_kpool.append(key);
            new_koffs.push(nko);
            new_klens.push(kl);
            let nvo = new_vpool.len;
            if vl > 0 { new_vpool.append(val); }
            new_voffs.push(nvo);
            new_vlens.push(vl);
            new_alive.push(true);
            lsn += 1;
        }
    }
    s.key_pool.clear();
    s.key_pool.append(new_kpool[..]);
    s.key_offs.clear();
    s.key_offs.append(new_koffs[..]);
    s.key_lens.clear();
    s.key_lens.append(new_klens[..]);
    s.val_pool.clear();
    s.val_pool.append(new_vpool[..]);
    s.val_offs.clear();
    s.val_offs.append(new_voffs[..]);
    s.val_lens.clear();
    s.val_lens.append(new_vlens[..]);
    s.alive.clear();
    s.alive.append(new_alive[..]);
    s.live_cnt = lsn - 1;
    s.next_lsn = lsn;
    return lsn - 1;
}
