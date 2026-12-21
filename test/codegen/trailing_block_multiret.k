// Regression: calling a multi-return function inside a trailing block or block argument
// must never leak stale `g_tc_last_call_rets_*` to an enclosing `return F();` or builtin call.
import std;

fn pair(x: i64) -> i64, bool {
    return x * 2, x > 10;
}

fn call_bool<F>() -> bool {
    return F();
}

fn call_void<F>() {
    F();
}

fn via_builtin(s: const u8[:]) -> i64 {
    return find(s, {
        let _, ok = pair(20);
        if ok { "bar" } else { "zzz" }
    });
}

fn main() {
    let ok1 = call_bool() {
        let _, b = pair(21);
        b
    };
    let ok2 = call_bool() {
        let n, b = pair(5);
        assert(n == 10);
        b
    };
    var seen: i64 = 0;
    call_void() {
        let n, ok = pair(7);
        if !ok { seen = n; }
    };
    assert(ok1 && !ok2 && seen == 14);
    assert(via_builtin("foo bar baz") == 4);
    print("trailing_block_multiret ok");
}
