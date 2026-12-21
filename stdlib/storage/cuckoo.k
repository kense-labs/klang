// The K standard library: `storage.cuckoo` — pure-K Cuckoo Filter (4-slot
// buckets, non-zero 8-bit fingerprints, XOR alternate bucket eviction,
// deletion support) with formally verified fingerprint and slot invariants.

namespace cuckoo;

import std;
import hash;

const CUCKOO_SLOTS:     i64 = 4;
const CUCKOO_MAX_KICKS: i64 = 128;

root struct CuckooFilter {
    slots:       u8[>..] = [],
    num_buckets: i64     = 0,
    mask:        u64     = 0,
    len:         i64     = 0,
    kick_seed:   u64     = 0x9e3779b97f4a7c15,
}

fn cuckoo_nonzero_fp(raw_byte: u8) -> u8
    ensures nonzero: result >= 1
{
    return if raw_byte == 0 { 1 } else { raw_byte };
}

fn cuckoo_valid_bucket(idx: i64, num_buckets: i64) -> bool
    ensures valid: result == (0 <= idx && idx < num_buckets)
{
    return 0 <= idx && idx < num_buckets;
}

fn cuckoo_slot_offset(bucket: i64, slot: i64) -> i64
    requires 0 <= bucket && bucket <= 1000000 && 0 <= slot && slot < CUCKOO_SLOTS
    ensures exact: result == bucket * CUCKOO_SLOTS + slot && result >= 0
{
    return bucket * CUCKOO_SLOTS + slot;
}

fn init(cf: CuckooFilter&, min_buckets: i64) -> bool {
    if min_buckets < 1 || min_buckets > 1048576 { return false; }
    var nb: i64 = 1;
    while nb < min_buckets { nb *= 2; }
    cf.num_buckets = nb;
    cf.mask = (nb - 1) as! u64;
    cf.slots.resize(0);
    cf.slots.resize(nb * CUCKOO_SLOTS, 0);
    cf.len = 0;
    return true;
}

fn fp_and_b1(cf: const CuckooFilter&, key: const u8[:]) -> u8, i64 {
    let h = hash::fnv1a_64(key);
    let fp = cuckoo_nonzero_fp(((h >> 56) & 0xFF) as! u8);
    let b1: i64 = (h & cf.mask) as! i64;
    return fp, b1;
}

fn alt_bucket(cf: const CuckooFilter&, b: i64, fp: u8) -> i64 {
    let fh = (((fp as u64) * 0x5bd1e995) | 1) & cf.mask;
    return ((b as! u64) ^ fh) as! i64;
}

fn bucket_try_put(cf: CuckooFilter&, b: i64, fp: u8) -> bool {
    for s in CUCKOO_SLOTS {
        let off = cuckoo_slot_offset(b, s);
        if cf.slots[off] == 0 {
            cf.slots[off] = fp;
            return true;
        }
    }
    return false;
}

fn insert(cf: CuckooFilter&, key: const u8[:]) -> bool {
    if cf.num_buckets <= 0 { return false; }
    var fp: u8  = 0;
    var i1: i64 = 0;
    fp, i1 = fp_and_b1(cf, key);
    let i2 = alt_bucket(cf, i1, fp);
    if bucket_try_put(cf, i1, fp) || bucket_try_put(cf, i2, fp) {
        cf.len += 1;
        return true;
    }
    var cur_b = i1;
    var cur_fp = fp;
    for _ in CUCKOO_MAX_KICKS {
        cf.kick_seed = cf.kick_seed * 6364136223846793005 + 1;
        let pick: i64 = ((cf.kick_seed >> 32) & 3) as! i64;
        let off = cuckoo_slot_offset(cur_b, pick);
        let evicted = cf.slots[off];
        cf.slots[off] = cur_fp;
        cur_fp = evicted;
        cur_b = alt_bucket(cf, cur_b, cur_fp);
        if bucket_try_put(cf, cur_b, cur_fp) {
            cf.len += 1;
            return true;
        }
    }
    return false;
}

fn bucket_has(cf: const CuckooFilter&, b: i64, fp: u8) -> bool {
    for s in CUCKOO_SLOTS {
        if cf.slots[cuckoo_slot_offset(b, s)] == fp { return true; }
    }
    return false;
}

fn contains(cf: const CuckooFilter&, key: const u8[:]) -> bool {
    if cf.num_buckets <= 0 { return false; }
    var fp: u8  = 0;
    var i1: i64 = 0;
    fp, i1 = fp_and_b1(cf, key);
    let i2 = alt_bucket(cf, i1, fp);
    return bucket_has(cf, i1, fp) || bucket_has(cf, i2, fp);
}

fn bucket_del(cf: CuckooFilter&, b: i64, fp: u8) -> bool {
    for s in CUCKOO_SLOTS {
        let off = cuckoo_slot_offset(b, s);
        if cf.slots[off] == fp {
            cf.slots[off] = 0;
            return true;
        }
    }
    return false;
}

fn remove(cf: CuckooFilter&, key: const u8[:]) -> bool {
    if cf.num_buckets <= 0 { return false; }
    var fp: u8  = 0;
    var i1: i64 = 0;
    fp, i1 = fp_and_b1(cf, key);
    let i2 = alt_bucket(cf, i1, fp);
    if bucket_del(cf, i1, fp) || bucket_del(cf, i2, fp) {
        cf.len -= 1;
        return true;
    }
    return false;
}

fn count(cf: const CuckooFilter&) -> i64 {
    return cf.len;
}
