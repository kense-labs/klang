// error: pure fn parameter x must be read-only (const) or passed by value
pure fn mutate(x: i64&) {
    x += 1;
}

fn main() {
    var v: i64 = 1;
    mutate(v);
    print(v);
}
