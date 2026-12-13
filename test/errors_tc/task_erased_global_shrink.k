// error: cannot run erased task
// error: is still used: it may refer into values
var values: i64[>..<] = [1, 2, 3];

async fn shrink() { values.clear(); }

async fn run_erased(t: task<>) {
    let view = values[0..2];
    await t;
    print(view[0]);
}

fn main() {
    let t = own_task(shrink());
    run_erased(t).join();
}
