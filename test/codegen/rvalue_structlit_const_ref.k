// Regression: passing an rvalue struct literal or call result to a `const T&`
// parameter must set TCNF_AUTOREF so codegen materializes a temporary instead
// of passing TY_REF into cg_struct_lit_at.

import std;

struct Cfg {
    a: i64 = 10,
    b: i64 = 20,
}

fn sum_cfg(c: const Cfg&) -> i64 {
    return c.a + c.b;
}

fn make_cfg(x: i64) -> Cfg {
    return Cfg { a: x, b: x * 2 };
}

fn main() {
    assert(sum_cfg(Cfg { .. }) == 30);
    assert(sum_cfg(Cfg { a: 3, b: 4 }) == 7);
    assert(sum_cfg(make_cfg(5)) == 15);
    print("rvalue_structlit_const_ref ok");
}
