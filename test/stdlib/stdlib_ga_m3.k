import std;
import hex;
import io;
import http.h2;
import errors;

fn test_hpack_huffman() {
    // 1. Official RFC 7541 Appendix C.4 / C.6 Huffman vectors (bit-for-bit)
    var enc: u8[>..] = [];
    var hx:  u8[>..] = [];
    var dec: u8[>..] = [];

    http_h2::hpack_huffman_encode("www.example.com", enc);
    hex::encode(hx, enc[..]);
    assert(hx[..] == "f1e3c2e5f23a6ba0ab90f4ff");
    assert(http_h2::hpack_huffman_decode(enc[..], dec) && dec[..] == "www.example.com");

    enc.clear(); hx.clear(); dec.clear();
    http_h2::hpack_huffman_encode("no-cache", enc);
    hex::encode(hx, enc[..]);
    assert(hx[..] == "a8eb10649cbf");
    assert(http_h2::hpack_huffman_decode(enc[..], dec) && dec[..] == "no-cache");

    enc.clear(); hx.clear(); dec.clear();
    http_h2::hpack_huffman_encode("Mon, 21 Oct 2013 20:13:21 GMT", enc);
    hex::encode(hx, enc[..]);
    assert(hx[..] == "d07abe941054d444a8200595040b8166e082a62d1bff");
    assert(http_h2::hpack_huffman_decode(enc[..], dec) && dec[..] == "Mon, 21 Oct 2013 20:13:21 GMT");

    // Exact byte-aligned output (nbits == 0 at end: "302" -> 5+6+5 = 16 bits = 0x6402)
    enc.clear(); hx.clear(); dec.clear();
    http_h2::hpack_huffman_encode("302", enc);
    hex::encode(hx, enc[..]);
    assert(hx[..] == "6402");
    assert(http_h2::hpack_huffman_decode(enc[..], dec) && dec[..] == "302");

    // 2. Roundtrip ALL 256 byte values 0x00..0xff
    var all256: u8[256] = [0; 256];
    for i in 256 { all256[i] = i as! u8; }
    enc.clear(); dec.clear();
    http_h2::hpack_huffman_encode(all256[..], enc);
    assert(http_h2::hpack_huffman_decode(enc[..], dec) && dec[..] == all256[..]);

    // 3. Full HPACK header block with Huffman-encoded name & value
    var blk: u8[>..] = [];
    blk.push(0x40); // Literal Header Field with Incremental Indexing — New Name
    http_h2::hpack_encode_str_huffman("custom-key", blk);
    http_h2::hpack_encode_str_huffman("custom-value", blk);
    var ht = http_h2::HpackTable { .. };
    var hl = http_h2::HeaderList { .. };
    http_h2::hpack_table_init(ht, 4096);
    assert(http_h2::hpack_decode_block(ht, blk[..], hl));
    assert(hl.entries.len == 1 && http_h2::header_name(hl, 0) == "custom-key" && http_h2::header_val(hl, 0) == "custom-value");

    // 4. Strict RFC 7541 §5.2 rejections: non-EOS 0-padding, >=8-bit padding, explicit EOS (>30 bits)
    let bad_pad_zero: u8[1] = [0x00];
    let bad_pad_long: u8[1] = [0xff];
    let bad_eos_32:   u8[4] = [0xff, 0xff, 0xff, 0xff];
    dec.clear();
    assert(!http_h2::hpack_huffman_decode(bad_pad_zero[..], dec));
    assert(!http_h2::hpack_huffman_decode(bad_pad_long[..], dec));
    assert(!http_h2::hpack_huffman_decode(bad_eos_32[..], dec));
    print("hpack_huffman: ok");
}

fn test_io_combinators() {
    // read_exact & discard
    let data = "abcdefghij";
    var r = io::reader_new(data);
    var out: u8[>..] = [];
    assert(!io::read_exact(r, data, -1, out));
    assert(!io::read_exact(r, data, 99, out) && r.pos == 0);
    assert(io::read_exact(r, data, 4, out) && out[..] == "abcd");
    assert(io::discard(r, -5) == 0);
    assert(io::discard(r, 2) == 2);
    assert(io::discard(r, 50) == 4 && io::reader_eof(r));

    // tee_read
    var rt = io::reader_new(data);
    var dst: u8[>..] = [];
    var tee: u8[>..] = [];
    assert(io::tee_read(rt, data, dst, tee, 5) == 5 && dst[..] == "abcde" && tee[..] == "abcde");
    assert(io::tee_read(rt, data, dst, tee, 0) == 0);

    // chain_read
    let p1 = "hello ";
    let p2 = "world!";
    var r1 = io::reader_new(p1);
    var r2 = io::reader_new(p2);
    var ch: u8[>..] = [];
    assert(io::chain_read(r1, p1, r2, p2, ch, 0) == 0);
    assert(io::chain_read(r1, p1, r2, p2, ch, 3) == 3 && ch[..] == "hel");
    assert(io::chain_read(r1, p1, r2, p2, ch, 20) == 9 && ch[..] == "hello world!");

    // RingPipe wrap-around, backpressure, close-write, and EOF
    var pipe = io::RingPipe { .. };
    io::pipe_init(pipe, 0);
    assert(pipe.cap == 1);
    io::pipe_init(pipe, 5);
    assert(io::pipe_len(pipe) == 0 && io::pipe_avail(pipe) == 5 && !io::pipe_eof(pipe));
    assert(io::pipe_write(pipe, "abcdef") == 5 && io::pipe_avail(pipe) == 0);
    var pr: u8[>..] = [];
    assert(io::pipe_read(pipe, pr, 0) == 0);
    assert(io::pipe_read(pipe, pr, 3) == 3 && pr[..] == "abc");
    // Wrap-around write + read across ring boundary
    assert(io::pipe_write(pipe, "XYZ") == 3 && io::pipe_len(pipe) == 5);
    io::pipe_close_write(pipe);
    assert(io::pipe_write(pipe, "!") == -1 && !io::pipe_eof(pipe));
    pr.clear();
    assert(io::pipe_read(pipe, pr, 10) == 5 && pr[..] == "deXYZ" && io::pipe_eof(pipe));

    // CountingWriter unlimited & quota-limited
    var cw0 = io::counting_writer_new(0);
    var sink: u8[>..] = [];
    assert(io::counting_write(cw0, sink, "unlimited") && cw0.written == 9);
    var cw = io::counting_writer_new(8);
    sink.clear();
    assert(io::counting_write(cw, sink, "12345") && cw.written == 5);
    assert(!io::counting_write(cw, sink, "6789") && cw.written == 5);
    assert(io::counting_write(cw, sink, "678") && cw.written == 8 && sink[..] == "12345678");
    print("io_combinators: ok");
}

fn test_errors() {
    assert(errors::code_name(errors::OK) == "OK");
    assert(errors::code_name(errors::PROTOCOL) == "PROTOCOL");
    assert(errors::code_name(99) == "INTERNAL");
    assert(errors::http_status(errors::NOT_FOUND) == 404 && errors::http_status(99) == 500);
    assert(errors::grpc_status(errors::UNAUTHENTICATED) == 16 && errors::grpc_status(-1) == 13);
    assert(errors::is_retryable(errors::UNAVAILABLE) && errors::is_retryable(errors::DEADLINE));
    assert(!errors::is_retryable(errors::INVALID_ARG));

    var e = errors::Error { .. };
    var msg: u8[>..] = [];
    assert(errors::is_ok(e));
    errors::format_chain(e, msg);
    assert(msg[..] == "OK");

    // Wrapping an OK error promotes to INTERNAL cleanly
    errors::error_wrap(e, "bootstrap", "");
    assert(errors::is_code(e, errors::INTERNAL));
    msg.clear();
    errors::format_chain(e, msg);
    assert(msg[..] == "bootstrap [INTERNAL]");

    // Multi-frame root -> outer error chain
    errors::error_new(e, errors::DEADLINE, "http.dial", "connect timed out");
    errors::error_wrap(e, "rpc.call", "upstream user-svc failed");
    errors::error_wrap(e, "", "request aborted");
    assert(!errors::is_ok(e) && errors::is_code(e, errors::DEADLINE));
    msg.clear();
    errors::format_chain(e, msg);
    assert(msg[..] == "request aborted: rpc.call: upstream user-svc failed: http.dial: connect timed out [DEADLINE]");
    errors::error_clear(e);
    assert(errors::is_ok(e));
    print("errors: ok");
}

fn main() {
    test_hpack_huffman();
    test_io_combinators();
    test_errors();
}
