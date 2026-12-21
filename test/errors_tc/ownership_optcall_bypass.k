// error: differs between control-flow paths
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

struct Box { v: i64 }
fn take(b: Box, h: own Handle) { let _ = b.v; release(h); }

fn test_optcall(b: Box?) {
    let h = acquire();
    b?.take(h);
}
fn main() { test_optcall(null); }
