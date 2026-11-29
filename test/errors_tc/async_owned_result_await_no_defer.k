// error: owned value h needs a defer to release it on cancellation
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

async fn open_async() -> own Handle {
    await yield_now();
    return acquire();
}

async fn bad() -> own Handle {
    let h = await open_async();
    await yield_now();
    return h;
}

fn main() {
    let h = bad().join();
    release(h);
}
