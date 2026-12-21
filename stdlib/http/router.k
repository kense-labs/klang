// Pure-K HTTP path router with method dispatch, `:param` captures, `*wildcard`
// catch-alls, deterministic precedence (exact > param > wildcard), and 404 vs 405 detection.
namespace router;

import std;

const MATCH_OK:                 i32 = 200;
const MATCH_NOT_FOUND:          i32 = 404;
const MATCH_METHOD_NOT_ALLOWED: i32 = 405;

struct RouteSpan {
    m_start: i64 = 0,
    m_len:   i64 = 0,
    p_start: i64 = 0,
    p_len:   i64 = 0,
    handler: i64 = 0,
}

root struct Router {
    buf:    u8[>..],
    routes: RouteSpan[>..],
}

struct ParamSpan {
    k_start: i64 = 0,
    k_len:   i64 = 0,
    v_start: i64 = 0,
    v_len:   i64 = 0,
}

root struct Params {
    buf:   u8[>..],
    items: ParamSpan[>..],
}

fn bytes_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

// Register a route `(method, pattern, handler_id)`. Use `"*"` as `method` to match any HTTP method.
fn add(r: Router&, method: const u8[:], pattern: const u8[:], handler_id: i64) {
    let ms = r.buf.len;
    r.buf.append(method);
    let ps = r.buf.len;
    r.buf.append(pattern);
    r.routes.push(RouteSpan {
        m_start: ms,
        m_len:   method.len,
        p_start: ps,
        p_len:   pattern.len,
        handler: handler_id,
    });
}

// Strip query string (`?...`) and normalize trailing slash (except root `/`).
fn clean_path(raw: const u8[:]) -> const u8[:] {
    var end = raw.len;
    for i in raw.len {
        if raw[i] == '?' { end = i; break; }
    }
    while end > 1 && raw[end - 1] == '/' { end -= 1; }
    return raw[..end];
}

// Match a single pattern against a cleaned request path.
// Returns score >= 0 on match (higher = more specific: exact +3, :param +2, *wild +1), or -1 on mismatch.
fn match_pattern(pat: const u8[:], path: const u8[:], params: Params&) -> i64 {
    params.buf.clear();
    params.items.clear();
    var pi: i64 = 0;
    var si: i64 = 0;
    if pi < pat.len && pat[pi] == '/' { pi += 1; }
    if si < path.len && path[si] == '/' { si += 1; }
    var score: i64 = 0;

    while pi < pat.len || si < path.len {
        if pi >= pat.len { return -1; }
        var pe = pi;
        while pe < pat.len && pat[pe] != '/' { pe += 1; }
        let pseg = pat[pi..pe];

        if pseg.len > 0 && pseg[0] == '*' {
            let key = pseg[1..];
            let ks = params.buf.len;
            params.buf.append(key);
            let vs = params.buf.len;
            params.buf.append(path[si..]);
            params.items.push(ParamSpan {
                k_start: ks,
                k_len:   key.len,
                v_start: vs,
                v_len:   path.len - si,
            });
            score = score * 4 + 1;
            return score;
        }

        if si >= path.len { return -1; }
        var se = si;
        while se < path.len && path[se] != '/' { se += 1; }
        let sseg = path[si..se];

        if pseg.len > 0 && pseg[0] == ':' {
            let key = pseg[1..];
            let ks = params.buf.len;
            params.buf.append(key);
            let vs = params.buf.len;
            params.buf.append(sseg);
            params.items.push(ParamSpan {
                k_start: ks,
                k_len:   key.len,
                v_start: vs,
                v_len:   sseg.len,
            });
            score = score * 4 + 2;
        } else {
            if !bytes_eq(pseg, sseg) { return -1; }
            score = score * 4 + 3;
        }

        pi = if pe < pat.len { pe + 1 } else { pe };
        si = if se < path.len { se + 1 } else { se };
    }
    return score;
}

// Dispatch `(method, raw_path)`.
// Returns `(status, handler_id)` where status is `MATCH_OK` (200), `MATCH_METHOD_NOT_ALLOWED` (405), or `MATCH_NOT_FOUND` (404).
// On 405, `allow_out` receives the comma-separated list of allowed methods for the matched path.
fn dispatch(r: const Router&, method: const u8[:], raw_path: const u8[:],
            params: Params&, allow_out: u8[>..]&) -> i32, i64 {
    let path = clean_path(raw_path);
    allow_out.clear();
    var best_score:   i64 = -1;
    var best_idx:     i64 = -1;
    var best_handler: i64 = -1;
    var path_matched_other = false;

    var scratch = Params { .. };
    for i in r.routes.len {
        let rt = r.routes[i];
        let pat = clean_path(r.buf[rt.p_start..rt.p_start + rt.p_len]);
        let sc = match_pattern(pat, path, scratch);
        if sc < 0 { continue; }
        let rm = r.buf[rt.m_start..rt.m_start + rt.m_len];
        if bytes_eq(rm, method) || bytes_eq(rm, "*") {
            if sc > best_score {
                best_score = sc;
                best_idx = i;
                best_handler = rt.handler;
            }
        } else {
            path_matched_other = true;
            if allow_out.len > 0 { allow_out.append(", "); }
            allow_out.append(rm);
        }
    }

    if best_idx >= 0 {
        let rt = r.routes[best_idx];
        let pat = clean_path(r.buf[rt.p_start..rt.p_start + rt.p_len]);
        let _ = match_pattern(pat, path, params);
        allow_out.clear();
        return MATCH_OK, best_handler;
    }
    params.buf.clear();
    params.items.clear();
    if path_matched_other { return MATCH_METHOD_NOT_ALLOWED, -1; }
    return MATCH_NOT_FOUND, -1;
}

fn param_count(p: const Params&) -> i64 { return p.items.len; }

fn param_get(p: const Params&, key: const u8[:], out: u8[>..]&) -> bool {
    for i in p.items.len {
        let it = p.items[i];
        if bytes_eq(p.buf[it.k_start..it.k_start + it.k_len], key) {
            out.clear();
            out.append(p.buf[it.v_start..it.v_start + it.v_len]);
            return true;
        }
    }
    return false;
}
