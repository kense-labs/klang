// Append after the original overloads renamed to reference.
fn main() {
    var cases = 0;
    for depth in 21 {
        for seed in [0 as u64, 1, 7, 12345, 0xffffffffffffffff] {
            let root: Expr..& = build(depth, seed);
            var expected = 0;
            var actual = 0;
            for p in PASSES {
                let a = eval(root, p);
                let b = reference(root, p);
                assert(a == b && a >= 0 && a < M);
                expected = (expected + b) % M;
                actual = (actual + a) % M;
                cases++;
            }
            assert(expected == actual);
        }
    }
    print(cases);
}
