// error: owned resource h has already moved
struct Handle { token: u64 }
extern fn acquire() -> own Handle;
extern fn release(h: own Handle);

struct Pair { a: i64, b: i64 }

fn test_spread() {
    let h = acquire();
    let _ = Pair { a: 1, ..{ release(h); Pair { a: 0, b: 2 } } };
    release(h);
}
fn main() { test_spread(); }
