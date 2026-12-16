// Wave 10 stdlib tests: collections.cms, collections.interval, math.complex, text.wrap.

import std;
import math;
import collections.cms;
import collections.interval;
import math.complex;
import text.wrap;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_cms() {
    var s = cms::Sketch { .. };
    assert(cms::estimate(s, "x") == 0);
    cms::add(s, "x", 5);
    assert(!cms::init(s, 0));
    assert(cms::init(s, 128));

    cms::add(s, "hot", 50);
    cms::add(s, "hot", 25);
    cms::add(s, "warm", 10);
    cms::add(s, "ignored", 0);
    assert(cms::total_count(s) == 85);
    assert(cms::estimate(s, "hot") >= 75);
    assert(cms::estimate(s, "warm") >= 10);
    assert(cms::estimate(s, "never-seen") == 0);

    var s2 = cms::Sketch { .. };
    assert(cms::init(s2, 128));
    cms::add(s2, "hot", 5);
    assert(cms::merge(s, s2));
    assert(cms::total_count(s) == 90 && cms::estimate(s, "hot") >= 80);

    var s3 = cms::Sketch { .. };
    assert(cms::init(s3, 64));
    assert(!cms::merge(s, s3));

    cms::clear(s);
    assert(cms::total_count(s) == 0 && cms::estimate(s, "hot") == 0);
    print("cms ok");
}

fn test_interval() {
    var iset = interval::IntervalSet { .. };
    assert(!interval::add(iset, 5, 5));
    assert(!interval::remove(iset, 5, 2));
    assert(!interval::overlaps(iset, 5, 5));

    assert(interval::add(iset, 10, 20));
    assert(interval::add(iset, 1, 5));   // before
    assert(interval::add(iset, 30, 40)); // after
    assert(interval::add(iset, 5, 10));  // bridges [1,5) and [10,20) -> [1,20)
    assert(interval::add(iset, 15, 25)); // extends to [1,25)
    assert(interval::count(iset) == 2 && interval::total_length(iset) == 34);

    assert(interval::contains(iset, 1) && interval::contains(iset, 24));
    assert(!interval::contains(iset, 0) && !interval::contains(iset, 25) && !interval::contains(iset, 50));
    assert(interval::overlaps(iset, 24, 26));
    assert(!interval::overlaps(iset, 25, 30));
    assert(!interval::overlaps(iset, 45, 50));

    // Split [1,25) by removing [5,15), trim [30,40) via [28,35), and remove non-overlapping [60,70).
    assert(interval::remove(iset, 5, 15));
    assert(interval::remove(iset, 28, 35));
    assert(interval::remove(iset, 60, 70));
    assert(interval::count(iset) == 3 && interval::total_length(iset) == 19);
    assert(interval::contains(iset, 4) && !interval::contains(iset, 5) && interval::contains(iset, 15));

    // Remove everything -> empty branch.
    assert(interval::remove(iset, 0, 100));
    assert(interval::count(iset) == 0);
    assert(interval::add(iset, 1, 3));
    interval::clear(iset);
    assert(interval::count(iset) == 0);
    print("interval ok");
}

fn test_complex() {
    let a = complex::make(3.0, 4.0);
    let b = complex::make(1.0, -2.0);
    assert(complex::approx_eq(complex::add(a, b), complex::make(4.0, 2.0), 1e-12));
    assert(complex::approx_eq(complex::sub(a, b), complex::make(2.0, 6.0), 1e-12));
    assert(complex::approx_eq(complex::neg(a), complex::make(-3.0, -4.0), 1e-12));
    assert(complex::approx_eq(complex::conj(a), complex::make(3.0, -4.0), 1e-12));
    assert(complex::approx_eq(complex::mul(a, b), complex::make(11.0, -2.0), 1e-12));

    // Smith division: both |re| >= |im| and |re| < |im| + zero divisor.
    let q1, ok1 = complex::div(complex::make(11.0, -2.0), b);
    assert(ok1 && complex::approx_eq(q1, a, 1e-12));
    let q2, ok2 = complex::div(complex::make(10.0, 5.0), complex::make(4.0, 3.0));
    assert(ok2 && complex::approx_eq(q2, complex::make(2.2, -0.4), 1e-12));
    let _, bad_div = complex::div(a, complex::make(0.0, 0.0));
    assert(!bad_div);

    // Polar, abs, arg, Euler's identity e^(i*pi) == -1, clog, csqrt, cpow.
    let p = complex::from_polar(5.0, complex::arg(a));
    assert(complex::approx_eq(p, a, 1e-12));
    assert(complex::abs(a) > 4.999999 && complex::abs(a) < 5.000001);

    let euler = complex::cexp(complex::make(0.0, PI));
    assert(complex::approx_eq(euler, complex::make(-1.0, 0.0), 1e-12));
    let l1 = complex::clog(complex::cexp(complex::make(1.5, 0.5)));
    assert(complex::approx_eq(l1, complex::make(1.5, 0.5), 1e-12));

    // Principal square root across all quadrants + zero.
    assert(complex::approx_eq(complex::csqrt(complex::make(0.0, 0.0)), complex::make(0.0, 0.0), 1e-12));
    let s1 = complex::csqrt(complex::make(3.0, 4.0));
    assert(complex::approx_eq(s1, complex::make(2.0, 1.0), 1e-12));
    let s2 = complex::csqrt(complex::make(-3.0, 4.0));
    assert(complex::approx_eq(s2, complex::make(1.0, 2.0), 1e-12));
    let s3 = complex::csqrt(complex::make(-3.0, -4.0));
    assert(complex::approx_eq(s3, complex::make(1.0, -2.0), 1e-12));

    // Complex power: 0^0=1, 0^2=0, i^2=-1.
    let z = complex::make(0.0, 0.0);
    assert(complex::approx_eq(complex::cpow(z, z), complex::make(1.0, 0.0), 1e-12));
    assert(complex::approx_eq(complex::cpow(z, complex::make(2.0, 0.0)), z, 1e-12));
    let i_sq = complex::cpow(complex::make(0.0, 1.0), complex::make(2.0, 0.0));
    assert(complex::approx_eq(i_sq, complex::make(-1.0, 0.0), 1e-12));
    print("complex ok");
}

fn test_wrap() {
    var out: u8[>..] = [];
    text_wrap::indent("a\n\nb", "  ", out);
    assert(eq_bytes(out[..], "  a\n\n  b"));
    out.resize(0);
    text_wrap::indent("x\n", "", out);
    assert(eq_bytes(out[..], "x\n"));

    out.resize(0);
    text_wrap::dedent("    line1\n  \n      line2\n    line3", out);
    assert(eq_bytes(out[..], "line1\n\n  line2\nline3"));
    out.resize(0);
    text_wrap::dedent("   \n  ", out);
    assert(eq_bytes(out[..], "\n"));

    assert(!text_wrap::wrap("hi", 0, out));
    out.resize(0);
    assert(text_wrap::wrap("one two three\n\ncafé supercalifragilistic   ", 10, out));
    assert(eq_bytes(out[..], "one two\nthree\n\ncafé\nsupercalif\nragilistic"));

    // Invalid UTF-8 byte inside overlong word & truncate_ellipsis fallback.
    let bad_word: u8[4] = [0xff, 'a', 'b', 'c'];
    out.resize(0);
    assert(text_wrap::wrap(bad_word[..], 2, out));
    assert(out.len == 5);

    out.resize(0);
    text_wrap::truncate_ellipsis("hi", 0, out);
    assert(out.len == 0);
    text_wrap::truncate_ellipsis("café", 4, out);
    assert(eq_bytes(out[..], "café"));
    out.resize(0);
    text_wrap::truncate_ellipsis("café world", 7, out);
    assert(eq_bytes(out[..], "café..."));
    out.resize(0);
    text_wrap::truncate_ellipsis("hello", 2, out);
    assert(eq_bytes(out[..], "he"));
    out.resize(0);
    text_wrap::truncate_ellipsis(bad_word[..], 3, out);
    assert(eq_bytes(out[..], "..."));
    print("wrap ok");
}

fn main() {
    test_cms();
    test_interval();
    test_complex();
    test_wrap();
}
