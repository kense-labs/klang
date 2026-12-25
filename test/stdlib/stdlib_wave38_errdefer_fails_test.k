// Wave 38: `errdefer` on `fail`, `?` (`fails` & `T?`), LIFO order, `async fn`, and dual-engine SMT verification
import std;

enum IoErr {
    BadInput,
    Closed,
}

var g_log: i64[>..] = [];

fn record(tag: i64) {
    g_log.push(tag);
}

fn failing_helper(should_fail: bool) -> i64 fails { IoErr } {
    if should_fail {
        fail IoErr.Closed;
    }
    return 42;
}

fn test_direct_fail(bad: bool) -> i64 fails { IoErr } {
    defer { record(1); }
    errdefer { record(2); }
    if bad {
        fail IoErr.BadInput;
    }
    return 7;
}

fn test_try_prop(bad: bool) -> i64 fails { IoErr } {
    defer { record(10); }
    errdefer { record(20); }
    let v = failing_helper(bad)?;
    return v + 1;
}

fn opt_lookup(found: bool, slot: i64&) -> i64&? {
    if !found { return null; }
    return slot;
}

fn test_opt_try(found: bool, slot: i64&) -> i64&? {
    defer { record(100); }
    errdefer { record(200); }
    let _ = opt_lookup(found, slot)?;
    return slot;
}

async fn async_fail_with_errdefer(bad: bool) -> i64 fails { IoErr } {
    defer { record(1000); }
    errdefer { record(2000); }
    if bad {
        fail IoErr.BadInput;
    }
    return 99;
}

// Formal verification: `errdefer` must NOT run on normal `Ok` return (if it did, `x` would become -1 and fail `x >= 1`)!
fn verified_errdefer_ref(x: i64&, bad: bool) -> i64 fails { IoErr }
    requires x_bound: x >= 0 && x <= 100
    ensures ok_keeps_inc: result >= 1 && x >= 1
{
    x += 1;
    errdefer { x = -1; }
    if bad {
        fail IoErr.BadInput;
    }
    return x;
}

async fn main() {
    // 1. Direct `fail` triggers errdefer THEN defer (LIFO: 2 then 1)
    let r1 = test_direct_fail(true) catch |_e| { -1 };
    assert(r1 == -1);
    assert(g_log.len == 2 && g_log[0] == 2 && g_log[1] == 1);
    g_log.clear();

    // 2. Normal `Ok` return skips errdefer, runs only defer (1)
    let r2 = test_direct_fail(false) catch |_e| { -1 };
    assert(r2 == 7);
    assert(g_log.len == 1 && g_log[0] == 1);
    g_log.clear();

    // 3. `?` failure propagation triggers errdefer THEN defer (20 then 10)
    let r3 = test_try_prop(true) catch |_e| { -2 };
    assert(r3 == -2);
    assert(g_log.len == 2 && g_log[0] == 20 && g_log[1] == 10);
    g_log.clear();

    // 4. `?` success skips errdefer (only 10)
    let r4 = test_try_prop(false) catch |_e| { -2 };
    assert(r4 == 43);
    assert(g_log.len == 1 && g_log[0] == 10);
    g_log.clear();

    // 5. Optional `T?` `?` triggers errdefer on null (200 then 100), skips on non-null (100)
    var slot: i64 = 55;
    let o1 = test_opt_try(false, slot);
    assert(o1 == null);
    assert(g_log.len == 2 && g_log[0] == 200 && g_log[1] == 100);
    g_log.clear();
    let o2 = test_opt_try(true, slot);
    assert(o2 != null);
    assert(g_log.len == 1 && g_log[0] == 100);
    g_log.clear();

    // 6. `async fn` + `fails` + `errdefer`
    let a1 = (await async_fail_with_errdefer(true)) catch |_e| { -3 };
    assert(a1 == -3);
    assert(g_log.len == 2 && g_log[0] == 2000 && g_log[1] == 1000);
    g_log.clear();
    let a2 = (await async_fail_with_errdefer(false)) catch |_e| { -3 };
    assert(a2 == 99);
    assert(g_log.len == 1 && g_log[0] == 1000);
    g_log.clear();

    // 7. Verified ref rollback on error vs kept increment on ok
    var v: i64 = 10;
    let vr1 = verified_errdefer_ref(v, true) catch |_e| { -4 };
    assert(vr1 == -4 && v == -1);
    v = 10;
    let vr2 = verified_errdefer_ref(v, false) catch |_e| { -4 };
    assert(vr2 == 11 && v == 11);

    print("stdlib_wave38_errdefer_fails_test ok");
}
