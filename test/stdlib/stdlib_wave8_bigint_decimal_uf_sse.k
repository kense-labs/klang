// Wave 8 stdlib tests: math.bigint, math.decimal, collections.union_find, http.sse.

import std;
import math.bigint;
import math.decimal;
import collections.union_find;
import http.sse;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_bigint() {
    var a = bigint::BigInt { .. };
    var b = bigint::BigInt { .. };
    var c = bigint::BigInt { .. };
    var q = bigint::BigInt { .. };
    var r = bigint::BigInt { .. };
    var s: u8[>..] = [];

    // Constructors & formatting for zero, u64, i64 (including MIN_I64).
    bigint::from_u64(0, a);
    assert(bigint::is_zero(a));
    bigint::to_dec(a, s);
    assert(eq_bytes(s[..], "0"));
    s.resize(0);
    bigint::to_hex(a, s);
    assert(eq_bytes(s[..], "0"));

    bigint::from_i64(-9223372036854775807 - 1, a);
    s.resize(0);
    bigint::to_dec(a, s);
    assert(eq_bytes(s[..], "-9223372036854775808"));
    s.resize(0);
    bigint::to_hex(a, s);
    assert(eq_bytes(s[..], "-8000000000000000"));

    bigint::from_i64(42, b);
    assert(bigint::cmp(a, b) < 0 && bigint::cmp(b, a) > 0 && !bigint::eq(a, b));

    // Decimal & hex parsing + large arithmetic (carry, borrow, mul, div_rem).
    assert(bigint::from_dec("123456789012345678901234567890", a));
    assert(bigint::from_dec("+987654321098765432109876543210", b));
    bigint::add(a, b, c);
    s.resize(0);
    bigint::to_dec(c, s);
    assert(eq_bytes(s[..], "1111111110111111111011111111100"));

    // Subtraction with borrow & sign flip & cancellation to zero.
    bigint::sub(a, b, c);
    s.resize(0);
    bigint::to_dec(c, s);
    assert(eq_bytes(s[..], "-864197532086419753208641975320"));
    bigint::sub(a, a, c);
    assert(bigint::is_zero(c));
    bigint::sub(b, a, c);
    assert(bigint::cmp(c, a) > 0);
    // Same-length limb compare both directions & neg-neg compare.
    var n1 = bigint::BigInt { .. };
    var n2 = bigint::BigInt { .. };
    assert(bigint::from_dec("-100", n1));
    assert(bigint::from_dec("-200", n2));
    assert(bigint::cmp(n1, n2) > 0 && bigint::cmp(n2, n1) < 0);
    // Carry into a new top limb.
    assert(bigint::from_hex("0xffffffffffffffff", n1));
    assert(bigint::from_hex("0x1", n2));
    bigint::add(n1, n2, c);
    s.resize(0);
    bigint::to_hex(c, s);
    assert(eq_bytes(s[..], "10000000000000000"));
    // Borrow across zero limbs.
    bigint::sub(c, n2, c);
    assert(bigint::eq(c, n1));

    // Multiplication (zero & multi-limb) + div_rem roundtrip.
    bigint::from_u64(0, n1);
    bigint::mul(a, n1, c);
    assert(bigint::is_zero(c));
    assert(!bigint::div_rem(a, n1, q, r)); // div by zero
    assert(bigint::div_rem(n2, a, q, r) && bigint::is_zero(q) && bigint::eq(r, n2));

    bigint::mul(a, b, c);
    assert(bigint::div_rem(c, a, q, r));
    assert(bigint::eq(q, b) && bigint::is_zero(r));

    // Modular exponentiation (2^100 mod 1000000007 = 976371285) + invalid args.
    var base = bigint::BigInt { .. };
    var exp = bigint::BigInt { .. };
    var md = bigint::BigInt { .. };
    bigint::from_u64(2, base);
    bigint::from_u64(100, exp);
    bigint::from_u64(1000000007, md);
    assert(bigint::pow_mod(base, exp, md, c));
    s.resize(0);
    bigint::to_dec(c, s);
    assert(eq_bytes(s[..], "976371285"));
    assert(!bigint::pow_mod(base, exp, n1, c)); // modulus == 0

    // GCD.
    assert(bigint::from_hex("-0X30", a)); // -48
    assert(bigint::from_hex("+0x12", b)); // +18
    bigint::gcd(a, b, c);
    s.resize(0);
    bigint::to_dec(c, s);
    assert(eq_bytes(s[..], "6"));

    // Parse error rejections.
    assert(!bigint::from_dec("", a));
    assert(!bigint::from_dec("-", a));
    assert(!bigint::from_dec("12a", a));
    assert(!bigint::from_hex("", a));
    assert(!bigint::from_hex("0x", a));
    assert(!bigint::from_hex("0xZZ", a));
    print("bigint ok");
}

fn test_decimal() {
    // Classic exact decimal arithmetic: 0.1 + 0.2 == 0.3!
    let d1, ok1 = decimal::parse("0.1");
    let d2, ok2 = decimal::parse("0.2");
    let d3, ok3 = decimal::parse("0.3");
    assert(ok1 && ok2 && ok3);
    let sum12, ok_sum = decimal::add(d1, d2);
    assert(ok_sum && decimal::eq(sum12, d3));

    // Constructors, normalize, formatting.
    let i42 = decimal::from_i64(42);
    var fs: u8[>..] = [];
    decimal::format(i42, fs);
    assert(eq_bytes(fs[..], "42"));

    let z0, ok_z0 = decimal::parse("0.00");
    assert(ok_z0);
    let zn = decimal::normalize(z0);
    assert(zn.mantissa == 0 && zn.scale == 0);
    fs.resize(0);
    decimal::format(z0, fs);
    assert(eq_bytes(fs[..], "0.00"));

    let m_neg, ok_mn = decimal::parse("-0.0050");
    assert(ok_mn);
    fs.resize(0);
    decimal::format(decimal::normalize(m_neg), fs);
    assert(eq_bytes(fs[..], "-0.005"));

    let big_d, ok_bd = decimal::parse("+1234.56");
    assert(ok_bd);
    fs.resize(0);
    decimal::format(big_d, fs);
    assert(eq_bytes(fs[..], "1234.56"));

    // Sub, mul, cmp, rescale, Banker's ROUND_HALF_EVEN vs ROUND_HALF_UP.
    let diff, ok_sub = decimal::sub(d3, d1);
    assert(ok_sub && decimal::eq(diff, d2));
    assert(decimal::cmp(d1, d2) < 0 && decimal::cmp(d2, d1) > 0);
    // Alignment fallback in cmp (huge scale-0 vs small scale-18).
    let huge = decimal::from_i64(1000000000000);
    let tiny, ok_tiny = decimal::make(1, 18);
    assert(ok_tiny);
    assert(decimal::cmp(huge, tiny) > 0 && decimal::cmp(tiny, huge) < 0);

    let prod, ok_mul = decimal::mul(d1, big_d);
    assert(ok_mul);
    fs.resize(0);
    decimal::format(prod, fs);
    assert(eq_bytes(fs[..], "123.456"));

    let two_half, _ = decimal::parse("2.5");
    let three_half, _ = decimal::parse("3.5");
    let neg_half, _ = decimal::parse("-2.5");
    let r_up, _ = decimal::rescale(two_half, 0, decimal::ROUND_HALF_UP);
    let r_ev2, _ = decimal::rescale(two_half, 0, decimal::ROUND_HALF_EVEN);
    let r_ev3, _ = decimal::rescale(three_half, 0, decimal::ROUND_HALF_EVEN);
    let r_evn, _ = decimal::rescale(neg_half, 0, decimal::ROUND_HALF_EVEN);
    assert(r_up.mantissa == 3 && r_ev2.mantissa == 2 && r_ev3.mantissa == 4 && r_evn.mantissa == -2);
    let r_same, ok_rs = decimal::rescale(two_half, 1, decimal::ROUND_HALF_UP);
    assert(ok_rs && r_same.mantissa == 25);
    let r_up3, ok_ru3 = decimal::rescale(two_half, 3, decimal::ROUND_HALF_UP);
    assert(ok_ru3 && r_up3.mantissa == 2500);

    // Division with positive shift, negative shift, and rounding.
    let ten = decimal::from_i64(10);
    let three = decimal::from_i64(3);
    let q_div, ok_div = decimal::div_round(ten, three, 4, decimal::ROUND_HALF_UP);
    assert(ok_div);
    fs.resize(0);
    decimal::format(q_div, fs);
    assert(eq_bytes(fs[..], "3.3333"));

    let two_thirds, ok_tt = decimal::div_round(decimal::from_i64(2), three, 2, decimal::ROUND_HALF_UP);
    assert(ok_tt && two_thirds.mantissa == 67);
    let neg_shift_q, ok_nsq = decimal::div_round(big_d, three, 0, decimal::ROUND_HALF_UP);
    assert(ok_nsq && neg_shift_q.mantissa == 412);

    // Error & overflow paths.
    let _, bad_mk = decimal::make(1, -1);
    assert(!bad_mk);
    let _, bad_rsc1 = decimal::rescale(d1, 19, 0);
    assert(!bad_rsc1);
    let _, bad_rsc2 = decimal::rescale(huge, 18, 0);
    assert(!bad_rsc2);
    let _, bad_add1 = decimal::add(huge, tiny);
    assert(!bad_add1);
    let max_d = decimal::from_i64(decimal::MAX_I64);
    let _, bad_add2 = decimal::add(max_d, decimal::from_i64(1));
    assert(!bad_add2);
    let _, bad_add3 = decimal::add(decimal::from_i64(-decimal::MAX_I64), decimal::from_i64(-1));
    assert(!bad_add3);
    let _, bad_mul1 = decimal::mul(tiny, tiny);
    assert(!bad_mul1);
    let _, bad_mul2 = decimal::mul(max_d, max_d);
    assert(!bad_mul2);
    let zero_d = decimal::from_i64(0);
    let _, ok_mz = decimal::mul(zero_d, max_d);
    assert(ok_mz);
    let _, bad_d0 = decimal::div_round(ten, zero_d, 2, 0);
    assert(!bad_d0);
    let _, bad_ds1 = decimal::div_round(ten, tiny, 5, 0);   // shift > 18
    assert(!bad_ds1);
    let _, bad_ds2 = decimal::div_round(max_d, three, 2, 0); // num overflow
    assert(!bad_ds2);
    let _, bad_ds3 = decimal::div_round(tiny, max_d, 0, 0); // den overflow (neg shift)
    assert(!bad_ds3);
    let tiny19_num, _ = decimal::make(1, 18);
    let _, bad_ds4 = decimal::div_round(tiny19_num, decimal::from_i64(1), 0, 0); // neg shift = -18 ok
    assert(bad_ds4);
    let _, bad_p1 = decimal::parse("");
    let _, bad_p2 = decimal::parse("1.2.3");
    let _, bad_p3 = decimal::parse("1a");
    let _, bad_p4 = decimal::parse("99999999999999999999");
    let _, bad_p5 = decimal::parse("0.0000000000000000001");
    let _, bad_p6 = decimal::parse("-");
    assert(!bad_p1 && !bad_p2 && !bad_p3 && !bad_p4 && !bad_p5 && !bad_p6);
    print("decimal ok");
}

fn test_union_find() {
    var uf = union_find::UnionFind { .. };
    assert(!union_find::init(uf, -1));
    assert(union_find::init(uf, 6));
    assert(union_find::len(uf) == 6 && union_find::components(uf) == 6);
    assert(union_find::find(uf, -1) == -1 && union_find::component_size(uf, 99) == 0);

    assert(union_find::unite(uf, 0, 1));
    assert(union_find::unite(uf, 2, 3));
    assert(union_find::unite(uf, 3, 4));
    assert(union_find::unite(uf, 0, 4)); // merges smaller (size 2) into larger (size 3)
    assert(!union_find::unite(uf, 1, 2)); // already connected
    assert(!union_find::unite(uf, 0, 99)); // out of bounds
    assert(union_find::components(uf) == 2);
    assert(union_find::connected(uf, 1, 4));
    assert(!union_find::connected(uf, 1, 5));
    assert(union_find::component_size(uf, 1) == 5);
    assert(union_find::component_size(uf, 5) == 1);
    print("union_find ok");
}

fn test_sse() {
    var p = sse::Parser { .. };
    // Split across chunks, including \r\n split across chunk boundary, comments, multi-line data,
    // NUL-in-id ignored, invalid retry ignored, and field without colon.
    let stream = ": keepalive ping\r\nevent: unused\n\nid: 42\r\nretry: 1500\ndata: line1\ndata: line2\r\n\r\nevent: token\rid: bad\000id\nretry: abc\nretry:\ndata\ndata: hello";
    // Feed 3 bytes at a time to stress chunk boundaries & split \r\n.
    var pos: i64 = 0;
    while pos < stream.len {
        let end = if pos + 3 < stream.len { pos + 3 } else { stream.len };
        sse::feed(p, stream[pos..end]);
        pos = end;
    }
    sse::finish(p);

    assert(sse::event_count(p) == 2);
    assert(eq_bytes(sse::event_type(p, 0), "message"));
    assert(eq_bytes(sse::event_data(p, 0), "line1\nline2"));
    assert(eq_bytes(sse::event_id(p, 0), "42"));
    assert(sse::event_retry(p, 0) == 1500);

    assert(eq_bytes(sse::event_type(p, 1), "token"));
    assert(eq_bytes(sse::event_data(p, 1), "\nhello"));
    assert(eq_bytes(sse::event_id(p, 1), "42")); // preserved because NUL id was ignored
    assert(sse::event_retry(p, 1) == -1);

    sse::clear_events(p);
    assert(sse::event_count(p) == 0);

    // Server-side encoder roundtrip + CR/LF injection stripping + retry=0.
    var wire: u8[>..] = [];
    sse::format_event("chat\r\ninject", "a\r\nb\nc", "id-9\n", 0, wire);
    sse::format_event("", "plain", "", 2500, wire);
    var p2 = sse::Parser { .. };
    sse::feed(p2, wire[..]);
    assert(sse::event_count(p2) == 2);
    assert(eq_bytes(sse::event_type(p2, 0), "chatinject"));
    assert(eq_bytes(sse::event_data(p2, 0), "a\nb\nc"));
    assert(eq_bytes(sse::event_id(p2, 0), "id-9"));
    assert(sse::event_retry(p2, 0) == 0);
    assert(eq_bytes(sse::event_type(p2, 1), "message"));
    assert(eq_bytes(sse::event_data(p2, 1), "plain"));
    assert(sse::event_retry(p2, 1) == 2500);
    print("sse ok");
}

fn main() {
    test_bigint();
    test_decimal();
    test_union_find();
    test_sse();
}
