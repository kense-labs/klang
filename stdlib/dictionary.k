// The K standard library: `dictionary` (docs/stdlib.md).
// Open addressing with linear probing over a power-of-two slot array,
// hash(key) & mask, backward-shift deletion (no tombstones). Keys and
// values are fixed-size; strings are keyed as u8[:] slices into text the
// caller owns, or as inline u8[..k]. A user key type provides
// `fn hash(k: key) -> u64` (and `==`), in its own namespace or the global
// one: `key.hash()` looks in the key type's namespace first (spec §11.1).
// A reference value is an optional one, plain or `in pool`: new slots hold
// default<V>(), which a non-optional reference has none of.
//
// Each slot keeps a tag: 0 when the slot is unused, else the low 31 bits of
// the key's hash with bit 31 set. A probe compares keys only where the tags
// agree, and while the table has at most 2^31 slots the tag holds the home
// slot, so growth and removal never hash a key again (a larger table hashes
// the keys it moves). The table doubles in place at 2/3 load.
//
// The slot array is grow-shrink so that growth can resize it in place
// through a reference (spec §5.2); as a consequence a reference obtained
// from get/get_or_insert, or a binder inside each, may not be in scope at
// the next insert, update, remove or clear (the checker says so).

import std;

extern fn dict_os_random(out: u8[:]) -> bool = "k_os_random_bytes";

struct dictionary_slot<K, V> { key: K, val: V, tag: u32 }
struct dictionary<K, V> { count: i64 = 0, seed: u64 = 0, slots: dictionary_slot<K, V>[>..<] = [] }

fn dict_new_seed() -> u64 {
    var raw: u8[8] = [0x9e, 0x37, 0x79, 0xb9, 0x7f, 0x4a, 0x7c, 0x15];
    let _ = dict_os_random(raw[..]);
    return hash_mix(hash_le64(raw[..], 0) | 1);
}

fn dict_hash<K>(seed: u64, key: K) -> u64 {
    const if same<K, u8[:]> {
        return hash_seeded(key, seed);
    } else const if same<K, const u8[:]> {
        return hash_seeded(key, seed);
    } else {
        return hash_mix(key.hash() ^ seed);
    }
}

fn dict_tag(h: u64) -> u32 { (h as! u32) | 2147483648 }

// The slot holding key, or -1.
fn dict_probe<K, V>(d: dictionary<K, V>&, key: K) -> i64 {
    if d.count == 0 { return -1; }
    let h = dict_hash(d.seed, key);
    let tag = dict_tag(h);
    let mask = d.slots.len - 1;
    var i = (h & (mask as u64)) as i64;
    loop {
        let t = d.slots[i].tag;
        if t == tag {
            if d.slots[i].key == key { return i; }
        } else if t == 0 {
            return -1;
        }
        i = (i + 1) & mask;
    }
}

// The slot holding key, or else the unused slot where it goes, for a table
// that has one.
fn dict_slot<K, V>(d: dictionary<K, V>&, key: K, h: u64) -> i64 {
    let tag = dict_tag(h);
    let mask = d.slots.len - 1;
    var i = (h & (mask as u64)) as i64;
    loop {
        let t = d.slots[i].tag;
        if t == tag {
            if d.slots[i].key == key { return i; }
        } else if t == 0 {
            return i;
        }
        i = (i + 1) & mask;
    }
}

// Room for one more entry: the table starts at 8 slots and doubles at 2/3
// load. With its two calls dict_grow stays a function of its own rather than
// being inlined into each caller, which keeps the callers small, and the
// stack top that resize fills through stays in a register there
// (docs/implementation.md §6.10).
fn dict_room<K, V>(d: dictionary<K, V>&) {
    if d.slots.len == 0 {
        dict_grow(d, 8);
    } else if (d.count + 1) * 3 > d.slots.len * 2 {
        dict_grow(d, d.slots.len * 2);
    }
}

// Grows the table to cap slots, a power of two above its length, in place:
// the new slots start unused, and every entry is re-placed by a walk over the
// old slots in cyclic order from just after an unused one. Each entry then
// lands within a run of slots that have all been walked already, so no
// entry yet to be moved ever lies on a moved entry's probe path.
fn dict_grow<K, V>(d: dictionary<K, V>&, cap: i64) {
    let old = d.slots.len;
    d.slots.resize(cap, dictionary_slot<K, V> { default<K>(), default<V>(), 0 });
    if d.count == 0 { return; }
    let mask = cap - 1;
    var s = 0;
    while d.slots[s].tag != 0 { s += 1; }
    for k in 1..old {
        var p = s + k;
        if p >= old { p -= old; }
        let t = d.slots[p].tag;
        if t != 0 {
            var q = (t as i64) & mask;
            if mask >= 2147483648 { q = (dict_hash(d.seed, d.slots[p].key) & (mask as u64)) as i64; }
            let e = d.slots[p];
            d.slots[p].tag = 0;
            while d.slots[q].tag != 0 { q = (q + 1) & mask; }
            d.slots[q] = e;
        }
    }
}

// A reference to the value for key, or null.
fn get<K, V>(d: dictionary<K, V>&, key: K) -> V? {
    let i = dict_probe(d, key);
    if i < 0 { return null; }
    return d.slots[i].val;
}

fn contains<K, V>(d: dictionary<K, V>&, key: K) -> bool { dict_probe(d, key) >= 0 }

// Sets key to val; true if the key was new. Probes existing keys before growing
// so updates at the 2/3 load boundary never trigger a spurious rehash.
fn insert<K, V>(d: dictionary<K, V>&, key: K, val: V) -> bool {
    if d.seed == 0 { d.seed = dict_new_seed(); }
    let h = dict_hash(d.seed, key);
    if d.slots.len > 0 {
        let i = dict_slot(d, key, h);
        if d.slots[i].tag != 0 {
            d.slots[i] = dictionary_slot<K, V> { d.slots[i].key, val, d.slots[i].tag };
            return false;
        }
        if (d.count + 1) * 3 <= d.slots.len * 2 {
            d.slots[i] = dictionary_slot<K, V> { key, val, dict_tag(h) };
            d.count += 1;
            return true;
        }
    }
    dict_room(d);
    let i = dict_slot(d, key, h);
    d.slots[i] = dictionary_slot<K, V> { key, val, dict_tag(h) };
    d.count += 1;
    return true;
}

// The value for key, inserted as v0 first if absent.
fn get_or_insert<K, V>(d: dictionary<K, V>&, key: K, v0: V) -> V& {
    if d.seed == 0 { d.seed = dict_new_seed(); }
    let h = dict_hash(d.seed, key);
    if d.slots.len > 0 {
        let i = dict_slot(d, key, h);
        if d.slots[i].tag != 0 { return d.slots[i].val; }
        if (d.count + 1) * 3 <= d.slots.len * 2 {
            d.slots[i] = dictionary_slot<K, V> { key, v0, dict_tag(h) };
            d.count += 1;
            return d.slots[i].val;
        }
    }
    dict_room(d);
    let i = dict_slot(d, key, h);
    d.slots[i] = dictionary_slot<K, V> { key, v0, dict_tag(h) };
    d.count += 1;
    return d.slots[i].val;
}

// F(val&) on the value for key, inserted as v0 first if absent.
fn update<K, V, F>(d: dictionary<K, V>&, key: K, v0: V) {
    F(&get_or_insert(d, key, v0));
}

// Removes key; true if it was there.
fn remove<K, V>(d: dictionary<K, V>&, key: K) -> bool {
    var i = dict_probe(d, key);
    if i < 0 { return false; }
    let mask = d.slots.len - 1;
    var j = i;
    loop {
        j = (j + 1) & mask;
        let t = d.slots[j].tag;
        if t == 0 { break; }
        var h = (t as i64) & mask;
        if mask >= 2147483648 { h = (dict_hash(d.seed, d.slots[j].key) & (mask as u64)) as i64; }
        // An entry whose home is not in the cyclic range (i, j] can move up
        // into the hole without leaving its probe sequence.
        if ((j - h) & mask) >= ((j - i) & mask) {
            d.slots[i] = d.slots[j];
            i = j;
        }
    }
    d.slots[i] = dictionary_slot<K, V> { default<K>(), default<V>(), 0 };
    d.count -= 1;
    return true;
}

fn clear<K, V>(d: dictionary<K, V>&) {
    for &s in d.slots { s = dictionary_slot<K, V> { default<K>(), default<V>(), 0 }; }
    d.count = 0;
}

// Room for n entries without growing.
fn reserve<K, V>(d: dictionary<K, V>&, n: i64) {
    let cap = if n <= 0 { 0 } else if n > 3074457345618258602 { 4611686018427387904 } else { (n * 3 + 1) / 2 };
    let need = max(next_pow2(cap), 8);
    if need > d.slots.len { dict_grow(d, need); }
}

// F(key, val&) for every entry, in no particular order.
fn each<K, V, F>(d: dictionary<K, V>&) {
    for &s in d.slots { if s.tag != 0 { F(s.key, &s.val); } }
}
