// Append after the extracted initialization code in check_size.
    assert(out.len == ne + 1);
    for v in out { assert(v == 0); }
    out[ne] = 1 as Vertex;
    if ne > 0 { assert(out[ne - 1] == 0); }
}
fn main() {
    seen.push(0); seen.push(0);
    for n in 513 { check_size(n); }
    for n in 3999999..4000002 { check_size(n); }
    for n in 15999998..16000001 { check_size(n); }
    print("ok");
}
