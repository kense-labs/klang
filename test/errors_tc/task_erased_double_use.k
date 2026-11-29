// error: owned resource t has already moved
async fn work() -> i64 {
    return 42;
}

fn main() {
    let t: task<i64> = work();
    print(t.join());
    print(t.join());
}
