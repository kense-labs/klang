// v0.8.1 M2 regression & adversarial test: regex, os, tensor, json, crypto/tls.
import std;
import regex;
import os;
import tensor;
import json;
import crypto;
import tls;
import net;
import time;

fn test_regex_hardening() {
    // 1. Massive non-parenthesized pattern exceeds MAX_NODES cleanly (no stack overflow).
    var huge: u8[>..] = [];
    var i:    i64     = 0;
    while i < 20000 {
        huge.push('a');
        huge.push('{');
        huge.push('0');
        huge.push('}');
        i += 1;
    }
    var err: u8[>..] = [];
    let _ = regex::compile(huge[..], err);
    assert(err.len > 0);

    // 2. Stacked quantifiers exceed MAX_DEPTH cleanly.
    var stacked: u8[>..] = "a";
    i = 0;
    while i < 200 {
        stacked.push('*');
        i += 1;
    }
    err.clear();
    let _ = regex::compile(stacked[..], err);
    assert(err.len > 0);

    // 3. Long concatenation (3000 chars) builds balanced O(log N) AST and matches.
    var long_pat: u8[>..] = [];
    i = 0;
    while i < 3000 {
        long_pat.push('a');
        i += 1;
    }
    err.clear();
    let r_long = regex::compile(long_pat[..], err);
    assert(err.len == 0);
    assert(regex::matches(r_long, long_pat[..]));
    long_pat[2999] = 'b';
    assert(!regex::matches(r_long, long_pat[..]));

    // 4. PikeVM left-most priority match preserves first alternative over lower-priority Match.
    err.clear();
    var r_prio = regex::compile("(a|ab)d|(ab)d", err);
    assert(err.len == 0);
    var slots: i64[>..] = [];
    slots.resize(2 * r_prio.groups, -1);
    regex::pike_captures(r_prio, "abd", 0, 3, slots[..]);
    assert(slots[0] == 0 && slots[1] == 3);
    assert(slots[2] == 0 && slots[3] == 2); // first alternative's group 1 ("ab"), not group 2
    assert(slots[4] == -1 && slots[5] == -1);
}

fn test_os_temp_dir_validation() {
    var out: u8[>..] = [];
    assert(!os::create_temp_dir("../escape-", out));
    assert(!os::create_temp_dir("sub/dir-", out));
    assert(!os::create_temp_dir("sub\\dir-", out));
    assert(!os::create_temp_dir("drive:dir-", out));
    assert(os::create_temp_dir("k_m2_ok_", out));
    assert(stat_kind(out[..], false) == 2);
    assert(os::remove_dir_all(out[..]));
}

fn test_tensor_overflow_and_fastpath() {
    // 1. Checked reshape rejects 64-bit product overflow.
    var s: i64[2] = [4, 4];
    let mt0 = tensor::alloc_cpu(tensor::dtype_f32(), s[..]);
    defer tensor::release(mt0);
    let v = tensor::view(mt0);
    var bad_shape: i64[2] = [0x4000000000000001, 4];
    let _, ok_rs = tensor::reshape(v, bad_shape[..]);
    assert(!ok_rs);

    // 2. offset_bytes handles INT64_MIN stride without signed negation UB.
    var neg_v = v;
    neg_v.strides[0] = -9223372036854775807 - 1;
    var idx: i64[2] = [1, 0];
    let _, ok_off = tensor::offset_bytes(neg_v, idx[..]);
    assert(!ok_off);

    // 3. slice_axis with huge step does not overflow when count <= 1, and fails closed when count > 1 overflows stride.
    let sv, ok_sl = tensor::slice_axis(v, 0, 0, 4, 9223372036854775807);
    assert(ok_sl && sv.shape[0] == 1);
    var big_st = v;
    big_st.strides[0] = 0x4000000000000000;
    let _, ok_sl_ov = tensor::slice_axis(big_st, 0, 0, 4, 2);
    assert(!ok_sl_ov);

    // 4. Contiguous bulk fast path vs strided path in copy_to_f32 + FLAG_READ_ONLY preservation.
    var shp: i64[2]   = [64, 128];
    var src: f32[>..] = [];
    var k:   i64      = 0;
    while k < 8192 {
        src.push(k * 0.25);
        k += 1;
    }
    let mt = tensor::from_f32(shp[..], src[..]);
    defer tensor::release(mt);
    var dst: f32[>..] = [];
    assert(tensor::copy_to_f32(mt, tensor::view(mt), dst));
    assert(dst.len == 8192);
    assert(dst[0] == 0.0 && dst[1234] == 1234.0 * 0.25 && dst[8191] == 8191.0 * 0.25);

    // Strided copy parity (step=2 on axis 1).
    let strided_v, ok_sv = tensor::slice_axis(tensor::view(mt), 1, 0, 128, 2);
    assert(ok_sv && !tensor::is_contiguous(strided_v));
    var dst2: f32[>..] = [];
    assert(tensor::copy_to_f32(mt, strided_v, dst2));
    assert(dst2.len == 4096 && dst2[0] == 0.0 && dst2[1] == 0.5);

    var tv = tensor::view(mt);
    tv.flags = tensor::FLAG_READ_ONLY;
    let ro_mt = tensor::alloc_cpu(tensor::dtype_f32(), shp[..]);
    let cap = tensor::into_dlpack_v1(ro_mt, tv);
    assert(cap != 0);
    let adopted = tensor::from_dlpack_v1(cap);
    defer tensor::release(adopted);
    assert(tensor::is_valid(adopted));
    assert(tensor::is_read_only(tensor::view(adopted)));
}

fn test_json_hardening() {
    // Reject leading zero in numbers.
    var r1 = json::Reader { text: "01" };
    json::skip_value(r1);
    assert(r1.error.len > 0);

    var r2 = json::Reader { text: "-01" };
    json::skip_value(r2);
    assert(r2.error.len > 0);

    var r3 = json::Reader { text: "0.5" };
    json::skip_value(r3);
    assert(r3.error.len == 0);

    // Reject pathological nesting (>65536).
    var deep: u8[>..] = [];
    var i:    i64     = 0;
    while i < 65600 {
        deep.push('[');
        i += 1;
    }
    i = 0;
    while i < 65600 {
        deep.push(']');
        i += 1;
    }
    var r4 = json::Reader { text: deep[..] };
    json::skip_value(r4);
    assert(r4.error.len > 0);
}

async fn tls_stream_srv(lfd: i64, srv_der: const u8[:], srv_key: const u8[:], payload_len: i64) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    if !(await tls::server_handshake_async(cfd, srv_der, srv_key, "", ch, cn, org, 5000)) {
        return false;
    }
    var got:   i64     = 0;
    var chunk: u8[>..] = [];
    while got < payload_len {
        chunk.clear();
        if !(await tls::receive_async(cfd, ch, chunk, 5000)) { return false; }
        var j: i64 = 0;
        while j < chunk.len {
            if chunk[j] != (((got + j) & 255) as u8) { return false; }
            j += 1;
        }
        got += chunk.len;
    }
    if !(await tls::send_async(cfd, ch, "STREAM_OK", 5000)) { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return true;
}

async fn tls_stream_cli(port: i32, ca_der: const u8[:], payload_len: i64) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, "localhost", ca_der, ch, "", "", 0, 5000)) {
        return false;
    }
    var big: u8[>..] = [];
    var i:   i64     = 0;
    while i < payload_len {
        big.push((i & 255) as u8);
        i += 1;
    }
    if !(await tls::send_async(cfd, ch, big[..], 5000)) { return false; }
    var resp: u8[>..] = [];
    if !(await tls::receive_async(cfd, ch, resp, 5000)) { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return resp[..] == "STREAM_OK";
}

fn test_tls_streaming_and_cached_rk() {
    let now = time::now_unix();
    let nb = now - 3600;
    let na = now + 86400 * 30;
    var ca_key:  u8[121] = [0; 121];
    var srv_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(srv_key[..]));
    var ca_der:  u8[>..] = [];
    var srv_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("TestCA", "TestOrg", "TestCA", "TestOrg",
                                      ca_key[56..121], ca_key[..], true, nb, na, ca_der));
    assert(tls::x509_create_cert_p256("localhost", "TestOrg", "TestCA", "TestOrg",
                                      srv_key[56..121], ca_key[..], false, nb, na, srv_der));

    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd >= 0);
    defer net::close(lfd);
    var host: u8[>..] = [];
    var port: i32     = 0;
    assert(net::local_addr(lfd, host, port) && port > 0);

    // 40 KiB forces 3 TLS records (16384 + 16384 + 8192) through streaming send_async + cached rk.
    let payload_len: i64 = 40960;
    var ok_srv = false;
    var ok_cli = false;
    task_scope(
        tls_stream_srv(lfd, srv_der[..], srv_key[..], payload_len),
        tls_stream_cli(port, ca_der[..], payload_len),
    ) { scope =>
        ok_srv = scope.join(0);
        ok_cli = scope.join(1);
    }
    assert(ok_srv && ok_cli);
}

fn main() {
    test_regex_hardening();
    test_os_temp_dir_validation();
    test_tensor_overflow_and_fastpath();
    test_json_hardening();
    test_tls_streaming_and_cached_rk();
    print("M2_V081_OK");
}
