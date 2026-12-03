// Self-hosted DAP helpers (Base64 decoder, hex address parser/formatter),
// migrated from src/dap.h.

fn sh_b64_digit(c: u8) -> i64 {
    if c >= 'A' && c <= 'Z' { return c - 'A'; }
    if c >= 'a' && c <= 'z' { return (c - 'a') + 26; }
    if c >= '0' && c <= '9' { return (c - '0') + 52; }
    if c == '+' { return 62; }
    if c == '/' { return 63; }
    if c == '=' { return -2; }
    -1
}

// Decodes standard Base64 (ignoring ASCII whitespace, stopping at `=`).
fn sh_dap_decode_base64(input: const u8[:], out: u8[>..]&) -> bool {
    var val:  u32 = 0;
    var bits: i64 = -8;
    for i in 0..input.len {
        let c = input[i];
        if c == ' ' || c == '\t' || c == '\r' || c == '\n' { continue; }
        let d = sh_b64_digit(c);
        if d == -2 { break; }
        if d < 0 { return false; }
        val = (val << 6) | (d as u32);
        bits += 6;
        if bits >= 0 {
            out.push(((val >> (bits as u32)) & 0xFF) as u8);
            bits -= 8;
        }
    }
    true
}

// Parses an optional `0x`-prefixed hex address, stopping at the first non-hex byte.
fn sh_dap_parse_hex_addr(raw: const u8[:]) -> bool, u64 {
    var i: i64 = 0;
    while i < raw.len && sh_is_space(raw[i]) { i += 1; }
    if i + 2 <= raw.len && raw[i] == '0' && (raw[i + 1] == 'x' || raw[i + 1] == 'X') {
        i += 2;
    }
    if i >= raw.len { return false, 0; }
    var v:      u64 = 0;
    var digits: i64 = 0;
    while i < raw.len {
        let d = sh_hex_val(raw[i]);
        if d < 0 { break; }
        v = (v << 4) | (d as u64);
        digits += 1;
        i += 1;
    }
    if digits == 0 { return false, 0; }
    return true, v;
}

// Formats a 64-bit address as lowercase `0x...`.
fn sh_dap_hex_addr(addr: u64, out: u8[>..]&) {
    out.append("0x");
    if addr == 0 {
        out.push('0');
        return;
    }
    var buf: u8[16] = [0; 16];
    var n:   i64    = 0;
    var v = addr;
    let hex = "0123456789abcdef";
    while v > 0 {
        buf[n] = hex[(v & 15) as i64];
        v >>= 4;
        n += 1;
    }
    while n > 0 {
        n -= 1;
        out.push(buf[n]);
    }
}
