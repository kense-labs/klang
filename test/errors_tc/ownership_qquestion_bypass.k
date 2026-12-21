// error: differs between control-flow paths
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

fn consume(h: own Handle) -> i64 {
    release(h);
    return 0;
}

fn test_qq(opt: i64?) {
    let h = acquire();
    let _ = opt ?? consume(h);
}
fn main() { test_qq(1); }
