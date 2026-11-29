// error: return an owned value as the sole result
struct Handle { token: u64 }
extern fn acquire() -> own Handle;

fn bad(cb: fn[0]() -> (own Handle, i32)) {
    let _ = cb;
}

fn main() {}
