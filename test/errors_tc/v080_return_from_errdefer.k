// error: owned resource h is already claimed by errdefer
// `return from self h` triggers errdefer in codegen, so moving an errdefer-claimed
// handle via `return from` must be rejected by the type checker.
struct H { token: u64 }
extern fn acquire() -> own H;
extern fn release(h: own H);

fn bad(flag: bool) -> own H {
    let h: own H = acquire();
    errdefer release(h);
    if flag { return h from bad; }
    return h;
}

fn main() {
    let h = bad(true);
    release(h);
}
