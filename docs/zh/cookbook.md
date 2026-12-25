# K 语言生产实战手册（Cookbook）

面向真实工程场景的可直接复制运行方案集：基于 **100% 纯 K 标准库（210 个模块，零外部 C/C++ 依赖）** 构建高并发服务、CLI 工具与安全基础设施。

本页每一段 `klang` 代码块均通过编译器自动编译并执行校验（`python3 scripts/check_doc_examples.py docs/zh/cookbook.md --run --exe build/k`）。

- 刚开始学习 K？先读 [零基础入门教程](tutorial.md) 或 [10 分钟快速上手](quickstart.md)。
- 查阅语法与语义细节？见 [语言参考手册](reference.md) 与 [形式化语言规范](k_spec.md)。
- 检索完整标准库 API？见 [标准库指南](stdlib.md)。

---

## 1. HTTP/1.1 服务端：链式响应、路由、CORS、缓存与优雅停机

组合 `http.server`、`http.router`、`http.cors`、`http.cache` 与 `sync::CancelToken`，构建防请求走私、支持优雅停机的零依赖 HTTP 服务：

```klang
import std;
import http.server;
import http.router;
import http.cors;
import http.cache;
import net;
import sync;

fn main() {
    // 1. 使用 UFCS 链式调用配置 CORS 策略与 Cache-Control 响应头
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

    // 2. 注册带路径参数的路由
    var r = router::Router { .. };
    router::add(r, "GET", "/v1/items/:id", 1);

    // 3. 启动本地回环监听并处理一个连接后优雅退出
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

### 纯 K 异步 RFC 8446 TLS 1.3 HTTPS 服务

如需跨 macOS / Linux / Windows 零 OpenSSL 依赖的原生 HTTPS，可在 `task_scope` 内将 `tls::server_handshake_async` 与 `http_server::tls13_read_frame`、`http_server::tls13_write_wire` 串联。完整 HTTP/1.1 API 示例见 [samples/33_http_api_server.k](../../samples/33_http_api_server.k)，完整 TLS 1.3 服务端/客户端回环用例见仓库内 `test/stdlib/stdlib_ga_m10.k`。

---

## 2. 结构化异步并发、级联 Context 与 OTLP 链路追踪

在 `task_scope` 结构化并发作用域中运行异步任务，结合 `context` 传播截止时间/级联取消与 W3C `traceparent`，并用 `trace` 导出 OTLP/JSON Span：

```klang
import std;
import context;
import trace;

async fn compute_part(x: i64) -> i64 {
    await yield_now();
    return x * x;
}

fn main() {
    // 1. 结构化并发：作用域退出前保证所有子任务收敛，无泄漏孤儿任务
    var a: i64 = 0;
    var b: i64 = 0;
    task_scope(compute_part(6), compute_part(7)) { sc =>
        a = sc.join(0);
        b = sc.join(1);
    }
    assert(a == 36 && b == 49);

    // 2. 级联 Context 超时控制 + W3C traceparent / tracestate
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

    // 3. 记录 Span 并导出 OTLP/JSON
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

## 3. 服务容错、有界缓存与分布式围栏租约

使用 `resilience`（熔断器 + 重试预算 + 防溢出指数退避）、`cache`（有界 TTL/LRU 缓存）与 `sync.lease`（Kleppmann 单调围栏令牌租约）构建高可用服务：

```klang
import std;
import resilience;
import cache;
import sync.lease;

fn main() {
    // 1. 熔断器 FSM 与防溢出指数退避
    var cb = resilience::CircuitBreaker { .. };
    let _ = cb.configure(2, 5000, 1)
        .record_failure_at(1000 * 1000000)
        .record_failure_at(1010 * 1000000);
    assert(cb.state_at(2000 * 1000000) == resilience::CB_OPEN);
    assert(!cb.allow_at(2000 * 1000000));
    assert(cb.allow_at(6500 * 1000000)); // 冷却结束进入 Half-Open 探活
    let _ = cb.record_success();
    assert(cb.state() == resilience::CB_CLOSED);

    let delay = resilience::backoff_delay_ms(100, 5000, 3, 0);
    assert(delay == 800);

    // 2. 有界 TTL/LRU 缓存
    var c = cache::TtlCache { .. };
    let _ = c.init(64, 65536).set("user:42", "alice", 60000);
    var hit: u8[>..] = [];
    assert(c.get("user:42", hit) && hit[..] == "alice");

    // 3. Kleppmann 围栏令牌租约：阻止过期持有者误释放或覆盖写入
    var leases = lease::LeaseTable { .. };
    let _ = leases.init(16);
    let tok1 = leases.acquire("shard-0", "worker-a", 1000, 100);
    assert(tok1 > 0 && leases.verify("shard-0", "worker-a", tok1, 500));

    let tok2 = leases.acquire("shard-0", "worker-b", 1000, 1100);
    assert(tok2 > tok1);
    assert(!leases.verify("shard-0", "worker-a", tok1, 1200));
    assert(!leases.release("shard-0", "worker-a", tok1)); // 陈旧释放被拦截
    assert(leases.release("shard-0", "worker-b", tok2));
    print("resilience_recipe ok");
}
```

---

## 4. SQL 防注入参数绑定、连接池与嵌套保存点事务

使用 `sql` 完成类型化参数绑定（`$1..$N` 与 `?`）、有界 LIFO 连接池调度与严格 LIFO 嵌套保存点状态机管理：

```klang
import std;
import sql;

fn main() {
    // 1. 链式类型化参数构造与防注入绑定
    var params = sql::Params { .. };
    let _ = params.int_val(42).text_val("O'Brien'; DROP TABLE users;--").bool_val(true);

    var rendered: u8[>..] = [];
    assert(sql::bind_query("SELECT id, name FROM users WHERE id = $1 AND name = $2 AND active = $3", params, rendered));
    assert(rendered[..] == "SELECT id, name FROM users WHERE id = 42 AND name = 'O''Brien''; DROP TABLE users;--' AND active = TRUE");

    // 2. 有界 LIFO 连接池
    var pool = sql::ConnPool { .. };
    let _ = pool.init(4, 2, 30000);
    let c1 = pool.acquire(1000);
    assert(c1 > 0 && pool.in_use_count() == 1);
    assert(pool.release(c1, 1500) && pool.idle_count() == 1);
    assert(pool.acquire(2000) == c1); // LIFO 优先复用热连接
    assert(pool.release(c1, 2500));
    pool.close();

    // 3. 严格 LIFO 事务与保存点跟踪
    var tx = sql::TxState { .. };
    assert(tx.begin() && tx.savepoint("sp_order") && tx.savepoint("sp_item"));
    assert(tx.rollback_to("sp_order") && tx.depth() == 1);
    assert(tx.commit() && tx.status() == sql::TX_COMMITTED);
    assert(!tx.savepoint("late")); // 提交后终态不可重开
    print("sql_recipe ok");
}
```

---

## 5. 纯 K PKI（PKCS#8 / SPKI / CSR）与 Webhook 双密钥轮换验签

使用 `crypto.pkcs8` 生成与 OpenSSL 字节级兼容的 Ed25519 私钥和 RFC 2986 CSR，使用 `http.signature` 完成防重放、零停机双密钥 Webhook 验签：

```klang
import std;
import crypto.ed25519;
import crypto.pkcs8;
import http.signature;

fn main() {
    // 1. Ed25519 PKCS#8 私钥 + RFC 2986 CSR 链式签发与自签名校验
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

    // 2. 双密钥零停机轮换 Webhook HMAC-SHA256 验签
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

## 6. 零开销函数式切片管道、流式 JSON 与原子 JSON Patch

用 `functional` 零堆分配处理切片，用 `json.stream` 以 $O(1)$ 内存解析超大 JSON，用 `json.patch` 执行全成功/全回滚的 RFC 6902 补丁：

```klang
import std;
import functional;
import json.stream;
import json.patch;

fn main() {
    // 1. 单态化零堆分配切片组合子
    let nums: i64[6] = [1, 2, 3, 4, 5, 6];
    let sum = functional::fold(nums[..], 0) { acc, x => acc + x };
    assert(sum == 21);

    var evens: i64[>..] = [];
    var odds: i64[>..] = [];
    functional::partition_into(nums[..], evens, odds) { x => x % 2 == 0 };
    assert(evens.len == 3 && odds.len == 3);

    // 2. O(1) 内存拉取式 JSON 分词器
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

    // 3. 原子 RFC 6902 JSON Patch
    let ops = "[{\"op\":\"replace\",\"path\":\"/replicas\",\"value\":5},{\"op\":\"add\",\"path\":\"/canary\",\"value\":true}]";
    var patched: u8[>..] = [];
    assert(json_patch::apply_patch(doc, ops, patched, 32));
    assert(find(patched[..], "\"replicas\":5") >= 0 && find(patched[..], "\"canary\":true") >= 0);
    print("data_recipe ok");
}
```

---

## 7. CLI 解析、结构化错误链、资源清理与单元测试

组合 `cli`、`errors`、`errdefer` 与 `testing` 构建可维护的命令行工具：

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
    // 1. CLI 参数解析
    var spec = cli::Spec { .. };
    let f_port = cli::add_i64(spec, "port", 'p', 3000, "监听端口");
    let f_verb = cli::add_bool(spec, "verbose", 'v', false, "输出详细日志");
    var args = cli::Args { .. };
    cli::args_push(args, "--port=8080");
    cli::args_push(args, "-v");
    cli::args_push(args, "serve");
    var parsed = cli::Parsed { .. };
    assert(cli::parse(spec, args, parsed));
    assert(cli::get_i64(parsed, f_port) == 8080 && cli::get_bool(parsed, f_verb));
    assert(cli::pos_count(parsed) == 1 && cli::pos_at(parsed, 0) == "serve");

    // 2. 结构化错误链与 HTTP/gRPC 状态码映射
    var err = errors::Error { .. };
    let _ = err.set(errors::DEADLINE, "postgres.query", "deadline exceeded")
        .wrap("order.create", "could not persist order");
    assert(err.has_code(errors::DEADLINE) && err.retryable() && err.http_code() == 504);

    // 3. errdefer 仅在异常展开路径（`return ... from` 或 `exception::throw`）触发清理
    var cleaned = false;
    assert(!open_resource(true, cleaned) && cleaned);
    var ok_cleaned = false;
    assert(open_resource(false, ok_cleaned) && !ok_cleaned);

    // 4. 内置测试套件
    var suite = testing::Suite { .. };
    assert(testing::expect_eq_i64(suite, err.http_code(), 504, "http timeout maps to 504"));
    assert(suite.failed == 0 && suite.passed == 1);
    print("cli_recipe ok");
}
```

---

## 8. 工程化工作流（`k.kcl`）、离线构建与 KStudio IDE

初始化工程、锁定依赖校验和、运行声明式任务并在 **[KStudio](https://github.com/kense-labs/kstudio)** 中开发调试：

```sh
# 1. 创建带 k.kcl 清单的新项目
k new order-service && cd order-service

# 2. 添加 Git 依赖并锁定 SHA-256 摘要
k add kense-labs/k-io-buffer && k lock

# 3. 离线打包依赖，适配无网 CI 环境
k vendor && k build --locked --offline

# 4. 运行测试、格式检查与环境自检
k test && k format --check . && k doctor
```

示例 `k.kcl` 项目清单：

```kcl
package "order-service" {
    version = "0.1.0"
    entry = "src/main.k"
}

task "ci" {
    run = "k format --check . && k test && k build -O2"
}
```

如需内置 `.k` / `.kcl` 语法高亮、诊断补全与 `k lsp` / `k dap` 一体化桌面体验，推荐下载 **[KStudio](https://github.com/kense-labs/kstudio/releases/latest)**，其他编辑器配置见 [编辑器与 LSP 指南](editors.md)。

---

## 9. 零信任支付与云原生服务：密文脱敏、ABAC 策略、幂等键、审计链、SLO 与健康探针

组合 6 个已通过 `k verify` 形式化验证的企业级纯 K 标准库模块（`security.secret`、`security.policy`、`http.idempotency`、`diag.audit`、`diag.slo`、`http.health`），零外部依赖构建金融/控制面服务防线：

```klang
import std;
import security.secret;
import security.policy;
import http.idempotency;
import http.health;
import diag.audit;
import diag.slo;

fn main() {
    // 1. 零泄漏密文与有界脱敏（内置证明器静态证明暴露不超过 25%）
    var api_key = secret::SecretBuf { .. };
    assert(secret::init(api_key, "sk_live_enterprise_9988", 1));
    var masked: u8[>..] = [];
    secret::redact(api_key, masked, 4);
    assert(masked[..] == "sk_l***[23B]");

    // 2. 零信任 ABAC 策略引擎（k verify 证明 DENY 恒覆盖 ALLOW）
    var pol = policy::Engine { .. };
    assert(policy::add_rule(pol, policy::Rule {
        effect: policy::EFFECT_ALLOW, tenant_id: 7, action_id: 1, max_risk: 60, require_mfa: true,
    }));
    assert(policy::add_rule(pol, policy::Rule {
        effect: policy::EFFECT_DENY, tenant_id: -1, action_id: -1, max_risk: 50,
    }));
    let req = policy::RequestCtx { tenant_id: 7, action_id: 1, risk_score: 15, hour_utc: 14, mfa_ok: true };
    assert(policy::is_allowed(pol, req));

    // 3. 支付接口 Idempotency-Key 幂等防重放
    var idem = idempotency::Store { .. };
    var cstatus: i32 = 0;
    var cbody: u8[>..] = [];
    assert(idempotency::begin(idem, "order-42", "{\"cents\":5000}", 1700000000, 3600, cstatus, cbody) == idempotency::STATE_MISS);
    assert(idempotency::complete(idem, "order-42", 201, "{\"tx\":\"ok\"}"));
    assert(idempotency::begin(idem, "order-42", "{\"cents\":5000}", 1700000010, 3600, cstatus, cbody) == idempotency::STATE_COMPLETED);
    assert(cstatus == 201 && cbody[..] == "{\"tx\":\"ok\"}");

    // 4. 防篡改 SHA-256 哈希链审计日志 + SRE SLO 燃烧率 + K8s 健康探针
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

## 10. 供应链 CycloneDX SBOM、OpenTelemetry OTLP 链路追踪与 MySQL 8 线协议

零外部依赖生成带 SHA-256 校验的 CycloneDX 1.5 SBOM（`diag.sbom`）、导出 OpenTelemetry OTLP/JSON 分布式 Span（`diag.span`）并完成 MySQL 8 `caching_sha2_password` 认证摘要与查询组帧（`net.mysql`）：

```klang
import std;
import diag.sbom;
import diag.span;
import net.mysql;

fn main() {
    // 1. CycloneDX 1.5 SBOM（内置证明器验证 64 位十六进制 SHA-256 摘要）
    var bom = sbom::Bom { .. };
    assert(sbom::init(bom, "billing-api", "0.9.1"));
    let digest = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    assert(sbom::add_component(bom, "k-io-buffer", "1.0.0", "pkg:github/kense-labs/k-io-buffer@1.0.0", digest));
    var sbom_json: u8[>..] = [];
    sbom::to_cyclonedx_json(bom, sbom_json);
    assert(sbom::component_count(bom) == 1 && sbom_json.len > 120);

    // 2. OpenTelemetry OTLP/JSON 分布式链路追踪导出
    var traces = span::SpanLog { .. };
    assert(span::init(traces, "billing-api"));
    let tid = "4bf92f3577b34da6a3ce929d0e0e4736";
    assert(span::record_span(traces, tid, "00f067aa0ba902b7", "", "HTTP POST /charge", 1000, 9500, span::STATUS_OK));
    assert(span::record_span(traces, tid, "b7ad6b7169203331", "00f067aa0ba902b7", "mysql.query", 2000, 6500, span::STATUS_OK));
    var otlp: u8[>..] = [];
    span::export_otlp_json(traces, otlp);
    assert(span::span_count(traces) == 2 && otlp.len > 200);

    // 3. MySQL 8 `caching_sha2_password` 摘要与 COM_QUERY 组帧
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

## 11. SLSA Ed25519 签名证明、有界指数退避与崩溃安全 WAL 键值引擎

零外部依赖签发并验证 SLSA Ed25519 制品证明信封（`security.attest`）、调度经 `k verify` 证明严格有界的退避抖动重试（`sync.backoff`），并在 CRC-32C 预写日志 KV 引擎中演练撕裂尾恢复与在线压缩（`storage.kv_store`）：

```klang
import std;
import crypto.ed25519;
import security.attest;
import sync.backoff;
import storage.kv_store;

fn main() {
    // 1. SLSA Ed25519 签名发布证明
    var seed: u8[32] = [0; 32];
    for i in 32 { seed[i] = (i + 7) as! u8; }
    var pub: u8[32] = [0; 32];
    assert(ed25519::public_key(seed[..], pub[..]));
    let sha = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    var env = attest::Envelope { .. };
    assert(attest::sign_artifact(seed[..], "k-darwin-arm64", "0.9.1", sha, "github-actions", 1700000000, env));
    assert(attest::verify_artifact(pub[..], env));

    // 2. 有界指数退避与符号取模证明的 [base, max] 抖动延迟
    var bo = backoff::init(50, 400, 4, 99);
    for _ in 4 {
        let delay = backoff::next_delay_ms(bo);
        assert(50 <= delay && delay <= 400);
    }
    assert(backoff::exhausted(bo));

    // 3. 崩溃安全 WAL 键值存储 + 撕裂尾恢复 + 在线压缩
    var db = kv_store::KvStore { .. };
    assert(kv_store::put(db, "cfg:mode", "strict"));
    assert(kv_store::put(db, "cfg:tmp", "drop"));
    assert(kv_store::del(db, "cfg:tmp"));
    var crashed: u8[>..] = [];
    crashed.append(db.wal_buf[..]);
    crashed.append("\xde\xad\xbe"); // 模拟掉电产生的撕裂尾字节
    var rec = kv_store::KvStore { .. };
    assert(kv_store::recover_from_wal(rec, crashed[..]) == 3);
    assert(kv_store::compact_wal(rec) == 1);
    var val: u8[>..] = [];
    assert(kv_store::get(rec, "cfg:mode", val) && val[..] == "strict");
    print("attest_backoff_kv_recipe ok");
}
```

---

## 12. 防重放 Webhook 签名、有界连接池状态机与工作线程活性看门狗

零外部依赖签发并验签带时间戳防重放窗口的 HMAC-SHA256 Webhook（`http.webhook`）、按 `k verify` 证明守恒的容量上限管理连接池（`net.pool_mgr`），并用活性看门狗实时发现卡死的工作线程（`diag.watchdog`）：

```klang
import std;
import http.webhook;
import net.pool_mgr;
import diag.watchdog;

fn main() {
    // 1. HMAC-SHA256 Webhook 签名 + 恒定时间防重放验签
    var sig_hdr: u8[>..] = [];
    let body = "{\"event\":\"payout.settled\",\"amount\":2500}";
    assert(webhook::sign_header("whsec_live_key", 1700000100, body, sig_hdr));
    assert(webhook::verify_header("whsec_live_key", sig_hdr[..], body, 1700000200, 300));
    assert(!webhook::verify_header("whsec_live_key", sig_hdr[..], body, 1700000900, 300)); // 超出窗口拒绝重放

    // 2. 有界连接池守恒管理（内置证明器验证 active + idle <= max_conns 无溢出）
    var pool = pool_mgr::init(16, 8);
    assert(pool_mgr::try_acquire(pool) == 2); // 分配新连接
    assert(pool_mgr::release(pool, true));    // 归还至空闲池
    assert(pool_mgr::try_acquire(pool) == 1); // 复用空闲连接
    assert(pool_mgr::utilization_bps(pool) == 625);

    // 3. 工作线程活性看门狗检测卡死任务
    var wd = watchdog::Watchdog { .. };
    assert(watchdog::register(wd, "pg-writer", 5000, 10000));
    assert(watchdog::register(wd, "webhook-worker", 2000, 10000));
    assert(watchdog::heartbeat(wd, "pg-writer", 13000));
    assert(watchdog::expired_count(wd, 13000) == 1); // webhook-worker 超时卡死 (> 12000)
    print("webhook_pool_watchdog_recipe ok");
}
```

---

## 13. 模块化形式化证明（`proof fn`、`prove ... by`、`opaque`/`reveal`、`broadcast` 与 `int`/`nat`）

借助零运行时开销的可复用归纳引理 `proof fn`、上下文隔离的 `prove(P) by { ... }`、`opaque spec fn` + `reveal(f)`、作用域内按需触发的 `broadcast use` 以及无界数学整数 `int` / `nat`，在零外部依赖内置证明器上构建清晰可维护的模块化证明：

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

## 14. 位向量隔离证明（`by(bit_vector)`）、`by(compute)`、`Seq`/`Map` 视图精化与覆盖率引导 Fuzz

将零外部依赖的 `prove(...) by(compute);` 与 `prove(...) by(bit_vector);` 策略、纯规约数学集合 `Seq<T>` / `Map<K, V>` 与 `spec fn view` 精化证明，以及 `diag.fuzz` 的 AFL 风格边位图覆盖率引导 Fuzz 结合使用（所有证明规约在编译期完全擦除，零运行时开销）：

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
