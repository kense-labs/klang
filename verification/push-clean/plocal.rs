// Growth while holding element pointers: see bench/klang/push.k. Safe Rust
// has no answer to this at all -- a `&Item` into `items` borrows the vector for
// as long as it is held, so the next `push` will not compile, and no std
// container gives both pointer stability and O(1) append. The marks are
// therefore indices, which is not a performance choice but the only shape the
// language admits. The capacity is reserved because N is a known constant here
// and a Rust programmer would write that; it keeps the benchmark about the
// pointers-versus-indices question rather than about reallocation.
mod bench;
use bench::*;

const N: i64 = 16000000;                  // BENCH_N

struct Item { bits: u32 }

fn main() {
    let mut items: Vec<Item> = Vec::with_capacity(N as usize);
    let mut marks: Vec<usize> = Vec::new();
    let mut r: u64 = 12345;
    for i in 0..N {
        r = xs_next(r);
        let key=xs_mod(r, 1000000) as u32;
        let value=(i % 97) as u32;
        items.push(Item {bits:key | (value << 20)});
        if i % 64 == 0 { marks.push(items.len() - 1); }
    }
    let mut total: i64 = 0;
    let mut mt: i64 = 0;
    for (&m,group) in marks.iter().zip(items.chunks(64)) {
        mt += (items[m].bits >> 20) as i64;
        for it in group { total += (it.bits & 0xfffff) as i64; }
    }
    emit(items.len() as i64);
    emit(marks.len() as i64);
    emit(total);
    emit(mt);
}
