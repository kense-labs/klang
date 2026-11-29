// error: cannot convert a task with borrowed inputs to task<...>
async fn read_ref(x: const i64&) -> i64 {
    await yield_now();
    return x;
}

fn main() {
    let v: i64 = 7;
    let t: task<i64> = read_ref(v);
    print(t.join());
}
