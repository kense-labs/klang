// error: an async result needs a value without references or an owned handle
async fn message() { "temporary view" }

fn main() {
    let task = message();
    print(task.join());
}
