// Wave 37: Native SMT Verification for Multi-Error `fails`, Payload Errors, and Modular `?` — spec §7.16
import std;

enum MathErr {
    DivZero,
    TooLarge { limit: i64 },
}

enum AuthErr { Denied }

fn safe_div_p(a: i64, b: i64) -> i64 fails { MathErr }
    requires non_neg: a >= 0 && b >= 0 && a <= 10000
    ensures res_bounds: result >= 0 && result <= 10000
{
    if b == 0 {
        fail MathErr.DivZero;
    }
    return a / b;
}

fn check_auth(ok: bool) fails { AuthErr } {
    if !ok {
        fail AuthErr.Denied;
    }
}

fn modular_pipeline(a: i64, b: i64, ok_auth: bool) -> i64 fails { MathErr, AuthErr }
    requires valid_in: a >= 0 && b >= 0 && a <= 10000
    ensures bounded_out: result >= 1 && result <= 1001
{
    check_auth(ok_auth)?;
    let q = safe_div_p(a, b)?;
    if q > 1000 {
        fail MathErr.TooLarge { limit: 1000 };
    }
    var acc = q;
    acc += 1;
    return acc;
}

fn main() {
    let r1 = modular_pipeline(100, 4, true) catch |_e| { -1 };
    assert(r1 == 26);
    let r2 = modular_pipeline(100, 0, true) catch |_e| { -2 };
    assert(r2 == -2);
    let r3 = modular_pipeline(100, 4, false) catch |_e| { -3 };
    assert(r3 == -3);
    let r4 = modular_pipeline(5000, 2, true) catch |_e| { -4 };
    assert(r4 == -4);
    print("stdlib_wave37_verify_fails_modular_test ok");
}
