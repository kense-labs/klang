# Effective K

Idiomatic patterns and engineering guidelines for writing fast, memory-safe, production K code. If you are new to K, start with the [Tutorial](tutorial.md); for full end-to-end recipes, see the [Production Cookbook](cookbook.md).

<details>
<summary>Contents</summary>

1. [Storage and ownership idioms](#1-storage-and-ownership-idioms)
2. [Fluent UFCS builders and sticky-error latches](#2-fluent-ufcs-builders-and-sticky-error-latches)
3. [Choosing the right error-handling mechanism](#3-choosing-the-right-error-handling-mechanism)
4. [Bounds-check elimination and `checkfree` contracts](#4-bounds-check-elimination-and-checkfree-contracts)
5. [Structured concurrency and graceful cancellation](#5-structured-concurrency-and-graceful-cancellation)
6. [Security and production defaults](#6-security-and-production-defaults)

</details>

---

## 1. Storage and ownership idioms

K puts growable values on address-stable data stacks and rewinds them in $O(1)$ at scope exit. To keep hot paths allocation-free and cache-friendly:

- **Accept `const u8[:]` (or `const T[:]`) for read-only inputs.** Slices accept fixed arrays, growable arrays, inline bounded arrays (`u8[..N]`), and string literals with zero copies.
- **Accept `out: u8[>..]&` for caller-owned output buffers.** Reusing a single `out` buffer across iterations (`out.clear()`) avoids growing the data stack inside loops.
- **Embed short labels inline with `u8[..N]`.** Fixed-size structs stay dense, indexable, sortable, and trivially copyable.
- **Use `slot_pool<T>` / `slice_pool` for long-lived dynamic handles** instead of the deprecated `reusable` keyword.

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

## 2. Fluent UFCS builders and sticky-error latches

K has no classes, inheritance, or method tables, yet supports clean fluent chaining via **Uniform Function Call Syntax (UFCS)**: any free function `fn step(self: T&, ...) -> T&` can be called as `x.step(...)`.

For multi-step builders (HTTP responses, SQL parameter lists, CLI specs, cryptographic CSRs), keep every intermediate step returning `Self&` and record validation failures in a **sticky error flag** (`err: bool`) that is checked once at `.build()` or `.finish()`. Callers get readable chains without losing error safety.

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

## 3. Choosing the right error-handling mechanism

Pick the lightest mechanism that fits the boundary:

| Mechanism | When to use | Notes |
|---|---|---|
| Trailing `bool` (`-> T, bool`) | Local fallible parsing, lookups, and I/O helpers | Zero overhead; pair with `guard ok else { ... }` |
| Optional `T?` + `?.` / `??` | Nullable values and config defaults | Chain safely without nested `if` blocks |
| `return ... from outer;` + `errdefer` | Deep parsers or transactional steps that unwind to an outer boundary | `defer` runs on **every** exit; `errdefer` runs **only** when `return ... from` or `exception::throw` unwinds |
| `errors::Error` (`stdlib/errors.k`) | Service/RPC boundaries needing status codes, retryability, and stack context | Fluent `.set(...).wrap(...)`, maps cleanly to HTTP/gRPC status |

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

<a id="4-bounds-check-elimination-checkfree-and-formal-verification"></a>
## 4. Bounds-check elimination, `checkfree` and formal verification

Never sprinkle unsafe unchecked indexing—K does not need an `unsafe` escape hatch for speed. Instead, validate bounds once at the entry boundary and climb K's static safety ladder as far as your module requires:

- **`checkfree fn`** / `default checkfree;`: proves every array/slice access is in bounds and fails compilation if a single runtime bounds check remains.
- **`abortfree fn`** / `default abortfree;`: implies `checkfree` and additionally eliminates panics, `abort()`, unproved `pop()`, and unproved division/modulo by zero (use `may_abort fn` for explicit boundary opt-outs).
- **`total fn`** / **`nowrap fn`** / `default nowrap;`: statically prove well-founded termination (`decreases`) and integer overflow freedom across all inputs in `requires`.
- **`requires` / `ensures` / `invariant` / `struct invariant` / `ghost` / `par for`**: discharge functional correctness, nested struct & sub-slice invariants, flow-sensitive `T&?` null-safety, multi-return `result_0..result_7` contracts, Zero-TCB Houdini loop synthesis, and race-free parallel loops directly via K's zero-dependency built-in prover (`k verify`), with CI gates via `--check-freeze`, `--sarif`, `--proof-cert`, `--verify-cert`, `--emit-smt2`, and `--dir`.
- **Prefer verified stdlib helpers on safety-critical boundaries**: use `math.checked` (`add_i64`/`sat_add_i64`), `math.geom2d` (`AABB2`/`lerp_f64`), `compress.columnar`, `collections.ringbuf`, `storage.wal`, `resilience`, and the other 40 formally verified core stdlib modules (`test/stdlib_verify.lock`, 158 obligations) instead of ad-hoc hand-rolled arithmetic.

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

Inspect bounds-check elimination with `k check --bce-lines file.k`, audit safety claims with `k claims --json file.k`, and verify full mathematical contracts with `k verify file.k` (see [Native Formal Verification](formal_verification.md)).

---

## 5. Structured concurrency and graceful cancellation

- **I/O concurrency (`async fn` + `task_scope`)**: Spawn concurrent tasks inside a lexical `task_scope` so child tasks are always joined before the scope exits and borrows cannot dangle. Propagate deadlines and cancellation with `context::Context` and wake blocking I/O immediately via `sync::CancelToken`.
- **CPU parallelism (`thread_fn`)**: Use share-nothing OS threads communicating over flat typed queues (`qput` / `qget`). Because threads never share mutable K memory, data races are eliminated by construction.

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

## 6. Security and production defaults

Adopt fail-closed defaults at every trust boundary:

1. **Never string-concatenate SQL queries.** Use `sql::Params` + `sql::bind_query` (or `sql::quote_ident` for dynamic identifiers).
2. **Use constant-time comparisons for secrets and MACs.** Call `ct_eq(a, b)` from `std` instead of `==` on tokens, HMACs, or password hashes.
3. **Bound every untrusted input.** Set explicit limits on `compress::gzip::decompress(..., max_output, ...)`, `http::server::ServerConfig` (`max_header_bytes`, `max_body_bytes`), `sql::ConnPool` (`max_open`), and `http::client` response caps + `on_connect_ip` SSRF hooks.
4. **Verify untrusted binary snapshots with `from_bytes<T>`.** External bytes are structurally validated before becoming a typed K value; pair with `crypto::sha256` or `crypto::blake3` when integrity is also required.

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

## Next steps

- [Production Cookbook](cookbook.md) — full HTTP/TLS 1.3, tracing, resilience, SQL pool, PKCS#8/CSR, and CLI recipes.
- [Standard Library Guide](stdlib.md) — all 209 zero-dependency pure-K modules.
- [Language Reference](reference.md) — complete grammar, lifetime rules, and C ABI.
