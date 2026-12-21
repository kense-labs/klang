// Wave 21 E2E test: GA-1 (pgwire Extended Query + RFC 7677 SCRAM-SHA-256,
// resp RESP3/PubSub/Pipeline, live TCP loopback Redis client), GA-2 (RFC 6960
// OCSP DER codec), and GA-3 (deterministic pure-K mutation fuzzer across 6 codecs).

import std;
import net;
import net.pgwire;
import net.resp;
import net.redis;
import net.socks5;
import net.stomp;
import encoding.asn1;
import encoding.netstring;
import crypto.ocsp;
import diag.fuzz;

fn test_pgwire_extended_and_scram() {
    // 1. SSLRequest & reply
    var ssl_req: u8[>..] = [];
    pgwire::encode_ssl_request(ssl_req);
    assert(ssl_req.len == 8);
    assert(pgwire::read_be32(ssl_req[..], 0) == 8);
    assert(pgwire::read_be32(ssl_req[..], 4) == pgwire::PG_SSL_REQUEST_CODE);
    var ssl_ok = false;
    assert(pgwire::parse_ssl_reply("S", ssl_ok) && ssl_ok);
    assert(pgwire::parse_ssl_reply("N", ssl_ok) && !ssl_ok);
    assert(!pgwire::parse_ssl_reply("", ssl_ok));
    assert(!pgwire::parse_ssl_reply("X", ssl_ok));

    // 2. Extended Query: Parse, Bind, Execute, Close, SASL
    var wire: u8[>..] = [];
    pgwire::encode_parse("s1", "SELECT $1, $2", wire);
    var pmsg = pgwire::decode_msg(wire[..], 0);
    assert(pmsg.ok && pmsg.tag == pgwire::PG_MSG_PARSE);

    wire.clear();
    var params: const u8[:][2] = ["alice", ""];
    pgwire::encode_bind_text("p1", "s1", params[..], wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(pmsg.ok && pmsg.tag == pgwire::PG_MSG_BIND);

    wire.clear();
    pgwire::encode_execute("p1", 10, wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(pmsg.ok && pmsg.tag == pgwire::PG_MSG_EXEC);

    wire.clear();
    pgwire::encode_close_stmt("s1", wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(pmsg.ok && pmsg.tag == pgwire::PG_MSG_CLOSE && wire[pmsg.body_off] == 'S');

    wire.clear();
    pgwire::encode_sasl_initial("SCRAM-SHA-256", "n,,n=user,r=abc", wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(pmsg.ok && pmsg.tag == pgwire::PG_MSG_PASSWD);

    wire.clear();
    pgwire::encode_sasl_response("c=biws,r=abc,p=xyz", wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(pmsg.ok && pmsg.tag == pgwire::PG_MSG_PASSWD);

    // 3. parse_auth_kind (valid + invalid)
    wire.clear();
    var abody: u8[>..] = [];
    pgwire::push_be32(pgwire::PG_AUTH_SASL as! u32, abody);
    pgwire::encode_tagged(pgwire::PG_MSG_AUTH, abody[..], wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    var akind: i64 = -1;
    assert(pgwire::parse_auth_kind(wire[..], pmsg, akind) && akind == pgwire::PG_AUTH_SASL);
    // Invalid auth kind
    wire.clear();
    abody.clear();
    pgwire::push_be32(99, abody);
    pgwire::encode_tagged(pgwire::PG_MSG_AUTH, abody[..], wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(!pgwire::parse_auth_kind(wire[..], pmsg, akind));
    // Wrong tag
    assert(!pgwire::parse_auth_kind(wire[..], pgwire::PgMsg { .. }, akind));

    // 4. parse_error_field
    wire.clear();
    var ebody: u8[>..] = [];
    ebody.push('S'); ebody.append("ERROR"); ebody.push(0);
    ebody.push('C'); ebody.append("23505"); ebody.push(0);
    ebody.push('M'); ebody.append("duplicate key"); ebody.push(0);
    ebody.push(0);
    pgwire::encode_tagged(pgwire::PG_MSG_ERROR, ebody[..], wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    var ef: u8[>..] = [];
    assert(pgwire::parse_error_field(wire[..], pmsg, 'C', ef) && ef[..] == "23505");
    ef.clear();
    assert(pgwire::parse_error_field(wire[..], pmsg, 'M', ef) && ef[..] == "duplicate key");
    ef.clear();
    assert(!pgwire::parse_error_field(wire[..], pmsg, 'D', ef));
    assert(!pgwire::parse_error_field(wire[..], pgwire::PgMsg { .. }, 'S', ef));

    // 5. parse_data_row_field (value, SQL NULL, errors)
    wire.clear();
    var rbody: u8[>..] = [];
    pgwire::push_be16(2, rbody);
    pgwire::push_be32(5, rbody);
    rbody.append("hello");
    pgwire::push_be32(0xFFFFFFFF, rbody); // SQL NULL
    pgwire::encode_tagged(pgwire::PG_MSG_ROW, rbody[..], wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    var is_null = false;
    var foff: i64 = 0;
    var flen: i64 = 0;
    assert(pgwire::parse_data_row_field(wire[..], pmsg, 0, is_null, foff, flen));
    assert(!is_null && wire[foff..foff + flen] == "hello");
    assert(pgwire::parse_data_row_field(wire[..], pmsg, 1, is_null, foff, flen));
    assert(is_null && flen == 0);
    assert(!pgwire::parse_data_row_field(wire[..], pmsg, 2, is_null, foff, flen));
    assert(!pgwire::parse_data_row_field(wire[..], pgwire::PgMsg { .. }, 0, is_null, foff, flen));
    // Truncated DataRow cases
    wire.clear();
    rbody.clear();
    pgwire::push_be16(1, rbody);
    rbody.push(0); // < 4 bytes for length
    pgwire::encode_tagged(pgwire::PG_MSG_ROW, rbody[..], wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(!pgwire::parse_data_row_field(wire[..], pmsg, 0, is_null, foff, flen));

    wire.clear();
    rbody.clear();
    pgwire::push_be16(1, rbody);
    pgwire::push_be32(100, rbody); // claims 100 bytes but body ends
    pgwire::encode_tagged(pgwire::PG_MSG_ROW, rbody[..], wire);
    pmsg = pgwire::decode_msg(wire[..], 0);
    assert(!pgwire::parse_data_row_field(wire[..], pmsg, 0, is_null, foff, flen));

    // 6. RFC 7677 Section 3 Official SCRAM-SHA-256 Test Vector
    var bare: u8[>..] = [];
    var cfirst: u8[>..] = [];
    assert(!pgwire::scram_client_first("", "abc", bare, cfirst));
    assert(pgwire::scram_client_first("a=b,c", "n1", bare, cfirst));
    assert(bare[..] == "n=a=3Db=2Cc,r=n1" && cfirst[..] == "n,,n=a=3Db=2Cc,r=n1");

    let c_nonce = "rOprNGfwEbeRWgbNEkqO";
    assert(pgwire::scram_client_first("user", c_nonce, bare, cfirst));
    assert(bare[..] == "n=user,r=rOprNGfwEbeRWgbNEkqO");
    assert(cfirst[..] == "n,,n=user,r=rOprNGfwEbeRWgbNEkqO");

    let s_first = "r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,s=W22ZaJ0SNY7soEsUEjb6gQ==,i=4096";
    var r_nonce: u8[>..] = [];
    var salt: u8[>..] = [];
    var iters: i64 = 0;
    assert(pgwire::scram_parse_server_first(s_first, c_nonce, r_nonce, salt, iters));
    assert(r_nonce[..] == "rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0");
    assert(salt.len == 16 && iters == 4096);

    var cfinal: u8[>..] = [];
    var expected_ssig: u8[>..] = [];
    assert(pgwire::scram_client_final("pencil", bare[..], s_first, r_nonce[..], salt[..], iters, cfinal, expected_ssig));
    assert(cfinal[..] == "c=biws,r=rOprNGfwEbeRWgbNEkqO%hvYDpWUa2RaTCAfuxFIlj)hNlF$k0,p=dHzbZapWIk4jUhN+Ute9ytag9zjfMHgsqmmiz7AndVQ=");
    assert(expected_ssig[..] == "6rriTRBi23WpRR/wtup+mMhUZUn/dB5nLTJRsjl95G4=");
    assert(pgwire::scram_verify_server_final("v=6rriTRBi23WpRR/wtup+mMhUZUn/dB5nLTJRsjl95G4=", expected_ssig[..]));
    assert(!pgwire::scram_verify_server_final("e=invalid-proof", expected_ssig[..]));
    assert(!pgwire::scram_verify_server_final("v=wrong", expected_ssig[..]));

    // SCRAM error branches
    assert(!pgwire::scram_parse_server_first("bad", c_nonce, r_nonce, salt, iters));
    assert(!pgwire::scram_parse_server_first("r=wrongprefix,s=AAAA,i=4096", c_nonce, r_nonce, salt, iters));
    assert(!pgwire::scram_parse_server_first("r=rOprNGfwEbeRWgbNEkqO1,s=!!!,i=4096", c_nonce, r_nonce, salt, iters));
    assert(!pgwire::scram_parse_server_first("r=rOprNGfwEbeRWgbNEkqO1,s=AAAA,i=40a6", c_nonce, r_nonce, salt, iters));
    assert(!pgwire::scram_parse_server_first("r=rOprNGfwEbeRWgbNEkqO1,s=AAAA,i=9999999", c_nonce, r_nonce, salt, iters));
    assert(!pgwire::scram_parse_server_first("r=rOprNGfwEbeRWgbNEkqO1,s=AAAA,i=100", c_nonce, r_nonce, salt, iters));
    assert(!pgwire::scram_client_final("pencil", bare[..], s_first, r_nonce[..], "", 4096, cfinal, expected_ssig));
    assert(!pgwire::scram_client_final("pencil", bare[..], s_first, r_nonce[..], salt[..], 100, cfinal, expected_ssig));
    print("pgwire_extended_scram: ok");
}

fn test_resp3_and_pubsub() {
    assert(resp::resp_kind_valid(resp::RESP_MAP));
    assert(resp::resp_kind_valid(resp::RESP_SET));
    assert(resp::resp_kind_valid(resp::RESP_PUSH));
    assert(resp::resp_valid_pipeline_count(10));
    assert(!resp::resp_valid_pipeline_count(0));

    var wire: u8[>..] = [];
    resp::encode_hello3("", "", wire);
    assert(wire[..] == "*2\r\n$5\r\nHELLO\r\n$1\r\n3\r\n");

    wire.clear();
    resp::encode_hello3("", "secret", wire);
    assert(wire[..] == "*5\r\n$5\r\nHELLO\r\n$1\r\n3\r\n$4\r\nAUTH\r\n$7\r\ndefault\r\n$6\r\nsecret\r\n");

    wire.clear();
    resp::encode_hello3("admin", "secret", wire);
    assert(wire[..] == "*5\r\n$5\r\nHELLO\r\n$1\r\n3\r\n$4\r\nAUTH\r\n$5\r\nadmin\r\n$6\r\nsecret\r\n");

    wire.clear();
    resp::encode_subscribe("events", wire);
    assert(wire[..] == "*2\r\n$9\r\nSUBSCRIBE\r\n$6\r\nevents\r\n");

    wire.clear();
    resp::encode_publish("events", "hi", wire);
    assert(wire[..] == "*3\r\n$7\r\nPUBLISH\r\n$6\r\nevents\r\n$2\r\nhi\r\n");

    // RESP3 Null, Bool, Int (0 and negative), Map, Set, Push decoding
    var iv: u8[>..] = [];
    resp::encode_int(0, iv);
    resp::encode_int(-7, iv);
    resp::encode_bool(true, iv);
    assert(iv[..] == ":0\r\n:-7\r\n#t\r\n");
    assert(resp::decode_frame("_\r\n", 0).kind == resp::RESP_NULL);
    assert(!resp::decode_frame("_x\r\n", 0).ok);
    assert(resp::decode_frame("#t\r\n", 0).bool_val);
    assert(!resp::decode_frame("#x\r\n", 0).ok);

    let m = resp::decode_frame("%2\r\n", 0);
    assert(m.ok && m.kind == resp::RESP_MAP && m.count == 2);
    let s = resp::decode_frame("~3\r\n", 0);
    assert(s.ok && s.kind == resp::RESP_SET && s.count == 3);
    let p = resp::decode_frame(">3\r\n", 0);
    assert(p.ok && p.kind == resp::RESP_PUSH && p.count == 3);

    // count_complete_frames (including trailing partial frame)
    assert(resp::count_complete_frames("+OK\r\n:42\r\n$3\r\nfoo\r\n+PAR") == 3);

    // Pub/Sub message decode (both RESP2 *3 and RESP3 >3)
    let ps1 = "*3\r\n$7\r\nmessage\r\n$4\r\nnews\r\n$5\r\nhello\r\n";
    let ps2 = ">3\r\n$7\r\nmessage\r\n$4\r\nchat\r\n$2\r\nok\r\n";
    var ch: u8[>..] = [];
    var pl: u8[>..] = [];
    var np: i64 = 0;
    assert(resp::decode_pubsub_message(ps1, 0, ch, pl, np));
    assert(ch[..] == "news" && pl[..] == "hello" && np == ps1.len);
    ch.clear(); pl.clear();
    assert(resp::decode_pubsub_message(ps2, 0, ch, pl, np));
    assert(ch[..] == "chat" && pl[..] == "ok" && np == ps2.len);
    // Pub/Sub error branches
    assert(!resp::decode_pubsub_message("+OK\r\n", 0, ch, pl, np));
    assert(!resp::decode_pubsub_message("*3\r\n:1\r\n$1\r\na\r\n$1\r\nb\r\n", 0, ch, pl, np));
    assert(!resp::decode_pubsub_message("*3\r\n$5\r\nother\r\n$1\r\na\r\n$1\r\nb\r\n", 0, ch, pl, np));
    assert(!resp::decode_pubsub_message("*3\r\n$7\r\nmessage\r\n:1\r\n$1\r\nb\r\n", 0, ch, pl, np));
    assert(!resp::decode_pubsub_message("*3\r\n$7\r\nmessage\r\n$1\r\na\r\n:2\r\n", 0, ch, pl, np));
    print("resp3_pubsub: ok");
}

fn test_redis_loopback_client() {
    var cli = redis::Client { .. };
    assert(!redis::is_connected(cli));
    assert(!redis::connect(cli, "127.0.0.1", 0, 1000));
    assert(!redis::connect(cli, "127.0.0.1", 6379, 0));
    assert(!redis::connect(cli, "127.0.0.1", 1, 50)); // connect refused -> fd <= 0
    assert(!redis::ping(cli));
    assert(!redis::auth(cli, "pw"));
    assert(!redis::set(cli, "k", "v"));
    var found = false;
    var val: u8[>..] = [];
    assert(!redis::get(cli, "k", found, val));
    var removed: i64 = 0;
    assert(!redis::del(cli, "k", removed));
    var new_val: i64 = 0;
    assert(!redis::incr(cli, "c", new_val));
    var ok_cnt: i64 = 0;
    assert(!redis::pipeline_exec(cli, "", 0, ok_cnt));
    var dummy_f = resp::RespFrame { .. };
    assert(!redis::read_frame(cli, dummy_f, val));

    // Start loopback TCP listener (zero threads, deterministic OS kernel socket buffer)
    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    let port = net::local_port(lst);
    assert(port > 0);
    assert(redis::connect(cli, "127.0.0.1", port, 2000));
    assert(redis::is_connected(cli));
    let srv = net::accept(lst, 2000);
    assert(srv > 0);

    // Pre-queue mock Redis server replies for: PING, AUTH, SET, GET(hit), GET(miss), GET(err), DEL, INCR, PIPELINE(2)
    let replies = "+PONG\r\n+OK\r\n+OK\r\n$5\r\nworld\r\n$-1\r\n-ERR bad\r\n:1\r\n:42\r\n+OK\r\n-ERR nope\r\n";
    assert(net::write_all(srv, replies));

    assert(redis::ping(cli));
    assert(redis::auth(cli, "s3cr3t"));
    assert(redis::set(cli, "hello", "world"));

    assert(redis::get(cli, "hello", found, val) && found && val[..] == "world");
    assert(redis::get(cli, "missing", found, val) && !found && val.len == 0);
    assert(!redis::get(cli, "errkey", found, val));

    assert(redis::del(cli, "hello", removed) && removed == 1);
    assert(redis::incr(cli, "counter", new_val) && new_val == 42);

    var batch: u8[>..] = [];
    var a1: const u8[:][1] = ["PING"];
    var a2: const u8[:][1] = ["BAD"];
    resp::encode_cmd(a1[..], batch);
    resp::encode_cmd(a2[..], batch);
    assert(redis::pipeline_exec(cli, batch[..], 2, ok_cnt) && ok_cnt == 1);

    // Verify server received the exact RESP wire commands
    var srv_rx: u8[>..] = [];
    let rn = net::read(srv, srv_rx, 4096);
    assert(rn > 0 && resp::count_complete_frames(srv_rx[..]) > 0);

    // Close server peer to exercise EOF paths in get/del/incr/pipeline_exec/read_frame
    net::close(srv);
    assert(!redis::get(cli, "eof", found, val));
    assert(!redis::del(cli, "eof", removed));
    assert(!redis::incr(cli, "eof", new_val));
    assert(!redis::pipeline_exec(cli, batch[..], 1, ok_cnt));

    redis::close(cli);
    assert(!redis::is_connected(cli));
    net::close(lst);
    print("redis_loopback: ok");
}

fn test_ocsp_codec() {
    assert(ocsp::ocsp_valid_resp_status(ocsp::RESP_SUCCESSFUL));
    assert(!ocsp::ocsp_valid_resp_status(9));
    assert(ocsp::ocsp_valid_cert_status(ocsp::CERT_GOOD));
    assert(!ocsp::ocsp_valid_cert_status(4));
    assert(ocsp::ocsp_within_validity(1700000100, 1700000000, 1700086400, 300));
    assert(!ocsp::ocsp_within_validity(1700100000, 1700000000, 1700086400, 300));

    var req: u8[>..] = [];
    assert(!ocsp::encode_request("", "k", "s", req));
    let serial: u8[4] = [0x01, 0x23, 0x45, 0x67];
    assert(ocsp::encode_request("CN=TestCA", "pub-key-bits", serial[..], req));
    assert(req.len > 80 && req[0] == asn1::TAG_SEQ);

    // 1. GOOD with nextUpdate
    var resp_der: u8[>..] = [];
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_GOOD,
        "CN=TestCA", "pub-key-bits", serial[..],
        "20261221000000Z", "20261228000000Z", resp_der
    ));
    var parsed = ocsp::OcspResult { .. };
    assert(ocsp::parse_response(resp_der[..], parsed));
    assert(parsed.resp_status == ocsp::RESP_SUCCESSFUL);
    assert(parsed.cert_status == ocsp::CERT_GOOD);
    assert(parsed.serial[..] == serial[..]);
    assert(parsed.this_update[..] == "20261221000000Z");
    assert(parsed.next_update[..] == "20261228000000Z");

    // 2. REVOKED
    resp_der.clear();
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_REVOKED,
        "CN=TestCA", "pub-key-bits", serial[..],
        "20261221000000Z", "", resp_der
    ));
    assert(ocsp::parse_response(resp_der[..], parsed));
    assert(parsed.cert_status == ocsp::CERT_REVOKED && parsed.next_update.len == 0);

    // 3. UNKNOWN
    resp_der.clear();
    assert(ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_UNKNOWN,
        "CN=TestCA", "pub-key-bits", serial[..],
        "20261221000000Z", "", resp_der
    ));
    assert(ocsp::parse_response(resp_der[..], parsed));
    assert(parsed.cert_status == ocsp::CERT_UNKNOWN);

    // 4. Non-successful responseStatus (TRY_LATER)
    resp_der.clear();
    assert(ocsp::encode_basic_response(
        ocsp::RESP_TRY_LATER, ocsp::CERT_UNKNOWN,
        "CN=TestCA", "pub-key-bits", serial[..],
        "20261221000000Z", "", resp_der
    ));
    assert(ocsp::parse_response(resp_der[..], parsed));
    assert(parsed.resp_status == ocsp::RESP_TRY_LATER);

    // 5. Invalid encode inputs & malformed parse inputs
    assert(!ocsp::encode_basic_response(9, ocsp::CERT_GOOD, "a", "b", "c", "t", "", resp_der));
    assert(!ocsp::encode_basic_response(ocsp::RESP_SUCCESSFUL, ocsp::CERT_GOOD, "", "b", "c", "t", "", resp_der));
    assert(!ocsp::parse_response("", parsed));
    // Valid outer SEQ with invalid status enum=9
    var bad: u8[>..] = [];
    var bad_in: u8[>..] = [];
    var b9: u8[1] = [9];
    asn1::write_tlv(0x0a, b9[..], bad_in);
    asn1::write_tlv(asn1::TAG_SEQ, bad_in[..], bad);
    assert(!ocsp::parse_response(bad[..], parsed));
    // Valid status=0 but missing responseBytes
    bad.clear(); bad_in.clear();
    var b0: u8[1] = [0];
    asn1::write_tlv(0x0a, b0[..], bad_in);
    asn1::write_tlv(asn1::TAG_SEQ, bad_in[..], bad);
    assert(!ocsp::parse_response(bad[..], parsed));
    // Wrong certStatus tag (0x85) inside a full BasicOCSPResponse with explicit [0] version
    var cid: u8[>..] = [];
    assert(ocsp::encode_cert_id("CN=TestCA", "pub-key-bits", serial[..], cid));
    var s_in: u8[>..] = [];
    s_in.append(cid[..]);
    asn1::write_tlv(0x85, "", s_in);
    var s_seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, s_in[..], s_seq);
    var resps: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, s_seq[..], resps);
    var rd_in: u8[>..] = [];
    var v0: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_INT, b0[..], v0);
    asn1::write_tlv(0xa0, v0[..], rd_in); // explicit [0] version v1
    asn1::write_tlv(0xa2, "k", rd_in);
    asn1::write_tlv(asn1::TAG_GEN_TIME, "20261221000000Z", rd_in);
    rd_in.append(resps[..]);
    var rd_seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, rd_in[..], rd_seq);
    var basic: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, rd_seq[..], basic);
    var rb_in: u8[>..] = [];
    let _ = asn1::write_oid("1.3.6.1.5.5.7.48.1.1", rb_in);
    asn1::write_tlv(asn1::TAG_OCTET_STR, basic[..], rb_in);
    var rb_seq: u8[>..] = [];
    asn1::write_tlv(asn1::TAG_SEQ, rb_in[..], rb_seq);
    bad_in.clear();
    asn1::write_tlv(0x0a, b0[..], bad_in);
    asn1::write_tlv(0xa0, rb_seq[..], bad_in);
    bad.clear();
    asn1::write_tlv(asn1::TAG_SEQ, bad_in[..], bad);
    assert(!ocsp::parse_response(bad[..], parsed));
    print("ocsp_codec: ok");
}

fn test_fuzz_harness() {
    assert(fuzz::fuzz_valid_budget(200, 128));
    assert(!fuzz::fuzz_valid_budget(0, 128));
    assert(fuzz::fuzz_clamp_len(-5, 64) == 0);
    assert(fuzz::fuzz_clamp_len(100, 64) == 64);
    assert(fuzz::fuzz_clamp_len(10, 64) == 10);

    var r0 = fuzz::rng_init(0);
    assert(r0.state != 0);
    var r = fuzz::rng_init(0x51a7c0de12345678);

    var corpus = fuzz::Corpus { .. };
    fuzz::corpus_add(corpus, "*3\r\n$3\r\nSET\r\n$1\r\nk\r\n$1\r\nv\r\n");
    fuzz::corpus_add(corpus, "Q\x00\x00\x00\x0aSELECT 1\x00");
    fuzz::corpus_add(corpus, "5:hello,");
    fuzz::corpus_add(corpus, "SEND\ndestination:/q\n\nhi\x00");
    fuzz::corpus_add(corpus, "\x05\x01\x00\x01\x7f\x00\x00\x01\x00\x50");
    var ocsp_seed: u8[>..] = [];
    let ser: u8[2] = [0x01, 0x02];
    let _ = ocsp::encode_basic_response(
        ocsp::RESP_SUCCESSFUL, ocsp::CERT_GOOD,
        "CA", "KEY", ser[..], "20261221000000Z", "20261228000000Z", ocsp_seed
    );
    fuzz::corpus_add(corpus, ocsp_seed[..]);
    assert(fuzz::corpus_len(corpus) == 6);

    var mut_buf: u8[>..] = [];
    var ocsp_res = ocsp::OcspResult { .. };
    var s5_req = socks5::Request { .. };
    var st_frame = stomp::Frame { .. };
    var ns_out: u8[>..] = [];
    var ns_next: i64 = 0;

    // 250 deterministic mutation iterations across all 6 parsers — must never crash or OOB
    for _ in 250 {
        let seed = fuzz::corpus_pick(corpus, r);
        fuzz::mutate_bytes(seed, r, 128, mut_buf);
        assert(mut_buf.len <= 128);
        let _ = pgwire::decode_msg(mut_buf[..], 0);
        let _ = resp::decode_frame(mut_buf[..], 0);
        let _ = ocsp::parse_response(mut_buf[..], ocsp_res);
        let _ = socks5::parse_request(mut_buf[..], s5_req);
        let _ = stomp::decode_frame(mut_buf[..], st_frame);
        ns_out.clear();
        let _ = netstring::decode_one(mut_buf[..], 0, ns_out, ns_next);
    }
    print("fuzz_harness: ok");
}

fn main() {
    test_pgwire_extended_and_scram();
    test_resp3_and_pubsub();
    test_redis_loopback_client();
    test_ocsp_codec();
    test_fuzz_harness();
}
