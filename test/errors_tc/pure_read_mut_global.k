// error: pure fn cannot read mutable global counter
var counter: i64 = 42;

pure fn peek() -> i64 {
    return counter;
}

fn main() {
    print(peek());
}
