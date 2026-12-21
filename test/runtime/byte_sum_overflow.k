// runtime-define: K_DEBUG=1
fn sum(seed: i64) -> i64 {
    var bytes: u8[>..] = [];
    bytes.resize(511, 255);
    var total = seed;
    for b in bytes { total += b; }
    return total;
}
fn main() {
    print(sum(9223372036854775807 - 258 * 255));
}
