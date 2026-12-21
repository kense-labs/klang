// Matched safe Rust 4-row-grouped 3x3 Gaussian blur matching bench/klang/blur_four.k.
mod bench;
use bench::*;

const W: usize = 2048;                   // BENCH_N
const PASSES: usize = 16;

fn blur(src: &[u8], dst: &mut [u8]) {
    let batches = (W - 2) / 4;
    for batch in 0..batches {
        let lo = batch * 4 * W;
        let s0 = &src[lo..lo + W];
        let s1 = &src[lo + W..lo + 2 * W];
        let s2 = &src[lo + 2 * W..lo + 3 * W];
        let s3 = &src[lo + 3 * W..lo + 4 * W];
        let s4 = &src[lo + 4 * W..lo + 5 * W];
        let s5 = &src[lo + 5 * W..lo + 6 * W];
        let out = &mut dst[lo + W..lo + 5 * W];
        let (d0, rest) = out.split_at_mut(W);
        let (d1, rest) = rest.split_at_mut(W);
        let (d2, d3) = rest.split_at_mut(W);
        for x in 1..W - 1 {
            let h0 = s0[x - 1] as u16 + s0[x] as u16 * 2 + s0[x + 1] as u16;
            let h1 = s1[x - 1] as u16 + s1[x] as u16 * 2 + s1[x + 1] as u16;
            let h2 = s2[x - 1] as u16 + s2[x] as u16 * 2 + s2[x + 1] as u16;
            let h3 = s3[x - 1] as u16 + s3[x] as u16 * 2 + s3[x + 1] as u16;
            let h4 = s4[x - 1] as u16 + s4[x] as u16 * 2 + s4[x + 1] as u16;
            let h5 = s5[x - 1] as u16 + s5[x] as u16 * 2 + s5[x + 1] as u16;
            d0[x] = ((h0 + h1 * 2 + h2) >> 4) as u8;
            d1[x] = ((h1 + h2 * 2 + h3) >> 4) as u8;
            d2[x] = ((h2 + h3 * 2 + h4) >> 4) as u8;
            d3[x] = ((h3 + h4 * 2 + h5) >> 4) as u8;
        }
    }
    for y in (1 + batches * 4)..(W - 1) {
        let lo = (y - 1) * W;
        let a = &src[lo..lo + W];
        let b = &src[lo + W..lo + 2 * W];
        let c = &src[lo + 2 * W..lo + 3 * W];
        let d = &mut dst[lo + W..lo + 2 * W];
        for x in 1..W - 1 {
            let s = a[x - 1] as u16 + a[x] as u16 * 2 + a[x + 1] as u16
                  + b[x - 1] as u16 * 2 + b[x] as u16 * 4 + b[x + 1] as u16 * 2
                  + c[x - 1] as u16 + c[x] as u16 * 2 + c[x + 1] as u16;
            d[x] = (s >> 4) as u8;
        }
    }
}

fn main() {
    let mut a = Vec::with_capacity(W * W);
    let mut r: u64 = 12345;
    for _ in 0..(W * W) {
        r = xs_next(r);
        a.push(xs_mod(r, 256) as u8);
    }
    let mut b = vec![0u8; W * W];
    for _ in 0..(PASSES / 2) {
        blur(&a, &mut b);
        blur(&b, &mut a);
    }
    let mut total: i64 = 0;
    for &v in &a { total += v as i64; }
    emit(W as i64);
    emit(total);
}
