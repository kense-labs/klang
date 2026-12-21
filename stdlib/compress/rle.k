// The K standard library: `compress.rle` — pure-K PackBits-style byte
// Run-Length Encoding codec (control byte 0..127 = literal run of N+1 bytes,
// 128..255 = repeat run of (ctrl-127) copies) with verified run-length bounds.

namespace rle;

import std;

fn rle_max_run(rem: i64) -> i64
    requires 1 <= rem && rem <= 100000000
    ensures bounded: 1 <= result && result <= 128 && result <= rem
{
    return if rem > 128 { 128 } else { rem };
}

fn rle_is_repeat_ctrl(ctrl: u8) -> bool
    ensures exact: result == (ctrl >= 128)
{
    return ctrl >= 128;
}

fn rle_run_len_from_ctrl(ctrl: u8) -> i64
    ensures bounded: 1 <= result && result <= 128
{
    let v: i64 = ctrl;
    return if v >= 128 { v - 127 } else { v + 1 };
}

fn encode(src: const u8[:], out: u8[>..]&) {
    var i: i64 = 0;
    while i < src.len {
        let lim = rle_max_run(src.len - i);
        // Check for repeat run of >= 3 identical bytes
        var rep: i64 = 1;
        while rep < lim && src[i + rep] == src[i] { rep += 1; }
        if rep >= 3 {
            out.push((127 + rep) as! u8);
            out.push(src[i]);
            i += rep;
        } else {
            var lit: i64 = 1;
            while lit < lim {
                if lit + 2 < lim && src[i + lit] == src[i + lit + 1] && src[i + lit] == src[i + lit + 2] {
                    break;
                }
                lit += 1;
            }
            out.push((lit - 1) as! u8);
            out.append(src[i..i + lit]);
            i += lit;
        }
    }
}

fn decode(src: const u8[:], out: u8[>..]&) -> bool {
    var i: i64 = 0;
    while i < src.len {
        let ctrl = src[i];
        i += 1;
        let n = rle_run_len_from_ctrl(ctrl);
        if rle_is_repeat_ctrl(ctrl) {
            if i >= src.len { return false; }
            let b = src[i];
            i += 1;
            for _ in n { out.push(b); }
        } else {
            if i + n > src.len { return false; }
            out.append(src[i..i + n]);
            i += n;
        }
    }
    return true;
}
