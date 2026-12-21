// The K standard library: `diag.audit` — pure-K tamper-evident SHA-256
// hash-chained audit log (`AuditLog` append, chain integrity verification,
// head digest, and JSONL export) with formally verified sequence invariants.

namespace audit;

import std;
import crypto;
import hex;

root struct AuditLog {
    seqs:          i64[>..] = [],
    timestamps:    i64[>..] = [],
    actor_pool:    u8[>..]  = [],
    actor_offs:    i64[>..] = [],
    actor_lens:    i64[>..] = [],
    action_pool:   u8[>..]  = [],
    action_offs:   i64[>..] = [],
    action_lens:   i64[>..] = [],
    resource_pool: u8[>..]  = [],
    resource_offs: i64[>..] = [],
    resource_lens: i64[>..] = [],
    hashes:        u8[>..]  = [], // 32 bytes per entry
}

fn audit_next_seq(cur_count: i64) -> i64
    requires 0 <= cur_count && cur_count <= 1000000000
    ensures monotonic: result == cur_count + 1 && result > cur_count
{
    return cur_count + 1;
}

fn audit_valid_index(idx: i64, count: i64) -> bool
    requires 0 <= count && count <= 1000000000
    ensures valid: result == (0 <= idx && idx < count)
{
    return 0 <= idx && idx < count;
}

fn audit_hash_offset(idx: i64) -> i64
    requires 0 <= idx && idx <= 1000000
    ensures aligned: result == idx * 32 && result >= 0
{
    return idx * 32;
}

fn push_be64(v: i64, out: u8[>..]&) {
    let u = v as! u64;
    for i in 8 {
        let shift: u64 = ((7 - i) * 8) as! u64;
        out.push(((u >> shift) & 0xff) as! u8);
    }
}

fn compute_entry_hash(prev32: const u8[:], seq: i64, ts_sec: i64,
                      actor: const u8[:], action: const u8[:], resource: const u8[:]) -> u8[32] {
    var msg: u8[>..] = [];
    msg.append(prev32);
    push_be64(seq, msg);
    push_be64(ts_sec, msg);
    msg.append(actor);
    msg.push(0);
    msg.append(action);
    msg.push(0);
    msg.append(resource);
    return crypto::sha256(msg[..]);
}

fn entry_count(log: const AuditLog&) -> i64 {
    return log.seqs.len;
}

fn append(log: AuditLog&, ts_sec: i64, actor: const u8[:], action: const u8[:], resource: const u8[:]) -> i64 {
    if actor.len == 0 || action.len == 0 || log.seqs.len >= 1000000 { return -1; }
    let seq = audit_next_seq(log.seqs.len);
    var prev: u8[32] = [0; 32];
    if log.seqs.len > 0 {
        let poff = audit_hash_offset(log.seqs.len - 1);
        for i in 32 { prev[i] = log.hashes[poff + i]; }
    }
    let h = compute_entry_hash(prev[..], seq, ts_sec, actor, action, resource);

    let aoff = log.actor_pool.len;
    log.actor_pool.append(actor);
    let acoff = log.action_pool.len;
    log.action_pool.append(action);
    let roff = log.resource_pool.len;
    if resource.len > 0 { log.resource_pool.append(resource); }

    log.seqs.push(seq);
    log.timestamps.push(ts_sec);
    log.actor_offs.push(aoff);
    log.actor_lens.push(actor.len);
    log.action_offs.push(acoff);
    log.action_lens.push(action.len);
    log.resource_offs.push(roff);
    log.resource_lens.push(resource.len);
    log.hashes.append(h[..]);
    return seq;
}

fn head_hash_hex(log: const AuditLog&, out: u8[>..]&) -> bool {
    out.clear();
    if log.seqs.len == 0 { return false; }
    let off = audit_hash_offset(log.seqs.len - 1);
    hex::encode(out, log.hashes[off..off + 32]);
    return true;
}

// Recompute every SHA-256 link from genesis; returns false immediately on any tamper.
fn verify_chain(log: const AuditLog&) -> bool {
    if log.hashes.len != log.seqs.len * 32 { return false; }
    var prev: u8[32] = [0; 32];
    for i in log.seqs.len {
        if log.seqs[i] != i + 1 { return false; }
        let ao = log.actor_offs[i];
        let aco = log.action_offs[i];
        let ro = log.resource_offs[i];
        let actor = log.actor_pool[ao..ao + log.actor_lens[i]];
        let action = log.action_pool[aco..aco + log.action_lens[i]];
        let resource = log.resource_pool[ro..ro + log.resource_lens[i]];
        let expected = compute_entry_hash(prev[..], log.seqs[i], log.timestamps[i], actor, action, resource);
        let hoff = audit_hash_offset(i);
        if !ct_eq(expected[..], log.hashes[hoff..hoff + 32]) { return false; }
        for k in 32 { prev[k] = expected[k]; }
    }
    return true;
}

fn append_dec(v: i64, out: u8[>..]&) {
    var n = v;
    if n == 0 { out.push('0'); return; }
    if n < 0 { out.push('-'); n = -n; }
    var tmp: u8[24] = [0; 24];
    var k:   i64    = 0;
    while n > 0 {
        tmp[k] = ('0' + (n % 10)) as! u8;
        n /= 10;
        k += 1;
    }
    while k > 0 { k -= 1; out.push(tmp[k]); }
}

fn export_jsonl(log: const AuditLog&, out: u8[>..]&) {
    var hhex: u8[>..] = [];
    for i in log.seqs.len {
        let ao = log.actor_offs[i];
        let aco = log.action_offs[i];
        let ro = log.resource_offs[i];
        let hoff = audit_hash_offset(i);
        hhex.clear();
        hex::encode(hhex, log.hashes[hoff..hoff + 32]);
        out.append("{\"seq\":");
        append_dec(log.seqs[i], out);
        out.append(",\"ts\":");
        append_dec(log.timestamps[i], out);
        out.append(",\"actor\":\"");
        out.append(log.actor_pool[ao..ao + log.actor_lens[i]]);
        out.append("\",\"action\":\"");
        out.append(log.action_pool[aco..aco + log.action_lens[i]]);
        out.append("\",\"resource\":\"");
        out.append(log.resource_pool[ro..ro + log.resource_lens[i]]);
        out.append("\",\"hash\":\"");
        out.append(hhex[..]);
        out.append("\"}\n");
    }
}
