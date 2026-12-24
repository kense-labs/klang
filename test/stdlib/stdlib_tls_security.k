import std;
import crypto;
import tls;
import net;
import time;

async fn srv_once(lfd: i64, srv_der: const u8[:], srv_key: const u8[:], ca_der: const u8[:]) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    if !(await tls::server_handshake_async(cfd, srv_der, srv_key, ca_der, ch, cn, org, 3000)) {
        return false;
    }
    var req: u8[>..] = [];
    if !(await tls::receive_async(cfd, ch, req, 3000)) { return false; }
    if req[..] != "before-ku" { return false; }
    if !(await tls::send_async(cfd, ch, "ack-1", 3000)) { return false; }
    // Client initiates KeyUpdate(request_peer_update=true) then sends "after-ku".
    req.clear();
    if !(await tls::receive_async(cfd, ch, req, 3000)) { return false; }
    if req[..] != "after-ku" { return false; }
    if !(await tls::send_async(cfd, ch, "ack-2", 3000)) { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return true;
}

async fn cli_ku(port: i32, host: const u8[:], ca_der: const u8[:],
                cli_der: const u8[:], cli_key: const u8[:]) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, host, ca_der, ch, cli_der, cli_key, 0, 3000)) {
        return false;
    }
    if !(await tls::send_async(cfd, ch, "before-ku", 3000)) { return false; }
    var resp: u8[>..] = [];
    if !(await tls::receive_async(cfd, ch, resp, 3000)) || resp[..] != "ack-1" { return false; }
    // Trigger RFC 8446 §4.6.3 bidirectional KeyUpdate!
    if !(await tls::key_update_async(cfd, ch, true, 3000)) { return false; }
    if !(await tls::send_async(cfd, ch, "after-ku", 3000)) { return false; }
    resp.clear();
    if !(await tls::receive_async(cfd, ch, resp, 3000)) || resp[..] != "ack-2" { return false; }
    await tls::shutdown_async(cfd, ch, 2000);
    return true;
}

async fn cli_oversized_hello(port: i32) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    // Forge a TLS Handshake record declaring a 1 MiB ClientHello (DoS attempt).
    let evil: u8[10] = [22, 3, 1, 0, 5, 1, 0x10, 0x00, 0x00, 0];
    let _ = await net::write_all_async(cfd, evil[..], 2000);
    // Server must immediately reject and send a Fatal Alert or close.
    var resp: u8[>..] = [];
    let n = await net::read_async(cfd, resp, 16, 2000);
    return n <= 0 || (n >= 7 && resp[0] == 21 && resp[5] == 2);
}

async fn cli_frag_alpn_hello(port: i32) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var priv: u8[32] = [7; 32];
    var pubk: u8[32] = [0; 32];
    if !crypto::x25519_public(priv[..], pubk[..]) { return false; }
    var body: u8[>..] = [];
    // version 0x0303 + 32B random + 4B session_id + ciphers(0x1303) + comp(0)
    body.push(3); body.push(3);
    for i in 32 { body.push((i + 1) as u8); }
    body.push(4); body.push(1); body.push(2); body.push(3); body.push(4);
    body.push(0); body.push(2); body.push(0x13); body.push(0x03);
    body.push(1); body.push(0);
    // extensions: supported_versions (0x002b), key_share (0x0033), ALPN (0x0010 "http/1.1")
    var exts: u8[>..] = [];
    let sv: u8[7] = [0, 0x2b, 0, 3, 2, 3, 4];
    exts.append(sv[..]);
    let ks_hdr: u8[10] = [0, 0x33, 0, 38, 0, 36, 0, 0x1d, 0, 32];
    exts.append(ks_hdr[..]);
    exts.append(pubk[..]);
    let alpn: u8[15] = [0, 0x10, 0, 11, 0, 9, 8, 'h', 't', 't', 'p', '/', '1', '.', '1'];
    exts.append(alpn[..]);
    body.push(((exts.len >> 8) & 0xff) as! u8);
    body.push((exts.len & 0xff) as! u8);
    body.append(exts[..]);
    var ch: u8[>..] = [];
    ch.push(1);
    ch.push(((body.len >> 16) & 0xff) as! u8);
    ch.push(((body.len >> 8) & 0xff) as! u8);
    ch.push((body.len & 0xff) as! u8);
    ch.append(body[..]);
    // Split ClientHello across 2 TLS records (40 bytes + remainder)
    var r1: u8[>..] = [];
    r1.push(22); r1.push(3); r1.push(1); r1.push(0); r1.push(40);
    r1.append(ch[..40]);
    let rem = ch.len - 40;
    var r2: u8[>..] = [];
    r2.push(22); r2.push(3); r2.push(1);
    r2.push(((rem >> 8) & 0xff) as! u8);
    r2.push((rem & 0xff) as! u8);
    r2.append(ch[40..]);
    if !(await net::write_all_async(cfd, r1[..], 2000)) { return false; }
    if !(await net::write_all_async(cfd, r2[..], 2000)) { return false; }
    // Read ServerHello + CCS + encrypted flight then close
    var resp: u8[>..] = [];
    let n = await net::read_async(cfd, resp, 4096, 3000);
    return n > 5 && resp[0] == 22;
}

async fn cli_corrupt_app_record(port: i32, ca_der: const u8[:], mode: i64) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, "localhost", ca_der, ch, "", "", 0, 3000)) {
        return false;
    }
    if mode == 0 {
        // Plaintext non-application record (type 22) during data phase -> ALERT_UNEXPECTED_MESSAGE
        let bad: u8[7] = [22, 3, 3, 0, 2, 1, 0];
        let _ = await net::write_all_async(cfd, bad[..], 2000);
    } else if mode == 1 {
        // Tampered ciphertext record -> ALERT_BAD_RECORD_MAC
        let bad_mac: u8[26] = [23, 3, 3, 0, 21, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21];
        let _ = await net::write_all_async(cfd, bad_mac[..], 2000);
    } else if mode == 2 {
        // Plaintext alert record (type 21) -> clean shutdown fail
        let al: u8[7] = [21, 3, 3, 0, 2, 2, 0];
        let _ = await net::write_all_async(cfd, al[..], 2000);
    } else if mode == 3 {
        // Encrypted close_notify alert via shutdown_async -> server receive_async sees kind == 21
        await tls::shutdown_async(cfd, ch, 2000);
        return true;
    } else if mode == 4 {
        // Encrypted all-zero inner plaintext (no content-type byte -> n == 0 -> ALERT_UNEXPECTED_MESSAGE)
        var wire: u8[>..] = [];
        let zeros: u8[4] = [0; 4];
        let _ = tls::protect_record(ch.tx, 0, zeros[..], wire);
        let _ = await net::write_all_async(cfd, wire[..], 2000);
    } else if mode == 5 {
        // Flood of 65 ChangeCipherSpec records -> hits 64-record non-data loop limit
        var flood: u8[>..] = [];
        let ccs: u8[6] = [20, 3, 3, 0, 1, 1];
        for _ in 65 { flood.append(ccs[..]); }
        let _ = await net::write_all_async(cfd, flood[..], 2000);
    } else if mode == 6 {
        // Flood of 32 encrypted NewSessionTicket records -> exhausts receive_async's 32-record loop
        var nst:   u8[10]  = [4, 0, 0, 6, 0, 0, 0, 1, 0, 0];
        var flood: u8[>..] = [];
        for _ in 32 {
            let _ = tls::protect_record(ch.tx, 22, nst[..], flood);
        }
        let _ = await net::write_all_async(cfd, flood[..], 2000);
    } else if mode == 7 {
        // Encrypted unknown inner content type (20) -> ALERT_UNEXPECTED_MESSAGE (tls.k L1256)
        var wire: u8[>..] = [];
        let ccs_inner: u8[1] = [1];
        let _ = tls::protect_record(ch.tx, 20, ccs_inner[..], wire);
        let _ = await net::write_all_async(cfd, wire[..], 2000);
    } else {
        // Encrypted non-close_notify fatal alert -> clean reset false (tls.k L1257)
        var wire: u8[>..] = [];
        let fatal_al: u8[2] = [2, 40];
        let _ = tls::protect_record(ch.tx, 21, fatal_al[..], wire);
        let _ = await net::write_all_async(cfd, wire[..], 2000);
    }
    var r: u8[>..] = [];
    let _ = await net::read_async(cfd, r, 64, 1000);
    return true;
}

// Mock TLS 1.3 server exercising client handshake protocol-attack paths:
// mode 0: out-of-order Certificate before EncryptedExtensions (line 1585)
// mode 1: truncated Certificate handshake message (line 1598)
// mode 2: valid EE + Certificate + tampered CertificateVerify signature (line 1628)
// mode 3: valid EE + Certificate + CertificateVerify + tampered Finished MAC (lines 1643-1644)
async fn srv_proto_attack(lfd: i64, srv_der: const u8[:], srv_key: const u8[:], mode: i64) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var rec: u8[>..] = [];
    if !(await tls::receive_record_async(cfd, rec, 3000)) || rec.len < 9 || rec[0] != 22 { return false; }
    let ch_msg = rec[5..];
    var sid:     u8[>..] = [];
    var cli_pub: u8[32]  = [0; 32];
    var cipher:  u16     = 0;
    var want_h1 = false;
    if !tls::parse_client_hello(ch_msg, sid, cli_pub[..], cipher, want_h1) { return false; }
    var priv:   u8[32] = [11; 32];
    var spub:   u8[32] = [0; 32];
    var shared: u8[32] = [0; 32];
    if !crypto::x25519_public(priv[..], spub[..]) { return false; }
    if !crypto::x25519(priv[..], cli_pub[..], shared[..]) { return false; }

    var sh: u8[>..] = [];
    sh.push(2); sh.push(0); sh.push(0); sh.push(0);
    sh.push(3); sh.push(3);
    for i in 32 { sh.push((i + 7) as u8); }
    sh.push(sid.len as! u8);
    sh.append(sid[..]);
    tls::put16(sh, cipher);
    sh.push(0);
    let ext_len_pos = sh.len;
    tls::put16(sh, 0);
    let ext_start = sh.len;
    let sv: u8[6] = [0, 0x2b, 0, 2, 3, 4];
    sh.append(sv[..]);
    let ks: u8[8] = [0, 0x33, 0, 36, 0, 0x1d, 0, 32];
    sh.append(ks[..]);
    sh.append(spub[..]);
    let el = sh.len - ext_start;
    sh[ext_len_pos] = ((el >> 8) & 0xff) as! u8;
    sh[ext_len_pos + 1] = (el & 0xff) as! u8;
    let bl = sh.len - 4;
    sh[1] = ((bl >> 16) & 0xff) as! u8;
    sh[2] = ((bl >> 8) & 0xff) as! u8;
    sh[3] = (bl & 0xff) as! u8;

    var transcript: u8[>..] = [];
    transcript.append(ch_msg);
    transcript.append(sh[..]);
    let zeros: u8[32] = [0; 32];
    let empty_h = crypto::sha256("");
    let early = crypto::hmac_sha256(zeros[..], zeros[..]);
    let salt = crypto::hkdf_expand_label(early[..], "derived", empty_h[..], 32);
    let hand = crypto::hmac_sha256(salt[..], shared[..]);
    let hh = crypto::sha256(transcript[..]);
    let s_hs = crypto::hkdf_expand_label(hand[..], "s hs traffic", hh[..], 32);
    var hs_tx = tls::Session { .. };
    tls::install_session(hs_tx, s_hs[..], cipher);

    var sflight: u8[>..] = [];
    if mode == 0 {
        let bad_cert: u8[8] = [11, 0, 0, 4, 0, 0, 0, 0];
        sflight.append(bad_cert[..]);
    } else {
        let ee: u8[6] = [8, 0, 0, 2, 0, 0];
        sflight.append(ee[..]);
        if mode == 1 {
            // Truncated Certificate message: mlen >= 7, 5 + ctx_l(10) + 3 = 18 > msg.len (11)
            let trunc_cert: u8[11] = [11, 0, 0, 7, 10, 0, 0, 0, 0, 0, 0];
            sflight.append(trunc_cert[..]);
        } else if mode == 4 {
            // Malformed CertificateRequest (msg.len < 7)
            let bad_cr: u8[6] = [13, 0, 0, 2, 0, 0];
            sflight.append(bad_cr[..]);
        } else if mode == 5 {
            // Duplicate CertificateRequest (second rejected as unexpected Certificate)
            let cr1: u8[7] = [13, 0, 0, 3, 0, 0, 0];
            sflight.append(cr1[..]);
            sflight.append(cr1[..]);
        } else {
            if mode == 6 || mode == 7 {
                // CertificateRequest with non-empty 3-byte certificate_request_context [0xaa, 0xbb, 0xcc]
                let cr_ctx: u8[10] = [13, 0, 0, 6, 3, 0xaa, 0xbb, 0xcc, 0, 0];
                sflight.append(cr_ctx[..]);
            }
            let entry_total = 3 + srv_der.len + 2;
            sflight.push(11);
            tls::put24(sflight, 1 + 3 + entry_total);
            sflight.push(0);
            tls::put24(sflight, entry_total);
            tls::put24(sflight, srv_der.len);
            sflight.append(srv_der);
            tls::put16(sflight, 0);

            var tr_cv: u8[>..] = [];
            tr_cv.append(transcript[..]);
            tr_cv.append(sflight[..]);
            let cv_h = crypto::sha256(tr_cv[..]);
            var signed_srv: u8[>..] = [];
            for _ in 64 { signed_srv.push(32); }
            signed_srv.append("TLS 1.3, server CertificateVerify");
            signed_srv.push(0);
            signed_srv.append(cv_h[..]);
            var sig: u8[>..] = [];
            if !crypto::p256_sign_der(srv_key[7..39], srv_key[56..121], signed_srv[..], sig) { return false; }
            if mode == 2 { sig[sig.len - 1] = sig[sig.len - 1] ^ 0xff; }
            sflight.push(15);
            tls::put24(sflight, 4 + sig.len);
            tls::put16(sflight, 0x0403);
            tls::put16(sflight, sig.len);
            sflight.append(sig[..]);

            var tr_fin: u8[>..] = [];
            tr_fin.append(transcript[..]);
            tr_fin.append(sflight[..]);
            let fk = crypto::hkdf_expand_label(s_hs[..], "finished", "", 32);
            let fh = crypto::sha256(tr_fin[..]);
            var vd = crypto::hmac_sha256(fk[..], fh[..]);
            if mode == 3 { vd[0] = vd[0] ^ 0xff; }
            sflight.push(20);
            tls::put24(sflight, 32);
            sflight.append(vd[..]);
        }
    }

    var wire: u8[>..] = [];
    wire.push(22); wire.push(3); wire.push(3);
    tls::put16(wire, sh.len);
    wire.append(sh[..]);
    if !tls::protect_record(hs_tx, 22, sflight[..], wire) { return false; }
    let _ = await net::write_all_async(cfd, wire[..], 2000);
    if mode == 7 {
        // Close immediately without reading so client's large reply_wire write fails!
        return true;
    }
    var al: u8[>..] = [];
    let _ = await net::read_async(cfd, al, 64, 1000);
    return true;
}

// Mock TLS 1.3 client exercising server mTLS handshake protocol-attack paths:
// mode 0: truncated client Certificate (line 1348)
// mode 1: valid client Certificate + tampered CertificateVerify (line 1378)
// mode 2: valid client Certificate + valid CertificateVerify + tampered Finished MAC (lines 1394-1395)
async fn cli_proto_attack(port: i32, cli_der: const u8[:], cli_key: const u8[:], mode: i64) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var priv: u8[32] = [13; 32];
    var cpub: u8[32] = [0; 32];
    if !crypto::x25519_public(priv[..], cpub[..]) { return false; }
    var crand:  u8[32]  = [21; 32];
    var ch_msg: u8[>..] = [];
    if !tls::build_client_hello("localhost", crand[..], cpub[..], 0x1301, ch_msg) { return false; }
    var wire: u8[>..] = [];
    wire.push(22); wire.push(3); wire.push(1);
    tls::put16(wire, ch_msg.len);
    wire.append(ch_msg[..]);
    if !(await net::write_all_async(cfd, wire[..], 2000)) { return false; }

    var sh_pkt: u8[>..] = [];
    if !(await tls::receive_record_async(cfd, sh_pkt, 3000)) || sh_pkt.len < 9 || sh_pkt[0] != 22 { return false; }
    let sh = sh_pkt[5..];
    var spub:   u8[32] = [0; 32];
    var cipher: u16    = 0;
    if !tls::parse_server_hello(sh, spub[..], cipher) { return false; }
    var shared: u8[32] = [0; 32];
    if !crypto::x25519(priv[..], spub[..], shared[..]) { return false; }

    var transcript: u8[>..] = [];
    transcript.append(ch_msg[..]);
    transcript.append(sh);
    let zeros: u8[32] = [0; 32];
    let empty_h = crypto::sha256("");
    let early = crypto::hmac_sha256(zeros[..], zeros[..]);
    let salt = crypto::hkdf_expand_label(early[..], "derived", empty_h[..], 32);
    let hand = crypto::hmac_sha256(salt[..], shared[..]);
    let hh = crypto::sha256(transcript[..]);
    let s_hs = crypto::hkdf_expand_label(hand[..], "s hs traffic", hh[..], 32);
    let c_hs = crypto::hkdf_expand_label(hand[..], "c hs traffic", hh[..], 32);
    var hs_rx = tls::Session { .. };
    var hs_tx = tls::Session { .. };
    tls::install_session(hs_rx, s_hs[..], cipher);
    tls::install_session(hs_tx, c_hs[..], cipher);

    // Read encrypted server flight until Server Finished (type 20)
    var hs_buf: u8[>..] = [];
    var got_sfin = false;
    while !got_sfin {
        var r2: u8[>..] = [];
        if !(await tls::receive_record_async(cfd, r2, 3000)) || r2.len < 5 { return false; }
        if r2[0] == 20 { continue; }
        if r2[0] != 23 { return false; }
        var clear: u8[>..] = [];
        if !tls::decrypt_record(hs_rx, r2[..], 22, clear) { return false; }
        hs_buf.append(clear[..]);
        var pos: i64 = 0;
        while pos + 4 <= hs_buf.len {
            let mlen = tls::big(hs_buf[..], pos + 1, 3);
            if pos + 4 + mlen > hs_buf.len { break; }
            transcript.append(hs_buf[pos..pos + 4 + mlen]);
            if hs_buf[pos] == 20 { got_sfin = true; }
            pos += 4 + mlen;
        }
        if pos > 0 {
            var rem: u8[>..] = [];
            rem.append(hs_buf[pos..]);
            hs_buf.clear();
            hs_buf.append(rem[..]);
        }
    }

    var cflight: u8[>..] = [];
    if mode == 0 {
        // Truncated client Certificate: mlen >= 4, 5 + ctx_len(5) + 3 = 13 > msg.len (8)
        let tc: u8[8] = [11, 0, 0, 4, 5, 0, 0, 0];
        cflight.append(tc[..]);
    } else {
        let et = 3 + cli_der.len + 2;
        cflight.push(11);
        tls::put24(cflight, 1 + 3 + et);
        cflight.push(0);
        tls::put24(cflight, et);
        tls::put24(cflight, cli_der.len);
        cflight.append(cli_der);
        tls::put16(cflight, 0);

        var tr_cv: u8[>..] = [];
        tr_cv.append(transcript[..]);
        tr_cv.append(cflight[..]);
        let cv_h = crypto::sha256(tr_cv[..]);
        var sc: u8[>..] = [];
        for _ in 64 { sc.push(32); }
        sc.append("TLS 1.3, client CertificateVerify");
        sc.push(0);
        sc.append(cv_h[..]);
        var sig: u8[>..] = [];
        if !crypto::p256_sign_der(cli_key[7..39], cli_key[56..121], sc[..], sig) { return false; }
        if mode == 1 { sig[sig.len - 1] = sig[sig.len - 1] ^ 0xff; }
        cflight.push(15);
        tls::put24(cflight, 4 + sig.len);
        tls::put16(cflight, 0x0403);
        tls::put16(cflight, sig.len);
        cflight.append(sig[..]);

        var tr_fin: u8[>..] = [];
        tr_fin.append(transcript[..]);
        tr_fin.append(cflight[..]);
        let fk = crypto::hkdf_expand_label(c_hs[..], "finished", "", 32);
        let fh = crypto::sha256(tr_fin[..]);
        var vd = crypto::hmac_sha256(fk[..], fh[..]);
        if mode == 2 { vd[0] = vd[0] ^ 0xff; }
        cflight.push(20);
        tls::put24(cflight, 32);
        cflight.append(vd[..]);
    }

    var out: u8[>..] = [];
    if !tls::protect_record(hs_tx, 22, cflight[..], out) { return false; }
    let _ = await net::write_all_async(cfd, out[..], 2000);
    var al: u8[>..] = [];
    let _ = await net::read_async(cfd, al, 64, 1000);
    return true;
}

async fn check_tls_unit_errors(lfd: i64, port: i32, srv_der: const u8[:], ca_der: const u8[:]) {
    // 1. protect_record & decrypt_record invalid cipher fail closed and preserve wire length (tls.k:113,123,139-142)
    var bad_sess = tls::Session { live: true, cipher: 99, .. };
    var wire: u8[>..] = [];
    wire.append("hdr");
    assert(!tls::protect_record(bad_sess, 23, "abc", wire));
    assert(wire[..] == "hdr");
    let bad_wire: u8[22] = [23, 3, 3, 0, 17, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    var bad_out: u8[>..] = [];
    assert(!tls::decrypt_record(bad_sess, bad_wire[..], 23, bad_out));

    // 2. key_update_async fails cleanly on invalid tx cipher (tls.k:870)
    var bad_ch = tls::Channel { .. };
    bad_ch.tx.live = true;
    bad_ch.tx.cipher = 99;
    assert(!(await tls::key_update_async(-1, bad_ch, false, 100)));
    assert(!bad_ch.tx.live);

    // 3. client_handshake_async rejects >255-byte SNI hostname cleanly (tls.k:1551)
    var long_host: u8[>..] = [];
    for _ in 260 { long_host.push('a'); }
    var ch2 = tls::Channel { .. };
    assert(!(await tls::client_handshake_async(lfd, long_host[..], ca_der, ch2, "", "", 0, 100)));

    // 4. x509_create_cert_p256 with valid subject pubkey prefix + all-zero signer secret fails cleanly (tls.k:484)
    var zero_key: u8[121] = [0; 121];
    var fake_pub: u8[65]  = [0; 65];
    fake_pub[0] = 4;
    var bad_der: u8[>..] = [];
    assert(!tls::x509_create_cert_p256("a", "b", "c", "d", fake_pub[..], zero_key[..], false, 100, 200, bad_der));

    // 5. der_wrap 3-byte 0x83 length for >= 65536-byte payloads.
    var big_body: u8[>..] = [];
    big_body.resize(65536, 0x5a);
    var big_der: u8[>..] = [];
    tls::der_wrap(4, big_body[..], big_der);
    assert(big_der.len == 5 + 65536 && big_der[0] == 4 && big_der[1] == 0x83 && big_der[2] == 1 && big_der[3] == 0 && big_der[4] == 0);

    // 6. parse_server_hello strict RFC 8446 checks (legacy_version, sid_len==0, duplicate extensions).
    var sh_pub: u8[32]  = [0; 32];
    var sh_cs:  u16     = 0;
    var sh_ok:  u8[>..] = [];
    sh_ok.push(2); sh_ok.push(0); sh_ok.push(0); sh_ok.push(86);
    sh_ok.push(3); sh_ok.push(3);
    for _ in 32 { sh_ok.push(1); }
    sh_ok.push(0); // sid_len == 0
    sh_ok.push(0x13); sh_ok.push(0x01); sh_ok.push(0);
    sh_ok.push(0); sh_ok.push(46); // ext len = 6 + 40
    let sv_ext: u8[6] = [0, 0x2b, 0, 2, 3, 4];
    sh_ok.append(sv_ext[..]);
    let ks_hdr: u8[8] = [0, 0x33, 0, 36, 0, 0x1d, 0, 32];
    sh_ok.append(ks_hdr[..]);
    for _ in 32 { sh_ok.push(9); }
    assert(tls::parse_server_hello(sh_ok[..], sh_pub[..], sh_cs));
    // Bad legacy_version != 0x0303
    sh_ok[5] = 4;
    assert(!tls::parse_server_hello(sh_ok[..], sh_pub[..], sh_cs));
    sh_ok[5] = 3;
    // Non-empty legacy_session_id
    sh_ok[38] = 1;
    assert(!tls::parse_server_hello(sh_ok[..], sh_pub[..], sh_cs));
    sh_ok[38] = 0;
    // Duplicate supported_versions (0x002b)
    var sh_dup_sv: u8[>..] = [];
    sh_dup_sv.append(sh_ok[..]);
    sh_dup_sv.append(sv_ext[..]);
    sh_dup_sv[3] = (sh_dup_sv.len - 4) as! u8;
    sh_dup_sv[43] = 52;
    assert(!tls::parse_server_hello(sh_dup_sv[..], sh_pub[..], sh_cs));
    // Duplicate key_share (0x0033)
    var sh_dup_ks: u8[>..] = [];
    sh_dup_ks.append(sh_ok[..]);
    sh_dup_ks.append(ks_hdr[..]);
    for _ in 32 { sh_dup_ks.push(8); }
    sh_dup_ks[3] = (sh_dup_ks.len - 4) as! u8;
    sh_dup_ks[43] = 86;
    assert(!tls::parse_server_hello(sh_dup_ks[..], sh_pub[..], sh_cs));

    // 7. X.509v3 strict RFC 5280 extension checks: unknown critical OID, duplicate BC/SAN, non-canonical DER bool.
    fn make_cert_with_exts(exts_inner: const u8[:], out: u8[>..]&) {
        var tbs: u8[>..] = [];
        let v3: u8[5] = [0xa0, 3, 2, 1, 2];
        tbs.append(v3[..]);
        let ser: u8[3] = [2, 1, 1];
        tbs.append(ser[..]);
        let sig_alg: u8[12] = [48, 10, 6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 4, 3, 2];
        tbs.append(sig_alg[..]);
        let nm: u8[16] = [48, 14, 49, 12, 48, 10, 6, 3, 85, 4, 3, 12, 3, 'a', 'b', 'c'];
        tbs.append(nm[..]);
        let val: u8[32] = [48, 30, 23, 13, '2', '5', '0', '1', '0', '1', '0', '0', '0', '0', '0', '0', 'Z',
                           23, 13, '3', '5', '0', '1', '0', '1', '0', '0', '0', '0', '0', '0', 'Z'];
        tbs.append(val[..]);
        tbs.append(nm[..]);
        var spki: u8[>..] = [];
        let alg_ec: u8[21] = [48, 19, 6, 7, 0x2a, 0x86, 0x48, 0xce, 0x3d, 2, 1, 6, 8, 0x2a, 0x86, 0x48, 0xce, 0x3d, 3, 1, 7];
        spki.append(alg_ec[..]);
        var pbits: u8[>..] = [];
        pbits.push(0); pbits.push(4);
        for _ in 64 { pbits.push(1); }
        tls::der_wrap(3, pbits[..], spki);
        tls::der_wrap(48, spki[..], tbs);
        var ewrap: u8[>..] = [];
        tls::der_wrap(48, exts_inner, ewrap);
        tls::der_wrap(0xa3, ewrap[..], tbs);
        var cbody: u8[>..] = [];
        tls::der_wrap(48, tbs[..], cbody);
        cbody.append(sig_alg[..]);
        let sbits: u8[11] = [3, 9, 0, 1, 2, 3, 4, 5, 6, 7, 8];
        cbody.append(sbits[..]);
        tls::der_wrap(48, cbody[..], out);
    }
    var xinfo = tls::X509Info { .. };
    var xsig: u8[>..] = []; var xpub: u8[>..] = []; var xser: u8[>..] = [];
    var xcn:  u8[>..] = []; var xorg: u8[>..] = [];
    // Sanity check: single valid SAN cert parses cleanly (ensures below tests reach the extension loop).
    let san_ok: u8[16] = [48, 14, 6, 3, 85, 29, 17, 4, 7, 48, 5, 0x82, 3, 'a', '.', 'b'];
    var c_ok: u8[>..] = [];
    make_cert_with_exts(san_ok[..], c_ok);
    assert(tls::x509_parse_full(c_ok[..], xinfo, xsig, xpub, xser, xcn, xorg));
    // 7a. Unknown critical extension OID 2.5.29.99 -> MUST fail closed!
    let unk_crit: u8[14] = [48, 12, 6, 3, 85, 29, 99, 1, 1, 0xff, 4, 2, 5, 0];
    var c_unk: u8[>..] = [];
    make_cert_with_exts(unk_crit[..], c_unk);
    assert(!tls::x509_parse_full(c_unk[..], xinfo, xsig, xpub, xser, xcn, xorg));
    // 7b. Non-canonical DER boolean 0x01 on critical flag -> MUST fail!
    let bad_crit_bool: u8[14] = [48, 12, 6, 3, 85, 29, 99, 1, 1, 0x01, 4, 2, 5, 0];
    var c_bcb: u8[>..] = [];
    make_cert_with_exts(bad_crit_bool[..], c_bcb);
    assert(!tls::x509_parse_full(c_bcb[..], xinfo, xsig, xpub, xser, xcn, xorg));
    // 7c. Non-canonical DER boolean 0x01 on BasicConstraints cA -> MUST fail!
    let bad_bc_bool: u8[17] = [48, 15, 6, 3, 85, 29, 19, 1, 1, 0xff, 4, 5, 48, 3, 1, 1, 0x01];
    var c_bbb: u8[>..] = [];
    make_cert_with_exts(bad_bc_bool[..], c_bbb);
    assert(!tls::x509_parse_full(c_bbb[..], xinfo, xsig, xpub, xser, xcn, xorg));
    // 7d. Duplicate BasicConstraints extension -> MUST fail!
    let bc_ok: u8[17] = [48, 15, 6, 3, 85, 29, 19, 1, 1, 0xff, 4, 5, 48, 3, 1, 1, 0xff];
    // 7e. KeyUsage (2.5.29.15) & ExtendedKeyUsage (2.5.29.37), critical & duplicate/malformed checks.
    let ku_crit_ca:    u8[16] = [48, 14, 6, 3, 85, 29, 15, 1, 1, 0xff, 4, 4, 3, 2, 1, 0x06]; // keyCertSign+cRLSign
    let ku_crit_leaf:  u8[16] = [48, 14, 6, 3, 85, 29, 15, 1, 1, 0xff, 4, 4, 3, 2, 7, 0x80]; // digitalSignature
    let ku_bad_unused: u8[16] = [48, 14, 6, 3, 85, 29, 15, 1, 1, 0xff, 4, 4, 3, 2, 8, 0x80];
    let eku_srv:       u8[21] = [48, 19, 6, 3, 85, 29, 37, 4, 12, 48, 10, 6, 8, 43, 6, 1, 5, 5, 7, 3, 1];
    let eku_cli:       u8[21] = [48, 19, 6, 3, 85, 29, 37, 4, 12, 48, 10, 6, 8, 43, 6, 1, 5, 5, 7, 3, 2];
    let eku_any:       u8[17] = [48, 15, 6, 3, 85, 29, 37, 4, 8, 48, 6, 6, 4, 85, 29, 37, 0];
    let eku_bad:       u8[14] = [48, 12, 6, 3, 85, 29, 37, 4, 5, 48, 3, 2, 1, 1];
    var c_ku: u8[>..] = [];
    make_cert_with_exts(ku_crit_ca[..], c_ku);
    assert(tls::x509_parse_full(c_ku[..], xinfo, xsig, xpub, xser, xcn, xorg));
    assert(xinfo.has_ku && (xinfo.ku_bits & 0x04) != 0);
    var ku_dup_ex: u8[>..] = [];
    ku_dup_ex.append(ku_crit_ca[..]); ku_dup_ex.append(ku_crit_leaf[..]);
    var c_kud: u8[>..] = []; make_cert_with_exts(ku_dup_ex[..], c_kud);
    assert(!tls::x509_parse_full(c_kud[..], xinfo, xsig, xpub, xser, xcn, xorg));
    var c_kub: u8[>..] = []; make_cert_with_exts(ku_bad_unused[..], c_kub);
    assert(!tls::x509_parse_full(c_kub[..], xinfo, xsig, xpub, xser, xcn, xorg));
    var c_es: u8[>..] = []; make_cert_with_exts(eku_srv[..], c_es);
    assert(tls::x509_parse_full(c_es[..], xinfo, xsig, xpub, xser, xcn, xorg) && xinfo.has_eku && xinfo.eku_server && !xinfo.eku_client);
    var c_ec: u8[>..] = []; make_cert_with_exts(eku_cli[..], c_ec);
    assert(tls::x509_parse_full(c_ec[..], xinfo, xsig, xpub, xser, xcn, xorg) && xinfo.has_eku && !xinfo.eku_server && xinfo.eku_client);
    var c_ea: u8[>..] = []; make_cert_with_exts(eku_any[..], c_ea);
    assert(tls::x509_parse_full(c_ea[..], xinfo, xsig, xpub, xser, xcn, xorg) && xinfo.has_eku && xinfo.eku_server && xinfo.eku_client);
    var eku_dup_ex: u8[>..] = []; eku_dup_ex.append(eku_srv[..]); eku_dup_ex.append(eku_cli[..]);
    var c_ed:       u8[>..] = []; make_cert_with_exts(eku_dup_ex[..], c_ed);
    assert(!tls::x509_parse_full(c_ed[..], xinfo, xsig, xpub, xser, xcn, xorg));
    var c_eb: u8[>..] = []; make_cert_with_exts(eku_bad[..], c_eb);
    assert(!tls::x509_parse_full(c_eb[..], xinfo, xsig, xpub, xser, xcn, xorg));
    // 7f. IPv6 literal parsing, IPv6 iPAddress SAN matching, and RFC 6066 §3 no-IP-in-SNI.
    var ip6: u8[16] = [0; 16];
    assert(tls::parse_ipv6_literal("::", ip6[..]) && ip6[0] == 0 && ip6[15] == 0);
    assert(tls::parse_ipv6_literal("::1", ip6[..]) && ip6[15] == 1);
    assert(tls::parse_ipv6_literal("2001:db8::1", ip6[..]) && ip6[0] == 0x20 && ip6[1] == 0x01 && ip6[15] == 1);
    assert(tls::parse_ipv6_literal("1:2:3:4:5:6:7:8", ip6[..]) && ip6[1] == 1 && ip6[15] == 8);
    assert(!tls::parse_ipv6_literal(":1", ip6[..]));
    assert(!tls::parse_ipv6_literal("1:", ip6[..]));
    assert(!tls::parse_ipv6_literal("1::2::3", ip6[..]));
    assert(!tls::parse_ipv6_literal("1:2:3:4:5:6:7::8", ip6[..]));
    assert(!tls::parse_ipv6_literal("1:2:3:4:5:6:7:8:9", ip6[..]));
    assert(!tls::parse_ipv6_literal("12345::1", ip6[..]));
    assert(!tls::parse_ipv6_literal("1:2:3", ip6[..]));
    assert(!tls::parse_ipv6_literal("a", ip6[..]));
    let san_ip6: u8[29] = [48, 27, 6, 3, 85, 29, 17, 4, 20, 48, 18, 0x87, 16,
                           0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1];
    var c_ip6: u8[>..] = []; make_cert_with_exts(san_ip6[..], c_ip6);
    assert(tls::x509_parse_full(c_ip6[..], xinfo, xsig, xpub, xser, xcn, xorg));
    assert(tls::x509_match_host(c_ip6[..], xinfo, "", "::1"));
    assert(!tls::x509_match_host(c_ip6[..], xinfo, "", "::2"));
    var ch_ip:  u8[>..] = [];
    var ch_dns: u8[>..] = [];
    let r32: u8[32] = [7; 32];
    assert(tls::build_client_hello("127.0.0.1", r32[..], r32[..], tls::CIPHER_AES_128_GCM_SHA256, ch_ip));
    assert(tls::build_client_hello("::1", r32[..], r32[..], tls::CIPHER_AES_128_GCM_SHA256, ch_ip));
    assert(tls::build_client_hello("example.com", r32[..], r32[..], tls::CIPHER_AES_128_GCM_SHA256, ch_dns));
    assert(ch_ip.len / 2 < ch_dns.len);
    // 7g. AES-128-GCM 2^24 record sequence limit (RFC 8446 §5.5).
    var lim_tx = tls::Session { live: true, cipher: tls::CIPHER_AES_128_GCM_SHA256, seq: 16777216 };
    var lim_wire: u8[>..] = [];
    assert(!tls::protect_record(lim_tx, 23, "hi", lim_wire));
    var lim_rx = tls::Session { live: true, cipher: tls::CIPHER_AES_128_GCM_SHA256, seq: 16777216 };
    let fake_rec: u8[22] = [23, 3, 3, 0, 17, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0];
    assert(!tls::decrypt_record(lim_rx, fake_rec[..], 23, lim_wire));
    // 7h. CA missing keyCertSign and leaf with wrong EKU rejected in x509_verify_* checks.
    var ca_noks_ex: u8[>..] = [];
    ca_noks_ex.append(bc_ok[..]); ca_noks_ex.append(ku_crit_leaf[..]);
    var c_ca_noks: u8[>..] = []; make_cert_with_exts(ca_noks_ex[..], c_ca_noks);
    var dummy_p:   u8[>..] = []; var dummy_c: u8[>..] = []; var dummy_o: u8[>..] = [];
    assert(!tls::x509_verify_signed_by_ca_at(c_es[..], c_ca_noks[..], 1750000000, dummy_p, dummy_c, dummy_o));
    var clist_bad_eku: u8[>..] = [];
    tls::put24(clist_bad_eku, c_ec.len); clist_bad_eku.append(c_ec[..]); tls::put16(clist_bad_eku, 0);
    assert(!tls::x509_verify_tls_cert_list(clist_bad_eku[..], ca_der[..], "abc", 1750000000, dummy_p, dummy_c, dummy_o));
    var clist_srv_for_cli: u8[>..] = [];
    tls::put24(clist_srv_for_cli, c_es.len); clist_srv_for_cli.append(c_es[..]); tls::put16(clist_srv_for_cli, 0);
    assert(!tls::x509_verify_tls_cert_list(clist_srv_for_cli[..], ca_der[..], "", 1750000000, dummy_p, dummy_c, dummy_o));
    var dup_bc: u8[>..] = [];
    dup_bc.append(bc_ok[..]); dup_bc.append(bc_ok[..]);
    var c_dbc: u8[>..] = [];
    make_cert_with_exts(dup_bc[..], c_dbc);
    assert(!tls::x509_parse_full(c_dbc[..], xinfo, xsig, xpub, xser, xcn, xorg));
    // 7e. Duplicate SAN extension -> MUST fail!
    var dup_san: u8[>..] = [];
    dup_san.append(san_ok[..]); dup_san.append(san_ok[..]);
    var c_dsan: u8[>..] = [];
    make_cert_with_exts(dup_san[..], c_dsan);
    assert(!tls::x509_parse_full(c_dsan[..], xinfo, xsig, xpub, xser, xcn, xorg));

    // send_async failure on inactive channel (tls.k L1185) + client_handshake_async write failure on bad fd (tls.k L1819-1820)
    var dead_ch = tls::Channel { .. };
    assert(!(await tls::send_async(0, dead_ch, "hi", 100)));
    assert(!(await tls::client_handshake_async(999999, "localhost", ca_der, dead_ch, "", "", 0, 100)));

    let _ = port;
    let _ = srv_der;
}

async fn cli_hello_then_close(port: i32) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    var priv: u8[32] = [19; 32];
    var cpub: u8[32] = [0; 32];
    if !crypto::x25519_public(priv[..], cpub[..]) { net::close(cfd); return false; }
    var crand:  u8[32]  = [29; 32];
    var ch_msg: u8[>..] = [];
    if !tls::build_client_hello("localhost", crand[..], cpub[..], 0x1301, ch_msg) { net::close(cfd); return false; }
    var wire: u8[>..] = [];
    wire.push(22); tls::put16(wire, 0x0301); tls::put16(wire, ch_msg.len);
    wire.append(ch_msg[..]);
    let ok = await net::write_all_async(cfd, wire[..], 2000);
    net::close(cfd);
    return ok;
}

async fn srv_bad_hs_mac(lfd: i64) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var req: u8[>..] = [];
    let _ = await net::read_async(cfd, req, 4096, 2000);
    // Reply with valid TLS 1.3 ServerHello (X25519 + 0x1301) followed by a tampered encrypted record.
    var priv: u8[32] = [9; 32];
    var pubk: u8[32] = [0; 32];
    if !crypto::x25519_public(priv[..], pubk[..]) { return false; }
    var sh: u8[>..] = [];
    sh.push(2); sh.push(0); sh.push(0); sh.push(88);
    sh.push(3); sh.push(3);
    for i in 32 { sh.push((i + 3) as u8); }
    sh.push(0); // empty session_id
    sh.push(0x13); sh.push(0x01); // AES-128-GCM
    sh.push(0); // compression
    // extensions len = 48: supported_versions (6B) + key_share (40B) + 2B len
    let exts: u8[14] = [0, 46, 0, 0x2b, 0, 2, 3, 4, 0, 0x33, 0, 36, 0, 0x1d];
    sh.append(exts[..]);
    sh.push(0); sh.push(32);
    sh.append(pubk[..]);
    // Fix handshake body len (sh.len - 4)
    let bl = sh.len - 4;
    sh[1] = ((bl >> 16) & 0xff) as! u8;
    sh[2] = ((bl >> 8) & 0xff) as! u8;
    sh[3] = (bl & 0xff) as! u8;
    var wire: u8[>..] = [];
    wire.push(22); wire.push(3); wire.push(3);
    wire.push(((sh.len >> 8) & 0xff) as! u8);
    wire.push((sh.len & 0xff) as! u8);
    wire.append(sh[..]);
    // Tampered encrypted handshake record (record type 23) -> triggers client ALERT_BAD_RECORD_MAC!
    let bad_enc: u8[26] = [23, 3, 3, 0, 21, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
    wire.append(bad_enc[..]);
    let _ = await net::write_all_async(cfd, wire[..], 2000);
    var al: u8[>..] = [];
    let _ = await net::read_async(cfd, al, 64, 1000);
    return true;
}

fn append_cert_entry(list: u8[>..]&, der: const u8[:]) {
    list.push(((der.len >> 16) & 0xff) as! u8);
    list.push(((der.len >> 8) & 0xff) as! u8);
    list.push((der.len & 0xff) as! u8);
    list.append(der);
    list.push(0);
    list.push(0);
}

async fn srv_sync_test(lfd: i64, srv_der: const u8[:], srv_key: const u8[:], mode: i64) -> bool {
    let cfd = await net::accept_async(lfd, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    var cn:  u8[>..] = [];
    var org: u8[>..] = [];
    if !(await tls::server_handshake_async(cfd, srv_der, srv_key, "", ch, cn, org, 3000)) {
        return false;
    }
    if mode == 10 {
        // Trigger seq-limit guard on sync tls::receive (tls.k L1131-1133).
        if (await net::wait_readable_async(cfd, 3000)) <= 0 { return false; }
        ch.rx.seq = tls::cipher_seq_limit(ch.rx.cipher);
        var tmp: u8[>..] = [];
        return !tls::receive(cfd, ch, tmp);
    }
    if (await net::wait_readable_async(cfd, 3000)) <= 0 { return false; }
    var req: u8[>..] = [];
    if !tls::receive(cfd, ch, req) { return false; }
    if req[..] != "sync-before-ku" { return false; }
    if !tls::send(cfd, ch, "sync-ack-1") { return false; }
    // Client sends NST + KeyUpdate(req=1) + "sync-after-ku"
    if (await net::wait_readable_async(cfd, 3000)) <= 0 { return false; }
    req.clear();
    if !tls::receive(cfd, ch, req) { return false; }
    if req[..] != "sync-after-ku" { return false; }
    if !tls::send(cfd, ch, "sync-ack-2") { return false; }
    let _ = tls::shutdown(cfd, ch);
    return true;
}

async fn cli_sync_ku_and_attack(port: i32, ca_der: const u8[:], mode: i64) -> bool {
    let cfd = await net::connect_tcp_async("127.0.0.1", port, 5000);
    if cfd < 0 { return false; }
    defer net::close(cfd);
    var ch = tls::Channel { .. };
    if !(await tls::client_handshake_async(cfd, "localhost", ca_der, ch, "", "", 0, 3000)) {
        return false;
    }
    if mode == 0 {
        // Happy path: sync send, NST + sync key_update(true), sync receive
        if !tls::send(cfd, ch, "sync-before-ku") { return false; }
        if (await net::wait_readable_async(cfd, 3000)) <= 0 { return false; }
        var resp: u8[>..] = [];
        if !tls::receive(cfd, ch, resp) || resp[..] != "sync-ack-1" { return false; }
        // Send a NewSessionTicket record followed by KeyUpdate(request_peer_update=true)
        var nst:      u8[10]  = [4, 0, 0, 6, 0, 0, 0, 1, 0, 0];
        var nst_wire: u8[>..] = [];
        if !tls::protect_record(ch.tx, 22, nst[..], nst_wire) || !net::write_all(cfd, nst_wire[..]) { return false; }
        if !tls::key_update(cfd, ch, true) { return false; }
        if !tls::send(cfd, ch, "sync-after-ku") { return false; }
        if (await net::wait_readable_async(cfd, 3000)) <= 0 { return false; }
        resp.clear();
        if !tls::receive(cfd, ch, resp) || resp[..] != "sync-ack-2" { return false; }
        let _ = tls::shutdown(cfd, ch);
        return true;
    }
    if mode == 1 {
        // Plaintext non-23 record -> sync receive L1126-1127 + send_fatal_alert_sync (live)
        let bad: u8[7] = [22, 3, 3, 0, 2, 1, 0];
        let _ = net::write_all(cfd, bad[..]);
    } else if mode == 2 {
        // Tampered ciphertext -> sync receive L1141-1145 (BAD_RECORD_MAC)
        let bad_mac: u8[26] = [23, 3, 3, 0, 21, 9, 8, 7, 6, 5, 4, 3, 2, 1, 0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11];
        let _ = net::write_all(cfd, bad_mac[..]);
    } else if mode == 3 {
        // All-zero inner plaintext -> sync receive L1150-1153
        var wire: u8[>..] = [];
        let zeros: u8[4] = [0; 4];
        let _ = tls::protect_record(ch.tx, 0, zeros[..], wire);
        let _ = net::write_all(cfd, wire[..]);
    } else if mode == 4 {
        // Invalid post-handshake message (mtype=99) -> sync receive L1166-1169
        var wire: u8[>..] = [];
        let bad_ph: u8[5] = [99, 0, 0, 1, 0];
        let _ = tls::protect_record(ch.tx, 22, bad_ph[..], wire);
        let _ = net::write_all(cfd, wire[..]);
    } else if mode == 5 {
        // Valid app record sent when server rx.seq is at cipher_seq_limit -> L1131-1133
        let _ = tls::send(cfd, ch, "over-seq-limit");
    } else if mode == 6 {
        // Unexpected inner content type (20) -> sync receive L1182-1183
        var wire: u8[>..] = [];
        let ccs_b: u8[1] = [1];
        let _ = tls::protect_record(ch.tx, 20, ccs_b[..], wire);
        let _ = net::write_all(cfd, wire[..]);
    } else if mode == 7 {
        // 32 consecutive NewSessionTickets -> exhausts sync receive loop -> L1186-1187
        var nst:  u8[10]  = [4, 0, 0, 6, 0, 0, 0, 1, 0, 0];
        var wire: u8[>..] = [];
        for _ in 0..32 {
            let _ = tls::protect_record(ch.tx, 22, nst[..], wire);
        }
        let _ = net::write_all(cfd, wire[..]);
    }
    var drain: u8[>..] = [];
    let _ = await net::read_async(cfd, drain, 64, 500);
    return true;
}

fn main() {
    let now = time::now_unix();
    let nb = now - 3600;
    let na = now + 86400 * 30;

    var ca_key:    u8[121] = [0; 121];
    var inter_key: u8[121] = [0; 121];
    var leaf_key:  u8[121] = [0; 121];
    var nonca_key: u8[121] = [0; 121];
    assert(crypto::p256_keygen_sec1(ca_key[..]));
    assert(crypto::p256_keygen_sec1(inter_key[..]));
    assert(crypto::p256_keygen_sec1(leaf_key[..]));
    assert(crypto::p256_keygen_sec1(nonca_key[..]));

    var ca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("root-ca", "k-sec", "root-ca", "k-sec",
                                      ca_key[56..121], ca_key[..], true, nb, na, ca_der));

    // 1. Expired certificate (1970) MUST be rejected.
    var exp_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "root-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, 100, 1000, exp_der));
    var pub: u8[>..] = []; var cn: u8[>..] = []; var org: u8[>..] = [];
    assert(!tls::x509_verify_signed_by_ca(exp_der[..], ca_der[..], pub, cn, org));

    // 2. Future not-yet-valid certificate MUST be rejected.
    var fut_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "root-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, now + 86400, now + 86400 * 2, fut_der));
    assert(!tls::x509_verify_signed_by_ca(fut_der[..], ca_der[..], pub, cn, org));

    // 3. Non-CA cert signing a leaf MUST be rejected (BasicConstraints cA:TRUE required).
    var nonca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("end-entity", "k-sec", "root-ca", "k-sec",
                                      nonca_key[56..121], ca_key[..], false, nb, na, nonca_der));
    var forged_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "end-entity", "k-sec",
                                      leaf_key[56..121], nonca_key[..], false, nb, na, forged_der));
    assert(!tls::x509_verify_signed_by_ca(forged_der[..], nonca_der[..], pub, cn, org));

    // 4. Issuer DN mismatch (signed by CA key, wrong issuer string) MUST be rejected.
    var bad_iss_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "other-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, nb, na, bad_iss_der));
    assert(!tls::x509_verify_signed_by_ca(bad_iss_der[..], ca_der[..], pub, cn, org));

    // 5. SAN DNS wildcard (*.example.com) + SAN IPv4 (127.0.0.1) + RFC 6125 CN suppression!
    var san_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("ignored-cn.local", "k-sec", "root-ca", "k-sec",
                                          leaf_key[56..121], ca_key[..], false, nb, na,
                                          "*.example.com", "127.0.0.1", san_der));
    var san_list: u8[>..] = [];
    append_cert_entry(san_list, san_der[..]);
    assert(tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "api.example.com", now, pub, cn, org));
    assert(tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "API.EXAMPLE.COM", now, pub, cn, org));
    assert(tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "127.0.0.1", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "example.com", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "a.b.example.com", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "ignored-cn.local", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(san_list[..], ca_der[..], "127.0.0.2", now, pub, cn, org));

    // 6. 2-level chain (leaf -> intermediate CA with pathLen=0 -> root CA) succeeds;
    //    3-level chain violating pathLen=0, wrong intermediate issuer, wrong intermediate sig, and non-CA intermediate all fail.
    var inter_ca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("inter-ca", "k-sec", "root-ca", "k-sec",
                                         inter_key[56..121], ca_key[..], true, nb, na,
                                         "", "", inter_ca_der, 0));
    var chain_leaf_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("svc.internal", "k-sec", "inter-ca", "k-sec",
                                         leaf_key[56..121], inter_key[..], false, nb, na,
                                         "svc.internal", "", chain_leaf_der));
    var chain_list: u8[>..] = [];
    append_cert_entry(chain_list, chain_leaf_der[..]);
    append_cert_entry(chain_list, inter_ca_der[..]);
    assert(tls::x509_verify_tls_cert_list(chain_list[..], ca_der[..], "svc.internal", now, pub, cn, org));
    assert(!tls::x509_verify_tls_cert_list(chain_list[..], ca_der[..], "wrong.internal", now, pub, cn, org));

    // 3-level chain exceeding pathLen=0 on inter-ca MUST fail.
    var sub_ca_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256("sub-ca", "k-sec", "inter-ca", "k-sec",
                                      nonca_key[56..121], inter_key[..], true, nb, na, sub_ca_der));
    var deep_leaf_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("svc.internal", "k-sec", "sub-ca", "k-sec",
                                         leaf_key[56..121], nonca_key[..], false, nb, na,
                                         "svc.internal", "", deep_leaf_der));
    var deep_chain: u8[>..] = [];
    append_cert_entry(deep_chain, deep_leaf_der[..]);
    append_cert_entry(deep_chain, sub_ca_der[..]);
    append_cert_entry(deep_chain, inter_ca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(deep_chain[..], ca_der[..], "svc.internal", now, pub, cn, org));

    // Intermediate issuer mismatch & intermediate signature mismatch MUST fail.
    var bad_inter_iss: u8[>..] = [];
    append_cert_entry(bad_inter_iss, bad_iss_der[..]);
    append_cert_entry(bad_inter_iss, inter_ca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(bad_inter_iss[..], ca_der[..], "localhost", now, pub, cn, org));

    var wrong_sig_leaf: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("svc.internal", "k-sec", "inter-ca", "k-sec",
                                         leaf_key[56..121], nonca_key[..], false, nb, na,
                                         "svc.internal", "", wrong_sig_leaf));
    var bad_inter_sig: u8[>..] = [];
    append_cert_entry(bad_inter_sig, wrong_sig_leaf[..]);
    append_cert_entry(bad_inter_sig, inter_ca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(bad_inter_sig[..], ca_der[..], "svc.internal", now, pub, cn, org));

    // Non-CA intermediate chain MUST fail.
    var bad_chain: u8[>..] = [];
    append_cert_entry(bad_chain, forged_der[..]);
    append_cert_entry(bad_chain, nonca_der[..]);
    assert(!tls::x509_verify_tls_cert_list(bad_chain[..], ca_der[..], "localhost", now, pub, cn, org));

    // 7. Live TLS 1.3 security tests over loopback TCP!
    var srv_der: u8[>..] = [];
    assert(tls::x509_create_cert_p256_san("localhost", "k-sec", "root-ca", "k-sec",
                                          leaf_key[56..121], ca_key[..], false, nb, na,
                                          "localhost", "127.0.0.1", srv_der));

    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd >= 0);
    defer net::close(lfd);
    var lh:   u8[>..] = [];
    var port: i32     = 0;
    assert(net::local_addr(lfd, lh, port));

    // 7a. Fail-closed empty ca_cert_der on client -> MUST reject!
    var s_ok = false; var c_ok = false;
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "localhost", "", "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7b. Wrong hostname on client -> MUST reject!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "evil.example.com", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7c. Empty-certificate mTLS bypass on server -> MUST reject!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ca_der[..]),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 7d. Oversized (> 64 KiB) ClientHello DoS -> MUST reject with Fatal Alert!
    var dos_rejected = false;
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_oversized_hello(port),
    ) { scope =>
        s_ok = scope.join(0);
        dos_rejected = scope.join(1);
    }
    assert(!s_ok && dos_rejected);

    // 7e. Valid TLS 1.3 + RFC 8446 §4.6.3 bidirectional KeyUpdate!
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && c_ok);

    // 8. X.509 GeneralizedTime (>= 2050-01-01) creation + parsing + verification!
    let y2055: i64 = 2682288000;
    let y2060: i64 = 2840140800;
    var gen_ca:   u8[>..] = [];
    var gen_leaf: u8[>..] = [];
    assert(tls::x509_create_cert_p256("gen-ca", "k-sec", "gen-ca", "k-sec",
                                      ca_key[56..121], ca_key[..], true, y2055, y2060, gen_ca));
    assert(tls::x509_create_cert_p256("localhost", "k-sec", "gen-ca", "k-sec",
                                      leaf_key[56..121], ca_key[..], false, y2055, y2060, gen_leaf));
    var gen_list: u8[>..] = [];
    append_cert_entry(gen_list, gen_leaf[..]);
    assert(tls::x509_verify_tls_cert_list(gen_list[..], gen_ca[..], "localhost", y2055 + 3600, pub, cn, org));

    // 9. Fragmented ClientHello with session_id + ALPN "http/1.1" exercises multi-record reassembly,
    //    middlebox CCS compatibility record, and ALPN EncryptedExtensions.
    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ""),
        cli_frag_alpn_hello(port),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && c_ok);

    // 10. Post-handshake record validation errors (unexpected record type, bad MAC,
    //     plaintext & encrypted alert, all-zero inner plaintext, 65-CCS flood, 32-NST flood,
    //     unknown inner content type, encrypted fatal alert).
    for mode in 0..9 {
        task_scope(
            srv_once(lfd, srv_der[..], leaf_key[..], ""),
            cli_corrupt_app_record(port, ca_der[..], mode),
        ) { scope =>
            s_ok = scope.join(0);
            c_ok = scope.join(1);
        }
        assert(!s_ok && c_ok);
    }

    // 11. Client handshake rejects tampered encrypted handshake record with BAD_RECORD_MAC.
    task_scope(
        srv_bad_hs_mac(lfd),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && !c_ok);

    // 12. Direct unit error paths (invalid cipher, bad key update, >255B SNI, invalid signer key).
    check_tls_unit_errors(lfd, port, srv_der[..], ca_der[..]).join();

    // 13. Server protocol-attack paths rejected by client (bad EE order, truncated Cert, bad CertVerify,
    //     bad Finished, malformed CertificateRequest, duplicate CertificateRequest, non-empty cert_req_ctx).
    for smode in 0..6 {
        task_scope(
            srv_proto_attack(lfd, srv_der[..], leaf_key[..], smode),
            cli_ku(port, "localhost", ca_der[..], "", ""),
        ) { scope =>
            s_ok = scope.join(0);
            c_ok = scope.join(1);
        }
        assert(s_ok && !c_ok);
    }
    // Non-empty certificate_request_context echoed in both client-cert and empty-cert flights.
    task_scope(
        srv_proto_attack(lfd, srv_der[..], leaf_key[..], 6),
        cli_ku(port, "localhost", ca_der[..], srv_der[..], leaf_key[..]),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && !c_ok);
    task_scope(
        srv_proto_attack(lfd, srv_der[..], leaf_key[..], 6),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && !c_ok);

    // 13b. Write failures during handshake flights (peer closes while oversized valid DER chain writes)
    //      plus invalid DER certificate chain rejection in both server and client handshakes.
    var bad_cert: u8[>..] = [];
    bad_cert.append(srv_der[..]);
    bad_cert.push(0);
    task_scope(
        srv_once(lfd, bad_cert[..], leaf_key[..], ""),
        cli_hello_then_close(port),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && c_ok);
    task_scope(
        srv_proto_attack(lfd, srv_der[..], leaf_key[..], 7),
        cli_ku(port, "localhost", ca_der[..], bad_cert[..], leaf_key[..]),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && !c_ok);

    var big_cert: u8[>..] = [];
    big_cert.append(srv_der[..]);
    big_cert.push(0x30);
    big_cert.push(0x83);
    big_cert.push(0x20);
    big_cert.push(0x00);
    big_cert.push(0x00);
    big_cert.resize(big_cert.len + 0x200000, 0);
    task_scope(
        srv_once(lfd, big_cert[..], leaf_key[..], ""),
        cli_hello_then_close(port),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && c_ok);
    task_scope(
        srv_proto_attack(lfd, srv_der[..], leaf_key[..], 7),
        cli_ku(port, "localhost", ca_der[..], big_cert[..], leaf_key[..]),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(s_ok && !c_ok);

    // 14. Client mTLS protocol-attack paths rejected by server (truncated Cert, bad CertVerify, bad Finished).
    for cmode in 0..3 {
        task_scope(
            srv_once(lfd, srv_der[..], leaf_key[..], ca_der[..]),
            cli_proto_attack(port, srv_der[..], leaf_key[..], cmode),
        ) { scope =>
            s_ok = scope.join(0);
            c_ok = scope.join(1);
        }
        assert(!s_ok && c_ok);
    }

    // 15. Invalid all-zero server key and invalid all-zero mTLS client key fail cleanly.
    var bad_sec1: u8[121] = [0; 121];
    task_scope(
        srv_once(lfd, srv_der[..], bad_sec1[..], ""),
        cli_ku(port, "localhost", ca_der[..], "", ""),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    task_scope(
        srv_once(lfd, srv_der[..], leaf_key[..], ca_der[..]),
        cli_ku(port, "localhost", ca_der[..], srv_der[..], bad_sec1[..]),
    ) { scope =>
        s_ok = scope.join(0);
        c_ok = scope.join(1);
    }
    assert(!s_ok && !c_ok);

    // 16. Sync TLS send/receive/key_update/send_fatal_alert_sync unit & loopback coverage.
    {
        var dead_s = tls::Session { .. };
        tls::send_fatal_alert_sync(-1, dead_s, tls::ALERT_UNEXPECTED_MESSAGE);
        var bad_ch = tls::Channel { .. };
        assert(!tls::send(-1, bad_ch, "x"));
        assert(!tls::key_update(-1, bad_ch, false));
        var live_ch = tls::Channel { .. };
        live_ch.tx.live = true;
        live_ch.tx.cipher = tls::CIPHER_AES_128_GCM_SHA256;
        assert(!tls::key_update(-1, live_ch, true));

        // Plaintext alert on a live loopback fd (!tx.live branch in send_fatal_alert_sync L220-221)
        let pfd = net::connect_tcp("127.0.0.1", port, 2000);
        if pfd >= 0 {
            let afd = net::accept(lfd, 2000);
            tls::send_fatal_alert_sync(pfd, dead_s, tls::ALERT_UNEXPECTED_MESSAGE);
            if afd >= 0 { net::close(afd); }
            net::close(pfd);
        }

        // Sync bidirectional KeyUpdate + NewSessionTicket happy path
        task_scope(
            srv_sync_test(lfd, srv_der[..], leaf_key[..], 0),
            cli_sync_ku_and_attack(port, ca_der[..], 0),
        ) { scope =>
            s_ok = scope.join(0);
            c_ok = scope.join(1);
        }
        assert(s_ok && c_ok);

        // Sync receive error paths: bad header, bad MAC, zero plaintext, invalid post-handshake, unexpected kind, 16-NST flood
        let err_modes: i64[6] = [1, 2, 3, 4, 6, 7];
        for sm in err_modes {
            task_scope(
                srv_sync_test(lfd, srv_der[..], leaf_key[..], sm),
                cli_sync_ku_and_attack(port, ca_der[..], sm),
            ) { scope =>
                s_ok = scope.join(0);
                c_ok = scope.join(1);
            }
            assert(!s_ok && c_ok);
        }

        // Sync receive seq-limit guard
        task_scope(
            srv_sync_test(lfd, srv_der[..], leaf_key[..], 10),
            cli_sync_ku_and_attack(port, ca_der[..], 5),
        ) { scope =>
            s_ok = scope.join(0);
            c_ok = scope.join(1);
        }
        assert(s_ok && c_ok);
    }

    print("ok");
}
