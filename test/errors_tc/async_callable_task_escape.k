// error: a task with borrowed arguments needs direct await, join, or task_scope
fn inc(x: i64) -> i64 { x + 1 }

async fn run(cb: fn&(i64) -> i64, x: i64) -> i64 {
    await yield_now();
    return cb(x);
}

fn main() {
    let cb: fn&(i64) -> i64 = borrow_callable(inc);
    let t = run(cb, 5);
    print(t.join());
}
