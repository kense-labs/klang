// The K standard library: `math.checked` — formally verified overflow-checked
// and saturating 64-bit integer arithmetic (`k verify --solver builtin` proved).

namespace checked;

import std;

const I64_MAX: i64 = 9223372036854775807;
const I64_MIN: i64 = -9223372036854775807 - 1;
const U64_MAX: u64 = 18446744073709551615;

// Checked signed addition: returns `(a + b, true)` or `(0, false)` on overflow.
fn add_i64(a: i64, b: i64) -> i64, bool
    ensures exact: (!result_1) || result_0 == a + b
{
    if b > 0 && a > I64_MAX - b { return 0, false; }
    if b < 0 && a < I64_MIN - b { return 0, false; }
    return a + b, true;
}

// Checked signed subtraction: returns `(a - b, true)` or `(0, false)` on overflow.
fn sub_i64(a: i64, b: i64) -> i64, bool
    ensures exact: (!result_1) || result_0 == a - b
{
    if b < 0 && a > I64_MAX + b { return 0, false; }
    if b > 0 && a < I64_MIN + b { return 0, false; }
    return a - b, true;
}

// Checked signed division: rejects division by zero and `I64_MIN / -1`.
fn div_i64(a: i64, b: i64) -> i64, bool
    ensures ok_iff: result_1 == (b != 0 && !(a == I64_MIN && b == -1))
{
    if b == 0 || (a == I64_MIN && b == -1) { return 0, false; }
    return a / b, true;
}

// Checked signed multiplication using exact 128-bit widening multiply.
fn mul_i64(a: i64, b: i64) -> i64, bool {
    if a == 0 || b == 0 { return 0, true; }
    let neg = (a < 0) != (b < 0);
    let ua = if a < 0 { 0 - (a as! u64) } else { a as! u64 };
    let ub = if b < 0 { 0 - (b as! u64) } else { b as! u64 };
    let lo, hi = mul_wide_u64(ua, ub);
    if hi != 0 { return 0, false; }
    if !neg {
        if lo > (I64_MAX as! u64) { return 0, false; }
        return lo as! i64, true;
    }
    let min_mag: u64 = (I64_MAX as! u64) + 1;
    if lo > min_mag { return 0, false; }
    if lo == min_mag { return I64_MIN, true; }
    return -(lo as! i64), true;
}

// Checked unsigned addition: returns `(a + b, true)` iff `a + b <= U64_MAX`.
fn add_u64(a: u64, b: u64) -> u64, bool
    ensures exact: result_1 == (a <= U64_MAX - b) && ((!result_1) || result_0 == a + b)
{
    if a > U64_MAX - b { return 0, false; }
    return a + b, true;
}

// Checked unsigned subtraction: returns `(a - b, true)` iff `a >= b`.
fn sub_u64(a: u64, b: u64) -> u64, bool
    ensures exact: result_1 == (a >= b) && ((!result_1) || result_0 == a - b)
{
    if a < b { return 0, false; }
    return a - b, true;
}

// Checked unsigned multiplication using exact 128-bit widening multiply.
fn mul_u64(a: u64, b: u64) -> u64, bool {
    let lo, hi = mul_wide_u64(a, b);
    if hi != 0 { return 0, false; }
    return lo, true;
}

// Checked left shift for `u64`: rejects out-of-range shift counts `shift < 0 || shift >= 64`.
fn shl_u64(a: u64, shift: i64) -> u64, bool
    ensures shift_ok: result_1 == (0 <= shift && shift < 64)
{
    if shift < 0 || shift >= 64 { return 0, false; }
    // The flag checks the count. Discard outgoing bits before the shift.
    let k = shift as u64;
    return (a & (U64_MAX >> k)) << k, true;
}

// Saturating signed addition: clamps at `I64_MAX` / `I64_MIN`.
fn sat_add_i64(a: i64, b: i64) -> i64
    ensures mono: (b >= 0 && result >= a) || (b < 0 && result <= a)
{
    if b > 0 && a > I64_MAX - b { return I64_MAX; }
    if b < 0 && a < I64_MIN - b { return I64_MIN; }
    return a + b;
}

// Saturating signed subtraction: clamps at `I64_MAX` / `I64_MIN`.
fn sat_sub_i64(a: i64, b: i64) -> i64
    ensures mono: (b >= 0 && result <= a) || (b < 0 && result >= a)
{
    if b < 0 && a > I64_MAX + b { return I64_MAX; }
    if b > 0 && a < I64_MIN + b { return I64_MIN; }
    return a - b;
}

// Saturating unsigned addition: clamps at `U64_MAX`.
fn sat_add_u64(a: u64, b: u64) -> u64
    ensures ge_both: result >= a && result >= b
{
    if a > U64_MAX - b { return U64_MAX; }
    return a + b;
}

// Saturating unsigned subtraction: clamps at `0`.
fn sat_sub_u64(a: u64, b: u64) -> u64
    ensures exact_clamp: (a < b && result == 0) || (a >= b && result == a - b)
{
    if a < b { return 0; }
    return a - b;
}
