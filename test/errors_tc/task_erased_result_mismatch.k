// error: task result type i32 does not match task<i64>
async fn make32() -> i32 {
    return 7;
}

fn main() {
    let t: task<i64> = make32();
    print(t.join());
}
