// error: pure fn cannot mutate global variable counter
var counter: i64 = 0;

pure fn bump() -> i64 {
    counter += 1;
    return 1;
}

fn main() {
    print(bump());
}
