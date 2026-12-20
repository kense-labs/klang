// The K standard library: `collections.consistent_hash` — Google Jump
// Consistent Hash (O(ln N) zero-memory sharding) and weighted virtual-node
// consistent hashing ring (`HashRing`) with distinct replica selection.

namespace consistent_hash;

import std;

struct VNode {
    hash:    u64 = 0,
    node_id: i32 = 0,
}

root struct HashRing {
    vnodes: VNode[>..] = [],
}

fn ch_valid_buckets(num_buckets: i32) -> bool
    ensures iff_pos: result == (num_buckets > 0)
{
    return num_buckets > 0;
}

fn ring_pick_index(pos: i64, n: i64) -> i64
    requires 0 <= pos && pos <= n && n > 0
    ensures wrapped: 0 <= result && result < n && ((pos < n && result == pos) || (pos == n && result == 0))
{
    return if pos < n { pos } else { 0 };
}

// Lamping & Veach (2014) Jump Consistent Hash: maps `key` uniformly to `[0, num_buckets)`.
// Returns -1 if `num_buckets <= 0`.
fn jump_hash(key: u64, num_buckets: i32) -> i32 {
    if !ch_valid_buckets(num_buckets) { return -1; }
    var k = key;
    var b: i64 = -1;
    var j: i64 = 0;
    while j < num_buckets {
        b = j;
        k = k * 2862933555777941757 + 1;
        let denom = ((k >> 33) + 1) as f64;
        j = ((b + 1) * (2147483648.0 / denom)) as! i64;
    }
    return b as! i32;
}

fn hash_bytes(data: const u8[:]) -> u64 {
    var h: u64 = 14695981039346656037;
    for i in data.len {
        h ^= data[i];
        h *= 1099511628211;
    }
    h ^= h >> 30;
    h *= 0xbf58476d1ce4e5b9;
    h ^= h >> 27;
    h *= 0x94d049bb133111eb;
    return h ^ (h >> 31);
}

fn mix_vnode(node_id: i32, replica: i64) -> u64 {
    var z: u64 = ((node_id as! u64) * 0x9e3779b97f4a7c15) ^ ((replica as! u64) + 0x517cc1b727220a95);
    z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9;
    z = (z ^ (z >> 27)) * 0x94d049bb133111eb;
    return z ^ (z >> 31);
}

fn vnode_count(r: const HashRing&) -> i64 { return r.vnodes.len; }

fn add_node(r: HashRing&, node_id: i32, weight: i64) -> bool {
    if weight <= 0 { return false; }
    for rep in weight {
        let hv = mix_vnode(node_id, rep);
        let vn = VNode { hash: hv, node_id: node_id };
        var lo: i64 = 0;
        var hi = r.vnodes.len;
        while lo < hi {
            let mid = midpoint_i64(lo, hi);
            if r.vnodes[mid].hash < hv { lo = mid + 1; } else { hi = mid; }
        }
        r.vnodes.push(vn);
        var k = r.vnodes.len - 1;
        while k > lo {
            r.vnodes[k] = r.vnodes[k - 1];
            k -= 1;
        }
        r.vnodes[lo] = vn;
    }
    return true;
}

fn remove_node(r: HashRing&, node_id: i32) -> bool {
    var kept: VNode[>..] = [];
    var removed = false;
    for i in r.vnodes.len {
        if r.vnodes[i].node_id == node_id {
            removed = true;
        } else {
            kept.push(r.vnodes[i]);
        }
    }
    r.vnodes.resize(0);
    if kept.len > 0 { r.vnodes.append(kept[..]); }
    return removed;
}

fn lookup_pos(r: const HashRing&, hv: u64) -> i64 {
    var lo: i64 = 0;
    var hi = r.vnodes.len;
    while lo < hi {
        let mid = midpoint_i64(lo, hi);
        if r.vnodes[mid].hash < hv { lo = mid + 1; } else { hi = mid; }
    }
    return ring_pick_index(lo, r.vnodes.len);
}

fn lookup(r: const HashRing&, key: const u8[:]) -> i32, bool {
    if r.vnodes.len == 0 { return -1, false; }
    let idx = lookup_pos(r, hash_bytes(key));
    return r.vnodes[idx].node_id, true;
}

// Collect up to `n` distinct physical `node_id`s walking clockwise from `key`.
fn lookup_n(r: const HashRing&, key: const u8[:], n: i64, out: i32[>..]&) -> i64 {
    if r.vnodes.len == 0 || n <= 0 { return 0; }
    let start = lookup_pos(r, hash_bytes(key));
    var found: i64 = 0;
    for step in r.vnodes.len {
        if found >= n { break; }
        let idx = (start + step) % r.vnodes.len;
        let nid = r.vnodes[idx].node_id;
        var seen = false;
        for j in found {
            if out[out.len - found + j] == nid {
                seen = true;
                break;
            }
        }
        if !seen {
            out.push(nid);
            found += 1;
        }
    }
    return found;
}
