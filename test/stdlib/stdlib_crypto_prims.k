import std;

fn main() {
    // 1. mul_wide_u64 boundary & general cases.
    let lo0, hi0 = mul_wide_u64(0, 0);
    assert(lo0 == 0 && hi0 == 0);

    let lo1, hi1 = mul_wide_u64(0xffffffffffffffff, 0xffffffffffffffff);
    assert(lo1 == 1 && hi1 == 0xfffffffffffffffe);

    let lo2, hi2 = mul_wide_u64(0x100000000, 0x100000000);
    assert(lo2 == 0 && hi2 == 1);

    let lo3, hi3 = mul_wide_u64(0x0123456789abcdef, 0xfedcba9876543210);
    assert(hi3 == 0x0121fa00ad77d742);
    assert(lo3 == 0x2236d88fe5618cf0);

    // 2. add_carry_u64 cases.
    let s0, c0 = add_carry_u64(0, 0, 0);
    assert(s0 == 0 && c0 == 0);

    let s1, c1 = add_carry_u64(0xffffffffffffffff, 1, 0);
    assert(s1 == 0 && c1 == 1);

    let s2, c2 = add_carry_u64(0xffffffffffffffff, 0, 1);
    assert(s2 == 0 && c2 == 1);

    let s3, c3 = add_carry_u64(0xffffffffffffffff, 0xffffffffffffffff, 1);
    assert(s3 == 0xffffffffffffffff && c3 == 1);

    let s4, c4 = add_carry_u64(10, 20, 1);
    assert(s4 == 31 && c4 == 0);

    // 3. sub_borrow_u64 cases.
    let d0, b0 = sub_borrow_u64(10, 10, 0);
    assert(d0 == 0 && b0 == 0);

    let d1, b1 = sub_borrow_u64(0, 1, 0);
    assert(d1 == 0xffffffffffffffff && b1 == 1);

    let d2, b2 = sub_borrow_u64(0, 0, 1);
    assert(d2 == 0xffffffffffffffff && b2 == 1);

    let d3, b3 = sub_borrow_u64(0, 0xffffffffffffffff, 1);
    assert(d3 == 0 && b3 == 1);

    let d4, b4 = sub_borrow_u64(100, 40, 1);
    assert(d4 == 59 && b4 == 0);

    // 4. 256-bit add + sub roundtrip using add_carry_u64 / sub_borrow_u64.
    let a: u64[4] = [0xfffffffffffffff0, 0x123456789abcdef0, 0xfedcba9876543210, 0x0000000000000001];
    let b: u64[4] = [0x0000000000000025, 0xffffffffffffffff, 0x0123456789abcdef, 0x0000000000000002];
    var sum: u64[4] = [0; 4];
    var carry: u64 = 0;
    for i in 4 {
        let w, c = add_carry_u64(a[i], b[i], carry);
        sum[i] = w;
        carry = c;
    }
    assert(carry == 0);
    var diff: u64[4] = [0; 4];
    var borrow: u64 = 0;
    for i in 4 {
        let w, bw = sub_borrow_u64(sum[i], b[i], borrow);
        diff[i] = w;
        borrow = bw;
    }
    assert(borrow == 0);
    for i in 4 { assert(diff[i] == a[i]); }

    // 5. Constant-time primitives: ct_eq, ct_select_u64, secure_zero.
    assert(ct_eq("", ""));
    assert(ct_eq("secret-token-1234", "secret-token-1234"));
    assert(!ct_eq("secret-token-1234", "secret-token-1235"));
    assert(!ct_eq("Xecret-token-1234", "secret-token-1234"));
    assert(!ct_eq("short", "shorter"));

    assert(ct_select_u64(1, 0x1111111122222222, 0x3333333344444444) == 0x1111111122222222);
    assert(ct_select_u64(0, 0x1111111122222222, 0x3333333344444444) == 0x3333333344444444);
    assert(ct_select_u64(42, 0xaaaaaaaaaaaaaaaa, 0x5555555555555555) == 0xaaaaaaaaaaaaaaaa);

    var key: u8[32] = [0; 32];
    for i in 32 { key[i] = (i + 1) as u8; }
    secure_zero(key[..]);
    for i in 32 { assert(key[i] == 0); }

    print("ok");
}
