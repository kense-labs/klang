# K Production Cookbook

Practical, copy-pasteable recipes for building production services, CLIs, and security-critical systems in **100% pure K** using the standard library (**209 modules**, zero external C/C++ dependencies).

Every `klang` example on this page is automatically compiled and executed against the K compiler (`python3 scripts/check_doc_examples.py docs/cookbook.md --run --exe build/k`).

- New to K? Start with the [Tutorial](tutorial.md).
- Looking up syntax or rules? See the [Language Reference](reference.md) and [Specification](k_spec.md).
- Need full API listings? See the [Standard Library Guide](stdlib.md).

---

## 1. HTTP/1.1 Server with Fluent Responses, Routing, CORS, Caching & Graceful Shutdown

Combine `http.server`, `http.router`, `http.cors`, `http.cache`, and `sync::CancelToken` for a zero-dependency HTTP server with request-smuggling protection and clean shutdown:

```klang
import std;
import http.server;
import http.router;
import http.cors;
import http.cache;
import net;
import sync;

fn main() {
    // 1. Configure CORS policy and Cache-Control header using fluent UFCS chaining
    var cors = cors::CorsPolicy { .. };
    let _ = cors.reset()
        .origin("https://app.kense.io")
        .method("GET")
        .header("Authorization")
        .max_age(600);
    assert(cors.is_valid());

    var cc = http_cache::CacheControl { .. };
    let _ = cc.set_public().set_max_age(60).set_s_maxage(300).set_swr(30);
    var cc_hdr: u8[>..] = [];
    cc.format_header(cc_hdr);

    // 2. Register routes with typed path parameters
    var r = router::Router { .. };
    router::add(r, "GET", "/v1/items/:id", 1);

    // 3. Start loopback listener and serve one connection cleanly
    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    defer net::close(lst);
    let port = net::local_port(lst);

    let cli = net::connect_tcp("127.0.0.1", port, 2000);
    assert(cli > 0);
    defer net::close(cli);
    assert(net::write_all(cli, "GET /v1/items/42 HTTP/1.1\r\nHost: localhost\r\nOrigin: https://app.kense.io\r\nConnection: close\r\n\r\n"));

    var stop = sync::cancel_token_new();
    defer sync::cancel_token_release(stop);
    let cfg = http_server::ServerConfig { max_conns: 1, accept_poll_ms: 20, .. };
    var stats = http_server::ServerStats { .. };

    assert(http_server::serve_listener(lst, stop, cfg, stats) { req, resp =>
        var params = router::Params { .. };
        var allow: u8[>..] = [];
        let status, hid = router::dispatch(r, req.method[..], req.path[..], params, allow);
        if status == 200 && hid == 1 {
            var item_id: u8[>..] = [];
            let _ = router::param_get(params, "id", item_id);
            var body: u8[>..] = [];
            format(body, "{\"id\":\"", item_id[..], "\"}");
            let _ = resp.set_status(200)
                .header("Cache-Control", cc_hdr[..])
                .header("Access-Control-Allow-Origin", "https://app.kense.io")
                .json(200, body[..]);
        } else {
            let _ = resp.text(404, "not found");
        }
    });
    assert(stats.accepted == 1 && stats.requests == 1);

    var raw: u8[>..] = [];
    loop {
        let n = net::read(cli, raw, 4096);
        if n <= 0 { break; }
    }
    assert(http_server::contains_ci(raw[..], "{\"id\":\"42\"}"));
    assert(http_server::contains_ci(raw[..], "max-age=60, s-maxage=300"));
    print("http_recipe ok");
}
```

### Pure-K Async RFC 8446 TLS 1.3 HTTPS Framing

For zero-OpenSSL HTTPS across macOS, Linux, and Windows, pair `tls::server_handshake_async` with `http_server::tls13_read_frame` and `http_server::tls13_write_wire` inside `task_scope`. See [samples/33_http_api_server.k](../samples/33_http_api_server.k) for the full HTTP/1.1 API sample and `test/stdlib/stdlib_ga_m10.k` in the repository for the complete loopback TLS 1.3 server and client.

---

## 2. Structured Concurrency, Cascading Context & OTLP Tracing

Propagate deadlines, cancellation, W3C `traceparent`/`tracestate`, and OpenTelemetry spans across structured `task_scope` tasks without leaking background work:

```klang
import std;
import context;
import trace;

async fn compute_part(x: i64) -> i64 {
    await yield_now();
    return x * x;
}

fn main() {
    // 1. Run concurrent tasks in a structured scope (all tasks finish before scope exits)
    var a: i64 = 0;
    var b: i64 = 0;
    task_scope(compute_part(6), compute_part(7)) { sc =>
        a = sc.join(0);
        b = sc.join(1);
    }
    assert(a == 36 && b == 49);

    // 2. Cascading Context cancellation + W3C traceparent / tracestate
    var root = context::Context { .. };
    context::background(root);
    defer context::free_ctx(root);

    var child = context::Context { .. };
    context::with_timeout(root, 5000, child);
    defer context::free_ctx(child);
    let rem_ms, has_dl = context::remaining_ms(child);
    assert(has_dl && rem_ms > 0 && !context::is_done(child));

    let tc, ok_tc = context::new_root_trace(true);
    assert(ok_tc);
    var ts = trace::TraceState { .. };
    let _ = ts.set("kense", "prod").set("tenant1@edge", "eu-west");
    var ts_hdr: u8[>..] = [];
    assert(ts.format_header(ts_hdr));

    // 3. Record spans and export OTLP/JSON
    var sp = trace::Span { .. };
    let _ = sp.start_span(tc, "order.checkout", 1000)
        .attr_str("http.method", "POST")
        .attr_i64("items.count", 2)
        .attr_bool("cache.hit", false)
        .set_status(trace::SPAN_STATUS_OK, "ok")
        .end_span(2400);
    assert(sp.duration_ns() == 1400);

    var batch = trace::SpanBatch { .. };
    let _ = batch.batch_init(16);
    assert(batch.record(sp));
    var otlp: u8[>..] = [];
    batch.export_otlp_json("checkout-svc", otlp);
    assert(find(otlp[..], "\"resourceSpans\"") >= 0);
    print("trace_recipe ok");
}
```

---

## 3. Fault Tolerance, Bounded Caching & Distributed Fenced Leases

Protect downstream dependencies with `resilience` (`CircuitBreaker`, `RetryBudget`, jittered backoff), coalesce thundering herds with `cache` (`TtlCache` + `Singleflight`), and guard distributed writes with Kleppmann fencing tokens (`sync.lease`):

```klang
import std;
import resilience;
import cache;
import sync.lease;

fn main() {
    // 1. CircuitBreaker + RetryBudget + overflow-safe exponential backoff
    var cb = resilience::CircuitBreaker { .. };
    let _ = cb.configure(2, 5000, 1)
        .record_failure_at(1000 * 1000000)
        .record_failure_at(1010 * 1000000);
    assert(cb.state_at(2000 * 1000000) == resilience::CB_OPEN);
    assert(!cb.allow_at(2000 * 1000000));
    assert(cb.allow_at(6500 * 1000000)); // Half-Open probe after 5000ms cooldown
    let _ = cb.record_success();
    assert(cb.state() == resilience::CB_CLOSED);

    let delay = resilience::backoff_delay_ms(100, 5000, 3, 0);
    assert(delay == 800);

    // 2. Bounded TTL/LRU cache
    var c = cache::TtlCache { .. };
    let _ = c.init(64, 65536).set("user:42", "alice", 60000);
    var hit: u8[>..] = [];
    assert(c.get("user:42", hit) && hit[..] == "alice");

    // 3. Kleppmann fenced lease prevents stale holders from overwriting or releasing
    var leases = lease::LeaseTable { .. };
    let _ = leases.init(16);
    let tok1 = leases.acquire("shard-0", "worker-a", 1000, 100);
    assert(tok1 > 0 && leases.verify("shard-0", "worker-a", tok1, 500));

    // After lease expires at t=1100, worker-b takes over with strictly higher fencing token
    let tok2 = leases.acquire("shard-0", "worker-b", 1000, 1100);
    assert(tok2 > tok1);
    assert(!leases.verify("shard-0", "worker-a", tok1, 1200));
    assert(!leases.release("shard-0", "worker-a", tok1)); // stale release blocked
    assert(leases.release("shard-0", "worker-b", tok2));
    print("resilience_recipe ok");
}
```

---

## 4. SQL Parameters, Injection-Safe Binding, Connection Pool & Savepoints

Use `sql` for typed parameter binding (`$1..$N` and `?`), LIFO connection pooling with idle reclamation, and strict LIFO nested savepoint tracking:

```klang
import std;
import sql;

fn main() {
    // 1. Fluent typed parameters & injection-safe query binding
    var params = sql::Params { .. };
    let _ = params.int_val(42).text_val("O'Brien'; DROP TABLE users;--").bool_val(true);

    var rendered: u8[>..] = [];
    assert(sql::bind_query("SELECT id, name FROM users WHERE id = $1 AND name = $2 AND active = $3", params, rendered));
    assert(rendered[..] == "SELECT id, name FROM users WHERE id = 42 AND name = 'O''Brien''; DROP TABLE users;--' AND active = TRUE");

    // 2. Bounded LIFO connection pool
    var pool = sql::ConnPool { .. };
    let _ = pool.init(4, 2, 30000);
    let c1 = pool.acquire(1000);
    assert(c1 > 0 && pool.in_use_count() == 1);
    assert(pool.release(c1, 1500) && pool.idle_count() == 1);
    assert(pool.acquire(2000) == c1); // LIFO reuse
    assert(pool.release(c1, 2500));
    pool.close();

    // 3. Strict LIFO transaction & savepoint state machine
    var tx = sql::TxState { .. };
    assert(tx.begin() && tx.savepoint("sp_order") && tx.savepoint("sp_item"));
    assert(tx.rollback_to("sp_order") && tx.depth() == 1);
    assert(tx.commit() && tx.status() == sql::TX_COMMITTED);
    assert(!tx.savepoint("late")); // immutable once committed
    print("sql_recipe ok");
}
```

---

## 5. Pure-K PKI (PKCS#8 / SPKI / RFC 2986 CSR) & Webhook HMAC Rotation

Generate standard OpenSSL-compatible Ed25519 keys and CSRs (`crypto.pkcs8`) and verify rotating HMAC-SHA256 webhook signatures with anti-replay skew checks (`http.signature`):

```klang
import std;
import crypto.ed25519;
import crypto.pkcs8;
import http.signature;

fn main() {
    // 1. Ed25519 PKCS#8 private key + RFC 2986 CSR builder & self-signature verification
    var seed: u8[32] = [0; 32];
    for i in 32 { seed[i] = (i + 1) as! u8; }

    var priv_pem: u8[>..] = [];
    assert(pkcs8::encode_ed25519_private_pem(seed[..], priv_pem));
    var kind: i32 = 0;
    var raw_seed: u8[>..] = [];
    assert(pkcs8::parse_private_pem(priv_pem[..], kind, raw_seed) && raw_seed[..] == seed[..]);

    var builder = pkcs8::CsrBuilder { .. };
    let _ = builder.cn("api.kense.io").org("Kense Labs").san_dns("api.kense.io");
    var csr_pem: u8[>..] = [];
    assert(builder.sign_ed25519_pem(seed[..], csr_pem));

    var csr = pkcs8::ParsedCsr { .. };
    assert(pkcs8::parse_and_verify_csr_pem(csr_pem[..], csr));
    assert(csr.cn[..] == "api.kense.io" && csr.san_count() == 1);

    // 2. Dual-secret zero-downtime webhook HMAC-SHA256 verification
    let payload = "{\"event\":\"invoice.paid\"}";
    var sig_hdr: u8[>..] = [];
    assert(http_signature::sign_header("old_secret", 1700000100, payload, sig_hdr));

    var verifier = http_signature::Verifier { .. };
    let _ = verifier.with_active("new_secret")
        .with_previous("old_secret")
        .with_max_skew(300);
    assert(verifier.verify(sig_hdr[..], payload, 1700000150) == http_signature::VERIFY_OK);
    assert(verifier.verify(sig_hdr[..], payload, 1700001000) == http_signature::VERIFY_SKEW_EXCEEDED);
    print("security_recipe ok");
}
```

---

## 6. Zero-Cost Functional Combinators, Streaming JSON & Atomic JSON Patch

Process slices with zero heap allocations (`functional`), stream arbitrarily large JSON in O(1) memory (`json.stream`), and apply atomic RFC 6902 patches (`json.patch`):

```klang
import std;
import functional;
import json.stream;
import json.patch;

fn main() {
    // 1. Monomorphized zero-allocation slice pipelines
    let nums: i64[6] = [1, 2, 3, 4, 5, 6];
    let sum = functional::fold(nums[..], 0) { acc, x => acc + x };
    assert(sum == 21);

    var evens: i64[>..] = [];
    var odds: i64[>..] = [];
    functional::partition_into(nums[..], evens, odds) { x => x % 2 == 0 };
    assert(evens.len == 3 && odds.len == 3);

    // 2. O(1)-memory pull JSON tokenizer
    let doc = "{\"service\":\"gateway\",\"replicas\":3}";
    var rdr = json_stream::reader_new();
    var tokens: i64 = 0;
    loop {
        let tok = json_stream::next_token(rdr, doc);
        if tok.kind == json_stream::TOK_EOF { break; }
        assert(tok.kind != json_stream::TOK_ERROR);
        tokens += 1;
    }
    assert(tokens == 6);

    // 3. Atomic RFC 6902 JSON Patch (all-or-nothing)
    let ops = "[{\"op\":\"replace\",\"path\":\"/replicas\",\"value\":5},{\"op\":\"add\",\"path\":\"/canary\",\"value\":true}]";
    var patched: u8[>..] = [];
    assert(json_patch::apply_patch(doc, ops, patched, 32));
    assert(find(patched[..], "\"replicas\":5") >= 0 && find(patched[..], "\"canary\":true") >= 0);
    print("data_recipe ok");
}
```

---

## 7. CLI Parsing, Structured Errors, Resource Cleanup & Unit Tests

Build ergonomic CLIs with `cli`, structured error chains with `errors`, deterministic cleanup via `defer` / `errdefer`, and built-in test suites with `testing`:

```klang
import std;
import cli;
import errors;
import testing;

fn open_resource(fail_midway: bool, cleaned: bool&) -> bool {
    errdefer { cleaned = true; }
    if fail_midway { return false from open_resource; }
    return true;
}

fn main() {
    // 1. CLI flag parsing
    var spec = cli::Spec { .. };
    let f_port = cli::add_i64(spec, "port", 'p', 3000, "listen port");
    let f_verb = cli::add_bool(spec, "verbose", 'v', false, "enable verbose logs");
    var args = cli::Args { .. };
    cli::args_push(args, "--port=8080");
    cli::args_push(args, "-v");
    cli::args_push(args, "serve");
    var parsed = cli::Parsed { .. };
    assert(cli::parse(spec, args, parsed));
    assert(cli::get_i64(parsed, f_port) == 8080 && cli::get_bool(parsed, f_verb));
    assert(cli::pos_count(parsed) == 1 && cli::pos_at(parsed, 0) == "serve");

    // 2. Structured Error chain with HTTP/gRPC status mapping
    var err = errors::Error { .. };
    let _ = err.set(errors::DEADLINE, "postgres.query", "deadline exceeded")
        .wrap("order.create", "could not persist order");
    assert(err.has_code(errors::DEADLINE) && err.retryable() && err.http_code() == 504);

    // 3. errdefer runs only on error-unwind (`return ... from` or `exception::throw`)
    var cleaned = false;
    assert(!open_resource(true, cleaned) && cleaned);
    var ok_cleaned = false;
    assert(open_resource(false, ok_cleaned) && !ok_cleaned);

    // 4. Built-in testing Suite
    var suite = testing::Suite { .. };
    assert(testing::expect_eq_i64(suite, err.http_code(), 504, "http timeout maps to 504"));
    assert(suite.failed == 0 && suite.passed == 1);
    print("cli_recipe ok");
}
```

---

## 8. Project Workflow (`k.kcl`), Offline Builds & KStudio IDE

Scaffold a project, lock dependencies, run declarative tasks, check formatting, and develop in **[KStudio](https://github.com/kense-labs/kstudio)**:

```sh
# 1. Create a new project with a k.kcl manifest
k new order-service && cd order-service

# 2. Add a Git dependency and lock its SHA-256 digest
k add kense-labs/k-io-buffer && k lock

# 3. Vendor dependencies for air-gapped CI builds
k vendor && k build --locked --offline

# 4. Run tests, format check, and environment diagnostics
k test && k format --check . && k doctor
```

Example `k.kcl` manifest:

```kcl
package "order-service" {
    version = "0.1.0"
    entry = "src/main.k"
}

task "ci" {
    run = "k format --check . && k test && k build -O2"
}
```

For desktop development with built-in `.k` and `.kcl` highlighting, diagnostics, `k lsp`, and `k dap`, install **[KStudio](https://github.com/kense-labs/kstudio/releases/latest)** or see [Editors & LSP](editors.md).

---

## 9. Zero-Trust Payment Service: Secrets, ABAC Policy, Idempotency, Audit Log, SLO & Health Probes

Combine six formally verified enterprise stdlib modules (`security.secret`, `security.policy`, `http.idempotency`, `diag.audit`, `diag.slo`, and `http.health`) into a zero-dependency payment/control-plane guard:

```klang
import std;
import security.secret;
import security.policy;
import http.idempotency;
import http.health;
import diag.audit;
import diag.slo;

fn main() {
    // 1. Zero-leak secret & bounded log redaction (proved <= 25% visible)
    var api_key = secret::SecretBuf { .. };
    assert(secret::init(api_key, "sk_live_enterprise_9988", 1));
    var masked: u8[>..] = [];
    secret::redact(api_key, masked, 4);
    assert(masked[..] == "sk_l***[23B]");

    // 2. Zero-Trust ABAC policy (deny-overrides-allow proved in k verify)
    var pol = policy::Engine { .. };
    assert(policy::add_rule(pol, policy::Rule {
        effect: policy::EFFECT_ALLOW, tenant_id: 7, action_id: 1, max_risk: 60, require_mfa: true,
    }));
    assert(policy::add_rule(pol, policy::Rule {
        effect: policy::EFFECT_DENY, tenant_id: -1, action_id: -1, max_risk: 50,
    }));
    let req = policy::RequestCtx { tenant_id: 7, action_id: 1, risk_score: 15, hour_utc: 14, mfa_ok: true };
    assert(policy::is_allowed(pol, req));

    // 3. Payment Idempotency-Key store + replay protection
    var idem = idempotency::Store { .. };
    var cstatus: i32 = 0;
    var cbody: u8[>..] = [];
    assert(idempotency::begin(idem, "order-42", "{\"cents\":5000}", 1700000000, 3600, cstatus, cbody) == idempotency::STATE_MISS);
    assert(idempotency::complete(idem, "order-42", 201, "{\"tx\":\"ok\"}"));
    assert(idempotency::begin(idem, "order-42", "{\"cents\":5000}", 1700000010, 3600, cstatus, cbody) == idempotency::STATE_COMPLETED);
    assert(cstatus == 201 && cbody[..] == "{\"tx\":\"ok\"}");

    // 4. Tamper-evident SHA-256 audit log + SRE SLO tracker + K8s health probe
    var alog = audit::AuditLog { .. };
    assert(audit::append(alog, 1700000000, "svc-pay", "charge", "order-42") == 1);
    assert(audit::verify_chain(alog));

    var tracker = slo::init(9990); // 99.90% SLO
    slo::record_good(tracker, 999);
    slo::record_bad(tracker, 1);
    assert(slo::evaluate_alert(tracker) == slo::ALERT_NONE);

    var hreg = health::Registry { .. };
    assert(health::set_check(hreg, "postgres", health::STATUS_UP, "ok"));
    assert(health::set_check(hreg, "redis", health::STATUS_UP, "ok"));
    assert(health::http_status(hreg, true) == 200);

    secret::wipe(api_key);
    print("enterprise_ga_recipe ok");
}
```

---

## 10. Supply-Chain CycloneDX SBOM, OpenTelemetry OTLP Tracing & MySQL 8 Wire Framing

Emit a CycloneDX 1.5 SBOM with validated SHA-256 digests (`diag.sbom`), export OpenTelemetry OTLP/JSON distributed spans (`diag.span`), and compute MySQL 8 `caching_sha2_password` scrambles (`net.mysql`) with zero external dependencies:

```klang
import std;
import diag.sbom;
import diag.span;
import net.mysql;

fn main() {
    // 1. CycloneDX 1.5 SBOM with verified 64-hex SHA-256 digests
    var bom = sbom::Bom { .. };
    assert(sbom::init(bom, "billing-api", "0.9.1"));
    let digest = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    assert(sbom::add_component(bom, "k-io-buffer", "1.0.0", "pkg:github/kense-labs/k-io-buffer@1.0.0", digest));
    var sbom_json: u8[>..] = [];
    sbom::to_cyclonedx_json(bom, sbom_json);
    assert(sbom::component_count(bom) == 1 && sbom_json.len > 120);

    // 2. OpenTelemetry OTLP/JSON distributed tracing spans
    var traces = span::SpanLog { .. };
    assert(span::init(traces, "billing-api"));
    let tid = "4bf92f3577b34da6a3ce929d0e0e4736";
    assert(span::record_span(traces, tid, "00f067aa0ba902b7", "", "HTTP POST /charge", 1000, 9500, span::STATUS_OK));
    assert(span::record_span(traces, tid, "b7ad6b7169203331", "00f067aa0ba902b7", "mysql.query", 2000, 6500, span::STATUS_OK));
    var otlp: u8[>..] = [];
    span::export_otlp_json(traces, otlp);
    assert(span::span_count(traces) == 2 && otlp.len > 200);

    // 3. MySQL 8 `caching_sha2_password` scramble + COM_QUERY wire framing
    var scramble: u8[>..] = [];
    assert(mysql::caching_sha2_scramble("db-pass", "12345678abcdefghijkl", scramble) && scramble.len == 32);
    var pkt: u8[>..] = [];
    assert(mysql::encode_cmd(mysql::CMD_QUERY, "SELECT 1", pkt));
    let decoded = mysql::decode_packet(pkt[..], 0);
    assert(decoded.ok && decoded.payload_len == 9);
    print("sbom_otlp_mysql_recipe ok");
}
```

---

## 11. SLSA Ed25519 Signed Attestation, Bounded Retry Backoff & Crash-Safe WAL KV Store

Sign and verify SLSA provenance envelopes with Ed25519 (`security.attest`), schedule bounded jittered retries proved overflow-free in `k verify` (`sync.backoff`), and persist keys in a CRC-32C WAL engine with torn-tail crash recovery and compaction (`storage.kv_store`):

```klang
import std;
import crypto.ed25519;
import security.attest;
import sync.backoff;
import storage.kv_store;

fn main() {
    // 1. SLSA Ed25519 signed release attestation
    var seed: u8[32] = [0; 32];
    for i in 32 { seed[i] = (i + 7) as! u8; }
    var pub: u8[32] = [0; 32];
    assert(ed25519::public_key(seed[..], pub[..]));
    let sha = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    var env = attest::Envelope { .. };
    assert(attest::sign_artifact(seed[..], "k-darwin-arm64", "0.9.1", sha, "github-actions", 1700000000, env));
    assert(attest::verify_artifact(pub[..], env));

    // 2. Bounded exponential backoff with formally verified [base, max] jitter
    var bo = backoff::init(50, 400, 4, 99);
    for _ in 4 {
        let delay = backoff::next_delay_ms(bo);
        assert(50 <= delay && delay <= 400);
    }
    assert(backoff::exhausted(bo));

    // 3. Crash-safe WAL-backed KV store + torn-tail recovery + compaction
    var db = kv_store::KvStore { .. };
    assert(kv_store::put(db, "cfg:mode", "strict"));
    assert(kv_store::put(db, "cfg:tmp", "drop"));
    assert(kv_store::del(db, "cfg:tmp"));
    var crashed: u8[>..] = [];
    crashed.append(db.wal_buf[..]);
    crashed.append("\xde\xad\xbe"); // simulated torn power-loss tail
    var rec = kv_store::KvStore { .. };
    assert(kv_store::recover_from_wal(rec, crashed[..]) == 3);
    assert(kv_store::compact_wal(rec) == 1);
    var val: u8[>..] = [];
    assert(kv_store::get(rec, "cfg:mode", val) && val[..] == "strict");
    print("attest_backoff_kv_recipe ok");
}
```

---

## 12. Anti-Replay Webhooks, Bounded Connection Pool & Worker Liveness Watchdog

Sign and verify HMAC-SHA256 webhook headers with strict replay windows (`http.webhook`), manage bounded connection pool slots under formally proved conservation invariants (`net.pool_mgr`), and detect stalled background workers with a liveness watchdog (`diag.watchdog`):

```klang
import std;
import http.webhook;
import net.pool_mgr;
import diag.watchdog;

fn main() {
    // 1. HMAC-SHA256 webhook signing + constant-time anti-replay verification
    var sig_hdr: u8[>..] = [];
    let body = "{\"event\":\"payout.settled\",\"amount\":2500}";
    assert(webhook::sign_header("whsec_live_key", 1700000100, body, sig_hdr));
    assert(webhook::verify_header("whsec_live_key", sig_hdr[..], body, 1700000200, 300));
    assert(!webhook::verify_header("whsec_live_key", sig_hdr[..], body, 1700000900, 300)); // replay expired

    // 2. Bounded connection pool conservation (`active + idle <= max_conns` proved)
    var pool = pool_mgr::init(16, 8);
    assert(pool_mgr::try_acquire(pool) == 2); // open new conn
    assert(pool_mgr::release(pool, true));    // park in idle
    assert(pool_mgr::try_acquire(pool) == 1); // reuse idle conn
    assert(pool_mgr::utilization_bps(pool) == 625);

    // 3. Worker liveness watchdog detecting stalled background loops
    var wd = watchdog::Watchdog { .. };
    assert(watchdog::register(wd, "pg-writer", 5000, 10000));
    assert(watchdog::register(wd, "webhook-worker", 2000, 10000));
    assert(watchdog::heartbeat(wd, "pg-writer", 13000));
    assert(watchdog::expired_count(wd, 13000) == 1); // webhook-worker stalled (> 12000)
    print("webhook_pool_watchdog_recipe ok");
}
```

---

## 13. Modular Formal Proofs (`proof fn`, `prove ... by`, `opaque` / `reveal`, `broadcast` & `int` / `nat`)

Structure zero-dependency formal proofs with reusable inductive `proof fn` lemmas, isolated `prove(P) by { ... }` blocks, `opaque spec fn` + `reveal(f)`, scoped `broadcast use`, and unbounded mathematical `int` / `nat` types — all erased with zero runtime cost:

```klang
import std;

opaque spec fn scaled_quota(units: nat) -> int {
    return units * 8 + 16;
}

broadcast proof fn lemma_quota_pos(units: nat)
    ensures pos: scaled_quota(units) >= 16
{
    reveal(scaled_quota);
}

recursive proof fn lemma_nat_sum_ge(a: nat, b: nat)
    decreases b
    ensures ge_a: a + b >= a
{
    if b > 0 { lemma_nat_sum_ge(a, b - 1); }
}

fn reserve_quota(base: i64, extra: i64) -> i64
    requires 0 <= base && base <= 1000 && 0 <= extra && extra <= 1000
    ensures ok: result >= base && scaled_quota(result as nat) >= 16
{
    ghost {
        lemma_nat_sum_ge(base as nat, extra as nat);
        prove(scaled_quota(base as nat) == (base as int) * 8 + 16) by {
            reveal(scaled_quota);
        }
        broadcast use lemma_quota_pos;
    }
    return base + extra;
}

fn main() {
    assert(reserve_quota(12, 30) == 42);
    print("modular_proofs_recipe ok");
}
```

---

## 14. Bit-Vector Isolation (`by(bit_vector)`), `by(compute)`, `Seq`/`Map` View Refinement & Coverage-Guided Fuzzing

Combine zero-dependency `prove(...) by(compute);` and `prove(...) by(bit_vector);` tactics with specification-only `Seq<T>` / `Map<K, V>` refinement proofs (`spec fn view`) and AFL-style coverage-guided edge-bitmap fuzzing (`diag.fuzz`) — zero runtime overhead for all proof constructs:

```klang
import std;
import diag.fuzz;

struct SlotModel {
    used: i64 = 0,
    cap:  i64 = 16,
}

spec fn view(m: SlotModel) -> int {
    return m.cap - m.used;
}

spec fn step_alloc(m: SlotModel) -> SlotModel {
    return SlotModel { used: m.used + 1, cap: m.cap };
}

recursive spec fn fact_spec(n: int) -> int {
    if n <= 1 { return 1; }
    return n * fact_spec(n - 1);
}

proof fn refinement_and_tactics(s: Seq<int>, m: Map<int, int>, sm: SlotModel, k: int, v: int)
    requires 0 <= sm.used && sm.used < sm.cap && sm.cap <= 1024
    ensures compute_ok: fact_spec(5) == 120
    ensures seq_ok: seq_len(seq_push(s, v)) == seq_len(s) + 1 && seq_pop(seq_push(s, v)) == s
    ensures map_ok: map_contains(map_put(m, k, v), k) && map_get(map_put(m, k, v), k) == v
    ensures view_ok: step_alloc(sm).view() == sm.view() - 1
{
    prove(fact_spec(5) == 120) by(compute);
}

fn edge_bucket_idx(prev_loc: u32, cur_loc: u32) -> i64
    ensures in_bounds: 0 <= result && result < 4096
{
    let slot = ((prev_loc >> 1) ^ cur_loc) & 4095;
    ghost {
        prove((((prev_loc >> 1) ^ cur_loc) & 4095) <= 4095) by(bit_vector);
    }
    return slot;
}

fn main() {
    var em = fuzz::EdgeMap {};
    fuzz::edge_map_clear(em);
    let slot = edge_bucket_idx(12, 34);
    assert(slot == fuzz::fuzz_edge_slot(12, 34));
    em.prev_loc = 12;
    fuzz::edge_record(em, 34);
    assert(fuzz::edge_covered_count(em) == 1);
    print("bv_seq_map_fuzz_recipe ok");
}
```
