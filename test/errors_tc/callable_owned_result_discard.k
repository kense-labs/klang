// error: an owned value must be moved or passed to a foreign borrow
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

fn make() -> own Handle { acquire() }

fn main() {
    let cb: fn[0]() -> own Handle = own_callable(make);
    cb();
}
