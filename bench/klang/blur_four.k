// Compute each horizontal 1:2:1 sum once per row group. Retain all
// four bits of precision until the vertical sum is complete.
import rng;

let W = 2048;                            // BENCH_N
let PASSES = 16;

fn blur(src: u8[>..]&, dst: u8[>..]&) {
    let batches = (W - 2) / 4;
    for batch in batches {
        let lo = batch * 4 * W;
        let s0 = src[lo..lo + W];
        let s1 = src[lo + W..lo + 2 * W];
        let s2 = src[lo + 2 * W..lo + 3 * W];
        let s3 = src[lo + 3 * W..lo + 4 * W];
        let s4 = src[lo + 4 * W..lo + 5 * W];
        let s5 = src[lo + 5 * W..lo + 6 * W];
        assert(s0.len == W && s1.len == W && s2.len == W);
        assert(s3.len == W && s4.len == W && s5.len == W);
        let d0 = dst[lo + W..lo + 2 * W];
        let d1 = dst[lo + 2 * W..lo + 3 * W];
        let d2 = dst[lo + 3 * W..lo + 4 * W];
        let d3 = dst[lo + 4 * W..lo + 5 * W];
        assert(d0.len == W && d1.len == W && d2.len == W && d3.len == W);
        for x in 1..W - 1 {
            let h0 = s0[x - 1] + s0[x] as u16 * 2 + s0[x + 1];
            let h1 = s1[x - 1] + s1[x] as u16 * 2 + s1[x + 1];
            let h2 = s2[x - 1] + s2[x] as u16 * 2 + s2[x + 1];
            let h3 = s3[x - 1] + s3[x] as u16 * 2 + s3[x + 1];
            let h4 = s4[x - 1] + s4[x] as u16 * 2 + s4[x + 1];
            let h5 = s5[x - 1] + s5[x] as u16 * 2 + s5[x + 1];
            d0[x] = ((h0 + h1 * 2 + h2) >> 4) as! u8;
            d1[x] = ((h1 + h2 * 2 + h3) >> 4) as! u8;
            d2[x] = ((h2 + h3 * 2 + h4) >> 4) as! u8;
            d3[x] = ((h3 + h4 * 2 + h5) >> 4) as! u8;
        }
    }
    // Finish any rows left before the bottom border.
    for y in 1 + batches * 4..W - 1 {
        let lo = (y - 1) * W;
        let a = src[lo..lo + W];
        let b = src[lo + W..lo + 2 * W];
        let c = src[lo + 2 * W..lo + 3 * W];
        let d = dst[lo + W..lo + 2 * W];
        assert(a.len == W && b.len == W && c.len == W && d.len == W);
        for x in 1..W - 1 {
            let s = a[x - 1] + a[x] as u16 * 2 + a[x + 1]
                  + b[x - 1] as u16 * 2 + b[x] as u16 * 4 + b[x + 1] as u16 * 2
                  + c[x - 1] + c[x] as u16 * 2 + c[x + 1];
            d[x] = (s >> 4) as! u8;
        }
    }
}

fn main() {
    var a: u8[>..] = [];
    var b: u8[>..] = [];
    var r: u64 = 12345;
    for i in W * W {
        r = xs_next(r);
        a.push(xs_mod(r, 256) as! u8);
        b.push(0);
    }
    for p in PASSES / 2 {
        blur(a, b);
        blur(b, a);
    }
    var total = 0;
    for v in a { total += v; }
    print(W);
    print(total);
}
