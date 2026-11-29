// error: scoped task returning an owned result must be joined before leaving task_scope
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

async fn open_async() -> own Handle {
    await yield_now();
    return acquire();
}

fn main() {
    task_scope(open_async()) { scope =>
        let _ = scope.step();
    }
}
