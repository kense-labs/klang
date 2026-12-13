var g_sum: i64 = 0;

async fn worker(a: i64, n: i64) -> i64 {
    g_sum += a * n;
    return a + n;
}

async fn dyn_worker(a: i64, n: i64) {
    g_sum += a + n;
}

fn main() {
    let a: i64 = 3;
    let n: i64 = 10;
    let lim: i64 = 2;
    let bonus: i64 = 7;
    task_scope(worker(a, n)) { scope =>
        let _ = scope.spawn(dyn_worker(a, bonus), lim);
        let r = scope.join(0);
        scope.join_all();
        print(r + bonus);
    }
    print(g_sum);
}
