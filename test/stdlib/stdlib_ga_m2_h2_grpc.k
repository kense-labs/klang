import std;
import http.h2;
import net.grpc;

fn test_h2_framing() {
    assert(http_h2::is_valid_preface("PRI * HTTP/2.0\r\n\r\nSM\r\n\r\nEXTRA"));
    assert(!http_h2::is_valid_preface("GET / HTTP/1.1\r\n\r\n"));

    // Frame encode/decode roundtrip + R-bit masking + bounds rejections
    var wire: u8[>..] = [];
    assert(!http_h2::encode_frame(http_h2::FRAME_DATA, 0, 1, "hi", 1024, wire));
    assert(!http_h2::encode_frame(http_h2::FRAME_DATA, 0, 1, "hi", http_h2::MAX_MAX_FRAME + 1, wire));
    var big: u8[>..] = [];
    for _ in 16385 { big.push('x'); }
    assert(!http_h2::encode_frame(http_h2::FRAME_DATA, 0, 1, big[..], http_h2::MIN_MAX_FRAME, wire));

    assert(http_h2::encode_frame(http_h2::FRAME_DATA, http_h2::FLAG_END_STREAM, 0x80000003, "hello", http_h2::MIN_MAX_FRAME, wire));
    var hdr = http_h2::FrameHeader { .. };
    var poff: i64 = 0;
    var plen: i64 = 0;
    assert(http_h2::decode_frame(wire[..], http_h2::MIN_MAX_FRAME, hdr, poff, plen));
    assert(hdr.frame_type == http_h2::FRAME_DATA && hdr.flags == http_h2::FLAG_END_STREAM && hdr.stream_id == 3);
    assert(wire[poff..poff + plen] == "hello");

    // Truncated header, oversized declared length, and truncated payload rejections
    assert(!http_h2::decode_frame("short", http_h2::MIN_MAX_FRAME, hdr, poff, plen));
    assert(!http_h2::decode_frame(wire[..10], http_h2::MIN_MAX_FRAME, hdr, poff, plen));
    var over: u8[>..] = [];
    http_h2::encode_frame_header(http_h2::FrameHeader { length: 20000, frame_type: 0, flags: 0, stream_id: 1 }, over);
    assert(!http_h2::decode_frame_header(over[..], http_h2::MIN_MAX_FRAME, hdr));

    // SETTINGS encode/decode
    var spay: u8[>..] = [];
    http_h2::encode_settings_param(http_h2::SET_MAX_CONCURRENT_STREAMS, 128, spay);
    http_h2::encode_settings_param(http_h2::SET_INITIAL_WINDOW_SIZE, 65535, spay);
    var sids:  u16[>..] = [];
    var svals: u32[>..] = [];
    assert(http_h2::decode_settings(spay[..], sids, svals));
    assert(sids.len == 2 && sids[0] == http_h2::SET_MAX_CONCURRENT_STREAMS && svals[0] == 128);
    assert(!http_h2::decode_settings("12345", sids, svals));

    // WINDOW_UPDATE, RST_STREAM, GOAWAY, PING
    wire.clear();
    assert(!http_h2::encode_window_update(0, 0, wire));
    assert(http_h2::encode_window_update(1, 32768, wire));
    assert(http_h2::decode_frame(wire[..], http_h2::MIN_MAX_FRAME, hdr, poff, plen));
    let winc, ok_wu = http_h2::decode_window_update(wire[poff..poff + plen]);
    assert(ok_wu && winc == 32768);
    let _, bad_wu1 = http_h2::decode_window_update("123");
    let z4: u8[4] = [0, 0, 0, 0];
    let _, bad_wu2 = http_h2::decode_window_update(z4[..]);
    assert(!bad_wu1 && !bad_wu2);

    wire.clear();
    assert(!http_h2::encode_rst_stream(0, http_h2::ERR_CANCEL, wire));
    assert(http_h2::encode_rst_stream(5, http_h2::ERR_CANCEL, wire));
    assert(http_h2::decode_frame(wire[..], http_h2::MIN_MAX_FRAME, hdr, poff, plen));
    let rerr, ok_rst = http_h2::decode_rst_stream(wire[poff..poff + plen]);
    assert(ok_rst && (rerr as! i32) == http_h2::ERR_CANCEL);
    let _, bad_rst = http_h2::decode_rst_stream("12");
    assert(!bad_rst);

    wire.clear();
    assert(http_h2::encode_goaway(7, http_h2::ERR_ENHANCE_YOUR_CALM, "rapid-reset", wire));
    assert(http_h2::decode_frame(wire[..], http_h2::MIN_MAX_FRAME, hdr, poff, plen));
    var lsid: u32 = 0;
    var gerr: u32 = 0;
    assert(http_h2::decode_goaway(wire[poff..poff + plen], lsid, gerr) && lsid == 7 && (gerr as! i32) == http_h2::ERR_ENHANCE_YOUR_CALM);
    assert(!http_h2::decode_goaway("short", lsid, gerr));

    wire.clear();
    assert(!http_h2::encode_ping(false, "short", wire));
    assert(http_h2::encode_ping(false, "12345678", wire));
    assert(http_h2::encode_ping(true, "12345678", wire));
    print("h2_framing: ok");
}

fn test_h2_hpack() {
    // RFC 7541 Appendix C.1 integer encoding/decoding (C.1.1: 10 w/ 5-bit; C.1.2: 1337 w/ 5-bit; C.1.3: 42 w/ 8-bit)
    var buf: u8[>..] = [];
    assert(!http_h2::hpack_encode_int(0, 0, 1, buf));
    assert(!http_h2::hpack_encode_int(5, 0, -1, buf));
    assert(http_h2::hpack_encode_int(5, 0, 10, buf) && buf.len == 1 && buf[0] == 10);
    buf.clear();
    assert(http_h2::hpack_encode_int(5, 0, 1337, buf) && buf.len == 3 && buf[0] == 31 && buf[1] == 154 && buf[2] == 10);
    var pos: i64 = 0;
    let v1, ok1 = http_h2::hpack_decode_int(buf[..], pos, 5);
    assert(ok1 && v1 == 1337 && pos == 3);

    // Malformed / overflowing varints
    var bad_pos: i64 = 0;
    let _, bad_i0 = http_h2::hpack_decode_int("", bad_pos, 5);
    let trunc_v: u8[2] = [31, 0x80];
    bad_pos = 0;
    let _, bad_i1 = http_h2::hpack_decode_int(trunc_v[..], bad_pos, 5);
    let ov_v: u8[12] = [31, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x01];
    bad_pos = 0;
    let _, bad_i2 = http_h2::hpack_decode_int(ov_v[..], bad_pos, 5);
    assert(!bad_i0 && !bad_i1 && !bad_i2);

    // Static table lookups (first, middle, last, out-of-range)
    var nm: u8[>..] = [];
    var vl: u8[>..] = [];
    assert(http_h2::static_table_get(2, nm, vl) && nm[..] == ":method" && vl[..] == "GET");
    nm.clear(); vl.clear();
    assert(http_h2::static_table_get(61, nm, vl) && nm[..] == "www-authenticate" && vl.len == 0);
    assert(!http_h2::static_table_get(0, nm, vl) && !http_h2::static_table_get(62, nm, vl));

    // Dynamic table + RFC 7541 stateful encoding/decoding roundtrip (indexed, incremental, no-index, never-index, eviction)
    var enc_t = http_h2::HpackTable { .. };
    var dec_t = http_h2::HpackTable { .. };
    http_h2::hpack_table_init(enc_t, -5);
    assert(enc_t.max_size == 0);
    http_h2::hpack_table_init(enc_t, 128);
    http_h2::hpack_table_init(dec_t, 128);

    // Request 1: static exact match, static name match + incremental, custom incremental, never-indexed secret
    var blk: u8[>..] = [];
    http_h2::hpack_encode_header(enc_t, ":method", "GET", http_h2::HPACK_INDEX, blk);
    http_h2::hpack_encode_header(enc_t, ":path", "/v1/items", http_h2::HPACK_INDEX, blk);
    http_h2::hpack_encode_header(enc_t, "x-tenant", "acme", http_h2::HPACK_INDEX, blk);
    http_h2::hpack_encode_header(enc_t, "authorization", "Bearer s3cr3t", http_h2::HPACK_NEVER_IDX, blk);
    http_h2::hpack_encode_header(enc_t, "x-trace", "abc", http_h2::HPACK_NO_INDEX, blk);

    var hl = http_h2::HeaderList { .. };
    assert(http_h2::hpack_decode_block(dec_t, blk[..], hl));
    assert(hl.entries.len == 5);
    assert(http_h2::header_name(hl, 0) == ":method" && http_h2::header_val(hl, 0) == "GET");
    assert(http_h2::header_name(hl, 1) == ":path" && http_h2::header_val(hl, 1) == "/v1/items");
    assert(http_h2::header_name(hl, 2) == "x-tenant" && http_h2::header_val(hl, 2) == "acme");
    assert(http_h2::header_name(hl, 3) == "authorization" && http_h2::header_val(hl, 3) == "Bearer s3cr3t");
    assert(http_h2::header_name(hl, 4) == "x-trace" && http_h2::header_val(hl, 4) == "abc");

    // Request 2: re-encode `x-tenant: acme` -> hits dynamic table exact match (62+) + insert larger header forcing eviction
    blk.clear();
    http_h2::hpack_encode_header(enc_t, "x-tenant", "acme", http_h2::HPACK_INDEX, blk);
    http_h2::hpack_encode_header(enc_t, "x-tenant", "beta", http_h2::HPACK_NO_INDEX, blk);
    http_h2::hpack_encode_header(enc_t, "x-large-hdr-name", "01234567890123456789012345678901234567890123456789", http_h2::HPACK_INDEX, blk);
    assert(enc_t.cur_size <= enc_t.max_size);
    assert(http_h2::hpack_decode_block(dec_t, blk[..], hl));
    assert(hl.entries.len == 3 && http_h2::header_val(hl, 0) == "acme" && http_h2::header_val(hl, 1) == "beta");

    // Oversized single entry (> max_size) clears table cleanly per RFC 7541 §4.4
    http_h2::hpack_table_insert(enc_t, "huge-key", "0123456789012345678901234567890123456789012345678901234567890123456789012345678901234567890123456789");
    assert(enc_t.cur_size == 0 && enc_t.entries.len == 0);
    // Dynamic table size update (§6.3) + shrink to 0
    var szu: u8[>..] = [];
    let _ = http_h2::hpack_encode_int(5, 0x20, 64, szu);
    assert(http_h2::hpack_decode_block(dec_t, szu[..], hl) && dec_t.max_size == 64);
    http_h2::hpack_table_set_max(dec_t, -1);
    assert(dec_t.max_size == 0 && dec_t.entries.len == 0);

    // Rejections: index 0, out-of-range index, Huffman string, bad size update, header count/byte bomb, truncated strings
    let bad_idx0:      u8[1] = [0x80];
    let bad_idx99:     u8[2] = [0xff, 0x40];
    let bad_huff:      u8[4] = [0x00, 0x81, 0x00, 0x00];
    let bad_nidx:      u8[3] = [0x0f, 0x7f, 0x00];
    let bad_trunc_val: u8[3] = [0x00, 0x01, 'a'];
    let bad_szu:       u8[4] = [0x3f, 0xff, 0xff, 0x07];
    let bad_lit_hdr:   u8[2] = [0x7f, 0x80];
    assert(!http_h2::hpack_decode_block(dec_t, bad_idx0[..], hl));
    assert(!http_h2::hpack_decode_block(dec_t, bad_idx99[..], hl));
    assert(!http_h2::hpack_decode_block(dec_t, bad_huff[..], hl));
    assert(!http_h2::hpack_decode_block(dec_t, bad_nidx[..], hl));
    assert(!http_h2::hpack_decode_block(dec_t, bad_trunc_val[..], hl));
    assert(!http_h2::hpack_decode_block(dec_t, bad_szu[..], hl));
    assert(!http_h2::hpack_decode_block(dec_t, bad_lit_hdr[..], hl));
    // Header bomb caps
    let idx_get: u8[2] = [0x82, 0x82];
    assert(!http_h2::hpack_decode_block(dec_t, idx_get[..], hl, 1, 65536));
    let lit_ok: u8[6] = [0x00, 0x01, 'a', 0x02, 'b', 'c'];
    assert(!http_h2::hpack_decode_block(dec_t, lit_ok[..], hl, 10, 2));
    print("h2_hpack: ok");
}

fn test_h2_state_machine() {
    var c = http_h2::H2Conn { .. };
    http_h2::h2_init(c, true, 0, 100, 0);
    assert(c.max_concurrent == 1 && c.max_frame_size == http_h2::MIN_MAX_FRAME && c.rst_budget == 1);
    http_h2::h2_init(c, true, 2, http_h2::MAX_MAX_FRAME + 99, 2);
    assert(c.max_frame_size == http_h2::MAX_MAX_FRAME);

    // Parity, zero, monotonicity, and concurrency enforcement
    assert(http_h2::h2_open_stream(c, 0, true) == http_h2::ERR_PROTOCOL);
    assert(http_h2::h2_open_stream(c, 2, true) == http_h2::ERR_PROTOCOL);
    assert(http_h2::h2_open_stream(c, 1, true) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_open_stream(c, 1, true) == http_h2::ERR_PROTOCOL);
    assert(http_h2::h2_open_stream(c, 2, false) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_open_stream(c, 3, true) == http_h2::ERR_REFUSED_STREAM);

    // Flow control consume & WINDOW_UPDATE overflow guard
    assert(http_h2::h2_consume_send_window(c, 1, 1000));
    assert(!http_h2::h2_consume_send_window(c, 1, -1));
    assert(!http_h2::h2_consume_send_window(c, 99, 10));
    assert(http_h2::h2_apply_window_update(c, 0, 0) == http_h2::ERR_PROTOCOL);
    assert(http_h2::h2_apply_window_update(c, 0, 1000) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_apply_window_update(c, 0, 2147483647) == http_h2::ERR_FLOW_CONTROL);
    assert(http_h2::h2_apply_window_update(c, 1, 1000) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_apply_window_update(c, 1, 2147483647) == http_h2::ERR_FLOW_CONTROL);
    assert(http_h2::h2_apply_window_update(c, 99, 10) == http_h2::ERR_STREAM_CLOSED);

    // END_STREAM lifecycle (OPEN -> HALF_CLOSED_LOCAL -> CLOSED -> closed error)
    assert(http_h2::h2_end_stream(c, 99, true) == http_h2::ERR_STREAM_CLOSED);
    assert(http_h2::h2_end_stream(c, 1, true) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_end_stream(c, 1, true) == http_h2::ERR_STREAM_CLOSED);
    assert(http_h2::h2_end_stream(c, 1, false) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_end_stream(c, 1, false) == http_h2::ERR_STREAM_CLOSED);

    // Remote END_STREAM first then local END_STREAM
    assert(http_h2::h2_end_stream(c, 2, false) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_end_stream(c, 2, true) == http_h2::ERR_NO_ERROR);

    // CVE-2023-44487 Rapid-Reset defense (budget = 2 -> 3rd reset returns ERR_ENHANCE_YOUR_CALM)
    assert(http_h2::h2_reset_stream(c, 99) == http_h2::ERR_PROTOCOL);
    assert(http_h2::h2_open_stream(c, 3, true) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_reset_stream(c, 3) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_open_stream(c, 5, true) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_reset_stream(c, 5) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_open_stream(c, 7, true) == http_h2::ERR_NO_ERROR);
    assert(http_h2::h2_reset_stream(c, 7) == http_h2::ERR_ENHANCE_YOUR_CALM);
    print("h2_state: ok");
}

fn test_grpc() {
    assert(grpc::status_name(grpc::STATUS_OK) == "OK");
    assert(grpc::status_name(grpc::STATUS_UNAUTHENTICATED) == "UNAUTHENTICATED");
    assert(grpc::status_name(99) == "UNKNOWN");

    // Uncompressed + gzip compressed roundtrips
    var f_raw: u8[>..] = [];
    assert(grpc::encode_frame("protobuf-payload-data", false, f_raw));
    var out:  u8[>..] = [];
    var cons: i64     = 0;
    assert(grpc::decode_frame(f_raw[..], 1024, out, cons) == grpc::STATUS_OK);
    assert(out[..] == "protobuf-payload-data" && cons == f_raw.len);

    var f_gz: u8[>..] = [];
    let rep = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    assert(grpc::encode_frame(rep, true, f_gz));
    out.clear();
    assert(grpc::decode_frame(f_gz[..], 1024, out, cons) == grpc::STATUS_OK && out[..] == rep);

    // Rejections: short, bad max, bad comp flag, oversized, truncated, corrupt gzip
    assert(grpc::decode_frame("123", 1024, out, cons) == grpc::STATUS_INTERNAL);
    let bad_flag: u8[5] = [2, 0, 0, 0, 0];
    assert(grpc::decode_frame(bad_flag[..], 1024, out, cons) == grpc::STATUS_INTERNAL);
    assert(grpc::decode_frame(f_raw[..], 4, out, cons) == grpc::STATUS_RESOURCE_EXHAUSTED);
    assert(grpc::decode_frame(f_raw[..7], 1024, out, cons) == grpc::STATUS_INTERNAL);
    let bad_gz: u8[8] = [1, 0, 0, 0, 3, 0xff, 0x00, 0x01];
    assert(grpc::decode_frame(bad_gz[..], 1024, out, cons) == grpc::STATUS_INTERNAL);

    // grpc-timeout parsing (all 6 units) & formatting
    let tn, ok_n = grpc::parse_timeout_ns("42n");
    let tu, ok_u = grpc::parse_timeout_ns("5u");
    let tm, ok_m = grpc::parse_timeout_ns("12m");
    let ts, ok_s = grpc::parse_timeout_ns("3S");
    let tM, ok_M = grpc::parse_timeout_ns("2M");
    let tH, ok_H = grpc::parse_timeout_ns("1H");
    let tHmax, ok_Hm = grpc::parse_timeout_ns("99999999H");
    assert(ok_n && tn == 42 && ok_u && tu == 5000 && ok_m && tm == 12000000);
    assert(ok_s && ts == 3000000000 && ok_M && tM == 120000000000 && ok_H && tH == 3600000000000);
    assert(ok_Hm && tHmax == 9223372036854775807);
    let _, bt1 = grpc::parse_timeout_ns("S");
    let _, bt2 = grpc::parse_timeout_ns("12x");
    let _, bt3 = grpc::parse_timeout_ns("1aS");
    assert(!bt1 && !bt2 && !bt3);

    var tb: u8[>..] = [];
    grpc::format_timeout_ms(5000, tb);
    assert(tb[..] == "5S");
    tb.clear();
    grpc::format_timeout_ms(1500, tb);
    assert(tb[..] == "1500m");
    tb.clear();
    grpc::format_timeout_ms(-10, tb);
    assert(tb[..] == "0m");

    // grpc-message percent-encoding & decoding (incl. lowercase hex & passthrough invalid `%`)
    var enc: u8[>..] = [];
    var dec: u8[>..] = [];
    grpc::encode_message("err 100%\n\x0f", enc);
    assert(enc[..] == "err 100%25%0A%0F");
    grpc::decode_message(enc[..], dec);
    assert(dec[..] == "err 100%\n\x0f");
    dec.clear();
    grpc::decode_message("%6a%ZZ%1", dec);
    assert(dec[..] == "j%ZZ%1");
    print("grpc: ok");
}

fn main() {
    test_h2_framing();
    test_h2_hpack();
    test_h2_state_machine();
    test_grpc();
}
