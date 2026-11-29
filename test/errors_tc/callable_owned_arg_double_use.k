// error: owned resource h has already moved
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

fn drop_it(h: own Handle) { release(h); }

fn main() {
    let cb: fn&(own Handle) = borrow_callable(drop_it);
    let h = acquire();
    cb(h);
    release(h);
}
