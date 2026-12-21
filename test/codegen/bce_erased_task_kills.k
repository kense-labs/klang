// Regression test for BCE synthetic task-join opacity (bce.k).
// An erased task<> or task_join/task_select can shrink global arrays, so BCE
// MUST NOT preserve g.len facts across `await t` / `t.join()`.
var g_arr: i64[>..<] = [10, 20, 30];

async fn shrinker() {
    g_arr.clear();
}

fn check_erased() -> i64 {
    let t: task<> = shrinker();
    if g_arr.len > 2 {
        t.join();
        if g_arr.len > 2 {
            return g_arr[2];
        }
        return 77;
    }
    t.join();
    return 0;
}

fn main() {
    print(check_erased());
}
