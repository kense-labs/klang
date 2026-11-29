// error: owned resource j has already moved
async fn work(x: i64) -> i64 {
    return x;
}

fn main() {
    let j = task_join(work(1), work(2));
    let a, b = j.join();
    let c, d = j.join();
    print(a + b + c + d);
}
