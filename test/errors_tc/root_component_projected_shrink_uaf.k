// error: cannot clear p2.a while s
// A root-struct field projected through an inexact reference loaded from a
// holder must NOT forge an exact root; shrinking the same component on another
// parameter may alias it and invalidate the slice (§5.2).

root struct Pair {
    a: u8[>..<] = [],
    b: u8[>..<] = [],
}

struct Holder {
    p: Pair&,
}

fn bad_same_component(h: const Holder&, p2: Pair&) -> i64 {
    let s = h.p.a[..];
    p2.a.clear();
    return s.len;
}

fn main() {
    var p = Pair {};
    p.a.append("hi");
    let h = Holder { p };
    print(bad_same_component(h, p), "\n");
}
