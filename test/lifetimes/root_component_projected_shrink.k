// Projected root-struct components from an inexact holder reference keep
// component identity (comp_base + RAF_PROJECTED) so shrinking a sibling field
// is still allowed both directly and across helper calls (§5.2).

root struct Pair {
    a: u8[>..<] = [],
    b: u8[>..<] = [],
}

struct Holder {
    p: Pair&,
}

fn get_a(h: const Holder&) -> const u8[:] {
    return h.p.a[..];
}

fn direct_sibling(h: const Holder&, p2: Pair&) -> i64 {
    let s = h.p.a[..];
    p2.b.clear();
    return s.len;
}

fn callee_sibling(h: const Holder&, p2: Pair&) -> i64 {
    let s = get_a(h);
    p2.b.clear();
    return s.len;
}

fn main() {
    var p = Pair {};
    p.a.append("hi");
    p.b.append("bye");
    let h = Holder { p };
    let r1 = direct_sibling(h, p);
    p.b.append("again");
    let r2 = callee_sibling(h, p);
    print(r1, " ", r2, "\n");
}
