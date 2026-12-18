// Production async, SQL, resilience, fenced lease & PKI sample:
// Demonstrates structured `task_scope`, W3C `context`/`trace` + OTLP export,
// `resilience` CircuitBreaker, `sync.lease` Kleppmann fencing tokens,
// `sql` injection-safe binding + ConnPool + TxState, `crypto.pkcs8` CSR,
// and `http.signature` dual-secret webhook rotation.

import std;
import context;
import crypto.pkcs8;
import http.signature;
import resilience;
import sql;
import sync.lease;
import trace;

async fn shard_work(id: i64) -> i64 {
    await yield_now();
    return id * 10 + 1;
}

fn main() {
    // 1. Structured async concurrency
    var w0: i64 = 0;
    var w1: i64 = 0;
    task_scope(shard_work(1), shard_work(2)) { sc =>
        w0 = sc.join(0);
        w1 = sc.join(1);
    }

    // 2. W3C Trace Context + OpenTelemetry SpanBatch
    let tc, ok_tc = context::new_root_trace(true);
    assert(ok_tc);
    var sp = trace::Span { .. };
    let _ = sp.start_span(tc, "tx.apply", 1000)
        .attr_i64("shards", 2)
        .set_status(trace::SPAN_STATUS_OK, "ok")
        .end_span(1850);
    var batch = trace::SpanBatch { .. };
    let _ = batch.batch_init(8);
    assert(batch.record(sp));
    var otlp: u8[>..] = [];
    batch.export_otlp_json("kense-core", otlp);
    assert(find(otlp[..], "\"resourceSpans\"") >= 0);

    // 3. CircuitBreaker + Kleppmann fenced lease
    var cb = resilience::CircuitBreaker { .. };
    let _ = cb.configure(2, 5000, 1).record_failure_at(1000000000).record_failure_at(1010000000);
    assert(cb.allow_at(6500000000));
    let _ = cb.record_success();

    var leases = lease::LeaseTable { .. };
    let _ = leases.init(8);
    let t1 = leases.acquire("shard-1", "node-a", 1000, 100);
    let t2 = leases.acquire("shard-1", "node-b", 1000, 1200);
    assert(t2 > t1 && !leases.release("shard-1", "node-a", t1));

    // 4. SQL injection-safe binding + ConnPool + savepoint TxState
    var params = sql::Params { .. };
    let _ = params.int_val(t2).text_val("node-b's lock");
    var query: u8[>..] = [];
    assert(sql::bind_query("UPDATE shards SET fence = $1, note = $2 WHERE id = 1", params, query));

    var pool = sql::ConnPool { .. };
    let _ = pool.init(4, 2, 10000);
    let conn = pool.acquire(100);
    assert(conn > 0 && pool.release(conn, 200));

    var tx = sql::TxState { .. };
    assert(tx.begin() && tx.savepoint("s1") && tx.commit());

    // 5. Pure-K Ed25519 PKCS#8 + RFC 2986 CSR + rotating webhook HMAC
    var seed: u8[32] = [0; 32];
    for i in 32 { seed[i] = (i * 3 + 5) as! u8; }
    var b = pkcs8::CsrBuilder { .. };
    let _ = b.cn("node-b.kense.io").org("Kense").san_dns("node-b.kense.io");
    var csr_pem: u8[>..] = [];
    assert(b.sign_ed25519_pem(seed[..], csr_pem));
    var csr = pkcs8::ParsedCsr { .. };
    assert(pkcs8::parse_and_verify_csr_pem(csr_pem[..], csr));

    var sig_hdr: u8[>..] = [];
    assert(http_signature::sign_header("prev_key", 1700000100, query[..], sig_hdr));
    var ver = http_signature::Verifier { .. };
    let _ = ver.with_active("next_key").with_previous("prev_key").with_max_skew(300);
    assert(ver.verify(sig_hdr[..], query[..], 1700000120) == http_signature::VERIFY_OK);

    print("async=", w0, ",", w1, " span_ns=", sp.duration_ns(), " fence=", t1, "->", t2);
    print("sql=", query[..]);
    print("csr=", csr.cn[..], " webhook=verified");
}
