// Matched safe Rust SWAR space-scan + 2-word open-addressed table with carries
// matching bench/klang/words_carry.k (same Fibonacci hash_mix and key layout).
use std::convert::TryInto;
mod bench;
use bench::*;

const N: i64 = 4000000;                  // BENCH_N

#[derive(Clone, Copy)]
struct Slot { a: u64, b: u64 }

#[inline(always)]
fn read_le64(bytes: &[u8], off: usize) -> u64 {
    u64::from_le_bytes(bytes[off..off + 8].try_into().unwrap())
}

#[inline(always)]
fn spaces(bytes: &[u8], off: usize) -> u64 {
    const ONES: u64 = 0x0101_0101_0101_0101;
    let lanes = ((read_le64(bytes, off) >> 6) & ONES) ^ ONES;
    lanes.wrapping_mul(0x0102_0408_1020_4080) >> 56
}

#[inline(always)]
fn hash_mix(x: u64) -> u64 {
    let h = x.wrapping_mul(0x9e37_79b9_7f4a_7c15);
    h ^ (h >> 32)
}

fn main() {
    let vocab = (N / 10 + 16) as usize;
    let mut r: u64 = 12345;
    let mut dict: Vec<([u8; 15], u8)> = Vec::with_capacity(vocab);
    for _ in 0..vocab {
        let mut w = [0u8; 15];
        r = xs_next(r);
        let n = (3 + xs_mod(r, 12)) as usize;
        for j in 0..n {
            r = xs_next(r);
            w[j] = b'a' + xs_mod(r, 26) as u8;
        }
        w[n] = b' ';
        dict.push((w, (n + 1) as u8));
    }
    let mut text: Vec<u8> = Vec::new();
    for _ in 0..N {
        r = xs_next(r);
        let a = xs_mod(r, vocab as i64) as usize;
        let k = (a * a) / vocab;
        let (ref w, len) = dict[k];
        text.extend_from_slice(&w[..len as usize]);
    }
    let mut words: Vec<u32> = Vec::with_capacity(N as usize);
    let mut pos: usize = 0;
    while text.len() - pos >= 32 {
        let chunk = &text[pos..pos + 32];
        let mut mask = spaces(chunk, 0) | (spaces(chunk, 8) << 8)
                     | (spaces(chunk, 16) << 16) | (spaces(chunk, 24) << 24);
        while mask != 0 {
            words.push((pos + mask.trailing_zeros() as usize) as u32);
            mask &= mask - 1;
        }
        pos += 32;
    }
    while pos < text.len() {
        if text[pos] == b' ' { words.push(pos as u32); }
        pos += 1;
    }
    text.extend_from_slice(&[0u8; 16]);
    let mut low = [0u64; 15];
    let mut high = [0u64; 15];
    for i in 3..15 {
        low[i] = if i < 8 { (1u64 << (8 * i)) - 1 } else { u64::MAX };
        if i > 8 { high[i] = (1u64 << (8 * (i - 8))) - 1; }
    }
    let nslots = (vocab * 2).next_power_of_two().max(16);
    let mask = (nslots - 1) as u64;
    let mut slots = vec![Slot { a: 0, b: 0 }; nslots];
    let mut carries: Vec<u32> = Vec::new();
    let mut distinct: i64 = 0;
    let mut lo: usize = 0;
    for &hi_u32 in &words {
        let hi = hi_u32 as usize;
        let n = hi - lo;
        let a = read_le64(&text, lo) & low[n];
        let key = (read_le64(&text, lo + 8) & high[n]) | ((n as u64) << 48);
        lo = hi + 1;
        let mut idx = (hash_mix(a ^ key.rotate_left(19)) & mask) as usize;
        let unit: u64 = 1 << 52;
        loop {
            let s = slots[idx];
            let old = s.b;
            if old == 0 {
                slots[idx] = Slot { a, b: key | unit };
                distinct += 1;
                break;
            }
            if s.a == a && (old & 0xf_ffff_ffff_ffff) == key {
                if (old >> 52) == 4095 {
                    carries.push(idx as u32);
                    slots[idx].b = key;
                } else {
                    slots[idx].b = old + unit;
                }
                break;
            }
            idx = (idx + 1) & (mask as usize);
        }
    }
    let mut total: i64 = 0;
    for s in &slots {
        total += (s.b >> 52) as i64 * (((s.b >> 48) & 15) as i64 + (s.a & 255) as i64);
    }
    for &idx in &carries {
        let s = slots[idx as usize];
        total += 4096 * (((s.b >> 48) & 15) as i64 + (s.a & 255) as i64);
    }
    emit(words.len() as i64);
    emit(distinct);
    emit(total);
}
