// error: task_select arm 1 (B) field 0 expects f64, got bool
enum Pair {
    A { x: i64 },
    B { y: f64 },
}

async fn a_fn() -> i64 { return 1; }
async fn b_fn() -> bool { return true; }

fn main() {
    let _ = task_select<Pair>(a_fn(), b_fn()).join();
}
