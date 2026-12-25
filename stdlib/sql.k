// The K standard library: `sql` — pure-K typed SQL parameters, injection-safe
// identifier/literal quoting and `$1`/`?` placeholder binding, bounded connection
// pool state machine (`ConnPool`), and strict LIFO savepoint/transaction tracker (`TxState`).

namespace sql;

import std;
import hex;
import context;

const VAL_NULL:  i32 = 0;
const VAL_INT:   i32 = 1;
const VAL_FLOAT: i32 = 2;
const VAL_TEXT:  i32 = 3;
const VAL_BLOB:  i32 = 4;
const VAL_BOOL:  i32 = 5;

const TX_IDLE:        i32 = 0;
const TX_ACTIVE:      i32 = 1;
const TX_COMMITTED:   i32 = 2;
const TX_ROLLED_BACK: i32 = 3;

const MAX_SAVEPOINT_DEPTH: i64 = 64;

root struct Params {
    kinds:  i32[>..] = [],
    ints:   i64[>..] = [],
    floats: f64[>..] = [],
    offs:   i64[>..] = [],
    lens:   i64[>..] = [],
    buf:    u8[>..]  = [],
}

fn reset(p: Params&) -> Params& {
    p.kinds.clear();
    p.ints.clear();
    p.floats.clear();
    p.offs.clear();
    p.lens.clear();
    p.buf.clear();
    return p;
}

fn null_val(p: Params&) -> Params& {
    p.kinds.push(VAL_NULL);
    p.ints.push(0);
    p.floats.push(0.0);
    p.offs.push(0);
    p.lens.push(0);
    return p;
}

fn int_val(p: Params&, v: i64) -> Params& {
    p.kinds.push(VAL_INT);
    p.ints.push(v);
    p.floats.push(0.0);
    p.offs.push(0);
    p.lens.push(0);
    return p;
}

fn float_val(p: Params&, v: f64) -> Params& {
    p.kinds.push(VAL_FLOAT);
    p.ints.push(0);
    p.floats.push(v);
    p.offs.push(0);
    p.lens.push(0);
    return p;
}

fn bool_val(p: Params&, v: bool) -> Params& {
    p.kinds.push(VAL_BOOL);
    p.ints.push(if v { 1 } else { 0 });
    p.floats.push(0.0);
    p.offs.push(0);
    p.lens.push(0);
    return p;
}

fn text_val(p: Params&, s: const u8[:]) -> Params& {
    let off = p.buf.len;
    p.buf.append(s);
    p.kinds.push(VAL_TEXT);
    p.ints.push(0);
    p.floats.push(0.0);
    p.offs.push(off);
    p.lens.push(s.len);
    return p;
}

fn blob_val(p: Params&, b: const u8[:]) -> Params& {
    let off = p.buf.len;
    p.buf.append(b);
    p.kinds.push(VAL_BLOB);
    p.ints.push(0);
    p.floats.push(0.0);
    p.offs.push(off);
    p.lens.push(b.len);
    return p;
}

fn count(p: Params&) -> i64 {
    return p.kinds.len;
}

fn sql_valid_param_idx(idx: i64, len: i64) -> bool
    ensures valid: result == (0 <= idx && idx < len)
{
    return idx >= 0 && idx < len;
}

fn kind_at(p: Params&, idx: i64) -> i32 {
    if !sql_valid_param_idx(idx, p.kinds.len) { return -1; }
    return p.kinds[idx];
}

// Quote a SQL identifier with ANSI double quotes, rejecting empty or NUL-containing names.
fn quote_ident(name: const u8[:], out: u8[>..]&) -> bool {
    if name.len == 0 { return false; }
    for c in name {
        if c == 0 { return false; }
    }
    out.push('"');
    for c in name {
        if c == '"' { out.push('"'); }
        out.push(c);
    }
    out.push('"');
    return true;
}

// Quote a SQL string literal with single quotes, rejecting NUL bytes.
fn quote_literal(val: const u8[:], out: u8[>..]&) -> bool {
    for c in val {
        if c == 0 { return false; }
    }
    out.push('\'');
    for c in val {
        if c == '\'' { out.push('\''); }
        out.push(c);
    }
    out.push('\'');
    return true;
}

fn format_param(p: Params&, idx: i64, out: u8[>..]&) -> bool {
    if idx < 0 || idx >= p.kinds.len { return false; }
    let k = p.kinds[idx];
    if k == VAL_NULL {
        out.append("NULL");
        return true;
    }
    if k == VAL_INT {
        format(out, p.ints[idx]);
        return true;
    }
    if k == VAL_FLOAT {
        format(out, p.floats[idx]);
        return true;
    }
    if k == VAL_BOOL {
        out.append(if p.ints[idx] != 0 { "TRUE" } else { "FALSE" });
        return true;
    }
    let off = p.offs[idx];
    let slice = p.buf[off..off + p.lens[idx]];
    if k == VAL_TEXT {
        return quote_literal(slice, out);
    }
    out.append("X'");
    hex::encode(out, slice);
    out.push('\'');
    return true;
}

// Safely bind `$1..$N` (PostgreSQL) and `?` (SQLite/MySQL) placeholders into `out`.
// Preserves single-quoted string literals and double-quoted identifiers verbatim;
// rejects unclosed quotes, out-of-range indices, NUL bytes in text params, or overflow.
fn bind_query(tmpl: const u8[:], p: Params&, out: u8[>..]&) -> bool {
    var staging: u8[>..] = [];
    var pos:     i64     = 0;
    var q_idx:   i64     = 0;
    while pos < tmpl.len {
        let c = tmpl[pos];
        if c == '\'' || c == '"' {
            let q = c;
            staging.push(c);
            pos += 1;
            var closed = false;
            while pos < tmpl.len {
                let ch = tmpl[pos];
                staging.push(ch);
                pos += 1;
                if ch == q {
                    if pos < tmpl.len && tmpl[pos] == q {
                        staging.push(q);
                        pos += 1;
                    } else {
                        closed = true;
                        break;
                    }
                }
            }
            if !closed { return false; }
            continue;
        }
        if c == '?' {
            if !format_param(p, q_idx, staging) { return false; }
            q_idx += 1;
            pos += 1;
            continue;
        }
        if c == '$' && pos + 1 < tmpl.len && tmpl[pos + 1] >= '0' && tmpl[pos + 1] <= '9' {
            pos += 1;
            var n: i64 = 0;
            while pos < tmpl.len && tmpl[pos] >= '0' && tmpl[pos] <= '9' {
                let d: i64 = tmpl[pos] - '0';
                if n > (0x7fffffffffffffff - d) / 10 { return false; }
                n = n * 10 + d;
                pos += 1;
            }
            if n <= 0 || n > p.kinds.len { return false; }
            if !format_param(p, n - 1, staging) { return false; }
            continue;
        }
        staging.push(c);
        pos += 1;
    }
    out.append(staging[..]);
    return true;
}

// ---------------------------------------------------------------------------
// Bounded Database Connection Pool State Machine (`ConnPool`)
// ---------------------------------------------------------------------------

root struct ConnPool {
    max_open:        i64       = 0,
    max_idle:        i64       = 0,
    idle_timeout_ms: i64       = 0,
    next_id:         i64       = 1,
    closed:          bool      = false,
    ids:             i64[>..]  = [],
    in_use:          bool[>..] = [],
    idle_since_ms:   i64[>..]  = [],
    live:            bool[>..] = [],
    active_count:    i64       = 0,
    idle_cnt:        i64       = 0,
}

fn init(pool: ConnPool&, max_open: i64, max_idle: i64, idle_timeout_ms: i64) -> ConnPool& {
    let mo = if max_open > 0 { max_open } else { 1 };
    let mi = if max_idle < 0 { 0 } else if max_idle > mo { mo } else { max_idle };
    pool.max_open = mo;
    pool.max_idle = mi;
    pool.idle_timeout_ms = if idle_timeout_ms > 0 { idle_timeout_ms } else { 0 };
    pool.next_id = 1;
    pool.closed = false;
    pool.ids.clear();
    pool.in_use.clear();
    pool.idle_since_ms.clear();
    pool.live.clear();
    pool.active_count = 0;
    pool.idle_cnt = 0;
    return pool;
}

fn find_slot(pool: ConnPool&, conn_id: i64) -> i64 {
    for i in pool.live.len {
        if pool.live[i] && pool.ids[i] == conn_id { return i; }
    }
    return -1;
}

fn reclaim_idle(pool: ConnPool&, now_ms: i64) -> i64 {
    if now_ms < 0 || pool.idle_timeout_ms <= 0 { return 0; }
    var removed: i64 = 0;
    for i in pool.live.len {
        if pool.live[i] && !pool.in_use[i] && now_ms - pool.idle_since_ms[i] >= pool.idle_timeout_ms {
            pool.live[i] = false;
            pool.idle_cnt -= 1;
            removed += 1;
        }
    }
    return removed;
}

// Acquire a connection ID (> 0) via LIFO idle reuse or fresh allocation within `max_open`.
// Returns 0 if closed, negative timestamp, or at capacity.
fn acquire(pool: ConnPool&, now_ms: i64) -> i64 {
    if pool.closed || now_ms < 0 { return 0; }
    let _ = reclaim_idle(pool, now_ms);

    // LIFO reuse of most recently returned idle connection
    var best:    i64 = -1;
    var best_ts: i64 = -1;
    for i in pool.live.len {
        if pool.live[i] && !pool.in_use[i] && pool.idle_since_ms[i] >= best_ts {
            best = i;
            best_ts = pool.idle_since_ms[i];
        }
    }
    if best >= 0 {
        pool.in_use[best] = true;
        pool.idle_cnt -= 1;
        pool.active_count += 1;
        return pool.ids[best];
    }

    if pool.active_count + pool.idle_cnt >= pool.max_open { return 0; }
    let cid = pool.next_id;
    pool.next_id += 1;

    for i in pool.live.len {
        if !pool.live[i] {
            pool.ids[i] = cid;
            pool.in_use[i] = true;
            pool.idle_since_ms[i] = 0;
            pool.live[i] = true;
            pool.active_count += 1;
            return cid;
        }
    }
    pool.ids.push(cid);
    pool.in_use.push(true);
    pool.idle_since_ms.push(0);
    pool.live.push(true);
    pool.active_count += 1;
    return cid;
}

// Return a checked-out connection. Keeps it idle iff pool is open and `idle_cnt < max_idle`.
fn release(pool: ConnPool&, conn_id: i64, now_ms: i64) -> bool {
    if conn_id <= 0 || now_ms < 0 { return false; }
    let idx = find_slot(pool, conn_id);
    if idx < 0 || !pool.in_use[idx] { return false; }
    pool.active_count -= 1;
    if !pool.closed && pool.idle_cnt < pool.max_idle {
        pool.in_use[idx] = false;
        pool.idle_since_ms[idx] = now_ms;
        pool.idle_cnt += 1;
    } else {
        pool.live[idx] = false;
    }
    return true;
}

// Discard a broken checked-out connection without returning it to the idle pool.
fn discard(pool: ConnPool&, conn_id: i64) -> bool {
    if conn_id <= 0 { return false; }
    let idx = find_slot(pool, conn_id);
    if idx < 0 || !pool.in_use[idx] { return false; }
    pool.live[idx] = false;
    pool.active_count -= 1;
    return true;
}

fn sql_pool_has_capacity(active: i64, idle: i64, max_open: i64) -> bool
    requires 0 <= active && active <= 1000000 && 0 <= idle && idle <= 1000000 && 1 <= max_open && max_open <= 1000000
    ensures exact: result == (active + idle < max_open)
{
    return active + idle < max_open;
}

// Acquire a connection ID respecting a request `context::Context` cancellation/deadline.
// Returns 0 immediately when `ctx` is already canceled/expired or pool is closed/full.
fn acquire_ctx(pool: ConnPool&, ctx: context::Context&, now_ms: i64) -> i64 {
    if context::is_done(ctx) { return 0; }
    return acquire(pool, now_ms);
}

// Return a healthy connection to the idle pool or discard a broken one (e.g. after cancel/timeout).
fn release_or_discard(pool: ConnPool&, conn_id: i64, healthy: bool, now_ms: i64) -> bool {
    if healthy { return release(pool, conn_id, now_ms); }
    return discard(pool, conn_id);
}

fn close(pool: ConnPool&) {
    pool.closed = true;
    for i in pool.live.len {
        if pool.live[i] && !pool.in_use[i] {
            pool.live[i] = false;
            pool.idle_cnt -= 1;
        }
    }
}

fn in_use_count(pool: ConnPool&) -> i64 { return pool.active_count; }
fn idle_count(pool: ConnPool&) -> i64 { return pool.idle_cnt; }
fn is_closed(pool: ConnPool&) -> bool { return pool.closed; }

// ---------------------------------------------------------------------------
// Strict LIFO Savepoint & Transaction State Machine (`TxState`)
// ---------------------------------------------------------------------------

root struct TxState {
    state:   i32      = TX_IDLE,
    sp_buf:  u8[>..]  = [],
    sp_offs: i64[>..] = [],
    sp_lens: i64[>..] = [],
}

fn sql_is_ident_head(c: u8) -> bool
    ensures exact: result == ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_')
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
}

fn sql_can_push_savepoint(tx_state: i32, sp_depth: i64) -> bool
    ensures exact: result == (tx_state == TX_ACTIVE && sp_depth < MAX_SAVEPOINT_DEPTH)
{
    return tx_state == TX_ACTIVE && sp_depth < MAX_SAVEPOINT_DEPTH;
}

fn is_valid_sp_name(name: const u8[:]) -> bool {
    if name.len == 0 || name.len > 64 { return false; }
    for i in name.len {
        let c = name[i];
        let alpha = sql_is_ident_head(c);
        let digit = c >= '0' && c <= '9';
        if i == 0 && !alpha { return false; }
        if !alpha && !digit { return false; }
    }
    return true;
}

fn begin(tx: TxState&) -> bool {
    if tx.state != TX_IDLE { return false; }
    tx.state = TX_ACTIVE;
    tx.sp_buf.clear();
    tx.sp_offs.clear();
    tx.sp_lens.clear();
    return true;
}

fn savepoint(tx: TxState&, name: const u8[:]) -> bool {
    if !sql_can_push_savepoint(tx.state, tx.sp_offs.len) || !is_valid_sp_name(name) {
        return false;
    }
    let off = tx.sp_buf.len;
    tx.sp_buf.append(name);
    tx.sp_offs.push(off);
    tx.sp_lens.push(name.len);
    return true;
}

fn find_savepoint(tx: TxState&, name: const u8[:]) -> i64 {
    var i = tx.sp_offs.len - 1;
    while i >= 0 {
        let off = tx.sp_offs[i];
        if tx.sp_buf[off..off + tx.sp_lens[i]] == name { return i; }
        i -= 1;
    }
    return -1;
}

fn release_savepoint(tx: TxState&, name: const u8[:]) -> bool {
    if tx.state != TX_ACTIVE { return false; }
    let idx = find_savepoint(tx, name);
    if idx < 0 { return false; }
    tx.sp_offs.resize(idx);
    tx.sp_lens.resize(idx);
    return true;
}

fn rollback_to(tx: TxState&, name: const u8[:]) -> bool {
    if tx.state != TX_ACTIVE { return false; }
    let idx = find_savepoint(tx, name);
    if idx < 0 { return false; }
    tx.sp_offs.resize(idx + 1);
    tx.sp_lens.resize(idx + 1);
    return true;
}

fn commit(tx: TxState&) -> bool {
    if tx.state != TX_ACTIVE { return false; }
    tx.state = TX_COMMITTED;
    tx.sp_offs.clear();
    tx.sp_lens.clear();
    return true;
}

fn rollback(tx: TxState&) -> bool {
    if tx.state != TX_ACTIVE { return false; }
    tx.state = TX_ROLLED_BACK;
    tx.sp_offs.clear();
    tx.sp_lens.clear();
    return true;
}

fn depth(tx: TxState&) -> i64 { return tx.sp_offs.len; }
fn status(tx: TxState&) -> i32 { return tx.state; }

// ---- Typed Row View for `@derive(SqlRow)` & driver result hydration ----

const COL_INT:   i32 = 1;
const COL_FLOAT: i32 = 2;
const COL_BOOL:  i32 = 3;
const COL_TEXT:  i32 = 4;

pure fn sql_valid_col_idx(idx: i64, count: i64) -> bool
    requires count >= 0
    ensures exact: result == (idx >= 0 && idx < count)
{
    return idx >= 0 && idx < count;
}

root struct Row {
    names:     u8[>..]  = [],
    name_offs: i64[>..] = [],
    name_lens: i64[>..] = [],
    kinds:     i32[>..] = [],
    ints:      i64[>..] = [],
    floats:    f64[>..] = [],
    text_buf:  u8[>..]  = [],
    text_offs: i64[>..] = [],
    text_lens: i64[>..] = [],
}

fn row_reset(r: Row&) {
    r.names.clear();
    r.name_offs.clear();
    r.name_lens.clear();
    r.kinds.clear();
    r.ints.clear();
    r.floats.clear();
    r.text_buf.clear();
    r.text_offs.clear();
    r.text_lens.clear();
}

fn row_push_col(r: Row&, name: const u8[:], kind: i32, iv: i64, fv: f64, tv: const u8[:]) {
    let no = r.names.len;
    r.names.append(name);
    r.name_offs.push(no);
    r.name_lens.push(name.len);
    r.kinds.push(kind);
    r.ints.push(iv);
    r.floats.push(fv);
    let to = r.text_buf.len;
    r.text_buf.append(tv);
    r.text_offs.push(to);
    r.text_lens.push(tv.len);
}

fn row_add_int(r: Row&, name: const u8[:], v: i64) { row_push_col(r, name, COL_INT, v, 0.0, ""); }
fn row_add_float(r: Row&, name: const u8[:], v: f64) { row_push_col(r, name, COL_FLOAT, 0, v, ""); }
fn row_add_bool(r: Row&, name: const u8[:], v: bool) { row_push_col(r, name, COL_BOOL, if v { 1 } else { 0 }, 0.0, ""); }
fn row_add_text(r: Row&, name: const u8[:], v: const u8[:]) { row_push_col(r, name, COL_TEXT, 0, 0.0, v); }

fn row_find(r: const Row&, name: const u8[:]) -> i64 {
    for i in r.name_offs.len {
        let off = r.name_offs[i];
        if r.names[off..off + r.name_lens[i]] == name { return i; }
    }
    return -1;
}

fn row_get_int(r: const Row&, name: const u8[:], out: i64&) -> bool {
    let idx = row_find(r, name);
    if !sql_valid_col_idx(idx, r.kinds.len) || r.kinds[idx] != COL_INT { return false; }
    out = r.ints[idx];
    return true;
}

fn row_get_float(r: const Row&, name: const u8[:], out: f64&) -> bool {
    let idx = row_find(r, name);
    if !sql_valid_col_idx(idx, r.kinds.len) { return false; }
    if r.kinds[idx] == COL_FLOAT { out = r.floats[idx]; return true; }
    if r.kinds[idx] == COL_INT { out = r.ints[idx]; return true; }
    return false;
}

fn row_get_bool(r: const Row&, name: const u8[:], out: bool&) -> bool {
    let idx = row_find(r, name);
    if !sql_valid_col_idx(idx, r.kinds.len) || r.kinds[idx] != COL_BOOL { return false; }
    out = r.ints[idx] != 0;
    return true;
}

fn row_get_text(r: const Row&, name: const u8[:], out: u8[>..]&) -> bool {
    let idx = row_find(r, name);
    if !sql_valid_col_idx(idx, r.kinds.len) || r.kinds[idx] != COL_TEXT { return false; }
    out.clear();
    let off = r.text_offs[idx];
    out.append(r.text_buf[off..off + r.text_lens[idx]]);
    return true;
}
