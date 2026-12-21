// The K standard library: `math.fft` — pure-K iterative Radix-2 Cooley-Tukey
// Fast Fourier Transform (forward & inverse) with formally verified radix-2
// stride and butterfly indexing invariants.

namespace fft;

import std;
import math;

const FFT_TWO_PI: f64 = 6.283185307179586476925286766559;

fn fft_is_pow2(n: i64) -> bool
    requires 0 <= n && n <= 1048576
    ensures pos_when_true: !result || n >= 1
{
    return n >= 1 && (n & (n - 1)) == 0;
}

fn fft_half_len(step: i64) -> i64
    requires 2 <= step && step <= 1048576
    ensures valid: 1 <= result && result < step
{
    return step / 2;
}

fn fft_butterfly_partner(idx: i64, half: i64) -> i64
    requires 0 <= idx && idx <= 1048576 && 1 <= half && half <= 524288
    ensures right_of: result == idx + half && result > idx
{
    return idx + half;
}

// In-place iterative Radix-2 Cooley-Tukey FFT (`inverse = false`) or IFFT (`inverse = true`).
// `re` and `im` must have identical power-of-two lengths >= 1.
fn transform(re: f64[:], im: f64[:], inverse: bool) -> bool {
    let n = re.len;
    if n != im.len || n <= 0 || n > 1048576 || !fft_is_pow2(n) { return false; }

    // Bit-reversal permutation
    var j: i64 = 0;
    var i: i64 = 1;
    while i < n {
        var bit = n >> 1;
        while (j & bit) != 0 {
            j ^= bit;
            bit >>= 1;
        }
        j ^= bit;
        if i < j {
            let tr = re[i]; re[i] = re[j]; re[j] = tr;
            let ti = im[i]; im[i] = im[j]; im[j] = ti;
        }
        i += 1;
    }

    // Cooley-Tukey butterflies
    var step: i64 = 2;
    while step <= n {
        let half = fft_half_len(step);
        let ang = (if inverse { FFT_TWO_PI } else { -FFT_TWO_PI }) / step;
        let wstep_r = cos(ang);
        let wstep_i = sin(ang);
        var base: i64 = 0;
        while base < n {
            var wr: f64 = 1.0;
            var wi: f64 = 0.0;
            var k:  i64 = 0;
            while k < half {
                let u = base + k;
                let v = fft_butterfly_partner(u, half);
                let ur = re[u];
                let ui = im[u];
                let vr = re[v] * wr - im[v] * wi;
                let vi = re[v] * wi + im[v] * wr;
                re[u] = ur + vr;
                im[u] = ui + vi;
                re[v] = ur - vr;
                im[v] = ui - vi;
                let nwr = wr * wstep_r - wi * wstep_i;
                wi = wr * wstep_i + wi * wstep_r;
                wr = nwr;
                k += 1;
            }
            base += step;
        }
        step *= 2;
    }

    if inverse {
        let inv_n = 1.0 / (n as f64);
        for k in n {
            re[k] *= inv_n;
            im[k] *= inv_n;
        }
    }
    return true;
}

fn forward(re: f64[:], im: f64[:]) -> bool {
    return transform(re, im, false);
}

fn inverse(re: f64[:], im: f64[:]) -> bool {
    return transform(re, im, true);
}

fn magnitude_sq(re: f64, im: f64) -> f64 {
    return re * re + im * im;
}
