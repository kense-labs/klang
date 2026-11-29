// error: ownership of a scoped task result differs between control-flow paths
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

async fn open_async() -> own Handle {
    await yield_now();
    return acquire();
}

fn check(flag: bool) {
    task_scope(open_async()) { scope =>
        if flag {
            let h = scope.join(0);
            release(h);
        }
    }
}

fn main() { check(true); }
