// error: task_select<Tri> expects 3 task argument(s) to match its variants, got 2
enum Tri {
    A { x: i64 },
    B { y: i64 },
    C,
}

async fn work(x: i64) -> i64 {
    return x;
}

fn main() {
    let _ = task_select<Tri>(work(1), work(2)).join();
}
