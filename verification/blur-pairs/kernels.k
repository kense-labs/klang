import os;
import std;
import rng from "../../bench/klang";
let W = 2048;
let PASSES = 16;
fn blur_test(src: u8[>..]&, dst: u8[>..]&) {
    for y in 1..W - 1 {
        for x in 1..W - 1 {
            let i = y * W + x;
            let s = src[i - W - 1] + src[i - W] as u16 * 2 + src[i - W + 1]
                  + src[i - 1] as u16 * 2 + src[i] as u16 * 4 + src[i + 1] as u16 * 2
                  + src[i + W - 1] + src[i + W] as u16 * 2 + src[i + W + 1];
            dst[i] = (s >> 4) as! u8;
        }
    }
}
fn blur_rows_test(src: u8[>..]&, dst: u8[>..]&) {
    for y in 1..W - 1 {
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
fn blur_four_test(src: u8[>..]&, dst: u8[>..]&) {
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
fn pair2_test(src: u8[>..]&, dst: u8[>..]&) {
    let batches = (W - 2) / 2;
    for batch in batches {
        let lo = batch * 2 * W;
        let s0 = src[lo + 0 * W..lo + 1 * W];
        let s1 = src[lo + 1 * W..lo + 2 * W];
        let s2 = src[lo + 2 * W..lo + 3 * W];
        let s3 = src[lo + 3 * W..lo + 4 * W];
        assert(s0.len == W && s1.len == W && s2.len == W && s3.len == W);
        let d0 = dst[lo + 1 * W..lo + 2 * W];
        let d1 = dst[lo + 2 * W..lo + 3 * W];
        assert(d0.len == W && d1.len == W);
        for x in 1..W - 1 {
            let h0 = s0[x - 1] + s0[x] as u16 * 2 + s0[x + 1];
            let h1 = s1[x - 1] + s1[x] as u16 * 2 + s1[x + 1];
            let h2 = s2[x - 1] + s2[x] as u16 * 2 + s2[x + 1];
            let h3 = s3[x - 1] + s3[x] as u16 * 2 + s3[x + 1];
            let p0 = h0 + h1;
            let p1 = h1 + h2;
            d0[x] = ((p0 + p1) >> 4) as! u8;
            let p2 = h2 + h3;
            d1[x] = ((p1 + p2) >> 4) as! u8;
        }
    }
    // Finish any rows left before the bottom border.
    for y in 1 + batches * 2..W - 1 {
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
fn pair4_test(src: u8[>..]&, dst: u8[>..]&) {
    let batches = (W - 2) / 4;
    for batch in batches {
        let lo = batch * 4 * W;
        let s0 = src[lo + 0 * W..lo + 1 * W];
        let s1 = src[lo + 1 * W..lo + 2 * W];
        let s2 = src[lo + 2 * W..lo + 3 * W];
        let s3 = src[lo + 3 * W..lo + 4 * W];
        let s4 = src[lo + 4 * W..lo + 5 * W];
        let s5 = src[lo + 5 * W..lo + 6 * W];
        assert(s0.len == W && s1.len == W && s2.len == W && s3.len == W && s4.len == W && s5.len == W);
        let d0 = dst[lo + 1 * W..lo + 2 * W];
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
            let p0 = h0 + h1;
            let p1 = h1 + h2;
            d0[x] = ((p0 + p1) >> 4) as! u8;
            let p2 = h2 + h3;
            d1[x] = ((p1 + p2) >> 4) as! u8;
            let p3 = h3 + h4;
            d2[x] = ((p2 + p3) >> 4) as! u8;
            let p4 = h4 + h5;
            d3[x] = ((p3 + p4) >> 4) as! u8;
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
fn pair6_test(src: u8[>..]&, dst: u8[>..]&) {
    let batches = (W - 2) / 6;
    for batch in batches {
        let lo = batch * 6 * W;
        let s0 = src[lo + 0 * W..lo + 1 * W];
        let s1 = src[lo + 1 * W..lo + 2 * W];
        let s2 = src[lo + 2 * W..lo + 3 * W];
        let s3 = src[lo + 3 * W..lo + 4 * W];
        let s4 = src[lo + 4 * W..lo + 5 * W];
        let s5 = src[lo + 5 * W..lo + 6 * W];
        let s6 = src[lo + 6 * W..lo + 7 * W];
        let s7 = src[lo + 7 * W..lo + 8 * W];
        assert(s0.len == W && s1.len == W && s2.len == W && s3.len == W && s4.len == W && s5.len == W && s6.len == W && s7.len == W);
        let d0 = dst[lo + 1 * W..lo + 2 * W];
        let d1 = dst[lo + 2 * W..lo + 3 * W];
        let d2 = dst[lo + 3 * W..lo + 4 * W];
        let d3 = dst[lo + 4 * W..lo + 5 * W];
        let d4 = dst[lo + 5 * W..lo + 6 * W];
        let d5 = dst[lo + 6 * W..lo + 7 * W];
        assert(d0.len == W && d1.len == W && d2.len == W && d3.len == W && d4.len == W && d5.len == W);
        for x in 1..W - 1 {
            let h0 = s0[x - 1] + s0[x] as u16 * 2 + s0[x + 1];
            let h1 = s1[x - 1] + s1[x] as u16 * 2 + s1[x + 1];
            let h2 = s2[x - 1] + s2[x] as u16 * 2 + s2[x + 1];
            let h3 = s3[x - 1] + s3[x] as u16 * 2 + s3[x + 1];
            let h4 = s4[x - 1] + s4[x] as u16 * 2 + s4[x + 1];
            let h5 = s5[x - 1] + s5[x] as u16 * 2 + s5[x + 1];
            let h6 = s6[x - 1] + s6[x] as u16 * 2 + s6[x + 1];
            let h7 = s7[x - 1] + s7[x] as u16 * 2 + s7[x + 1];
            let p0 = h0 + h1;
            let p1 = h1 + h2;
            d0[x] = ((p0 + p1) >> 4) as! u8;
            let p2 = h2 + h3;
            d1[x] = ((p1 + p2) >> 4) as! u8;
            let p3 = h3 + h4;
            d2[x] = ((p2 + p3) >> 4) as! u8;
            let p4 = h4 + h5;
            d3[x] = ((p3 + p4) >> 4) as! u8;
            let p5 = h5 + h6;
            d4[x] = ((p4 + p5) >> 4) as! u8;
            let p6 = h6 + h7;
            d5[x] = ((p5 + p6) >> 4) as! u8;
        }
    }
    // Finish any rows left before the bottom border.
    for y in 1 + batches * 6..W - 1 {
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
fn pair8_test(src: u8[>..]&, dst: u8[>..]&) {
    let batches = (W - 2) / 8;
    for batch in batches {
        let lo = batch * 8 * W;
        let s0 = src[lo + 0 * W..lo + 1 * W];
        let s1 = src[lo + 1 * W..lo + 2 * W];
        let s2 = src[lo + 2 * W..lo + 3 * W];
        let s3 = src[lo + 3 * W..lo + 4 * W];
        let s4 = src[lo + 4 * W..lo + 5 * W];
        let s5 = src[lo + 5 * W..lo + 6 * W];
        let s6 = src[lo + 6 * W..lo + 7 * W];
        let s7 = src[lo + 7 * W..lo + 8 * W];
        let s8 = src[lo + 8 * W..lo + 9 * W];
        let s9 = src[lo + 9 * W..lo + 10 * W];
        assert(s0.len == W && s1.len == W && s2.len == W && s3.len == W && s4.len == W && s5.len == W && s6.len == W && s7.len == W && s8.len == W && s9.len == W);
        let d0 = dst[lo + 1 * W..lo + 2 * W];
        let d1 = dst[lo + 2 * W..lo + 3 * W];
        let d2 = dst[lo + 3 * W..lo + 4 * W];
        let d3 = dst[lo + 4 * W..lo + 5 * W];
        let d4 = dst[lo + 5 * W..lo + 6 * W];
        let d5 = dst[lo + 6 * W..lo + 7 * W];
        let d6 = dst[lo + 7 * W..lo + 8 * W];
        let d7 = dst[lo + 8 * W..lo + 9 * W];
        assert(d0.len == W && d1.len == W && d2.len == W && d3.len == W && d4.len == W && d5.len == W && d6.len == W && d7.len == W);
        for x in 1..W - 1 {
            let h0 = s0[x - 1] + s0[x] as u16 * 2 + s0[x + 1];
            let h1 = s1[x - 1] + s1[x] as u16 * 2 + s1[x + 1];
            let h2 = s2[x - 1] + s2[x] as u16 * 2 + s2[x + 1];
            let h3 = s3[x - 1] + s3[x] as u16 * 2 + s3[x + 1];
            let h4 = s4[x - 1] + s4[x] as u16 * 2 + s4[x + 1];
            let h5 = s5[x - 1] + s5[x] as u16 * 2 + s5[x + 1];
            let h6 = s6[x - 1] + s6[x] as u16 * 2 + s6[x + 1];
            let h7 = s7[x - 1] + s7[x] as u16 * 2 + s7[x + 1];
            let h8 = s8[x - 1] + s8[x] as u16 * 2 + s8[x + 1];
            let h9 = s9[x - 1] + s9[x] as u16 * 2 + s9[x + 1];
            let p0 = h0 + h1;
            let p1 = h1 + h2;
            d0[x] = ((p0 + p1) >> 4) as! u8;
            let p2 = h2 + h3;
            d1[x] = ((p1 + p2) >> 4) as! u8;
            let p3 = h3 + h4;
            d2[x] = ((p2 + p3) >> 4) as! u8;
            let p4 = h4 + h5;
            d3[x] = ((p3 + p4) >> 4) as! u8;
            let p5 = h5 + h6;
            d4[x] = ((p4 + p5) >> 4) as! u8;
            let p6 = h6 + h7;
            d5[x] = ((p5 + p6) >> 4) as! u8;
            let p7 = h7 + h8;
            d6[x] = ((p6 + p7) >> 4) as! u8;
            let p8 = h8 + h9;
            d7[x] = ((p7 + p8) >> 4) as! u8;
        }
    }
    // Finish any rows left before the bottom border.
    for y in 1 + batches * 8..W - 1 {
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
    var initial: u8[>..] = [];
    var r: u64 = 12345;
    for i in W * W {
        r = xs_next(r);
        initial.push(xs_mod(r, 256) as! u8);
        a.push(0);
        b.push(0);
    }
    var expected: u8[>..] = [];
    for round in 42 {
        for slot in 7 {
            let id = (slot + round) % 7;
            for i in W * W { a[i] = initial[i]; b[i] = 0; }
            let t = clock_ns();
            if id == 0 { for p in PASSES / 2 { blur_test(a,b); blur_test(b,a); } }
            if id == 1 { for p in PASSES / 2 { blur_rows_test(a,b); blur_rows_test(b,a); } }
            if id == 2 { for p in PASSES / 2 { blur_four_test(a,b); blur_four_test(b,a); } }
            if id == 3 { for p in PASSES / 2 { pair2_test(a,b); pair2_test(b,a); } }
            if id == 4 { for p in PASSES / 2 { pair4_test(a,b); pair4_test(b,a); } }
            if id == 5 { for p in PASSES / 2 { pair6_test(a,b); pair6_test(b,a); } }
            if id == 6 { for p in PASSES / 2 { pair8_test(a,b); pair8_test(b,a); } }
            let elapsed = clock_ns() - t;
            if round == 0 && slot == 0 { expected.append(a[..]); }
            assert(a[..] == expected[..]);
            if round >= 7 { print(id, ",", round - 7, ",", slot, ",", elapsed); }
        }
    }
}
