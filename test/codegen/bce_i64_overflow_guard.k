// Regression test for BCE_INF sentinel vs i64.max overflow in bce_domain.k.
// Shifting an unbounded i64 interval by +1 must NOT drop the lower-bound check
// when x is near i64.max (wraparound could produce negative values or invalid upper bounds).
fn read_plus_one(a: i64[:], x: i64) -> i64 {
    if x >= 0 {
        let j = x + 1;
        if j < a.len {
            if j >= 0 {
                return a[j];
            }
            return -1;
        }
    }
    return -2;
}

fn main() {
    var arr: i64[3] = [10, 20, 30];
    let r1 = read_plus_one(arr[..], 0);
    let r2 = read_plus_one(arr[..], 1);
    let r3 = read_plus_one(arr[..], 9223372036854775807);
    print(r1, " ", r2, " ", r3);
}
