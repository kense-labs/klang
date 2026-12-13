import std;
import base64;
import hex;

fn main() {
    // 1. Base64url RFC 4648 §5 vectors (unpadded default and padded).
    let raw: u8[4] = [0xfb, 0xff, 0xbf, 0x3f];
    var u_nopad: u8[>..] = [];
    base64::encode_url(u_nopad, raw[..]);
    assert(u_nopad[..] == "-_-_Pw");
    // Verify '-' and '_' are produced (no '+' or '/' or '=').
    u_nopad.clear();
    let raw2: u8[3] = [0xfb, 0xff, 0xbf];
    base64::encode_url(u_nopad, raw2[..]);
    assert(u_nopad[..] == "-_-_");

    // JWT-like unpadded roundtrips for lengths 0..64.
    var buf: u8[>..] = [];
    for n in 65 {
        buf.clear();
        for i in n { buf.push(((i * 73 + 17) & 255) as u8); }

        var enc_np: u8[>..] = [];
        enc_np.append("pre:");
        base64::encode_url(enc_np, buf[..]);
        assert(enc_np[..4] == "pre:");
        for c in enc_np[4..] {
            assert(c != '+' && c != '/' && c != '=');
        }
        var dec_np: u8[>..] = [];
        dec_np.append("x");
        assert(base64::decode_url(dec_np, enc_np[4..]));
        assert(dec_np[0] == 'x' && dec_np[1..] == buf[..]);

        var enc_p: u8[>..] = [];
        base64::encode_url(enc_p, buf[..], true);
        assert(enc_p.len % 4 == 0);
        var dec_p: u8[>..] = [];
        assert(base64::decode_url(dec_p, enc_p[..]));
        assert(dec_p[..] == buf[..]);
    }

    // Invalid base64url inputs restore out and return false.
    var keep: u8[>..] = [];
    keep.append("keep");
    assert(!base64::decode_url(keep, "a"));        // rem == 1
    assert(!base64::decode_url(keep, "ab+d"));     // '+' not in URL alphabet
    assert(!base64::decode_url(keep, "ab/d"));     // '/' not in URL alphabet
    assert(!base64::decode_url(keep, "ab="));      // wrong padded length
    assert(!base64::decode_url(keep, "ab==="));    // excessive '='
    assert(!base64::decode_url(keep, "===="));     // all padding
    assert(keep[..] == "keep");

    // 2. hex::encode & hex::decode.
    var h: u8[>..] = [];
    hex::encode(h, "");
    assert(h.len == 0);

    let sample: u8[6] = [0x00, 0x0f, 0x10, 0xab, 0xcd, 0xff];
    h.append("0x");
    hex::encode(h, sample[..]);
    assert(h[..] == "0x000f10abcdff");

    var back: u8[>..] = [];
    back.append("Z");
    assert(hex::decode(back, "000f10ABCDff"));
    assert(back[0] == 'Z' && back[1..] == sample[..]);

    // Roundtrip all 256 byte values.
    var all: u8[>..] = [];
    for b in 256 { all.push(b as u8); }
    var hall: u8[>..] = [];
    hex::encode(hall, all[..]);
    assert(hall.len == 512);
    var decoded: u8[>..] = [];
    assert(hex::decode(decoded, hall[..]));
    assert(decoded[..] == all[..]);

    // Invalid hex inputs leave out untouched.
    var hkeep: u8[>..] = [];
    hkeep.append("stay");
    assert(!hex::decode(hkeep, "abc"));     // odd length
    assert(!hex::decode(hkeep, "0g"));      // invalid char
    assert(!hex::decode(hkeep, "zz"));      // invalid char
    assert(!hex::decode(hkeep, "001/"));    // invalid char
    assert(hkeep[..] == "stay");

    print("ok");
}
