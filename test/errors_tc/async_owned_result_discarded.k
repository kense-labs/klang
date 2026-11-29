// error: an owned value must be moved or passed to a foreign borrow
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

async fn open_async() -> own Handle {
    await yield_now();
    return acquire();
}

fn main() {
    open_async().join();
}
