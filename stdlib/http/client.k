// The K standard library: `http.client` — native pure-K HTTP/1.1 & HTTPS client
// with TLS 1.2/1.3, per-hop pre-connect IP SSRF guard, Range/Content-Range support,
// HTTP_PROXY/HTTPS_PROXY/NO_PROXY tunneling, gzip request compression, bounded
// response caps, and non-blocking millisecond-cancellable SSE streaming.
namespace http;

import std;
import os;
import net;
import tls;
import sync;
import time;
import compress.gzip;

root struct Request {
    method:             u8[..16]   = "GET",
    url:                u8[..2048] = "",
    headers:            u8[>..]    = [],
    body:               u8[>..]    = [],
    gzip_body:          bool       = false,
    allow_private:      bool       = false,
    follow_redirects:   bool       = false,
    max_redirects:      i32        = 5,
    use_env_proxy:      bool       = false,
    connect_timeout_ms: i32        = 5000,
    timeout_ms:         i32        = 15000,
    max_response_bytes: i64        = 1048576,
    ca_file:            u8[..512]  = "",
    cert_file:          u8[..512]  = "",
    key_file:           u8[..512]  = "",
    verify_tls:         bool       = true,
}

root struct Response {
    status:         i32        = 0,
    content_length: i64        = -1,
    content_range:  u8[..128]  = "",
    location:       u8[..2048] = "",
    content_type:   u8[..128]  = "",
    headers_raw:    u8[>..]    = [],
    body:           u8[>..]    = [],
}

root struct Stream {
    sock:           i64               = -1,
    tls_conn:       tls::Conn         = tls::Conn { .. },
    is_tls:         bool              = false,
    cancel:         sync::CancelToken = sync::CancelToken { .. },
    cancel_fd:      i64               = 0,
    peer_fd:        i64               = 0,
    status:         i32               = 0,
    chunked:        bool              = false,
    content_length: i64               = -1,
    body_read:      i64               = 0,
    chunk_rem:      i64               = 0,
    chunk_state:    i32               = 0,
    eof:            bool              = false,
    aborted:        bool              = false,
    raw_buf:        u8[>..]           = [],
    raw_pos:        i64               = 0,
}

struct ParsedUrl {
    is_https:    bool       = false,
    host:        u8[..256]  = "",
    port:        i32        = 80,
    path:        u8[..2048] = "/",
    host_header: u8[..300]  = "",
}

// In-memory HTTP loopback transport for zero-socket tests via `provide { Net = &lb }`.
struct LoopbackRoute {
    m_off:  i64 = 0,
    m_len:  i64 = 0,
    p_off:  i64 = 0,
    p_len:  i64 = 0,
    ct_off: i64 = 0,
    ct_len: i64 = 0,
    b_off:  i64 = 0,
    b_len:  i64 = 0,
    status: i32 = 200,
}

root struct Loopback {
    buf:    u8[>..]            = [],
    routes: LoopbackRoute[>..] = [],
    hits:   i64                = 0,
}

var g_lb_depth:  i64                = 0;
var g_lb_buf:    u8[>..]            = [];
var g_lb_routes: LoopbackRoute[>..] = [];
var g_lb_marks:  i64[>..]           = [];
var g_lb_hits:   i64                = 0;

fn loopback_route(lb: Loopback&, method: const u8[:], path: const u8[:],
                  status: i32, content_type: const u8[:], body: const u8[:]) {
    let mo = lb.buf.len; lb.buf.append(method);
    let po = lb.buf.len; lb.buf.append(path);
    let co = lb.buf.len; lb.buf.append(content_type);
    let bo = lb.buf.len; lb.buf.append(body);
    lb.routes.push(LoopbackRoute {
        m_off:  mo, m_len: method.len,
        p_off:  po, p_len: path.len,
        ct_off: co, ct_len: content_type.len,
        b_off:  bo, b_len: body.len,
        status: status,
    });
}

fn provide_net_enter(lb: Loopback&) -> u64 {
    g_lb_marks.push(g_lb_routes.len);
    g_lb_marks.push(g_lb_buf.len);
    g_lb_marks.push(g_lb_hits);
    let base = g_lb_buf.len;
    g_lb_buf.append(lb.buf[..]);
    for i in lb.routes.len {
        let r = lb.routes[i];
        g_lb_routes.push(LoopbackRoute {
            m_off:  base + r.m_off, m_len: r.m_len,
            p_off:  base + r.p_off, p_len: r.p_len,
            ct_off: base + r.ct_off, ct_len: r.ct_len,
            b_off:  base + r.b_off, b_len: r.b_len,
            status: r.status,
        });
    }
    g_lb_hits = 0;
    g_lb_depth += 1;
    return g_lb_depth as u64;
}

fn provide_net_exit(tok: u64, lb: Loopback&) {
    if tok == 0 || g_lb_depth <= 0 || g_lb_marks.len < 3 { return; }
    lb.hits += g_lb_hits;
    g_lb_hits = g_lb_marks[g_lb_marks.len - 1]; g_lb_marks.pop();
    let prev_blen = g_lb_marks[g_lb_marks.len - 1]; g_lb_marks.pop();
    let prev_rlen = g_lb_marks[g_lb_marks.len - 1]; g_lb_marks.pop();
    if g_lb_routes.len > prev_rlen { g_lb_routes.pop_n(g_lb_routes.len - prev_rlen); }
    if g_lb_buf.len > prev_blen { g_lb_buf.pop_n(g_lb_buf.len - prev_blen); }
    g_lb_depth -= 1;
}

fn loopback_try_dispatch(method: const u8[:], url: const u8[:], resp: Response&, err: u8[>..]&) -> bool {
    var target = ParsedUrl { .. };
    if !parse_url(url, target) {
        err.append("invalid HTTP URL");
        return false;
    }
    let start_r = if g_lb_marks.len >= 3 { g_lb_marks[g_lb_marks.len - 3] } else { 0 };
    var i = start_r;
    while i < g_lb_routes.len {
        let r = g_lb_routes[i];
        let rm = g_lb_buf[r.m_off..r.m_off + r.m_len];
        let rp = g_lb_buf[r.p_off..r.p_off + r.p_len];
        if (rm == "*" || eq_ci(rm, method)) && rp == target.path[..] {
            resp.status = r.status;
            resp.content_length = r.b_len;
            let ct = g_lb_buf[r.ct_off..r.ct_off + r.ct_len];
            let ct_n = if ct.len < 128 { ct.len } else { 128 };
            resp.content_type = "";
            for j in ct_n { resp.content_type.push(ct[j]); }
            resp.body.append(g_lb_buf[r.b_off..r.b_off + r.b_len]);
            g_lb_hits += 1;
            return true;
        }
        i += 1;
    }
    resp.status = 404;
    resp.content_length = 0;
    g_lb_hits += 1;
    return true;
}

fn ascii_lower(c: u8) -> u8 {
    return if c >= 'A' && c <= 'Z' { c + 32 } else { c };
}

fn eq_ci(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if ascii_lower(a[i]) != ascii_lower(b[i]) { return false; }
    }
    return true;
}

fn contains_ci(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 { return true; }
    if needle.len > hay.len { return false; }
    var i: i64 = 0;
    while i + needle.len <= hay.len {
        var ok = true;
        for j in needle.len {
            if ascii_lower(hay[i + j]) != ascii_lower(needle[j]) { ok = false; break; }
        }
        if ok { return true; }
        i += 1;
    }
    return false;
}

fn parse_url(raw: const u8[:], out: ParsedUrl&) -> bool {
    out = ParsedUrl { .. };
    if raw.len < 8 || raw.len > 2048 { return false; }
    for i in raw.len {
        let c = raw[i];
        if c <= 0x20 || c == 0x7f { return false; }
    }
    var pos: i64 = 0;
    if raw.len >= 8 && eq_ci(raw[..8], "https://") {
        out.is_https = true;
        out.port = 443;
        pos = 8;
    } else if raw.len >= 7 && eq_ci(raw[..7], "http://") {
        out.is_https = false;
        out.port = 80;
        pos = 7;
    } else {
        return false;
    }
    // Strip fragment if present.
    var end = raw.len;
    for i in pos..raw.len {
        if raw[i] == '#' { end = i; break; }
    }
    var auth_end = end;
    for i in pos..end {
        if raw[i] == '/' || raw[i] == '?' { auth_end = i; break; }
    }
    let auth = raw[pos..auth_end];
    if auth.len == 0 { return false; }
    // Reject embedded userinfo and backslashes.
    for i in auth.len {
        if auth[i] == '@' || auth[i] == '\\' { return false; }
    }
    var host_slice: const u8[:] = auth;
    var has_port = false;
    var port_val: i64 = out.port;
    if auth[0] == '[' {
        var rb: i64 = -1;
        for i in 1..auth.len { if auth[i] == ']' { rb = i; break; } }
        if rb <= 1 { return false; }
        host_slice = auth[1..rb];
        if rb + 1 < auth.len {
            if auth[rb + 1] != ':' { return false; }
            let ps = auth[rb + 2..];
            if ps.len == 0 { return false; }
            let pv, ok = parse_int(ps, 10);
            if !ok || pv < 1 || pv > 65535 { return false; }
            port_val = pv;
            has_port = true;
        }
    } else {
        var colon: i64 = -1;
        for i in auth.len {
            if auth[i] == ':' {
                if colon >= 0 { return false; }
                colon = i;
            }
        }
        if colon >= 0 {
            host_slice = auth[..colon];
            let ps = auth[colon + 1..];
            if ps.len == 0 { return false; }
            let pv, ok = parse_int(ps, 10);
            if !ok || pv < 1 || pv > 65535 { return false; }
            port_val = pv;
            has_port = true;
        }
    }
    if host_slice.len == 0 || host_slice.len > 255 { return false; }
    out.host.clear();
    out.host.append(host_slice);
    out.port = port_val as! i32;

    out.host_header.clear();
    if auth[0] == '[' {
        out.host_header.push('[');
        out.host_header.append(host_slice);
        out.host_header.push(']');
    } else {
        out.host_header.append(host_slice);
    }
    let def_port: i32 = if out.is_https { 443 } else { 80 };
    if has_port && out.port != def_port {
        var pstr: u8[>..] = [];
        format(pstr, ":", out.port);
        if out.host_header.len + pstr.len <= 300 { out.host_header.append(pstr[..]); }
    }

    out.path.clear();
    if auth_end < end {
        if raw[auth_end] == '?' { out.path.push('/'); }
        let rest = raw[auth_end..end];
        if out.path.len + rest.len > 2048 { return false; }
        out.path.append(rest);
    } else {
        out.path.push('/');
    }
    return true;
}

fn parse_ipv4(ip: const u8[:], out: u8[4]&) -> bool {
    var parts: i64 = 0;
    var pos:   i64 = 0;
    while parts < 4 {
        if pos >= ip.len { return false; }
        var val:    i64 = 0;
        var digits: i64 = 0;
        while pos < ip.len && ip[pos] >= '0' && ip[pos] <= '9' {
            val = val * 10 + (ip[pos] - '0');
            if val > 255 { return false; }
            pos += 1;
            digits += 1;
        }
        if digits == 0 { return false; }
        out[parts] = val as! u8;
        parts += 1;
        if parts < 4 {
            if pos >= ip.len || ip[pos] != '.' { return false; }
            pos += 1;
        }
    }
    return pos == ip.len;
}

fn is_ipv4_allowed(oct: u8[4], allow_private: bool) -> bool {
    let a = oct[0] as i32;
    let b = oct[1] as i32;
    // Always block unspecified (0/8), multicast/reserved (>=224), and link-local/cloud metadata (169.254/16).
    if a == 0 || a >= 224 { return false; }
    if a == 169 && b == 254 { return false; }
    if !allow_private {
        if a == 127 || a == 10 { return false; }
        if a == 172 && b >= 16 && b <= 31 { return false; }
        if a == 192 && b == 168 { return false; }
        if a == 100 && b >= 64 && b <= 127 { return false; }
    }
    return true;
}

// Default SSRF-safe IP policy (handles IPv4, IPv6, and IPv4-mapped IPv6 `::ffff:a.b.c.d`).
fn is_ip_allowed(ip: const u8[:], allow_private: bool) -> bool {
    if ip.len == 0 { return false; }
    var v4: u8[4] = [0; 4];
    if parse_ipv4(ip, v4) {
        return is_ipv4_allowed(v4, allow_private);
    }
    // Check IPv4-mapped IPv6 (`::ffff:a.b.c.d`)
    if ip.len > 7 && eq_ci(ip[..7], "::ffff:") {
        if parse_ipv4(ip[7..], v4) {
            return is_ipv4_allowed(v4, allow_private);
        }
    }
    // IPv6 checks
    if ip == "::" || ip == "0:0:0:0:0:0:0:0" { return false; }
    if ip == "::1" || ip == "0:0:0:0:0:0:0:1" { return allow_private; }
    // Link-local fe80::/10, multicast ff00::/8
    if ip.len >= 3 {
        let c0 = ascii_lower(ip[0]);
        let c1 = ascii_lower(ip[1]);
        let c2 = ascii_lower(ip[2]);
        if c0 == 'f' && c1 == 'f' { return false; }
        if c0 == 'f' && c1 == 'e' && (c2 == '8' || c2 == '9' || c2 == 'a' || c2 == 'b') { return false; }
        if !allow_private && c0 == 'f' && (c1 == 'c' || c1 == 'd') { return false; }
    }
    return true;
}

fn env_ci(upper: const u8[:], lower: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    if env(upper, out) && out.len > 0 { return true; }
    out.clear();
    if env(lower, out) && out.len > 0 { return true; }
    return false;
}

fn host_matches_no_proxy(host: const u8[:]) -> bool {
    var np: u8[>..] = [];
    if !env_ci("NO_PROXY", "no_proxy", np) { return false; }
    var pos: i64 = 0;
    while pos < np.len {
        var end = pos;
        while end < np.len && np[end] != ',' { end += 1; }
        var item = trim(np[pos..end]);
        pos = end + 1;
        if item.len == 0 { continue; }
        if item == "*" { return true; }
        // Strip optional :port from no_proxy entry
        let colon = find(item, ":");
        if colon >= 0 { item = item[..colon]; }
        if item.len == 0 { continue; }
        if eq_ci(host, item) { return true; }
        if item[0] == '.' {
            if host.len > item.len && eq_ci(host[host.len - item.len..], item) { return true; }
            if eq_ci(host, item[1..]) { return true; }
        } else if host.len > item.len && host[host.len - item.len - 1] == '.' &&
                  eq_ci(host[host.len - item.len..], item) {
            return true;
        }
    }
    return false;
}

fn resolve_proxy_url(is_https: bool, target_host: const u8[:], proxy_out: ParsedUrl&) -> bool {
    if host_matches_no_proxy(target_host) { return false; }
    var raw: u8[>..] = [];
    let found = if is_https { env_ci("HTTPS_PROXY", "https_proxy", raw) }
                else { env_ci("HTTP_PROXY", "http_proxy", raw) };
    if !found { return false; }
    let trimmed = trim(raw[..]);
    if trimmed.len == 0 { return false; }
    var full: u8[>..] = [];
    if !contains_ci(trimmed, "://") {
        full.append("http://");
        full.append(trimmed);
    } else {
        full.append(trimmed);
    }
    return parse_url(full[..], proxy_out);
}

fn remaining_ms(deadline_ns: i64, cap_ms: i32) -> i32 {
    if deadline_ns <= 0 { return cap_ms; }
    let rem = deadline_ns - time::monotonic_ns();
    if rem <= 0 { return 0; }
    let ms = (rem + 999999) / 1000000;
    var r: i32 = if ms > 2147483647 { 2147483647 } else { ms as! i32 };
    if cap_ms > 0 && r > cap_ms { r = cap_ms; }
    return r;
}

// Write all bytes over raw TCP or TLS with timeout & cancellation.
// Returns 1 ok, -1 canceled/peer closed, 0 error/timeout.
fn transport_write_all(sock: i64, is_tls: bool, tc: tls::Conn, data: const u8[:],
                       deadline_ns: i64, cancel: sync::CancelToken, cancel_fd: i64, peer_fd: i64) -> i32 {
    var off: i64 = 0;
    while off < data.len {
        if sync::cancel_token_is_canceled(cancel) { return -1; }
        var n:       i64 = 0;
        var need_ev: i32 = 2; // POLLOUT
        if is_tls {
            n = tls::write_some(tc, data[off..]);
            if n == -2 { need_ev = 1; n = -2; }
            else if n == -3 { need_ev = 2; n = -2; }
        } else {
            n = net::write_some(sock, data[off..]);
            if n == 0 { n = -2; }
        }
        if n > 0 { off += n; continue; }
        if n == -1 { return 0; }
        let wms = remaining_ms(deadline_ns, 5000);
        if deadline_ns > 0 && wms <= 0 { return 0; }
        let pr = net::poll_multi(sock, need_ev, cancel_fd, peer_fd, wms);
        if pr <= 0 { return 0; }
        if (pr & 6) != 0 { return -1; }
    }
    return 1;
}

// Read one chunk from raw TCP or TLS into `out` with timeout & cancellation.
// Returns >0 bytes, 0 EOF, -1 canceled/peer closed, -2 transport error, -3 timeout.
fn transport_read_chunk(sock: i64, is_tls: bool, tc: tls::Conn, out: u8[>..]&, max: i64,
                        timeout_ms: i32, cancel: sync::CancelToken, cancel_fd: i64, peer_fd: i64) -> i64 {
    if sync::cancel_token_is_canceled(cancel) { return -1; }
    let deadline = if timeout_ms > 0 { time::monotonic_ns() + (timeout_ms as i64) * 1000000 } else { 0 };
    while true {
        if sync::cancel_token_is_canceled(cancel) { return -1; }
        if is_tls && tls::pending(tc) > 0 {
            let n = tls::read_some(tc, out, max);
            if n >= 0 { return n; }
            if n == -1 { return -2; }
        }
        var n:       i64 = 0;
        var need_ev: i32 = 1; // POLLIN
        if is_tls {
            n = tls::read_some(tc, out, max);
            if n == -3 { need_ev = 2; }
            else if n == -2 { need_ev = 1; }
            else if n >= 0 { return n; }
            else { return -2; }
        } else {
            n = net::read_some(sock, out, max);
            if n >= 0 { return n; }
            if n == -1 { return -2; }
        }
        var wms: i32 = timeout_ms;
        if timeout_ms > 0 {
            wms = remaining_ms(deadline, timeout_ms);
            if wms <= 0 { return -3; }
        }
        let pr = net::poll_multi(sock, need_ev, cancel_fd, peer_fd, wms);
        if pr == 0 { return -3; }
        if pr < 0 { return -2; }
        if (pr & 6) != 0 { return -1; }
    }
    return -2;
}

fn find_header_end(buf: const u8[:]) -> i64 {
    var i: i64 = 0;
    while i + 3 < buf.len {
        if buf[i] == '\r' && buf[i + 1] == '\n' && buf[i + 2] == '\r' && buf[i + 3] == '\n' {
            return i + 4;
        }
        i += 1;
    }
    return -1;
}

fn find_crlf(buf: const u8[:], start: i64) -> i64 {
    var i = start;
    while i + 1 < buf.len {
        if buf[i] == '\r' && buf[i + 1] == '\n' { return i; }
        i += 1;
    }
    return -1;
}

struct ParsedHeaders {
    status:         i32        = 0,
    content_length: i64        = -1,
    chunked:        bool       = false,
    content_range:  u8[..128]  = "",
    location:       u8[..2048] = "",
    content_type:   u8[..128]  = "",
}

fn parse_response_headers(hdrs: const u8[:], out: ParsedHeaders&) -> bool {
    out = ParsedHeaders { .. };
    let eol = find_crlf(hdrs, 0);
    if eol < 12 { return false; }
    let line0 = hdrs[..eol];
    if !eq_ci(line0[..5], "HTTP/") { return false; }
    let sp1 = find(line0, " ");
    if sp1 < 0 || sp1 + 4 > line0.len { return false; }
    let code_s = line0[sp1 + 1..sp1 + 4];
    let st, ok = parse_int(code_s, 10);
    if !ok || st < 100 || st > 599 { return false; }
    out.status = st as! i32;

    var pos = eol + 2;
    while pos < hdrs.len {
        let nl = find_crlf(hdrs, pos);
        let end = if nl >= 0 { nl } else { hdrs.len };
        if end == pos { break; }
        let line = hdrs[pos..end];
        let colon = find(line, ":");
        if colon > 0 {
            let k = trim(line[..colon]);
            let v = trim(line[colon + 1..]);
            if eq_ci(k, "Content-Length") {
                let cl, ok_cl = parse_int(v, 10);
                if ok_cl && cl >= 0 { out.content_length = cl; }
            } else if eq_ci(k, "Transfer-Encoding") {
                if contains_ci(v, "chunked") { out.chunked = true; }
            } else if eq_ci(k, "Content-Range") {
                out.content_range.clear();
                let take = if v.len > 128 { 128 } else { v.len };
                out.content_range.append(v[..take]);
            } else if eq_ci(k, "Location") {
                out.location.clear();
                let take = if v.len > 2048 { 2048 } else { v.len };
                out.location.append(v[..take]);
            } else if eq_ci(k, "Content-Type") {
                out.content_type.clear();
                let take = if v.len > 128 { 128 } else { v.len };
                out.content_type.append(v[..take]);
            }
        }
        if nl < 0 { break; }
        pos = nl + 2;
    }
    return true;
}

fn header_blob_has(hdrs: const u8[:], name: const u8[:]) -> bool {
    var pos: i64 = 0;
    while pos < hdrs.len {
        var end = pos;
        while end < hdrs.len && hdrs[end] != '\n' { end += 1; }
        var line = hdrs[pos..end];
        if line.len > 0 && line[line.len - 1] == '\r' { line = line[..line.len - 1]; }
        let colon = find(line, ":");
        if colon > 0 && eq_ci(trim(line[..colon]), name) { return true; }
        pos = end + 1;
    }
    return false;
}

fn append_custom_headers(out: u8[>..]&, hdrs: const u8[:], strip_auth: bool) {
    var pos: i64 = 0;
    while pos < hdrs.len {
        var end = pos;
        while end < hdrs.len && hdrs[end] != '\n' { end += 1; }
        var line = hdrs[pos..end];
        if line.len > 0 && line[line.len - 1] == '\r' { line = line[..line.len - 1]; }
        let colon = find(line, ":");
        if colon > 0 {
            let k = trim(line[..colon]);
            if !(strip_auth && eq_ci(k, "Authorization")) &&
               !eq_ci(k, "Host") && !eq_ci(k, "Content-Length") && !eq_ci(k, "Connection") {
                out.append(line);
                out.append("\r\n");
            }
        }
        pos = end + 1;
    }
}

fn resolve_redirect_url(cur: const ParsedUrl&, loc: const u8[:], out: u8[>..]&) -> bool {
    out.clear();
    let l = trim(loc);
    if l.len == 0 { return false; }
    if (l.len >= 7 && eq_ci(l[..7], "http://")) || (l.len >= 8 && eq_ci(l[..8], "https://")) {
        out.append(l);
        return true;
    }
    let scheme = if cur.is_https { "https://" } else { "http://" };
    if l.len >= 2 && l[0] == '/' && l[1] == '/' {
        out.append(if cur.is_https { "https:" } else { "http:" });
        out.append(l);
        return true;
    }
    out.append(scheme);
    out.append(cur.host_header[..]);
    if l[0] == '/' {
        out.append(l);
    } else {
        out.push('/');
        out.append(l);
    }
    return true;
}

fn parse_hex_chunk_size(line: const u8[:], size_out: i64&) -> bool {
    let semi = find(line, ";");
    let raw = trim(if semi >= 0 { line[..semi] } else { line });
    if raw.len == 0 || raw.len > 15 { return false; }
    var v: i64 = 0;
    for i in raw.len {
        let c = raw[i];
        var d: i64 = -1;
        if c >= '0' && c <= '9' { d = c - '0'; }
        else if c >= 'a' && c <= 'f' { d = c - 'a' + 10; }
        else if c >= 'A' && c <= 'F' { d = c - 'A' + 10; }
        else { return false; }
        v = (v << 4) | d;
    }
    size_out = v;
    return true;
}

// Resolve DNS and connect directly to an approved numeric IP (zero second DNS lookup).
fn open_checked_socket<OnConnectIp>(host: const u8[:], port: i32, connect_ms: i32, cancel_fd: i64,
                                    err: u8[>..]&) -> i64 {
    var ips: u8[>..] = [];
    if !net::resolve(host, ips) || ips.len == 0 {
        format(err, "DNS resolution failed for ", host);
        return -1;
    }
    var pos: i64 = 0;
    var any_allowed = false;
    while pos < ips.len {
        var end = pos;
        while end < ips.len && ips[end] != '\n' { end += 1; }
        let ip = ips[pos..end];
        pos = end + 1;
        if ip.len == 0 { continue; }
        if !OnConnectIp(ip) {
            err.clear();
            format(err, "outbound IP ", ip, " blocked by policy");
            return -1;
        }
        any_allowed = true;
    }
    if !any_allowed {
        err.append("no usable IP addresses resolved");
        return -1;
    }
    pos = 0;
    while pos < ips.len {
        var end = pos;
        while end < ips.len && ips[end] != '\n' { end += 1; }
        let ip = ips[pos..end];
        pos = end + 1;
        if ip.len == 0 { continue; }
        let fd = net::connect_ip(ip, port, connect_ms, cancel_fd);
        if fd > 0 { return fd; }
    }
    format(err, "failed to connect to ", host, ":", port);
    return -1;
}

// Open connected TCP/TLS transport for `target` (with optional HTTP/HTTPS proxy tunneling)
// and send HTTP/1.1 request + read response headers into `hdr_out` and leftover bytes into `leftover`.
// Returns 1 ok, -1 canceled/peer closed, 0 error.
fn connect_and_exchange_headers<OnConnectIp>(
    req:      const Request&, method: const u8[:], target: const ParsedUrl&,
    payload:  const u8[:], strip_auth: bool, deadline_ns: i64,
    cancel:   sync::CancelToken, cancel_fd: i64, peer_fd: i64,
    sock_out: i64&, tls_out: tls::Conn&, is_tls_out: bool&,
    hdr_out:  ParsedHeaders&, raw_hdrs_out: u8[>..]&, leftover: u8[>..]&, err: u8[>..]&,
) -> i32 {
    sock_out = -1;
    tls_out = tls::Conn { .. };
    is_tls_out = false;
    hdr_out = ParsedHeaders { .. };
    raw_hdrs_out.clear();
    leftover.clear();

    var proxy = ParsedUrl { .. };
    let use_proxy = req.use_env_proxy && resolve_proxy_url(target.is_https, target.host[..], proxy);

    // Check target IP policy BEFORE connecting (even when proxied, verify direct IP unless proxy handles remote DNS).
    var sock: i64 = -1;
    let c_ms = remaining_ms(deadline_ns, req.connect_timeout_ms);
    if deadline_ns > 0 && c_ms <= 0 { err.append("connect timeout"); return 0; }

    if use_proxy {
        // Connect to proxy (proxy is typically local/configured host; allow connecting directly via net::connect_tcp).
        sock = net::connect_tcp(proxy.host[..], proxy.port, c_ms);
        if sock <= 0 {
            format(err, "failed to connect to proxy ", proxy.host[..], ":", proxy.port);
            return 0;
        }
        if target.is_https {
            var creq: u8[>..] = [];
            format(creq, "CONNECT ", target.host[..], ":", target.port, " HTTP/1.1\r\nHost: ",
                   target.host[..], ":", target.port, "\r\n\r\n");
            let wr = transport_write_all(sock, false, tls::Conn { .. }, creq[..], deadline_ns, cancel, cancel_fd, peer_fd);
            if wr != 1 {
                net::close_abort(sock);
                if wr == -1 { err.append("canceled"); return -1; }
                err.append("proxy CONNECT write failed");
                return 0;
            }
            var cbuf: u8[>..] = [];
            var hend: i64     = -1;
            while hend < 0 {
                let wms = remaining_ms(deadline_ns, 5000);
                if deadline_ns > 0 && wms <= 0 { net::close_abort(sock); err.append("proxy CONNECT timeout"); return 0; }
                let rn = transport_read_chunk(sock, false, tls::Conn { .. }, cbuf, 4096, wms, cancel, cancel_fd, peer_fd);
                if rn == -1 { net::close_abort(sock); err.append("canceled"); return -1; }
                if rn <= 0 { net::close_abort(sock); err.append("proxy CONNECT failed"); return 0; }
                hend = find_header_end(cbuf[..]);
                if cbuf.len > 16384 && hend < 0 { net::close_abort(sock); err.append("proxy header too large"); return 0; }
            }
            var chdr = ParsedHeaders { .. };
            if !parse_response_headers(cbuf[..hend], chdr) || chdr.status != 200 {
                net::close_abort(sock);
                format(err, "proxy CONNECT rejected with HTTP ", chdr.status);
                return 0;
            }
        }
    } else {
        sock = open_checked_socket(target.host[..], target.port, c_ms, cancel_fd, err) { ip => OnConnectIp(ip) };
        if sock <= 0 {
            if sync::cancel_token_is_canceled(cancel) { err.clear(); err.append("canceled"); return -1; }
            return 0;
        }
    }

    var tc = tls::Conn { .. };
    var is_tls = false;
    if target.is_https {
        tc = tls::client_open(sock, target.host[..], req.ca_file[..], req.cert_file[..], req.key_file[..], req.verify_tls);
        if !tls::conn_valid(tc) {
            net::close_abort(sock);
            err.append("TLS initialization failed");
            return 0;
        }
        let hms = remaining_ms(deadline_ns, req.connect_timeout_ms);
        if deadline_ns > 0 && hms <= 0 {
            tls::conn_close(tc, true);
            net::close_abort(sock);
            err.append("TLS handshake timeout");
            return 0;
        }
        let hr = tls::handshake(tc, hms, cancel_fd, peer_fd);
        if hr != 1 {
            tls::last_error(tc, err);
            if err.len == 0 { err.append(if hr == -1 { "canceled" } else { "TLS handshake failed" }); }
            tls::conn_close(tc, true);
            net::close_abort(sock);
            return if hr == -1 { -1 } else { 0 };
        }
        is_tls = true;
    }

    // Build HTTP/1.1 request
    var wire: u8[>..] = [];
    wire.append(method);
    wire.push(' ');
    if use_proxy && !target.is_https {
        wire.append("http://");
        wire.append(target.host_header[..]);
        wire.append(target.path[..]);
    } else {
        wire.append(target.path[..]);
    }
    wire.append(" HTTP/1.1\r\nHost: ");
    wire.append(target.host_header[..]);
    wire.append("\r\nConnection: close\r\n");
    if !header_blob_has(req.headers[..], "User-Agent") {
        wire.append("User-Agent: klang-http/1.0\r\n");
    }
    append_custom_headers(wire, req.headers[..], strip_auth);
    if req.gzip_body && payload.len > 0 && !header_blob_has(req.headers[..], "Content-Encoding") {
        wire.append("Content-Encoding: gzip\r\n");
    }
    if payload.len > 0 || method == "POST" || method == "PUT" || method == "PATCH" {
        format(wire, "Content-Length: ", payload.len, "\r\n");
    }
    wire.append("\r\n");
    if payload.len > 0 { wire.append(payload); }

    let wr = transport_write_all(sock, is_tls, tc, wire[..], deadline_ns, cancel, cancel_fd, peer_fd);
    if wr != 1 {
        if is_tls { tls::conn_close(tc, true); }
        net::close_abort(sock);
        if wr == -1 { err.append("canceled"); return -1; }
        err.append("HTTP write failed");
        return 0;
    }

    // Read response headers (handle 100 Continue if sent)
    var rbuf: u8[>..] = [];
    while true {
        var hend = find_header_end(rbuf[..]);
        while hend < 0 {
            let wms = remaining_ms(deadline_ns, 5000);
            if deadline_ns > 0 && wms <= 0 {
                if is_tls { tls::conn_close(tc, true); }
                net::close_abort(sock);
                err.append("HTTP response header timeout");
                return 0;
            }
            let rn = transport_read_chunk(sock, is_tls, tc, rbuf, 8192, wms, cancel, cancel_fd, peer_fd);
            if rn == -1 {
                if is_tls { tls::conn_close(tc, true); }
                net::close_abort(sock);
                err.append("canceled");
                return -1;
            }
            if rn == -3 {
                if deadline_ns > 0 && remaining_ms(deadline_ns, 1) <= 0 {
                    if is_tls { tls::conn_close(tc, true); }
                    net::close_abort(sock);
                    err.append("HTTP timeout");
                    return 0;
                }
                continue;
            }
            if rn <= 0 {
                if is_tls { tls::conn_close(tc, true); }
                net::close_abort(sock);
                err.append("upstream closed connection before response headers");
                return 0;
            }
            hend = find_header_end(rbuf[..]);
            if rbuf.len > 65536 && hend < 0 {
                if is_tls { tls::conn_close(tc, true); }
                net::close_abort(sock);
                err.append("HTTP response headers too large");
                return 0;
            }
        }
        if !parse_response_headers(rbuf[..hend], hdr_out) {
            if is_tls { tls::conn_close(tc, true); }
            net::close_abort(sock);
            err.append("malformed HTTP response");
            return 0;
        }
        if hdr_out.status >= 100 && hdr_out.status < 200 && hdr_out.status != 101 {
            // Discard interim 1xx headers and continue reading final status.
            var rem: u8[>..] = [];
            if hend < rbuf.len { rem.append(rbuf[hend..]); }
            rbuf.clear();
            rbuf.append(rem[..]);
            continue;
        }
        raw_hdrs_out.append(rbuf[..hend]);
        if hend < rbuf.len { leftover.append(rbuf[hend..]); }
        break;
    }

    sock_out = sock;
    tls_out = tc;
    is_tls_out = is_tls;
    return 1;
}

fn read_chunked_bounded(sock: i64, is_tls: bool, tc: tls::Conn,
                        buf:    u8[>..]&, max_bytes: i64, deadline_ns: i64,
                        cancel: sync::CancelToken, cancel_fd: i64, peer_fd: i64,
                        body_out: u8[>..]&, err: u8[>..]&) -> bool {
    var pos: i64 = 0;
    while true {
        var crlf = find_crlf(buf[..], pos);
        while crlf < 0 {
            let wms = remaining_ms(deadline_ns, 5000);
            if deadline_ns > 0 && wms <= 0 { err.append("HTTP chunked timeout"); return false; }
            let n = transport_read_chunk(sock, is_tls, tc, buf, 16384, wms, cancel, cancel_fd, peer_fd);
            if n <= 0 { err.append("unexpected EOF in chunked header"); return false; }
            crlf = find_crlf(buf[..], pos);
            if buf.len - pos > 4096 && crlf < 0 { err.append("chunk header too long"); return false; }
        }
        var csz: i64 = 0;
        if !parse_hex_chunk_size(buf[pos..crlf], csz) {
            err.append("invalid chunk size");
            return false;
        }
        pos = crlf + 2;
        if csz == 0 { return true; }
        if body_out.len + csz > max_bytes {
            err.append("response body exceeds max_response_bytes");
            return false;
        }
        var need = csz;
        while need > 0 {
            if pos < buf.len {
                let avail = buf.len - pos;
                let take = if avail < need { avail } else { need };
                body_out.append(buf[pos..pos + take]);
                pos += take;
                need -= take;
                if pos == buf.len { buf.clear(); pos = 0; }
            } else {
                buf.clear();
                pos = 0;
                let wms = remaining_ms(deadline_ns, 5000);
                if deadline_ns > 0 && wms <= 0 { err.append("HTTP chunked read timeout"); return false; }
                let want = if need > 32768 { 32768 } else { need };
                let n = transport_read_chunk(sock, is_tls, tc, buf, want, wms, cancel, cancel_fd, peer_fd);
                if n <= 0 { err.append("unexpected EOF in chunk data"); return false; }
            }
        }
        // Consume trailing CRLF after chunk payload
        while buf.len - pos < 2 {
            let wms = remaining_ms(deadline_ns, 5000);
            if deadline_ns > 0 && wms <= 0 { err.append("HTTP chunked trailer timeout"); return false; }
            let n = transport_read_chunk(sock, is_tls, tc, buf, 4096, wms, cancel, cancel_fd, peer_fd);
            if n <= 0 { err.append("unexpected EOF after chunk"); return false; }
        }
        if buf[pos] != '\r' || buf[pos + 1] != '\n' {
            err.append("malformed chunk framing");
            return false;
        }
        pos += 2;
        if pos >= 16384 && pos <= buf.len {
            var rem: u8[>..] = [];
            rem.append(buf[pos..]);
            buf.clear();
            buf.append(rem[..]);
            pos = 0;
        }
    }
    return true;
}

fn reset_response(resp: Response&) {
    resp.status = 0;
    resp.content_length = -1;
    resp.content_range.clear();
    resp.location.clear();
    resp.content_type.clear();
    resp.headers_raw.clear();
    resp.body.clear();
}

fn reset_stream(out: Stream&) {
    out.sock = -1;
    out.tls_conn = tls::Conn { .. };
    out.is_tls = false;
    out.cancel = sync::CancelToken { .. };
    out.cancel_fd = 0;
    out.peer_fd = 0;
    out.status = 0;
    out.chunked = false;
    out.content_length = -1;
    out.body_read = 0;
    out.chunk_rem = 0;
    out.chunk_state = 0;
    out.eof = false;
    out.aborted = false;
    out.raw_buf.clear();
    out.raw_pos = 0;
}

// Synchronous bounded HTTP/HTTPS request with custom per-hop pre-connect IP policy block:
//   http::request_checked(req, resp, err) { ip => ... }
fn request_checked<OnConnectIp>(req: const Request&, resp: Response&, err: u8[>..]&) -> bool {
    reset_response(resp);
    err.clear();
    if g_lb_depth > 0 {
        return loopback_try_dispatch(req.method[..], req.url[..], resp, err);
    }
    let deadline_ns = if req.timeout_ms > 0 {
        time::monotonic_ns() + (req.timeout_ms as i64) * 1000000
    } else { 0 };

    var cur_url: u8[>..] = [];
    cur_url.append(req.url[..]);
    var cur_method: u8[..16] = req.method;
    var payload:    u8[>..]  = [];
    if req.body.len > 0 {
        if req.gzip_body {
            if !gzip::compress(req.body[..], 6, payload) {
                err.append("gzip compression failed");
                return false;
            }
        } else {
            payload.append(req.body[..]);
        }
    }

    var orig_host: u8[..256] = "";
    var orig_port: i32       = 0;
    var orig_https = false;
    var hops: i32 = 0;
    let max_hops: i32 = if req.follow_redirects { (if req.max_redirects > 0 { req.max_redirects } else { 5 }) } else { 0 };
    let no_cancel = sync::cancel_token_none();

    while true {
        var target = ParsedUrl { .. };
        if !parse_url(cur_url[..], target) {
            err.append("invalid HTTP URL");
            return false;
        }
        if hops == 0 {
            orig_host = target.host;
            orig_port = target.port;
            orig_https = target.is_https;
        }
        let cross_origin = hops > 0 && (target.host[..] != orig_host[..] || target.port != orig_port || target.is_https != orig_https);

        var sock: i64 = -1;
        var tc = tls::Conn { .. };
        var is_tls = false;
        var hdrs = ParsedHeaders { .. };
        var raw_hdrs: u8[>..] = [];
        var leftover: u8[>..] = [];
        let xr = connect_and_exchange_headers(
            req, cur_method[..], target, payload[..], cross_origin, deadline_ns,
            no_cancel, 0, 0, sock, tc, is_tls, hdrs, raw_hdrs, leftover, err) { ip => OnConnectIp(ip) };
        if xr != 1 { return false; }

        let is_redir = (hdrs.status == 301 || hdrs.status == 302 || hdrs.status == 303 ||
                        hdrs.status == 307 || hdrs.status == 308) && hdrs.location.len > 0;
        if is_redir && hops < max_hops {
            if is_tls { tls::conn_close(tc, false); }
            net::close(sock);
            var next_url: u8[>..] = [];
            if !resolve_redirect_url(target, hdrs.location[..], next_url) {
                err.append("invalid redirect Location");
                return false;
            }
            cur_url.clear();
            cur_url.append(next_url[..]);
            if hdrs.status == 303 || ((hdrs.status == 301 || hdrs.status == 302) && cur_method[..] == "POST") {
                cur_method = "GET";
                payload.clear();
            }
            hops += 1;
            continue;
        }

        resp.status = hdrs.status;
        resp.content_length = hdrs.content_length;
        resp.content_range = hdrs.content_range;
        resp.location = hdrs.location;
        resp.content_type = hdrs.content_type;
        resp.headers_raw.append(raw_hdrs[..]);

        var ok_body = true;
        let max_b = if req.max_response_bytes >= 0 { req.max_response_bytes } else { 1048576 };
        let no_body = cur_method[..] == "HEAD" || hdrs.status == 204 || hdrs.status == 304;
        if !no_body {
            if hdrs.chunked {
                ok_body = read_chunked_bounded(sock, is_tls, tc, leftover, max_b, deadline_ns, no_cancel, 0, 0, resp.body, err);
            } else if hdrs.content_length >= 0 {
                if hdrs.content_length > max_b {
                    err.append("response Content-Length exceeds max_response_bytes");
                    ok_body = false;
                } else {
                    if leftover.len > 0 {
                        let take = if leftover.len > hdrs.content_length { hdrs.content_length } else { leftover.len };
                        resp.body.append(leftover[..take]);
                    }
                    while resp.body.len < hdrs.content_length {
                        let wms = remaining_ms(deadline_ns, 5000);
                        if deadline_ns > 0 && wms <= 0 { err.append("HTTP body timeout"); ok_body = false; break; }
                        let rem = hdrs.content_length - resp.body.len;
                        let want = if rem > 32768 { 32768 } else { rem };
                        let n = transport_read_chunk(sock, is_tls, tc, resp.body, want, wms, no_cancel, 0, 0);
                        if n == -3 { continue; }
                        if n <= 0 { err.append("unexpected EOF reading HTTP body"); ok_body = false; break; }
                    }
                }
            } else {
                if leftover.len > max_b {
                    err.append("response body exceeds max_response_bytes");
                    ok_body = false;
                } else {
                    resp.body.append(leftover[..]);
                    while true {
                        let wms = remaining_ms(deadline_ns, 5000);
                        if deadline_ns > 0 && wms <= 0 { err.append("HTTP body timeout"); ok_body = false; break; }
                        let before = resp.body.len;
                        let n = transport_read_chunk(sock, is_tls, tc, resp.body, 32768, wms, no_cancel, 0, 0);
                        if n == 0 { break; }
                        if n == -3 { continue; }
                        if n < 0 { err.append("HTTP body read failed"); ok_body = false; break; }
                        if resp.body.len > max_b {
                            resp.body.resize(before);
                            err.append("response body exceeds max_response_bytes");
                            ok_body = false;
                            break;
                        }
                    }
                }
            }
        }

        if is_tls { tls::conn_close(tc, !ok_body); }
        if ok_body { net::close(sock); } else { net::close_abort(sock); }
        return ok_body;
    }
    return false;
}

// Synchronous bounded HTTP/HTTPS request using the built-in SSRF-safe IP policy (`req.allow_private`).
fn request(req: const Request&, resp: Response&, err: u8[>..]&) -> bool {
    let allow_priv = req.allow_private;
    return request_checked(req, resp, err) { ip => is_ip_allowed(ip, allow_priv) };
}

// Start a non-blocking / millisecond-cancellable HTTP/HTTPS streaming response (SSE / load tests)
// with custom per-hop pre-connect IP policy block:
//   http::stream_start_checked(req, cancel, peer_fd, stream, err) { ip => ... }
fn stream_start_checked<OnConnectIp>(req: const Request&, cancel: sync::CancelToken, peer_fd: i64,
                                     out: Stream&, err: u8[>..]&) -> bool {
    reset_stream(out);
    err.clear();
    let deadline_ns = if req.timeout_ms > 0 {
        time::monotonic_ns() + (req.timeout_ms as i64) * 1000000
    } else { 0 };
    let c_clone = sync::cancel_token_clone(cancel);
    let cancel_fd = sync::cancel_token_poll_fd(c_clone);

    var cur_url: u8[>..] = [];
    cur_url.append(req.url[..]);
    var cur_method: u8[..16] = req.method;
    var payload:    u8[>..]  = [];
    if req.body.len > 0 {
        if req.gzip_body {
            if !gzip::compress(req.body[..], 6, payload) {
                var ct = c_clone;
                sync::cancel_token_release(ct);
                err.append("gzip compression failed");
                return false;
            }
        } else {
            payload.append(req.body[..]);
        }
    }

    var orig_host: u8[..256] = "";
    var orig_port: i32       = 0;
    var orig_https = false;
    var hops: i32 = 0;
    let max_hops: i32 = if req.follow_redirects { (if req.max_redirects > 0 { req.max_redirects } else { 5 }) } else { 0 };

    while true {
        var target = ParsedUrl { .. };
        if !parse_url(cur_url[..], target) {
            var ct = c_clone; sync::cancel_token_release(ct);
            err.append("invalid HTTP URL");
            return false;
        }
        if hops == 0 {
            orig_host = target.host;
            orig_port = target.port;
            orig_https = target.is_https;
        }
        let cross_origin = hops > 0 && (target.host[..] != orig_host[..] || target.port != orig_port || target.is_https != orig_https);
        var sock: i64 = -1;
        var tc = tls::Conn { .. };
        var is_tls = false;
        var hdrs = ParsedHeaders { .. };
        var raw_hdrs: u8[>..] = [];
        var leftover: u8[>..] = [];
        let xr = connect_and_exchange_headers(
            req, cur_method[..], target, payload[..], cross_origin, deadline_ns,
            c_clone, cancel_fd, peer_fd, sock, tc, is_tls, hdrs, raw_hdrs, leftover, err) { ip => OnConnectIp(ip) };
        if xr != 1 {
            var ct = c_clone; sync::cancel_token_release(ct);
            return false;
        }
        let is_redir = (hdrs.status == 301 || hdrs.status == 302 || hdrs.status == 303 ||
                        hdrs.status == 307 || hdrs.status == 308) && hdrs.location.len > 0;
        if is_redir && hops < max_hops {
            if is_tls { tls::conn_close(tc, false); }
            net::close(sock);
            var next_url: u8[>..] = [];
            if !resolve_redirect_url(target, hdrs.location[..], next_url) {
                var ct = c_clone; sync::cancel_token_release(ct);
                err.append("invalid redirect Location");
                return false;
            }
            cur_url.clear(); cur_url.append(next_url[..]);
            if hdrs.status == 303 || ((hdrs.status == 301 || hdrs.status == 302) && cur_method[..] == "POST") {
                cur_method = "GET";
                payload.clear();
            }
            hops += 1;
            continue;
        }
        out.sock = sock;
        out.tls_conn = tc;
        out.is_tls = is_tls;
        out.cancel = c_clone;
        out.cancel_fd = cancel_fd;
        out.peer_fd = peer_fd;
        out.status = hdrs.status;
        out.chunked = hdrs.chunked;
        out.content_length = hdrs.content_length;
        out.eof = (cur_method[..] == "HEAD" || hdrs.status == 204 || hdrs.status == 304 || hdrs.content_length == 0);
        if leftover.len > 0 { out.raw_buf.append(leftover[..]); }
        return true;
    }
    var ct = c_clone; sync::cancel_token_release(ct);
    return false;
}

fn stream_start(req: const Request&, cancel: sync::CancelToken, peer_fd: i64,
                out: Stream&, err: u8[>..]&) -> bool {
    let allow_priv = req.allow_private;
    return stream_start_checked(req, cancel, peer_fd, out, err) { ip => is_ip_allowed(ip, allow_priv) };
}

fn stream_compact(s: Stream&) {
    if s.raw_pos == 0 { return; }
    if s.raw_pos >= s.raw_buf.len {
        s.raw_buf.clear();
        s.raw_pos = 0;
        return;
    }
    if s.raw_pos >= 8192 {
        var tmp: u8[>..] = [];
        tmp.append(s.raw_buf[s.raw_pos..]);
        s.raw_buf.clear();
        s.raw_buf.append(tmp[..]);
        s.raw_pos = 0;
    }
}

// Read next available stream bytes into `dst`.
// Returns >0 bytes, 0 clean EOF, -1 canceled/peer disconnected, -2 error, -3 timeout_ms elapsed.
fn stream_read(s: Stream&, dst: u8[:], timeout_ms: i32 = 200) -> i64 {
    if dst.len == 0 { return 0; }
    if s.aborted || sync::cancel_token_is_canceled(s.cancel) {
        s.aborted = true;
        return -1;
    }
    if s.peer_fd > 0 && net::poll_multi(0, 0, 0, s.peer_fd, 0) > 0 {
        s.aborted = true;
        return -1;
    }
    if s.eof { return 0; }
    if s.sock <= 0 { return -2; }

    let deadline = if timeout_ms > 0 { time::monotonic_ns() + (timeout_ms as i64) * 1000000 } else { 0 };

    while true {
        if sync::cancel_token_is_canceled(s.cancel) { s.aborted = true; return -1; }

        if s.chunked {
            if s.chunk_state == 3 { s.eof = true; return 0; }
            if s.chunk_state == 1 && s.raw_pos < s.raw_buf.len {
                let avail = s.raw_buf.len - s.raw_pos;
                var take = if avail < s.chunk_rem { avail } else { s.chunk_rem };
                if take > dst.len { take = dst.len; }
                for i in take { dst[i] = s.raw_buf[s.raw_pos + i]; }
                s.raw_pos += take;
                s.chunk_rem -= take;
                s.body_read += take;
                if s.chunk_rem == 0 { s.chunk_state = 2; }
                stream_compact(s);
                return take;
            }
            if s.chunk_state == 2 && s.raw_buf.len - s.raw_pos >= 2 {
                if s.raw_buf[s.raw_pos] != '\r' || s.raw_buf[s.raw_pos + 1] != '\n' { return -2; }
                s.raw_pos += 2;
                s.chunk_state = 0;
                stream_compact(s);
                continue;
            }
            if s.chunk_state == 0 {
                let crlf = find_crlf(s.raw_buf[..], s.raw_pos);
                if crlf >= 0 {
                    var csz: i64 = 0;
                    if !parse_hex_chunk_size(s.raw_buf[s.raw_pos..crlf], csz) { return -2; }
                    s.raw_pos = crlf + 2;
                    stream_compact(s);
                    if csz == 0 {
                        s.chunk_state = 3;
                        s.eof = true;
                        return 0;
                    }
                    s.chunk_rem = csz;
                    s.chunk_state = 1;
                    continue;
                }
            }
        } else {
            if s.content_length >= 0 && s.body_read >= s.content_length {
                s.eof = true;
                return 0;
            }
            if s.raw_pos < s.raw_buf.len {
                let avail = s.raw_buf.len - s.raw_pos;
                var take = if avail < dst.len { avail } else { dst.len };
                if s.content_length >= 0 {
                    let rem = s.content_length - s.body_read;
                    if take > rem { take = rem; }
                }
                for i in take { dst[i] = s.raw_buf[s.raw_pos + i]; }
                s.raw_pos += take;
                s.body_read += take;
                stream_compact(s);
                if s.content_length >= 0 && s.body_read >= s.content_length { s.eof = true; }
                return take;
            }
        }

        // Need more bytes from transport.
        let wms = if timeout_ms > 0 { remaining_ms(deadline, timeout_ms) } else { timeout_ms };
        if timeout_ms > 0 && wms <= 0 { return -3; }
        let rn = transport_read_chunk(s.sock, s.is_tls, s.tls_conn, s.raw_buf, 16384, wms, s.cancel, s.cancel_fd, s.peer_fd);
        if rn == -1 { s.aborted = true; return -1; }
        if rn == -3 { return -3; }
        if rn == -2 { return -2; }
        if rn == 0 {
            if s.chunked && s.chunk_state != 3 { return -2; }
            if s.content_length >= 0 && s.body_read < s.content_length { return -2; }
            s.eof = true;
            return 0;
        }
    }
    return -2;
}

fn stream_status(s: const Stream&) -> i64 { return s.status as i64; }

// Close the stream. If closed early (before EOF) or aborted, sends TCP RST (SO_LINGER {1,0})
// so upstream AI/benchmark servers observe immediate disconnect.
fn stream_close(s: Stream&) {
    let abortive = s.aborted || !s.eof;
    if s.is_tls {
        tls::conn_close(s.tls_conn, abortive);
        s.is_tls = false;
    }
    if s.sock > 0 {
        if abortive { net::close_abort(s.sock); }
        else { net::close(s.sock); }
        s.sock = -1;
    }
    sync::cancel_token_release(s.cancel);
    s.cancel_fd = 0;
}
