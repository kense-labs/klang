import std;
import os;
import time;
import sync;
import sys;
import crypto;
import crypto.sha256;
import compress.gzip;
import hash;
import hex;
import net;
import tls;

fn test_sha256() {
    // FIPS 180-4 vectors via both crypto:: and sha256:: namespaces
    var h0: u8[>..] = [];
    sha256::hex_digest("", h0);
    assert(h0[..] == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");

    var h1: u8[>..] = [];
    sha256::hex_digest("abc", h1);
    assert(h1[..] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");

    // Multi-block streaming update across unaligned chunk boundaries
    var st = sha256::init();
    var chunk: u8[>..] = [];
    for i in 1000 { chunk.push('a'); }
    for r in 1000 { sha256::update(st, chunk[..]); }
    let d = sha256::final(st);
    var h2: u8[>..] = [];
    hex::encode(h2, d[..]);
    assert(h2[..] == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0");
    print("sha256: ok");
}

fn test_gzip() {
    // Empty input roundtrip
    var gz0: u8[>..] = [];
    assert(gzip::compress("", 6, gz0));
    var out0: u8[>..] = [];
    assert(gzip::decompress(gz0[..], 1024, out0) == 0);
    assert(out0.len == 0);

    // Repetitive text across levels 0, 1, 6, 9
    var src: u8[>..] = [];
    for i in 500 {
        src.append("The quick brown fox jumps over the lazy dog 0123456789! ");
    }
    var levels: i32[4] = [0, 1, 6, 9];
    for li in 4 {
        var gz: u8[>..] = [];
        assert(gzip::compress(src[..], levels[li], gz));
        if levels[li] > 0 { assert(gz.len < src.len / 10); }
        var dec: u8[>..] = [];
        let n = gzip::decompress(gz[..], src.len + 16, dec);
        assert(n == src.len);
        assert(dec[..] == src[..]);
    }

    // Zip-bomb cap enforcement: max_output smaller than uncompressed size must fail
    var gz_big: u8[>..] = [];
    assert(gzip::compress(src[..], 6, gz_big));
    var capped: u8[>..] = [];
    assert(gzip::decompress(gz_big[..], 100, capped) == -1);
    assert(capped.len == 0);

    // Trailing unconsumed garbage rejection
    var gz_bad: u8[>..] = [];
    gz_bad.append(gz_big[..]);
    gz_bad.push(0x42);
    var dec_bad: u8[>..] = [];
    assert(gzip::decompress(gz_bad[..], src.len + 64, dec_bad) == -1);

    // Corrupted CRC rejection
    var gz_crc: u8[>..] = [];
    gz_crc.append(gz_big[..]);
    gz_crc[gz_crc.len - 6] ^= 0xff;
    var dec_crc: u8[>..] = [];
    assert(gzip::decompress(gz_crc[..], src.len + 64, dec_crc) == -1);

    // Exercise stored-block decompression, invalid magic, truncated header, and FEXTRA/FNAME/FCOMMENT/FHCRC flags
    var gz_small: u8[>..] = [];
    assert(gzip::compress("hello", 0, gz_small));
    var dec_small: u8[>..] = [];
    assert(gzip::decompress(gz_small[..], 64, dec_small) == 5 && dec_small[..] == "hello");
    var gz_flags: u8[>..] = [];
    gz_flags.append([0x1f, 0x8b, 8, 0x1e, 0, 0, 0, 0, 0, 255]); // FHCRC|FEXTRA|FNAME|FCOMMENT
    gz_flags.append([2, 0, 0xaa, 0xbb]); // FEXTRA len=2
    gz_flags.append("a.txt"); gz_flags.push(0); // FNAME
    gz_flags.append("cmt"); gz_flags.push(0); // FCOMMENT
    let hcrc = hash::crc32(gz_flags[..]) & 0xffff;
    gz_flags.push((hcrc & 0xff) as! u8);
    gz_flags.push(((hcrc >> 8) & 0xff) as! u8);
    gz_flags.append(gz_small[10..]);
    var dec_fl: u8[>..] = [];
    assert(gzip::decompress(gz_flags[..], 64, dec_fl) == 5 && dec_fl[..] == "hello");
    // Corrupt FHCRC must be rejected
    gz_flags[gz_flags.len - (gz_small.len - 10) - 1] ^= 0xff;
    var dec_bad_hcrc: u8[>..] = [];
    assert(gzip::decompress(gz_flags[..], 64, dec_bad_hcrc) == -1);
    var dec_err: u8[>..] = [];
    assert(gzip::decompress("bad", 64, dec_err) == -1);
    assert(gzip::decompress("", 64, dec_err) == -1);
    // Pseudo-random incompressible bytes (exercises literal/dynamic & stored fallback)
    var rnd: u8[>..] = [];
    var x:   u32     = 0x12345678;
    for i in 4096 {
        x ^= x << 13; x ^= x >> 17; x ^= x << 5;
        rnd.push((x & 0xff) as! u8);
    }
    var gz_rnd: u8[>..] = [];
    assert(gzip::compress(rnd[..], 6, gz_rnd));
    var dec_rnd: u8[>..] = [];
    assert(gzip::decompress(gz_rnd[..], 8192, dec_rnd) == 4096 && dec_rnd[..] == rnd[..]);

    // Fixed-Huffman (BTYPE=1) gzip payload decode
    var gz_fix: u8[40] = [
        31, 139, 8, 0, 0, 0, 0, 0, 4, 19, 203, 72, 205, 201, 201, 87, 72, 203, 172, 72,
        77, 81, 200, 40, 77, 75, 203, 77, 204, 83, 4, 0, 228, 253, 35, 44, 20, 0, 0, 0,
    ];
    var dec_fix: u8[>..] = [];
    assert(gzip::decompress(gz_fix[..], 64, dec_fix) == 20 && dec_fix[..] == "hello fixed huffman!");

    // Skewed frequency stream with interleaved markers to exercise >9-bit Huffman decode & >15-bit Kraft limiting
    var skew: u8[>..] = [];
    var f0:   i64     = 1;
    var f1:   i64     = 1;
    var prng: u32     = 0x9e3779b9;
    for sym in 20 {
        for k in f0 {
            skew.push((33 + sym) as! u8);
            prng ^= prng << 13; prng ^= prng >> 17; prng ^= prng << 5;
            skew.push((128 + ((prng & 15) as i64)) as! u8);
        }
        let fn_next = f0 + f1;
        f0 = f1;
        f1 = fn_next;
    }
    var gz_skew: u8[>..] = [];
    assert(gzip::compress(skew[..], 6, gz_skew));
    var dec_skew: u8[>..] = [];
    assert(gzip::decompress(gz_skew[..], skew.len + 64, dec_skew) == skew.len && dec_skew[..] == skew[..]);

    // >65535-byte level-0 stored multi-block roundtrip
    var big_stored: u8[>..] = [];
    big_stored.resize(70000, 'Z');
    var gz_st: u8[>..] = [];
    assert(gzip::compress(big_stored[..], 0, gz_st));
    var dec_st: u8[>..] = [];
    assert(gzip::decompress(gz_st[..], 80000, dec_st) == 70000 && dec_st[..] == big_stored[..]);

    print("gzip: ok");
}

fn test_time_and_sync() {
    let t0 = time::monotonic_ns();
    sleep_ms(5);
    let t1 = time::monotonic_ns();
    assert(t1 > t0);
    assert(t1 - t0 >= 1000000);

    var ai = sync::atomic_i64_new(10);
    assert(sync::atomic_i64_load(ai) == 10);
    assert(sync::atomic_i64_fetch_add(ai, 5) == 10);
    assert(sync::atomic_i64_load(ai) == 15);
    assert(!sync::atomic_i64_cas(ai, 14, 20));
    assert(sync::atomic_i64_cas(ai, 15, 42));
    assert(sync::atomic_i64_load(ai) == 42);
    sync::atomic_i64_store(ai, 99);
    assert(sync::atomic_i64_load(ai) == 99);
    sync::atomic_i64_free(ai);

    var ab = sync::atomic_bool_new(false);
    assert(!sync::atomic_bool_load(ab));
    assert(sync::atomic_bool_cas(ab, false, true));
    assert(sync::atomic_bool_load(ab));
    sync::atomic_bool_free(ab);

    var hos: u8[>..] = [];
    let is_win = host_os(hos) && hos[..] == "windows";

    assert(!sync::cancel_token_valid(sync::cancel_token_none()));
    var tok = sync::cancel_token_new();
    assert(sync::cancel_token_valid(tok));
    assert(!sync::cancel_token_is_canceled(tok));
    if !is_win { assert(sync::cancel_token_poll_fd(tok) > 0); }
    var tok2 = sync::cancel_token_clone(tok);
    assert(!sync::cancel_token_wait_done(tok, 5));
    sync::cancel_token_cancel(tok);
    assert(sync::cancel_token_is_canceled(tok2));
    sync::cancel_token_mark_done(tok2);
    assert(sync::cancel_token_wait_done(tok, 1000));
    sync::cancel_token_release(tok2);
    sync::cancel_token_release(tok);

    print("time_sync: ok");
}

fn dir_bytes_safe(root: const u8[:], max_depth: i32) -> i64 {
    let rst, rok = os::lstat(root);
    if !rok || rst.kind == 3 { return 0; }
    if rst.kind == 1 { return rst.size; }
    if rst.kind != 2 { return 0; }
    var buf:    u8[>..]  = [];
    var starts: i64[>..] = [];
    var lens:   i64[>..] = [];
    var depths: i32[>..] = [];
    starts.push(0);
    lens.push(root.len);
    depths.push(0);
    buf.append(root);
    var total:   i64               = 0;
    var cur:     u8[>..]           = [];
    var entries: os::DirEntry[>..] = [];
    while starts.len > 0 {
        let top = starts.len - 1;
        let s = starts[top];
        let n = lens[top];
        let d = depths[top];
        starts.pop();
        lens.pop();
        depths.pop();
        cur.clear();
        cur.append(buf[s..s + n]);
        buf.resize(s);
        if d > max_depth { continue; }
        entries.clear();
        if !os::read_dir(cur[..], entries) { continue; }
        for i in entries.len {
            let child = str(cur[..], "/", entries[i].name[..]);
            let cst, cok = os::lstat(child[..]);
            if !cok || cst.kind == 3 { continue; } // never follow symlinks
            if cst.kind == 1 {
                total += cst.size;
            } else if cst.kind == 2 && d < max_depth {
                starts.push(buf.len);
                lens.push(child.len);
                depths.push(d + 1);
                buf.append(child[..]);
            }
        }
    }
    return total;
}

fn test_sys_and_symlink_safety() {
    var rel: u8[>..] = [];
    assert(os::uname_release(rel) && rel.len > 0);
    assert(os::cpu_count() >= 1);
    assert(os::mem_total_bytes() > 0);
    assert(os::mem_available_bytes() >= 0);
    let ds, ok_ds = os::disk_stats(".");
    assert(ok_ds && ds.total_bytes > 0);
    let _, bad_ds = os::disk_stats("/nonexistent_k_cov_disk_stats_99999");
    assert(!bad_ds);
    let _, bad_ls = os::lstat("/nonexistent_k_cov_lstat_99999");
    assert(!bad_ls);
    var uid: u8[>..] = [];
    let _ = os::host_uuid(uid);
    var brand: u8[>..] = [];
    let _ = os::cpu_brand(brand);
    let _, _ = os::sysctl_u64("hw.memsize");
    let _, _ = os::sysctl_u64("hw.ncpu");
    var sc_str: u8[>..] = [];
    let _ = os::sysctl_str("kern.ostype", sc_str);
    let _ = sys::apple_gpu_wired_limit_mb();

    // Exercise net_resolve / connect_ip / poll_multi / close_abort on all native OSes (incl. Windows)
    var ips: u8[>..] = [];
    assert(net::resolve("127.0.0.1", ips) && ips.len > 0);
    let _ = net::resolve("localhost", ips);
    assert(net::connect_ip("not-an-ip", 80, 10, 0) < 0);
    let _ = net::connect_ip("::1", 1, 20, 0);
    var ctok = sync::cancel_token_new();
    let cfd = sync::cancel_token_poll_fd(ctok);
    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    let lp = net::local_port(lst);
    let c0 = net::connect_ip("127.0.0.1", lp, 2000, cfd);
    let s0 = net::accept(lst, 2000);
    assert(c0 > 0 && s0 > 0);
    assert(net::poll_multi(c0, 2, cfd, s0, 100) > 0);
    sync::cancel_token_cancel(ctok);
    assert((net::poll_multi(s0, 1, cfd, 0, 100) & 2) != 0);
    net::close_abort(c0);
    net::close(s0);
    sync::cancel_token_release(ctok);

    // Native TLS loopback server+client test (POSIX OpenSSL server_open)
    var hos_net: u8[>..] = [];
    let is_win_net = host_os(hos_net) && hos_net[..] == "windows";
    if !is_win_net {

        // Self-contained single-thread non-blocking loopback TLS 1.2/1.3 + mTLS test
        var tls_tmp: u8[>..] = [];
        assert(os::create_temp_dir("k_tls_cap_", tls_tmp));
        let cert_pem = "-----BEGIN CERTIFICATE-----\nMIICRDCCAeqgAwIBAgIJAMer+Bx+/tmuMAoGCCqGSM49BAMCMBQxEjAQBgNVBAMM\nCWxvY2FsaG9zdDAgFw0yNjEyMTUwODM3NTNaGA8yMTA5MDIwMzA4Mzc1M1owFDES\nMBAGA1UEAwwJbG9jYWxob3N0MIIBSzCCAQMGByqGSM49AgEwgfcCAQEwLAYHKoZI\nzj0BAQIhAP////8AAAABAAAAAAAAAAAAAAAA////////////////MFsEIP////8A\nAAABAAAAAAAAAAAAAAAA///////////////8BCBaxjXYqjqT57PrvVV2mIa8ZR0G\nsMxTsPY7zjw+J9JgSwMVAMSdNgiG5wSTamZ44ROdJreBn36QBEEEaxfR8uEsQkf4\nvOblY6RA8ncDfYEt6zOg9KE5RdiYwpZP40Li/hp/m47n60p8D54WK84zV2sxXs7L\ntkBoN79R9QIhAP////8AAAAA//////////+85vqtpxeehPO5ysL8YyVRAgEBA0IA\nBIEUGDBtoDSnKcmPohFEaSbWpYW5HCUsoIdRiOfFfeNKIgrKF9etwz3Y5f1UDEsb\nrD3HZWblWN4UpdlL8Qe01YOjLzAtMBoGA1UdEQQTMBGHBH8AAAGCCWxvY2FsaG9z\ndDAPBgNVHRMBAf8EBTADAQH/MAoGCCqGSM49BAMCA0gAMEUCIQCIazYyU2DQ/pMf\nGeelNvBp42sm6TCGLie3wMHBJFa9jgIgNrSEgzH9R4AK9qieXro+U8Iz77yKfUBP\nB1kDXzfDoq0=\n-----END CERTIFICATE-----\n";
        let key_pem = "-----BEGIN PRIVATE KEY-----\nMIIBeQIBADCCAQMGByqGSM49AgEwgfcCAQEwLAYHKoZIzj0BAQIhAP////8AAAAB\nAAAAAAAAAAAAAAAA////////////////MFsEIP////8AAAABAAAAAAAAAAAAAAAA\n///////////////8BCBaxjXYqjqT57PrvVV2mIa8ZR0GsMxTsPY7zjw+J9JgSwMV\nAMSdNgiG5wSTamZ44ROdJreBn36QBEEEaxfR8uEsQkf4vOblY6RA8ncDfYEt6zOg\n9KE5RdiYwpZP40Li/hp/m47n60p8D54WK84zV2sxXs7LtkBoN79R9QIhAP////8A\nAAAA//////////+85vqtpxeehPO5ysL8YyVRAgEBBG0wawIBAQQgvYE+j5RhIGTn\nrhq9Udz2an/Cgud+qi+x4bakrwuK1eGhRANCAASBFBgwbaA0pynJj6IRRGkm1qWF\nuRwlLKCHUYjnxX3jSiIKyhfXrcM92OX9VAxLG6w9x2Vm5VjeFKXZS/EHtNWD\n-----END PRIVATE KEY-----\n";
        let cp = str(tls_tmp[..], "/cert.pem");
        let kp = str(tls_tmp[..], "/key.pem");
        assert(os::write_file(cp[..], cert_pem));
        assert(os::write_file(kp[..], key_pem));

        let c1 = net::connect_ip("127.0.0.1", lp, 2000, 0);
        let s1 = net::accept(lst, 2000);
        assert(c1 > 0 && s1 > 0);
        var srv_t = tls::server_open(s1, cp[..], kp[..], cp[..], true);
        var cli_t = tls::client_open(c1, "localhost", cp[..], cp[..], kp[..], true);
        if tls::conn_valid(srv_t) && tls::conn_valid(cli_t) {
            var c_ok = false;
            var s_ok = false;
            for step in 200 {
                if !c_ok {
                    let r = tls::raw_handshake_step(cli_t.h);
                    if r == 1 { c_ok = true; } else { assert(r == 2 || r == 3); }
                }
                if !s_ok {
                    let r = tls::raw_handshake_step(srv_t.h);
                    if r == 1 { s_ok = true; } else { assert(r == 2 || r == 3); }
                }
                if c_ok && s_ok { break; }
                let _ = net::poll_multi(c1, 1, 0, s1, 5);
            }
            assert(c_ok && s_ok);
            assert(tls::write_some(cli_t, "hello-tls") == 9);
            var rx: u8[>..] = [];
            for step in 50 {
                let n = tls::read_some(srv_t, rx, 64);
                if n > 0 { break; }
                let _ = net::poll_multi(s1, 1, 0, 0, 5);
            }
            assert(rx[..] == "hello-tls");
            let _ = tls::pending(srv_t);
            assert(tls::write_some(srv_t, "ack-tls") == 7);
            var rx2: u8[>..] = [];
            for step in 50 {
                let n = tls::read_some(cli_t, rx2, 64);
                if n > 0 { break; }
                let _ = net::poll_multi(c1, 1, 0, 0, 5);
            }
            assert(rx2[..] == "ack-tls");
            tls::conn_close(cli_t, false);
            tls::conn_close(srv_t, true);
        }
        net::close(c1);
        net::close(s1);

        // Hostname mismatch -> exercises TLS verify failure + k_tls_capture_err + last_error
        let c2 = net::connect_ip("127.0.0.1", lp, 2000, 0);
        let s2 = net::accept(lst, 2000);
        var srv_t2 = tls::server_open(s2, cp[..], kp[..]);
        var cli_t2 = tls::client_open(c2, "wrong.example.test", cp[..], "", "", true);
        if tls::conn_valid(srv_t2) && tls::conn_valid(cli_t2) {
            var c_failed = false;
            for step in 100 {
                let r1 = tls::raw_handshake_step(cli_t2.h);
                if r1 < 0 { c_failed = true; break; }
                let _ = tls::raw_handshake_step(srv_t2.h);
                let _ = net::poll_multi(c2, 1, 0, s2, 5);
            }
            assert(c_failed);
            var emsg: u8[>..] = [];
            tls::last_error(cli_t2, emsg);
            assert(emsg.len > 0);
            tls::conn_close(cli_t2, true);
            tls::conn_close(srv_t2, true);
        }
        // Exercise system CA store, IP SAN, verify_peer=false, and bad CA/cert error paths
        var t_sys = tls::client_open(c2, "127.0.0.1", "", "", "", true);
        tls::conn_close(t_sys, true);
        var t_nv = tls::client_open(c2, "127.0.0.1", "", "", "", false);
        tls::conn_close(t_nv, true);
        assert(!tls::conn_valid(tls::client_open(c2, "localhost", "/nonexistent_k_ca.pem", "", "", true)));
        assert(!tls::conn_valid(tls::client_open(c2, "localhost", cp[..], "/nonexistent_k_c.pem", kp[..], true)));
        assert(!tls::conn_valid(tls::server_open(s2, "/nonexistent_k_c.pem", kp[..])));
        assert(!tls::conn_valid(tls::server_open(s2, cp[..], kp[..], "/nonexistent_k_ca.pem", true)));
        net::close(c2);
        net::close(s2);

        // Exercise tls::handshake(): success (via worker thread), peer error, cancel, timeout, and deadline expiry
        let c3 = net::connect_ip("127.0.0.1", lp, 2000, 0);
        let s3 = net::accept(lst, 2000);
        assert(c3 > 0 && s3 > 0);
        var srv_t3 = tls::server_open(s3, cp[..], kp[..]);
        var cli_t3 = tls::client_open(c3, "localhost", cp[..], "", "", true);
        if tls::conn_valid(srv_t3) && tls::conn_valid(cli_t3) {
            let tid_hs = thread_spawn(tls_srv_hs_worker, srv_t3.h, srv_t3.sock);
            assert(tls::handshake(cli_t3, 5000) == 1);
            thread_wait(tid_hs);
            tls::conn_close(cli_t3, false);
            tls::conn_close(srv_t3, true);
        }
        net::close(c3);
        net::close(s3);

        // tls::handshake(): peer sends invalid TLS bytes -> st < 0 -> returns 0; cancel -> returns -1; timeout -> 0
        let c4 = net::connect_ip("127.0.0.1", lp, 2000, 0);
        let s4 = net::accept(lst, 2000);
        assert(c4 > 0 && s4 > 0);
        var cli_t4 = tls::client_open(c4, "localhost", cp[..], "", "", false);
        if tls::conn_valid(cli_t4) {
            var htok = sync::cancel_token_new();
            let hcfd = sync::cancel_token_poll_fd(htok);
            // Timeout via poll_multi returning 0
            assert(tls::handshake(cli_t4, 5, 0, 0) == 0);
            // Immediate cancel via pre-cancelled token
            sync::cancel_token_cancel(htok);
            assert(tls::handshake(cli_t4, 5000, hcfd, 0) == -1);
            sync::cancel_token_release(htok);
            // Deadline expiry (rem <= 0) via dripping incomplete TLS record bytes
            let tid_drip = thread_spawn(tls_drip_worker, s4);
            assert(tls::handshake(cli_t4, 15, 0, 0) == 0);
            thread_wait(tid_drip);
            // Protocol error (st < 0) via unexpected peer EOF during handshake
            net::close(s4);
            assert(tls::handshake(cli_t4, 1000, 0, 0) == 0);
            tls::conn_close(cli_t4, true);
        } else {
            net::close(s4);
        }
        net::close(c4);

        let _ = os::remove_dir_all(tls_tmp[..]);
    }
    net::close(lst);
    var bad_tls = tls::client_open(0, "localhost");
    assert(!tls::conn_valid(bad_tls));
    assert(tls::handshake(bad_tls, 10) == 0);
    var terr: u8[>..] = [];
    tls::last_error(bad_tls, terr);
    assert(tls::pending(bad_tls) == 0);
    tls::conn_close(bad_tls, true);

    // Symlink escape guard test: symlink inside dir pointing to a large outside file must NOT be counted
    var tmp: u8[>..] = [];
    assert(os::create_temp_dir("k_caps_", tmp));
    let inner = str(tmp[..], "/inner");
    let outer = str(tmp[..], "/outer.bin");
    assert(os::make_dir(inner[..]));
    var big: u8[>..] = [];
    big.resize(8192, 'X');
    assert(os::write_file(outer[..], big[..]));
    assert(os::write_file(str(inner[..], "/real.txt")[..], "hello12345"));
    var hos: u8[>..] = [];
    let is_win = host_os(hos) && hos[..] == "windows";
    if !is_win {
        assert(symlink(outer[..], str(inner[..], "/escape_link")[..]));
        assert(symlink(tmp[..], str(inner[..], "/loop_link")[..]));

        let lst, lok = os::lstat(str(inner[..], "/escape_link")[..]);
        assert(lok && lst.kind == 3);
    }
    let bytes = dir_bytes_safe(inner[..], 16);
    assert(bytes == 10);
    let _ = os::remove_dir_all(tmp[..]);
    print("sys_fs: ok");
}

thread_fn tls_srv_hs_worker(h: u64, sock: i64) {
    let c = tls::Conn { h: h, sock: sock };
    let _ = tls::handshake(c, 5000);
}

thread_fn tls_drip_worker(sfd: i64) {
    let hdr: u8[5] = [22, 3, 3, 16, 0];
    let _ = net::write_all(sfd, hdr[..]);
    let b: u8[1] = [0];
    for _ in 25 {
        sleep_ms(1);
        if !net::write_all(sfd, b[..]) { break; }
    }
}

fn main() {
    test_sha256();
    test_gzip();
    test_time_and_sync();
    test_sys_and_symlink_safety();
}
