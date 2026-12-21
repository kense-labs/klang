// error: constant 256 does not fit u8
const BYTE: u8 = 7;
fn main() { const if BYTE < 256 { print("bad"); } }
