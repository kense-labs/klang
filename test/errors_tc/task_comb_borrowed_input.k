// error: task_join cannot combine a task with borrowed inputs
async fn read_ref(x: const i64&) -> i64 {
    return x;
}

async fn plain() -> i64 {
    return 1;
}

fn main() {
    let x: i64 = 7;
    let a, b = task_join(read_ref(x), plain()).join();
    print(a + b);
}
