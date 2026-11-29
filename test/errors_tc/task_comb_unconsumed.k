// error: owned resource j is still held at scope exit; move it, return it, or release it with defer
async fn work(x: i64) -> i64 {
    return x;
}

fn main() {
    let j = task_join(work(1), work(2));
}
