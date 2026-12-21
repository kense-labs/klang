// Wave 9 stdlib tests: collections.hll, collections.fenwick, text.fuzzy, math.rational.

import std;
import collections.hll;
import collections.fenwick;
import text.fuzzy;
import math.rational;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn make_key(prefix: u8, n: i64, out: u8[>..]&) {
    out.resize(0);
    out.push(prefix);
    var x = n;
    for _ in 6 {
        out.push(('0' + ((x % 10) as! u8)));
        x /= 10;
    }
}

fn test_hll() {
    var h1 = hll::HyperLogLog { .. };
    var h2 = hll::HyperLogLog { .. };
    assert(hll::count(h1) == 0);

    // Small-range Linear Counting (~200 distinct items).
    var key: u8[>..] = [];
    for i in 200 {
        make_key('a', i, key);
        hll::add(h1, key[..]);
        hll::add(h1, key[..]); // duplicates do not inflate count
    }
    let c_small = hll::count(h1);
    assert(c_small >= 170 && c_small <= 230);

    // Large-range harmonic mean (> 2.5 * 1024 = 2560 distinct items).
    for i in 4000 {
        make_key('b', i, key);
        hll::add(h2, key[..]);
    }
    let c_large = hll::count(h2);
    assert(c_large >= 3400 && c_large <= 4600);

    hll::merge(h1, h2);
    let c_merged = hll::count(h1);
    assert(c_merged >= 3600 && c_merged <= 4800);

    hll::clear(h1);
    assert(hll::count(h1) == 0);
    print("hll ok");
}

fn test_fenwick() {
    var f = fenwick::Fenwick { .. };
    assert(fenwick::len(f) == 0 && fenwick::prefix_sum(f, 5) == 0);
    assert(!fenwick::init(f, -1));
    assert(fenwick::init(f, 8));
    assert(fenwick::len(f) == 8);
    assert(!fenwick::add(f, -1, 1) && !fenwick::add(f, 8, 1));
    assert(!fenwick::set(f, 8, 5));
    assert(fenwick::get(f, -1) == 0);

    // Values: [3, 1, 4, 1, 5, 9, 2, 6] (total = 31).
    let vals: i64[8] = [3, 1, 4, 1, 5, 9, 2, 6];
    for i in 8 { assert(fenwick::add(f, i, vals[i])); }
    assert(fenwick::prefix_sum(f, 0) == 0);
    assert(fenwick::prefix_sum(f, 4) == 9);
    assert(fenwick::prefix_sum(f, 99) == 31);
    assert(fenwick::range_sum(f, 5, 2) == 0);
    assert(fenwick::range_sum(f, 2, 6) == 19);
    assert(fenwick::get(f, 5) == 9);

    assert(fenwick::set(f, 5, 2)); // 9 -> 2 (total = 24)
    assert(fenwick::get(f, 5) == 2 && fenwick::prefix_sum(f, 8) == 24);

    // Order-statistic lower_bound.
    assert(fenwick::lower_bound(f, 0) == 0);
    assert(fenwick::lower_bound(f, 3) == 0);
    assert(fenwick::lower_bound(f, 4) == 1);
    assert(fenwick::lower_bound(f, 9) == 3);
    assert(fenwick::lower_bound(f, 100) == 8);
    print("fenwick ok");
}

fn test_fuzzy() {
    var pos: i64[>..] = [];
    let s0, ok0 = fuzzy::match_positions("", "anything", pos);
    assert(ok0 && s0 == 0 && pos.len == 0);
    let _, ok_long = fuzzy::match_score("longer", "hi");
    assert(!ok_long);
    let _, ok_miss = fuzzy::match_score("xyz", "abc");
    assert(!ok_miss);

    // Tight clustering ("foo" in "f_x_foo" tightens [0,5,6] -> [4,5,6]).
    pos.resize(0);
    let sc_tight, ok_t = fuzzy::match_positions("foo", "f_x_foo", pos);
    assert(ok_t && pos.len == 3 && pos[0] == 4 && pos[1] == 5 && pos[2] == 6);

    // Boundary & camelCase matches rank strictly higher than scattered matches.
    let sc_camel, ok_c = fuzzy::match_score("hsu", "httpServerUrl");
    let sc_snake, ok_s = fuzzy::match_score("hsu", "http_server_url");
    let sc_gap, ok_g = fuzzy::match_score("hsu", "xhyyyyyyyyyyysyzu");
    assert(ok_c && ok_s && ok_g);
    assert(sc_camel > sc_gap && sc_snake > sc_gap && sc_tight > 0);
    print("fuzzy ok");
}

fn test_rational() {
    let z = rational::from_i64(0);
    var s: u8[>..] = [];
    rational::format(z, s);
    assert(eq_bytes(s[..], "0"));

    // Canonical reduction & formatting.
    let r1, ok1 = rational::make(-6, -9);
    let r2, ok2 = rational::make(6, -9);
    let r0, ok0 = rational::make(0, 5);
    assert(ok1 && ok2 && ok0);
    assert(r1.num == 2 && r1.den == 3);
    assert(r2.num == -2 && r2.den == 3);
    assert(r0.num == 0 && r0.den == 1);
    assert(rational::eq(rational::abs(r2), r1));
    assert(rational::eq(rational::neg(r1), r2));
    assert(rational::to_f64(r1) > 0.66 && rational::to_f64(r1) < 0.67);

    s.resize(0);
    rational::format(r2, s);
    assert(eq_bytes(s[..], "-2/3"));

    // Arithmetic & exactness: 1/3 + 1/6 == 1/2, (1/2 - 1/3) * (6/5) / (1/5) == 1.
    let third, _ = rational::parse("1/3");
    let sixth, _ = rational::parse("1/6");
    let half, _ = rational::parse("2/4");
    let sum, ok_sum = rational::add(third, sixth);
    assert(ok_sum && rational::eq(sum, half));
    let diff, ok_sub = rational::sub(half, third);
    assert(ok_sub && rational::eq(diff, sixth));
    let six_fifths, _ = rational::parse("+6/5");
    let one_fifth, _ = rational::parse("1/5");
    let prod, ok_mul = rational::mul(diff, six_fifths);
    assert(ok_mul && rational::eq(prod, one_fifth));
    let quot, ok_div = rational::div(prod, one_fifth);
    assert(ok_div && rational::eq(quot, rational::from_i64(1)));

    // 128-bit overflow-free comparison (hits ahi<bhi, ahi>bhi, alo<blo, alo>blo, neg, mixed).
    let big1, _ = rational::make(4000000000, 3);
    let big2, _ = rational::make(4000000001, 3);
    let big3, _ = rational::make(5000000000, 1);
    assert(rational::cmp(big1, big2) < 0 && rational::cmp(big2, big1) > 0);
    assert(rational::cmp(big1, big3) < 0 && rational::cmp(big3, big1) > 0);
    assert(rational::cmp(big1, big1) == 0);
    assert(rational::cmp(r2, r1) < 0 && rational::cmp(r1, r2) > 0);
    assert(rational::cmp(rational::neg(big1), rational::neg(big2)) > 0);

    // Parse integers & error rejections.
    let p_int, ok_pi = rational::parse("-7");
    assert(ok_pi && p_int.num == -7 && p_int.den == 1);
    let _, bp1 = rational::parse("");
    let _, bp2 = rational::parse("-");
    let _, bp3 = rational::parse("12a");
    let _, bp4 = rational::parse("99999999999999999999");
    let _, bp5 = rational::parse("1/0");
    let _, bp6 = rational::parse("1/abc");
    assert(!bp1 && !bp2 && !bp3 && !bp4 && !bp5 && !bp6);

    // Overflow & divide-by-zero rejections.
    let min_i64: i64 = -9223372036854775807 - 1;
    let _, bad_mk0 = rational::make(1, 0);
    let _, bad_mkn = rational::make(min_i64, 1);
    let _, bad_div0 = rational::div(r1, z);
    let huge_a, _ = rational::make(rational::MAX_I64, 1);
    let huge_b, _ = rational::make(1, 3);
    let _, bad_add1 = rational::add(huge_a, huge_b); // mul overflow
    let _, bad_add2 = rational::add(huge_a, rational::from_i64(1)); // add overflow
    let _, bad_add3 = rational::add(rational::from_i64(-rational::MAX_I64), rational::from_i64(-1));
    let _, bad_mul1 = rational::mul(huge_a, huge_a);
    let huge_den, _ = rational::make(1, rational::MAX_I64);
    let _, bad_div_rec = rational::div(huge_a, huge_den);
    assert(!bad_mk0 && !bad_mkn && !bad_div0 && !bad_add1 && !bad_add2 && !bad_add3 && !bad_mul1 && !bad_div_rec);
    print("rational ok");
}

fn main() {
    test_hll();
    test_fenwick();
    test_fuzzy();
    test_rational();
}
