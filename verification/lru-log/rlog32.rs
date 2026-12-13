// Matched safe Rust log-structured LRU (24-bit stamp + 8-bit hit delta, 16-wide eviction).
mod bench;
use bench::*;

const N: i64 = 8000000;                  // BENCH_N
const CAP: usize = (N / 8) as usize;
const KEYS: usize = CAP * 2;
const STAMP_MASK: u32 = 0xffffff;
const WINDOW: usize = 16;

#[inline(always)]
fn request(state: u64) -> u64 {
    let a = state % (KEYS as u64);
    ((a * a) / (KEYS as u64)) | (state & 0xf0000000000)
}

fn carry_add(carries: &mut Vec<(u32, i64)>, key: u32) {
    for c in carries.iter_mut() {
        if c.0 == key {
            c.1 += 1;
            return;
        }
    }
    carries.push((key, 1));
}

fn carry_clear(carries: &mut Vec<(u32, i64)>, key: u32) {
    for c in carries.iter_mut() {
        if c.0 == key {
            c.1 = 0;
            return;
        }
    }
}

fn compact(slots: &mut [u32], log: &mut [u32], rmask: usize, evict: u64, t: u64, count: usize) -> u64 {
    let mut live = Vec::with_capacity(count);
    let mut cur = evict;
    while cur <= t {
        let cand = log[(cur as usize) & rmask];
        let w = slots[cand as usize];
        if (w & STAMP_MASK) == (cur as u32) {
            live.push(cand);
        }
        cur += 1;
    }
    assert_eq!(live.len(), count);
    let mut nt: u64 = 0;
    for k in live {
        nt += 1;
        let hi = slots[k as usize] & 0xff000000;
        slots[k as usize] = hi | (nt as u32);
        log[(nt as usize) & rmask] = k;
    }
    nt
}

fn main() {
    let ring = (CAP * 2).next_power_of_two();
    let rmask = ring - 1;
    let mut slots = vec![0u32; KEYS];
    let mut log = vec![0u32; ring];
    let mut carries: Vec<(u32, i64)> = Vec::new();
    let mut count: usize = 0;
    let mut hits: i64 = 0;
    let mut misses: i64 = 0;
    let mut removes: i64 = 0;
    let mut r: u64 = 12345;
    let mut t: u64 = 0;
    let mut evict: u64 = 1;

    let mut ev_cs = [0u32; 16];
    let mut ev_base: u64 = 1;
    let mut ev_mask: u32 = 0;

    let mut pending = [0u64; WINDOW];
    let init = (N as usize).min(WINDOW);
    for j in 0..init {
        r = xs_next(r);
        pending[j] = request(r);
    }

    for op in 0..(N as usize) {
        let j = op & (WINDOW - 1);
        let current = pending[j];
        if op + WINDOW < (N as usize) {
            r = xs_next(r);
            pending[j] = request(r);
        }
        let key = (current & 0xffffffff) as usize;
        let w = slots[key];
        let st = w & STAMP_MASK;
        if (current >> 40) == 0 {
            if st != 0 {
                slots[key] = 0;
                if !carries.is_empty() { carry_clear(&mut carries, key as u32); }
                count -= 1;
                removes += 1;
            }
            continue;
        }
        if t - evict + 1 >= (ring as u64) || t >= 0xfffffe {
            t = compact(&mut slots, &mut log, rmask, evict, t, count);
            evict = 1;
            ev_mask = 0;
        }
        t += 1;
        if st != 0 {
            hits += 1;
            let mut hi = w >> 24;
            if hi == 255 {
                carry_add(&mut carries, key as u32);
                hi = 0;
            } else {
                hi += 1;
            }
            slots[key] = (hi << 24) | (t as u32);
            log[(t as usize) & rmask] = key as u32;
        } else {
            misses += 1;
            if count == CAP {
                let mut evicted = false;
                while !evicted {
                    if ev_mask != 0 {
                        let off = ev_mask.trailing_zeros() as u64;
                        ev_mask &= ev_mask - 1;
                        let victim = ev_cs[off as usize];
                        let et = (ev_base + off) as u32;
                        evict = if ev_mask != 0 { ev_base + (ev_mask.trailing_zeros() as u64) } else { ev_base + 16 };
                        if (slots[victim as usize] & STAMP_MASK) == et {
                            slots[victim as usize] = 0;
                            if !carries.is_empty() { carry_clear(&mut carries, victim); }
                            evicted = true;
                        }
                    } else if t - evict >= 16 {
                        ev_base = evict;
                        let mut ws = [0u32; 16];
                        for k in 0..16 {
                            ev_cs[k] = log[((ev_base + k as u64) as usize) & rmask];
                        }
                        for k in 0..16 {
                            ws[k] = slots[ev_cs[k] as usize];
                        }
                        let mut mask: u32 = 0;
                        for k in 0..16 {
                            if (ws[k] & STAMP_MASK) == ((ev_base + k as u64) as u32) {
                                mask |= 1u32 << k;
                            }
                        }
                        if mask != 0 {
                            let off = mask.trailing_zeros() as u64;
                            mask &= mask - 1;
                            ev_mask = mask;
                            evict = if mask != 0 { ev_base + (mask.trailing_zeros() as u64) } else { ev_base + 16 };
                            let victim = ev_cs[off as usize];
                            slots[victim as usize] = 0;
                            if !carries.is_empty() { carry_clear(&mut carries, victim); }
                            evicted = true;
                        } else {
                            evict = ev_base + 16;
                        }
                    } else {
                        let cand = log[(evict as usize) & rmask];
                        let et = evict as u32;
                        evict += 1;
                        if (slots[cand as usize] & STAMP_MASK) == et {
                            slots[cand as usize] = 0;
                            if !carries.is_empty() { carry_clear(&mut carries, cand); }
                            evicted = true;
                        }
                    }
                }
            } else {
                count += 1;
            }
            slots[key] = t as u32;
            log[(t as usize) & rmask] = key as u32;
        }
    }

    let mut walk: u64 = 0;
    let mut vals: i64 = 0;
    let mut cur = t;
    let mut rem = count;
    while rem > 0 && cur >= evict + 15 {
        let mut cs = [0u32; 16];
        let mut ws = [0u32; 16];
        for k in 0..16 {
            cs[k] = log[((cur - k as u64) as usize) & rmask];
        }
        for k in 0..16 {
            ws[k] = slots[cs[k] as usize];
        }
        for k in 0..16 {
            let cand = cs[k] as u64;
            let w = ws[k];
            let live = (w & STAMP_MASK) == ((cur - k as u64) as u32);
            if live {
                walk = walk.wrapping_mul(31).wrapping_add(cand);
                vals += (cand % 1000) as i64 + (w >> 24) as i64;
                rem -= 1;
            }
        }
        cur -= 16;
    }
    while rem > 0 {
        let cand = log[(cur as usize) & rmask] as u64;
        let w = slots[cand as usize];
        if (w & STAMP_MASK) == (cur as u32) {
            walk = walk.wrapping_mul(31).wrapping_add(cand);
            vals += (cand % 1000) as i64 + (w >> 24) as i64;
            rem -= 1;
        }
        cur -= 1;
    }
    for &(_, blocks) in &carries {
        vals += blocks * 256;
    }
    emit(hits);
    emit(misses);
    emit(removes);
    emit(count as i64);
    println!("{}", walk);
    emit(vals);
}
