// The K standard library: `sync.crdt` — pure-K state-based Conflict-Free
// Replicated Data Types (GCounter, PNCounter, LWWRegister, ORSet) with
// formally verified join-semilattice & tie-break invariants.

namespace crdt;

import std;

fn crdt_g_merge_slot(a: i64, b: i64) -> i64
    requires a >= 0 && b >= 0
    ensures lub: result >= a && result >= b && (result == a || result == b)
{
    return if a >= b { a } else { b };
}

fn crdt_pn_diff(p: i64, n: i64) -> i64
    requires 0 <= p && p <= 1000000000 && 0 <= n && n <= 1000000000
    ensures exact: result == p - n
{
    return p - n;
}

fn crdt_lww_beats(ts_a: i64, rep_a: i64, ts_b: i64, rep_b: i64) -> bool
    ensures total_tiebreak: result == (ts_a > ts_b || (ts_a == ts_b && rep_a > rep_b))
{
    return ts_a > ts_b || (ts_a == ts_b && rep_a > rep_b);
}

// ============================================================================
// GCounter (Grow-only per-replica counter)
// ============================================================================

root struct GCounter {
    slots: i64[>..] = [],
}

fn gcounter_init(g: GCounter&, num_replicas: i64) {
    g.slots.clear();
    for _ in num_replicas { g.slots.push(0); }
}

fn gcounter_inc(g: GCounter&, replica: i64, delta: i64) -> bool {
    if replica < 0 || replica >= g.slots.len || delta < 0 { return false; }
    g.slots[replica] += delta;
    return true;
}

fn gcounter_value(g: const GCounter&) -> i64 {
    var sum: i64 = 0;
    for i in g.slots.len { sum += g.slots[i]; }
    return sum;
}

fn gcounter_merge(dst: GCounter&, other: const GCounter&) {
    while dst.slots.len < other.slots.len { dst.slots.push(0); }
    for i in other.slots.len {
        dst.slots[i] = crdt_g_merge_slot(dst.slots[i], other.slots[i]);
    }
}

// ============================================================================
// PNCounter (Increment / Decrement counter)
// ============================================================================

root struct PNCounter {
    pos: i64[>..] = [],
    neg: i64[>..] = [],
}

fn pncounter_init(pn: PNCounter&, num_replicas: i64) {
    pn.pos.clear();
    pn.neg.clear();
    for _ in num_replicas {
        pn.pos.push(0);
        pn.neg.push(0);
    }
}

fn pncounter_inc(pn: PNCounter&, replica: i64, delta: i64) -> bool {
    if replica < 0 || replica >= pn.pos.len || delta < 0 { return false; }
    pn.pos[replica] += delta;
    return true;
}

fn pncounter_dec(pn: PNCounter&, replica: i64, delta: i64) -> bool {
    if replica < 0 || replica >= pn.neg.len || delta < 0 { return false; }
    pn.neg[replica] += delta;
    return true;
}

fn pncounter_value(pn: const PNCounter&) -> i64 {
    var ps: i64 = 0;
    var ns: i64 = 0;
    for i in pn.pos.len { ps += pn.pos[i]; }
    for i in pn.neg.len { ns += pn.neg[i]; }
    return crdt_pn_diff(ps, ns);
}

fn pncounter_merge(dst: PNCounter&, other: const PNCounter&) {
    while dst.pos.len < other.pos.len { dst.pos.push(0); }
    while dst.neg.len < other.neg.len { dst.neg.push(0); }
    for i in other.pos.len { dst.pos[i] = crdt_g_merge_slot(dst.pos[i], other.pos[i]); }
    for i in other.neg.len { dst.neg[i] = crdt_g_merge_slot(dst.neg[i], other.neg[i]); }
}

// ============================================================================
// LWWRegister (Last-Write-Wins Register with deterministic replica tie-break)
// ============================================================================

struct LWWRegister {
    val:     i64 = 0,
    ts:      i64 = 0,
    replica: i64 = 0,
}

fn lww_write(reg: LWWRegister&, val: i64, ts: i64, replica: i64) -> bool {
    if crdt_lww_beats(ts, replica, reg.ts, reg.replica) {
        reg.val = val;
        reg.ts = ts;
        reg.replica = replica;
        return true;
    }
    return false;
}

fn lww_merge(dst: LWWRegister&, other: LWWRegister) {
    let _ = lww_write(dst, other.val, other.ts, other.replica);
}

// ============================================================================
// ORSet (Observed-Remove Set with `(elem, replica, seq)` dot tags)
// ============================================================================

root struct ORSet {
    add_elem: i64[>..] = [],
    add_rep:  i64[>..] = [],
    add_seq:  i64[>..] = [],
    rem_rep:  i64[>..] = [],
    rem_seq:  i64[>..] = [],
    next_seq: i64      = 1,
}

fn orset_has_dot(reps: const i64[:], seqs: const i64[:], rep: i64, seq: i64) -> bool {
    for i in reps.len {
        if reps[i] == rep && seqs[i] == seq { return true; }
    }
    return false;
}

fn orset_add(s: ORSet&, elem: i64, replica: i64) {
    let seq = s.next_seq;
    s.next_seq += 1;
    s.add_elem.push(elem);
    s.add_rep.push(replica);
    s.add_seq.push(seq);
}

fn orset_remove(s: ORSet&, elem: i64) {
    for i in s.add_elem.len {
        if s.add_elem[i] == elem && !orset_has_dot(s.rem_rep[..], s.rem_seq[..], s.add_rep[i], s.add_seq[i]) {
            s.rem_rep.push(s.add_rep[i]);
            s.rem_seq.push(s.add_seq[i]);
        }
    }
}

fn orset_contains(s: const ORSet&, elem: i64) -> bool {
    for i in s.add_elem.len {
        if s.add_elem[i] == elem && !orset_has_dot(s.rem_rep[..], s.rem_seq[..], s.add_rep[i], s.add_seq[i]) {
            return true;
        }
    }
    return false;
}

// Add-wins concurrent merge: union of add-dots and remove-tombstone dots.
fn orset_merge(dst: ORSet&, other: const ORSet&) {
    for i in other.add_elem.len {
        if !orset_has_dot(dst.add_rep[..], dst.add_seq[..], other.add_rep[i], other.add_seq[i]) {
            dst.add_elem.push(other.add_elem[i]);
            dst.add_rep.push(other.add_rep[i]);
            dst.add_seq.push(other.add_seq[i]);
        }
    }
    for i in other.rem_rep.len {
        if !orset_has_dot(dst.rem_rep[..], dst.rem_seq[..], other.rem_rep[i], other.rem_seq[i]) {
            dst.rem_rep.push(other.rem_rep[i]);
            dst.rem_seq.push(other.rem_seq[i]);
        }
    }
}
