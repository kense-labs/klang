// error: owned resource t is still held at scope exit
async fn work() -> i64 {
    return 42;
}

fn main() {
    let t: task<i64> = work();
}
