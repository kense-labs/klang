// Matched safe Rust compact Header + tags + inline length-prefixed text layout
// matching bench/klang/records_compact.k.
mod bench;
use bench::*;

const N: i64 = 4000000;                  // BENCH_N
const PASSES: i64 = 4;

struct Header { id: i32, x: i16, y: i16 }

#[inline(always)]
fn push_word(texts: &mut Vec<u8>, seed: u64) -> (i16, i16) {
    let mut r = xs_next(seed);
    let n = (4 + xs_mod(r, 12)) as usize;
    texts.push(n as u8);
    let mut first = 0u8;
    for i in 0..n {
        r = xs_next(r);
        let b = b'a' + xs_mod(r, 26) as u8;
        if i == 0 { first = b; }
        texts.push(b);
    }
    (n as i16, first as i16)
}

fn main() {
    let mut log: Vec<Header> = Vec::with_capacity(N as usize);
    let mut tags: Vec<u8> = Vec::with_capacity(N as usize);
    let mut texts: Vec<u8> = Vec::new();
    let mut r: u64 = 12345;
    for _ in 0..N {
        r = xs_next(r);
        let k = xs_mod(r, 8);
        if k < 4 {
            let id = xs_mod(r >> 3, 100000) as i32;
            tags.push(1);
            log.push(Header {
                id,
                x: (xs_mod(r >> 20, 201) - 100) as i16,
                y: (xs_mod(r >> 40, 201) - 100) as i16,
            });
        } else if k < 6 {
            let id = xs_mod(r >> 3, 100000) as i32;
            let (len, first) = push_word(&mut texts, r);
            log.push(Header { id, x: len, y: first });
            tags.push(2);
        } else if k < 7 {
            let id = xs_mod(r >> 3, 100000) as i32;
            log.push(Header { id, x: xs_mod(r >> 20, 256) as i16, y: 0 });
            tags.push(3);
        } else {
            log.push(Header { id: 1, x: 0, y: 0 });
            tags.push(0);
        }
    }
    let mut total: i64 = 0;
    for _ in 0..PASSES {
        for e in &log {
            total += e.id as i64 + e.x as i64 + e.y as i64;
        }
    }
    emit(log.len() as i64);
    emit(total);
}
