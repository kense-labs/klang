// error: task_join cannot combine tasks with owned results; use task_scope to release each owned result explicitly
struct RawH { token: u64 }

extern "no_such" {
    fn make_h() -> own RawH;
    fn close_h(h: own RawH);
}

async fn open_one() -> own RawH {
    return make_h();
}

async fn other() -> i64 {
    return 1;
}

fn main() {
    let h, n = task_join(open_one(), other()).join();
    close_h(h);
    print(n);
}
