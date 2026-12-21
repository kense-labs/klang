// error: owned resource h is already claimed by errdefer
// Moving an owned resource in a non-return statement while an errdefer holds it would double-release on unwind.
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

fn bad() {
    let h: own Handle = acquire();
    errdefer release(h);
    release(h);
}

fn main() { bad(); }
