// The K standard library: `collections.hll`: HyperLogLog streaming cardinality
// estimator (1024 registers = 1 KiB fixed footprint, SipHash-2-4, Linear Counting
// small-range correction, and lossless merge).

namespace hll;

import std;
import math;
import hash;

const P:       i64 = 10;
const M:       i64 = 1024;
const ALPHA_M: f64 = 0.7205410997876926; // 0.7213 / (1 + 1.079 / 1024)
const SIP_K0:  u64 = 0x243f6a8885a308d3;
const SIP_K1:  u64 = 0x13198a2e03707344;

struct HyperLogLog {
    regs: u8[1024] = [0; 1024],
}

// Observe one element `item` in the stream.
fn add(h: HyperLogLog&, item: const u8[:]) {
    let hv = hash::siphash24(SIP_K0, SIP_K1, item);
    let idx: i64 = (hv >> 54) as! i64;
    // Count leading zeros in the lower 54 bits (sentinel bit at position 9 guarantees <= 54).
    let rem = (hv << 10) | 0x200;
    let rho: u8 = (clz(rem) + 1) as! u8;
    if rho > h.regs[idx] { h.regs[idx] = rho; }
}

// Estimate the number of distinct elements observed so far.
fn count(h: const HyperLogLog&) -> i64 {
    var inv_sum: f64 = 0.0;
    var zeros:   i64 = 0;
    for i in M {
        let r = h.regs[i];
        if r == 0 { zeros += 1; }
        let neg_r: f64 = -(r as f64);
        inv_sum += exp2(neg_r);
    }
    let m_f: f64 = M;
    var est = (ALPHA_M * m_f * m_f) / inv_sum;
    if est <= 2.5 * m_f && zeros > 0 {
        est = m_f * log(m_f / zeros);
    }
    return round(est) as! i64;
}

// Merge `src` into `dst` (element-wise register maximum).
fn merge(dst: HyperLogLog&, src: const HyperLogLog&) {
    for i in M {
        if src.regs[i] > dst.regs[i] { dst.regs[i] = src.regs[i]; }
    }
}

// Reset all registers to zero.
fn clear(h: HyperLogLog&) {
    for i in M { h.regs[i] = 0; }
}
