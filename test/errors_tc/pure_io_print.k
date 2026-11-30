// error: pure fn cannot call impure builtin print
pure fn noisy(x: i64) -> i64 {
    print(x);
    return x;
}

fn main() {
    print(noisy(3));
}
