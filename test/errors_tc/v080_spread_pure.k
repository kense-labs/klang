// error: pure fn cannot read mutable global g_base
// Struct literal spread (`S { ..g_base }`) must be checked by pure_visit.
struct S { a: i64, b: i64 }
var g_base: S = S { a: 1, b: 2 };

pure fn bad() -> S {
    return S { a: 10, ..g_base };
}

fn main() {
    let s = bad();
    print(s.a, s.b);
}
