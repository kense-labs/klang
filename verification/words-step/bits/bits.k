// The generator produces 3..14 lowercase bytes followed by one space.
// End offsets index the immutable text. Slots keep the complete key in
// two words, including length, so collisions require no text lookup.
import rng;
import std;

let N = 4000000;                         // BENCH_N
let MAXW = 20;

struct Slot { a: u64, b: u64, count: i32 }

// In the generated text, bit 6 is set in a..z and clear in a space.
// Keep one bit per byte and gather them into the high byte of the product.
inline fn spaces(bytes: u8[:], off: i64) -> u64 {
    let ones: u64 = 0x0101010101010101;
    let lanes = ((hash_le64(bytes, off) >> 6) & ones) ^ ones;
    return (lanes * 0x0102040810204080) >> 56;
}

fn main() {
    let vocab = N / 10 + 16;
    var r: u64 = 12345;
    // A vocabulary of fixed-capacity words, so it stays randomly indexable.
    var dict: u8[..MAXW][>..] = [];
    for i in vocab {
        var w: u8[..MAXW] = [];
        r = xs_next(r);
        let n = 3 + xs_mod(r, 12);
        for j in n {
            r = xs_next(r);
            w.push(('a' + xs_mod(r, 26)) as! u8);
        }
        w.push(' ');
        dict.push(w);
    }
    // A text of N words drawn with a skew towards the front of the vocabulary.
    var text: u8[>..] = [];
    for i in N {
        r = xs_next(r);
        let a = xs_mod(r, vocab);
        let k = (a * a) / vocab;
        text.append(dict[k]);
    }
    var words: u32[>..] = [];
    var pos = 0;
    while text.len - pos >= 32 {
        let chunk = text[pos..pos+32];
        var mask = spaces(chunk, 0) | (spaces(chunk, 8) << 8)
                 | (spaces(chunk, 16) << 16) | (spaces(chunk, 24) << 24);
        while mask != 0 {
            words.push((pos + ctz(mask)) as u32);
            mask &= mask - 1;
        }
        pos += 32;
    }
    while pos < text.len {
        if text[pos] == ' ' { words.push(pos as u32); }
        pos++;
    }
    // Probe with both packed fields to resolve hash collisions.
    // vocab * 2 still leaves the table under half full, and the probe stays in cache.
    let nslots = max(16, next_pow2(vocab * 2));
    let mask = (nslots - 1) as u64;
    var slots: Slot[>..] = [];
    push_n(slots, Slot { a: 0, b: 0, count: 0 }, nslots);
    var distinct = 0;
    var lo = 0;
    for hi in words {
        let key: u8[:] = text[lo..hi];
        lo = hi + 1;
        let n = key.len;
        var a: u64 = 0;
        var b = (n as u64) << 56;
        if n >= 8 {
            a = hash_le64(key, 0);
            b |= hash_le64(key, n - 8) >> 16;
        } else if n >= 4 {
            a = hash_le32(key, 0) | (hash_le32(key, n - 4) << 32);
        } else {
            a = key[0] | ((key[1] as u64) << 8) | ((key[2] as u64) << 16);
        }
        var idx = hash_mix(a ^ rotl(b, 19)) & mask;
        loop {
            if slots[idx].count == 0 {
                slots[idx] = Slot { a: a, b: b, count: 1 };
                distinct++;
                break;
            }
            if slots[idx].a == a && slots[idx].b == b { slots[idx].count++; break; }
            idx = (idx + 1) & mask;
        }
    }
    var total = 0;
    for &s in slots {
        if s.count > 0 { total += s.count * ((s.b >> 56) as i64 + (s.a & 255) as i64); }
    }
    print(words.len);
    print(distinct);
    print(total);
}
