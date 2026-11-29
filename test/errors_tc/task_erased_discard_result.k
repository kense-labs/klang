// error: an owned value must be moved or passed to a foreign borrow
async fn work() -> i64 {
    return 7;
}

fn make() -> task<i64> {
    return work();
}

fn main() {
    make();
}
