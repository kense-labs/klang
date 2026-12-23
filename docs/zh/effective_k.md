# 惯用 K 编程规范与最佳实践（Effective K）

本指南总结编写高性能、内存安全、可维护的生产级 K 语言代码的惯用写法与工程规范。如果你刚接触 K，建议先阅读[零基础交互式教程](tutorial.md)或[10 分钟快速上手](quickstart.md)；如需直接复制运行的完整服务端/安全/CLI 配方，请参阅[生产实战手册（Cookbook）](cookbook.md)。

<details>
<summary>目录</summary>

1. [存储与所有权惯用法](#1-storage-and-ownership-idioms)
2. [UFCS 链式构建器与粘性错误锁存](#2-fluent-ufcs-builders-and-sticky-error-latches)
3. [错误处理机制选型矩阵](#3-choosing-the-right-error-handling-mechanism)
4. [边界检查消除与 `checkfree` 契约](#4-bounds-check-elimination-and-checkfree-contracts)
5. [结构化并发与优雅取消](#5-structured-concurrency-and-graceful-cancellation)
6. [默认安全与生产防护清单](#6-security-and-production-defaults)

</details>

---

<a id="1-storage-and-ownership-idioms"></a>
## 1. 存储与所有权惯用法

K 将可变大小数据存放在地址稳定的数据栈上，并在作用域退出时以 $O(1)$ 时间瞬间回收。为保持热路径零堆分配与高缓存局部性，请遵循以下惯用法：

- **只读入参优先使用 `const u8[:]`（或 `const T[:]`）**：切片视图可零拷贝接收定长数组、可增长数组、内联定界数组（`u8[..N]`）以及字符串字面量。
- **可变输出优先传入调用方拥有的 `out: u8[>..]&`**：在循环中复用同一个 `out` 缓冲区（`out.clear()`）可避免在迭代内持续扩张数据栈。
- **短标签直接用 `u8[..N]` 内联进结构体**：定长结构体内存紧凑、可直接索引与排序，并可按平凡数据整块复制。
- **长生命周期动态对象使用 `slot_pool<T>` / `slice_pool`**：替代已弃用的 `reusable` 关键字，实现确定性的 $O(1)$ 槽位复用。

```klang
import std;
import slot_pool;

struct Tag { name: u8[..16], weight: i32 }

fn append_csv(tags: const Tag[:], out: u8[>..]&) {
    for t, i in tags {
        if i > 0 { out.push(','); }
        format(out, t.name, "=", t.weight);
    }
}

fn main() {
    let tags: Tag[2] = [
        Tag { name: "cpu", weight: 80 },
        Tag { name: "mem", weight: 60 },
    ];
    var buf: u8[>..] = [];
    append_csv(tags, buf);
    print(buf);

    var pool = slot_pool<Tag> {};
    let idx0 = pool.alloc_index(Tag { name: "io", weight: 40 });
    pool.free(idx0);
    let idx1 = pool.alloc_index(Tag { name: "net", weight: 90 });
    print("reused=", idx1 == idx0);
}
```

```
cpu=80,mem=60
reused=true
```

---

<a id="2-fluent-ufcs-builders-and-sticky-error-latches"></a>
## 2. UFCS 链式构建器与粘性错误锁存

K 没有类继承和虚函数表，但原生支持 **统一函数调用语法（UFCS）**：只要自由函数以 `self: T&` 为首个参数并返回 `T&`，即可写成流畅的 `x.step(...)` 链式调用，且编译期完全零开销内联。

对于多步骤构建器（HTTP 响应、SQL 参数表、CLI 规格、PKCS#10 CSR 等），推荐让中间步骤全部返回 `Self&`，并将校验失败记录在**粘性错误标志（`err: bool`）**中，最后在 `.render()` / `.build()` 时统一检查返回 `bool`。这样既保持链式可读性，又不会吞掉任何中间错误。

```klang
import std;

struct RangeQuery {
    table: u8[..32],
    limit: i64,
    offset: i64,
    err: bool,
}

fn from_table(q: RangeQuery&, name: const u8[:]) -> RangeQuery& {
    guard name.len > 0 && name.len <= 32 else { q.err = true; return q; }
    format(q.table, name);
    return q;
}

fn skip(q: RangeQuery&, n: i64) -> RangeQuery& {
    guard n >= 0 else { q.err = true; return q; }
    q.offset = n;
    return q;
}

fn take(q: RangeQuery&, n: i64) -> RangeQuery& {
    guard n > 0 && n <= 1000 else { q.err = true; return q; }
    q.limit = n;
    return q;
}

fn render(q: RangeQuery&, out: u8[>..]&) -> bool {
    guard !q.err && q.table.len > 0 else { return false; }
    format(out, "SELECT * FROM ", q.table, " LIMIT ", q.limit, " OFFSET ", q.offset);
    return true;
}

fn main() {
    var q = RangeQuery { .. };
    var out: u8[>..] = [];
    let ok = q.from_table("events").skip(20).take(50).render(out);
    print("ok=", ok, " sql=", out);

    var bad = RangeQuery { .. };
    out.clear();
    let bad_ok = bad.from_table("events").take(-5).render(out);
    print("bad_ok=", bad_ok);
}
```

```
ok=true sql=SELECT * FROM events LIMIT 50 OFFSET 20
bad_ok=false
```

---

<a id="3-choosing-the-right-error-handling-mechanism"></a>
## 3. 错误处理机制选型矩阵

按调用边界选择最轻量的错误处理机制：

| 机制 | 适用场景 | 关键要点 |
|---|---|---|
| 尾随 `bool`（`-> T, bool`） | 局部解析、查找、I/O 辅助函数 | 零额外开销；配合 `guard ok else { ... }` 扁平早退 |
| 可选值 `T?` + `?.` / `??` | 可空字段访问与配置默认值 | 消除多层 `if` 嵌套 |
| `return ... from outer;` + `errdefer` | 深层解析器或事务步骤直接回退到外层边界 | `defer` 在**每次**退出时执行；`errdefer` **仅**在 `return ... from` 或 `exception::throw` 展开时执行 |
| `errors::Error`（`stdlib/errors.k`） | 需要错误码、可重试判定与调用链上下文的服务/RPC 边界 | 支持流式 `.set(...).wrap(...)`，直接映射 HTTP/gRPC 状态码 |

```klang
import std;
import errors;

struct Config { port: i64? }

fn validate_port(raw: const u8[:]) -> i64 {
    let p, ok = parse_int(raw);
    guard ok && p >= 1 && p <= 65535 else {
        return false from load_port;
    }
    p
}

fn load_port(raw: const u8[:], out: i64&, rolled_back: bool&) -> bool {
    errdefer { rolled_back = true; }
    out = validate_port(raw);
    return true;
}

fn main() {
    let cfg = Config { .. };
    let effective = cfg.port ?? 8080;
    print("default_port=", effective);

    var port: i64 = 0;
    var rolled = false;
    let ok = load_port("not-a-port", port, rolled);
    print("ok=", ok, " errdefer_ran=", rolled);

    var err = errors::Error { .. };
    err.set(errors::DEADLINE, "db.query", "replica timeout")
       .wrap("api.orders", "failed to fetch order");
    var chain: u8[>..] = [];
    err.write_chain(chain);
    print("http=", err.http_code(), " retryable=", err.retryable());
    print(chain);
}
```

```
default_port=8080
ok=false errdefer_ran=true
http=504 retryable=true
api.orders: failed to fetch order: db.query: replica timeout [DEADLINE]
```

---

<a id="4-bounds-check-elimination-and-checkfree-contracts"></a>
## 4. 边界检查消除、`checkfree` 契约与原生形式化验证

在 K 中无需借助 `unsafe` 关闭安全检查来换取性能。最佳实践是在入口处统一验证范围（或使用 `u32 in arr` / `u32 upto end` 索引类型），并按模块要求逐级启用 K 的静态安全保证：

- **`checkfree fn`** / `default checkfree;`：证明函数内全部索引访问均安全，若残留哪怕一条运行时越界检查就会直接拒绝编译。
- **`abortfree fn`** / `default abortfree;`：在 `checkfree` 之上进一步排除 `abort()`、未证 `assert()`、空容器 `pop()` 与未证除零（显式边界函数可标注 `may_abort fn`）。
- **`total fn`** / **`nowrap fn`** / `default nowrap;`：静态证明良基必终止（`decreases`）与全输入域无整数溢出。
- **`requires` / `ensures` / `invariant` / `struct invariant` / `ghost` / `par for`**：直接通过零外部依赖纯 K 证明器（`k verify`）完成功能正确性、嵌套结构体与子切片不变量、流敏感 `T&?` 空安全、多返回值 `result_0..result_7`、零可信基 Houdini 循环不变量综合及无数据竞争并行证明，并在 CI 中配合 `--check-freeze`、`--sarif`、`--proof-cert`、`--verify-cert`、`--emit-smt2` 与 `--dir` 固化防回归门禁。
- **在关键边界优先复用已形式化验证标准库**：直接选用 `math.checked`（`add_i64`/`sat_add_i64`）、`math.geom2d`（`AABB2`/`lerp_f64`）、`compress.columnar`、`collections.ringbuf`、`storage.wal`、`resilience` 等 40 个已通过 `k verify --solver builtin` 锁定的核心标准库模块（`test/stdlib_verify.lock`，158 条契约），避免重复手写易错边界算术。

```klang
import std;

checkfree fn dot_i64(a: const i64[:], b: const i64[:]) -> i64 {
    guard a.len == b.len else { return 0; }
    var acc: i64 = 0;
    for i in 0..a.len {
        acc += a[i] * b[i];
    }
    return acc;
}

fn main() {
    let a: i64[4] = [1, 2, 3, 4];
    let b: i64[4] = [10, 20, 30, 40];
    print("dot=", dot_i64(a, b));
}
```

```
dot=300
```

随时可以运行 `k check --bce-lines file.k` 逐行审计越界消除，运行 `k claims --json file.k` 审计安全声明，或运行 `k verify file.k` 执行完整数学契约证明（详见[原生数学形式化验证](formal_verification.md)）。

---

<a id="5-structured-concurrency-and-graceful-cancellation"></a>
## 5. 结构化并发与优雅取消

- **I/O 并发（`async fn` + `task_scope`）**：所有并发子任务都应在词法 `task_scope` 内派生，确保作用域结束前全部汇合且借用绝不悬垂；用 `context::Context` 传递截止时间与级联取消信号，并用 `sync::CancelToken` 毫秒级打断阻塞 I/O。
- **CPU 并行（`thread_fn`）**：采用无共享原生线程与扁平类型化队列（`qput` / `qget`）通信。由于工作线程之间绝不共享可变 K 内存，数据竞争在设计层即被彻底消除。

```klang
import std;
import context;
import sync;

async fn compute_slice(base: i64, tok: sync::CancelToken) -> i64 {
    await yield_now();
    if sync::cancel_token_is_canceled(tok) { return 0; }
    return base * 10;
}

fn main() {
    var root = context::Context { .. };
    context::background(root);
    defer context::free_ctx(root);

    var req = context::Context { .. };
    context::with_cancel(root, req);
    defer context::free_ctx(req);

    var tok = sync::cancel_token_new();
    defer sync::cancel_token_release(tok);

    var a: i64 = 0;
    var b: i64 = 0;
    task_scope(compute_slice(2, tok), compute_slice(5, tok)) { sc =>
        a = sc.join(0);
        b = sc.join(1);
    }

    context::cancel_ctx(req);
    sync::cancel_token_cancel(tok);
    print("sum=", a + b, " ctx_done=", context::is_done(req),
          " tok_canceled=", sync::cancel_token_is_canceled(tok));
}
```

```
sum=70 ctx_done=true tok_canceled=true
```

---

<a id="6-security-and-production-defaults"></a>
## 6. 默认安全与生产防护清单

在每个外部信任边界坚持“默认封闭（fail-closed）”原则：

1. **严禁字符串拼接 SQL**：始终使用 `sql::Params` + `sql::bind_query` 绑定参数（动态表名/列名使用 `sql::quote_ident`）。
2. **密钥与签名比对使用恒定时间函数**：使用 `std` 内置的 `ct_eq(a, b)` 校验 Token、HMAC 或密码哈希，避免时序侧信道。
3. **为所有外部输入设置硬上限**：显式配置 `compress::gzip::decompress(..., max_output, ...)`、`http::server::ServerConfig`（`max_header_bytes`、`max_body_bytes`）、`sql::ConnPool`（`max_open`）以及 `http::client` 响应体上限与 `on_connect_ip` SSRF 拦截钩子。
4. **外部二进制快照必须经 `from_bytes<T>` 校验**：加载前验证帧边界、枚举标签与相对引用合法性；如需防篡改完整性保护，请配合 `crypto::sha256` 或 `crypto::blake3` 校验摘要。

```klang
import std;
import sql;

fn main() {
    var p = sql::Params { .. };
    p.text_val("alice' OR '1'='1").int_val(10);
    var query: u8[>..] = [];
    let ok = sql::bind_query("SELECT id FROM users WHERE name = $1 LIMIT $2", p, query);
    print("sql_ok=", ok);
    print(query);

    let secret = "tok_9f3a2c";
    print("auth_match=", ct_eq(secret, "tok_9f3a2c"),
          " auth_miss=", ct_eq(secret, "tok_000000"));
}
```

```
sql_ok=true
SELECT id FROM users WHERE name = 'alice'' OR ''1''=''1' LIMIT 10
auth_match=true auth_miss=false
```

---

## 下一步阅读

- [生产实战手册（Cookbook）](cookbook.md) — HTTP/TLS 1.3、异步追踪、熔断限流、SQL 连接池、PKCS#8/CSR 与 CLI 完整配方。
- [标准库指南](stdlib.md) — 全部 208 个零外部依赖纯 K 标准库模块索引。
- [语言参考手册](reference.md) — 完整语法、生命周期规则与 C ABI 规范。
