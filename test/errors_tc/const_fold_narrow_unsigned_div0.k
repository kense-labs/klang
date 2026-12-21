// error: constant division by zero
const A: u8 = 10;
fn main() {
    const if A / (~255) == 0 { print("bad"); }
}
