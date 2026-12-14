// Cooperative task_scope with zero external wait imports (K_NEED_TASK_WAIT == 0).
async fn add_one(x: i64) -> i64 {
    return x + 1;
}

fn main() {
    var out: i64 = 0;
    task_scope(add_one(41)) { scope =>
        out = scope.join(0);
    }
    print(out);
}
