// The K standard library: `math.complex`: IEEE-754 f64 complex number arithmetic
// (polar form, overflow-safe Smith division, exp, log, principal sqrt, pow).

namespace complex;

import std;
import math;

struct Complex {
    re: f64 = 0.0,
    im: f64 = 0.0,
}

fn make(re: f64, im: f64) -> Complex { return Complex { re: re, im: im }; }

fn from_polar(r: f64, theta: f64) -> Complex {
    return Complex { re: r * cos(theta), im: r * sin(theta) };
}

fn add(a: Complex, b: Complex) -> Complex { return Complex { re: a.re + b.re, im: a.im + b.im }; }
fn sub(a: Complex, b: Complex) -> Complex { return Complex { re: a.re - b.re, im: a.im - b.im }; }
fn neg(a: Complex) -> Complex { return Complex { re: -a.re, im: -a.im }; }
fn conj(a: Complex) -> Complex { return Complex { re: a.re, im: -a.im }; }

fn mul(a: Complex, b: Complex) -> Complex {
    return Complex {
        re: a.re * b.re - a.im * b.im,
        im: a.re * b.im + a.im * b.re,
    };
}

fn fabs(x: f64) -> f64 { return if x < 0.0 { -x } else { x }; }

// Smith's overflow-safe complex division (`a / b`). Returns `(0, false)` if `b == 0`.
fn div(a: Complex, b: Complex) -> Complex, bool {
    if b.re == 0.0 && b.im == 0.0 { return Complex { .. }, false; }
    if fabs(b.re) >= fabs(b.im) {
        let r = b.im / b.re;
        let denom = b.re + b.im * r;
        return Complex {
            re: (a.re + a.im * r) / denom,
            im: (a.im - a.re * r) / denom,
        }, true;
    }
    let r = b.re / b.im;
    let denom = b.im + b.re * r;
    return Complex {
        re: (a.re * r + a.im) / denom,
        im: (a.im * r - a.re) / denom,
    }, true;
}

fn abs(a: Complex) -> f64 { return hypot(a.re, a.im); }
fn arg(a: Complex) -> f64 { return atan2(a.im, a.re); }

// Complex exponential `e^(re + i*im) = e^re * (cos(im) + i*sin(im))`.
fn cexp(a: Complex) -> Complex {
    let er = exp(a.re);
    return Complex { re: er * cos(a.im), im: er * sin(a.im) };
}

// Principal natural logarithm `ln(|a|) + i*arg(a)`.
fn clog(a: Complex) -> Complex {
    return Complex { re: log(abs(a)), im: arg(a) };
}

// Principal square root (re >= 0, sign of im matches a.im).
fn csqrt(a: Complex) -> Complex {
    let r = abs(a);
    if r == 0.0 { return Complex { .. }; }
    let t = sqrt(0.5 * (r + fabs(a.re)));
    if a.re >= 0.0 {
        return Complex { re: t, im: a.im / (2.0 * t) };
    }
    let im = if a.im < 0.0 { -t } else { t };
    return Complex { re: fabs(a.im) / (2.0 * t), im: im };
}

// Principal complex power `a^b = exp(b * log(a))`.
fn cpow(a: Complex, b: Complex) -> Complex {
    if a.re == 0.0 && a.im == 0.0 {
        if b.re == 0.0 && b.im == 0.0 { return Complex { re: 1.0, im: 0.0 }; }
        return Complex { .. };
    }
    return cexp(mul(b, clog(a)));
}

fn approx_eq(a: Complex, b: Complex, eps: f64) -> bool {
    return fabs(a.re - b.re) <= eps && fabs(a.im - b.im) <= eps;
}
