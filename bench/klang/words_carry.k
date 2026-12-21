// The generator produces 3..14 lowercase bytes followed by one space.
// End offsets index the immutable text. Slots keep the complete key in
// two words, including length, so collisions require no text lookup.
import rng;
import std;

let N = 4000000;                         // BENCH_N
let MAXW = 15;

struct Slot { a: u64, b: u64 }

// In the generated text, bit 6 is set in a..z and clear in a space.
// Keep one bit per byte and gather them into the high byte of the product.
inline fn spaces(bytes: u8[:], off: i64) -> u64 {
    let ones: u64 = 0x0101010101010101;
    let lanes = ((hash_le64(bytes, off) >> 6) & ones) ^ ones;
    return (lanes * 0x0102040810204080) >> 56;
}

fn record_carry(carries: u32[>..]&, idx: u32) { carries.push(idx); }

fn main() {
    let vocab = N / 10 + 16;
    var r: u64 = 12345;
    // A vocabulary of 16-byte-aligned fixed-capacity words (3..14 letters + space <= 15).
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
            words.push((pos + ctz(mask)) as! u32);
            mask &= mask - 1;
        }
        pos += 32;
    }
    while pos < text.len {
        if text[pos] == ' ' { words.push(pos as! u32); }
        pos++;
    }
    // Permit two full-width reads at every word start. Mask the unused bytes.
    for padding_index in 16 { text.push(0); }
    var low: u64[15] = [0; 15];
    var high: u64[15] = [0; 15];
    for i in 3..15 {
        low[i] = if i < 8 { ((1 as u64) << (8 * i)) - 1 } else { 0xffffffffffffffff };
        if i > 8 { high[i] = ((1 as u64) << (8 * (i-8))) - 1; }
    }
    let nslots = max(16, next_pow2(vocab * 2));
    let mask = (nslots - 1) as! u64;
    var slots: Slot[>..] = [];
    slots.resize(nslots, Slot { a: 0, b: 0 });
    var carries: u32[>..] = [];
    var distinct = 0;
    var lo = 0;
    let text_s: const u8[:] = text[..];
    var slots_s: Slot[:] = slots[..];
    for hi in words {
        let n = hi - lo;
        let a = hash_le64(text_s, lo) & low[n];
        let b_lo = hash_le64(text_s, lo + 8) & high[n];
        lo = hi + 1;
        let key = b_lo | ((n as! u64) << 48);
        var idx = hash_mix(a ^ rotl(key, 19)) & mask;
        let unit: u64 = 1 << 52;
        loop {
            let s = slots_s[idx];
            let old = s.b;
            if old == 0 {
                slots_s[idx] = Slot { a: a, b: key | unit };
                distinct++;
                break;
            }
            if s.a == a && (old & 0xfffffffffffff) == key {
                if (old >> 52) == 4095 {
                    record_carry(carries, idx as! u32);
                    slots_s[idx].b = key;
                } else {
                    slots_s[idx].b = old + unit;
                }
                break;
            }
            idx = (idx + 1) & mask;
        }
    }
    var total = 0;
    for &s in slots {
        total += (s.b >> 52) as! i64 * (((s.b >> 48) & 15) as! i64 + (s.a & 255) as! i64);
    }
    for idx in carries {
        let s = slots[idx];
        total += 4096 * (((s.b >> 48) & 15) as! i64 + (s.a & 255) as! i64);
    }
    print(words.len);
    print(distinct);
    print(total);
}
