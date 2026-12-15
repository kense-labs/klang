// Pure-K RFC 7468 PEM textual encoding/decoding for certificates, keys, and bundles.
namespace pem;

import std;
import base64;

let BEGIN_PREFIX: const u8[:] = "-----BEGIN ";
let END_PREFIX:   const u8[:] = "-----END ";
let DASH_SUFFIX:  const u8[:] = "-----";

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn starts_with_at(s: const u8[:], pos: i64, pref: const u8[:]) -> bool {
    if pos < 0 || pos + pref.len > s.len { return false; }
    return bytes_eq(s[pos..pos + pref.len], pref);
}

// Append RFC 7468 PEM block with 64-character wrapped Base64 lines.
fn encode(label: const u8[:], der: const u8[:], out: u8[>..]&) {
    out.append(BEGIN_PREFIX);
    out.append(label);
    out.append(DASH_SUFFIX);
    out.push('\n');

    var b64: u8[>..] = [];
    base64::encode(b64, der);
    var i: i64 = 0;
    while i < b64.len {
        let end = if i + 64 < b64.len { i + 64 } else { b64.len };
        out.append(b64[i..end]);
        out.push('\n');
        i = end;
    }

    out.append(END_PREFIX);
    out.append(label);
    out.append(DASH_SUFFIX);
    out.push('\n');
}

// Decode the next PEM block starting at or after `pos`. Advances `pos` past the END line.
// Skips pre-encapsulation prose and enforces matching BEGIN/END labels and valid Base64.
fn decode_next(src: const u8[:], pos: i64&, label_out: u8[>..]&, der_out: u8[>..]&) -> bool {
    var i = pos;
    while i < src.len {
        let line_start = i;
        var line_end = i;
        while line_end < src.len && src[line_end] != '\n' { line_end += 1; }
        var trimmed_end = line_end;
        if trimmed_end > line_start && src[trimmed_end - 1] == '\r' { trimmed_end -= 1; }
        let next_i = if line_end < src.len { line_end + 1 } else { line_end };

        let line = src[line_start..trimmed_end];
        if line.len > BEGIN_PREFIX.len + DASH_SUFFIX.len &&
           starts_with_at(line, 0, BEGIN_PREFIX) &&
           starts_with_at(line, line.len - DASH_SUFFIX.len, DASH_SUFFIX) {
            let lbl = line[BEGIN_PREFIX.len..line.len - DASH_SUFFIX.len];
            // Collect Base64 body lines until matching `-----END <lbl>-----`.
            var b64: u8[>..] = [];
            var cur = next_i;
            var found_end = false;
            while cur < src.len {
                let ls = cur;
                var le = cur;
                while le < src.len && src[le] != '\n' { le += 1; }
                var te = le;
                if te > ls && src[te - 1] == '\r' { te -= 1; }
                cur = if le < src.len { le + 1 } else { le };

                let bline = src[ls..te];
                if bline.len == END_PREFIX.len + lbl.len + DASH_SUFFIX.len &&
                   starts_with_at(bline, 0, END_PREFIX) &&
                   bytes_eq(bline[END_PREFIX.len..END_PREFIX.len + lbl.len], lbl) &&
                   starts_with_at(bline, bline.len - DASH_SUFFIX.len, DASH_SUFFIX) {
                    found_end = true;
                    break;
                }
                for k in bline.len {
                    let ch = bline[k];
                    if ch != ' ' && ch != '\t' { b64.push(ch); }
                }
            }
            if !found_end { return false; }
            let der_start = der_out.len;
            if !base64::decode(der_out, b64[..]) {
                der_out.resize(der_start);
                return false;
            }
            label_out.clear();
            label_out.append(lbl);
            pos = cur;
            return true;
        }
        i = next_i;
    }
    return false;
}

// Convenience helper to decode the first PEM block in `src`.
fn decode(src: const u8[:], label_out: u8[>..]&, der_out: u8[>..]&) -> bool {
    var pos: i64 = 0;
    return decode_next(src, pos, label_out, der_out);
}
