// runtime-debug: constant comparison uses the same widths as a runtime comparison.
const BIG: u64 = 18446744073709551615;
const ZERO: u64 = 0;
const MASK: u8 = 255;
const FROM_INT: f32 = 16777217;
const F: f32 = 16777217.0;
const W: f64 = 16777217.0;
fn main() {
    const if BIG > ZERO && ZERO < BIG && BIG >= ZERO && ZERO <= BIG &&
             MASK == ~0 && ~0 == MASK && BIG != ZERO && BIG == BIG && BIG > 0.0 && 0.0 < BIG &&
             9223372036854775808 > 1 && -1 < 0 {
        print("integers");
    }
    const if F == 16777216.0 && FROM_INT == F && F < W && W > F && F == 16777217 {
        print("floats");
    }
    assert(BIG > ZERO && BIG > 0.0 && F == 16777216.0);
}
