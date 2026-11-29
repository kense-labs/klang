// error: a task type result needs a value without references or an owned handle
fn accept(t: task<const u8[:]>) {
    t.cancel();
}

fn main() {}
