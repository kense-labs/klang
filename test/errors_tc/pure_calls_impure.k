// error: pure fn cannot call impure function helper
fn helper(x: i64) -> i64 {
    return x + 1;
}

pure fn caller(x: i64) -> i64 {
    return helper(x);
}

fn main() {
    print(caller(2));
}
