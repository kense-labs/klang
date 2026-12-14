// error: owned resource h is already claimed by errdefer
// Two errdefer statements cannot both take ownership of the same owned resource.
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

fn bad() -> own Handle {
    let h: own Handle = acquire();
    errdefer release(h);
    errdefer release(h);
    return h;
}

fn main() {
    let h = bad();
    release(h);
}
