// The K standard library: `http.server`: pure-K RFC 9112 HTTP/1.1 wire codec
// and hardened connection server (request smuggling protection, chunked transfer
// decoding, bounded header/body caps, keep-alive, CRLF injection rejection).

namespace http_server;

import std;
import net;
import sync;
import tls;

struct HeaderSpan {
    name_start: i64 = 0,
    name_len:   i64 = 0,
    val_start:  i64 = 0,
    val_len:    i64 = 0,
}

root struct Request {
    method:     u8[>..]         = [],
    target:     u8[>..]         = [],
    path:       u8[>..]         = [],
    query:      u8[>..]         = [],
    version:    u8[>..]         = [],
    hdr_buf:    u8[>..]         = [],
    headers:    HeaderSpan[>..] = [],
    body:       u8[>..]         = [],
    keep_alive: bool            = true,
    consumed:   i64             = 0,
}

root struct Response {
    status:     i32             = 200,
    hdr_buf:    u8[>..]         = [],
    headers:    HeaderSpan[>..] = [],
    body:       u8[>..]         = [],
    close:      bool            = false,
    header_err: bool            = false,
}

fn req_reset(req: Request&) {
    req.method.clear();
    req.target.clear();
    req.path.clear();
    req.query.clear();
    req.version.clear();
    req.hdr_buf.clear();
    req.headers.clear();
    req.body.clear();
    req.keep_alive = true;
    req.consumed = 0;
}

fn resp_reset(resp: Response&) {
    resp.status = 200;
    resp.hdr_buf.clear();
    resp.headers.clear();
    resp.body.clear();
    resp.close = false;
    resp.header_err = false;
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
    if needle.len == 0 || needle.len > hay.len { return false; }
    let lim = hay.len - needle.len + 1;
    for i in lim {
        if eq_ci(hay[i..i + needle.len], needle) { return true; }
    }
    return false;
}

fn is_tchar(c: u8) -> bool {
    if (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') { return true; }
    return c == '!' || c == '#' || c == '$' || c == '%' || c == '&' || c == '\'' ||
           c == '*' || c == '+' || c == '-' || c == '.' || c == '^' || c == '_' ||
           c == '`' || c == '|' || c == '~';
}

fn trim_ows(s: const u8[:]) -> const u8[:] {
    var a: i64 = 0;
    var b = s.len;
    while a < b && (s[a] == ' ' || s[a] == '\t') { a += 1; }
    while b > a && (s[b - 1] == ' ' || s[b - 1] == '\t') { b -= 1; }
    return s[a..b];
}

// Lookup the first header value matching `name` (ASCII case-insensitive).
fn req_header(req: Request&, name: const u8[:], out: u8[>..]&) -> bool {
    for i in req.headers.len {
        let h = req.headers[i];
        let hn = req.hdr_buf[h.name_start..h.name_start + h.name_len];
        if eq_ci(hn, name) {
            out.append(req.hdr_buf[h.val_start..h.val_start + h.val_len]);
            return true;
        }
    }
    return false;
}

// Add a header to `resp`. Rejects CR/LF/NUL injection in header name or value.
fn resp_add_header(resp: Response&, name: const u8[:], val: const u8[:]) -> bool {
    if name.len == 0 { return false; }
    for i in name.len { if !is_tchar(name[i]) { return false; } }
    for i in val.len {
        if val[i] == '\r' || val[i] == '\n' || val[i] == 0 { return false; }
    }
    let ns = resp.hdr_buf.len;
    resp.hdr_buf.append(name);
    let vs = resp.hdr_buf.len;
    resp.hdr_buf.append(val);
    resp.headers.push(HeaderSpan { name_start: ns, name_len: name.len, val_start: vs, val_len: val.len });
    return true;
}

fn resp_text(resp: Response&, status: i32, text: const u8[:]) {
    resp_reset(resp);
    resp.status = status;
    let _ = resp_add_header(resp, "Content-Type", "text/plain; charset=utf-8");
    resp.body.append(text);
}

fn resp_json(resp: Response&, status: i32, json_body: const u8[:]) {
    resp_reset(resp);
    resp.status = status;
    let _ = resp_add_header(resp, "Content-Type", "application/json");
    resp.body.append(json_body);
}

// Fluent UFCS response builders (preserve existing headers unless reset).
fn set_status(resp: Response&, code: i32) -> Response& {
    resp.status = code;
    return resp;
}

fn header(resp: Response&, name: const u8[:], val: const u8[:]) -> Response& {
    if !resp_add_header(resp, name, val) {
        resp.header_err = true;
    }
    return resp;
}

fn text(resp: Response&, code: i32, body: const u8[:]) -> Response& {
    resp.status = code;
    let _ = resp_add_header(resp, "Content-Type", "text/plain; charset=utf-8");
    resp.body.clear();
    resp.body.append(body);
    return resp;
}

fn json(resp: Response&, code: i32, body: const u8[:]) -> Response& {
    resp.status = code;
    let _ = resp_add_header(resp, "Content-Type", "application/json");
    resp.body.clear();
    resp.body.append(body);
    return resp;
}

fn no_content(resp: Response&) -> Response& {
    resp.status = 204;
    resp.body.clear();
    return resp;
}

fn with_close(resp: Response&, close: bool = true) -> Response& {
    resp.close = close;
    return resp;
}

fn status_reason(code: i32) -> const u8[:] {
    if code == 200 { return "OK"; }
    if code == 201 { return "Created"; }
    if code == 204 { return "No Content"; }
    if code == 206 { return "Partial Content"; }
    if code == 301 { return "Moved Permanently"; }
    if code == 302 { return "Found"; }
    if code == 304 { return "Not Modified"; }
    if code == 400 { return "Bad Request"; }
    if code == 401 { return "Unauthorized"; }
    if code == 403 { return "Forbidden"; }
    if code == 404 { return "Not Found"; }
    if code == 405 { return "Method Not Allowed"; }
    if code == 408 { return "Request Timeout"; }
    if code == 413 { return "Payload Too Large"; }
    if code == 429 { return "Too Many Requests"; }
    if code == 500 { return "Internal Server Error"; }
    if code == 502 { return "Bad Gateway"; }
    if code == 503 { return "Service Unavailable"; }
    return "OK";
}

fn parse_dec_u64(s: const u8[:]) -> i64, bool {
    if s.len == 0 { return 0, false; }
    var v: i64 = 0;
    for i in s.len {
        if s[i] < '0' || s[i] > '9' { return 0, false; }
        if v > 922337203685477580 { return 0, false; }
        v = v * 10 + (s[i] - '0');
    }
    return v, true;
}

fn parse_hex_size(s: const u8[:]) -> i64, bool {
    var end = s.len;
    for i in s.len { if s[i] == ';' { end = i; break; } }
    let t = trim_ows(s[..end]);
    if t.len == 0 || t.len > 15 { return 0, false; }
    var v: i64 = 0;
    for i in t.len {
        let c = t[i];
        var d: i64 = -1;
        if c >= '0' && c <= '9' { d = c - '0'; }
        else if c >= 'a' && c <= 'f' { d = c - 'a' + 10; }
        else if c >= 'A' && c <= 'F' { d = c - 'A' + 10; }
        if d < 0 { return 0, false; }
        v = (v << 4) | d;
    }
    return v, true;
}

// Decode RFC 9112 §7.1 chunked body starting at `raw[off..]`.
// Returns: 1=complete (sets `consumed_out`), 0=need more bytes, -1=invalid or exceeds `max_body`.
fn decode_chunked(raw: const u8[:], off: i64, max_body: i64, out_body: u8[>..]&, consumed_out: i64&) -> i32 {
    var p = off;
    loop {
        var crlf: i64 = -1;
        var i = p;
        while i + 1 < raw.len {
            if raw[i] == '\r' && raw[i + 1] == '\n' { crlf = i; break; }
            i += 1;
        }
        if crlf < 0 {
            if raw.len - p > 1024 { return -1; }
            return 0;
        }
        let sz, ok = parse_hex_size(raw[p..crlf]);
        if !ok || sz < 0 { return -1; }
        p = crlf + 2;
        if sz == 0 {
            // Optional trailer headers terminated by empty line `\r\n`
            loop {
                if p + 1 >= raw.len { return 0; }
                if raw[p] == '\r' && raw[p + 1] == '\n' {
                    consumed_out = p + 2;
                    return 1;
                }
                var t_end: i64 = -1;
                var j = p;
                while j + 1 < raw.len {
                    if raw[j] == '\r' && raw[j + 1] == '\n' { t_end = j; break; }
                    j += 1;
                }
                if t_end < 0 { return 0; }
                p = t_end + 2;
            }
        }
        if out_body.len + sz > max_body { return -1; }
        if p + sz + 2 > raw.len { return 0; }
        if raw[p + sz] != '\r' || raw[p + sz + 1] != '\n' { return -1; }
        out_body.append(raw[p..p + sz]);
        p += sz + 2;
    }
}

// Parse one HTTP/1.1 request from `raw`.
// Returns:
//   1  -> complete request parsed (`req.consumed` holds exact byte count consumed)
//   0  -> incomplete (need more bytes from socket)
//  -1  -> malformed, smuggling attempt (CL+TE or duplicate CL), or exceeds limits
fn parse_request(raw: const u8[:], req: Request&, max_header_bytes: i64 = 65536, max_body_bytes: i64 = 16777216) -> i32 {
    req_reset(req);
    var hdr_end: i64 = -1;
    let search_lim = min(raw.len, max_header_bytes + 4);
    var i: i64 = 0;
    while i + 3 < search_lim {
        if raw[i] == '\r' && raw[i + 1] == '\n' && raw[i + 2] == '\r' && raw[i + 3] == '\n' {
            hdr_end = i;
            break;
        }
        i += 1;
    }
    if hdr_end < 0 {
        return if raw.len > max_header_bytes { -1 } else { 0 };
    }
    if hdr_end > max_header_bytes { return -1; }

    // Request line: METHOD SP REQUEST-TARGET SP HTTP/1.x
    var line_end: i64 = -1;
    for j in hdr_end {
        if raw[j] == '\r' && j + 1 < hdr_end && raw[j + 1] == '\n' { line_end = j; break; }
    }
    let req_line = if line_end >= 0 { raw[..line_end] } else { raw[..hdr_end] };
    var sp1: i64 = -1;
    var sp2: i64 = -1;
    for j in req_line.len {
        if req_line[j] == ' ' {
            if sp1 < 0 { sp1 = j; }
            else if sp2 < 0 { sp2 = j; }
            else { return -1; }
        }
    }
    if sp1 <= 0 || sp2 <= sp1 + 1 || sp2 + 1 >= req_line.len { return -1; }
    let meth = req_line[..sp1];
    let tgt = req_line[sp1 + 1..sp2];
    let ver = req_line[sp2 + 1..];
    for j in meth.len { if !is_tchar(meth[j]) { return -1; } }
    if ver != "HTTP/1.1" && ver != "HTTP/1.0" { return -1; }

    req.method.append(meth);
    req.target.append(tgt);
    req.version.append(ver);
    req.keep_alive = ver == "HTTP/1.1";

    var qpos: i64 = -1;
    for j in tgt.len { if tgt[j] == '?' { qpos = j; break; } }
    if qpos >= 0 {
        req.path.append(tgt[..qpos]);
        req.query.append(tgt[qpos + 1..]);
    } else {
        req.path.append(tgt);
    }

    // Parse header lines
    var has_cl = false;
    var cl_val: i64 = 0;
    var is_chunked = false;
    var has_te = false;
    var has_host = false;
    var pos = if line_end >= 0 { line_end + 2 } else { hdr_end };
    while pos < hdr_end {
        var next_end = hdr_end;
        var j = pos;
        while j + 1 < hdr_end {
            if raw[j] == '\r' && raw[j + 1] == '\n' { next_end = j; break; }
            j += 1;
        }
        let hline = raw[pos..next_end];
        var colon: i64 = -1;
        for k in hline.len { if hline[k] == ':' { colon = k; break; } }
        if colon <= 0 { return -1; }
        let hname = hline[..colon];
        for k in hname.len { if !is_tchar(hname[k]) { return -1; } }
        let hval = trim_ows(hline[colon + 1..]);
        for k in hval.len { if hval[k] == '\r' || hval[k] == '\n' || hval[k] == 0 { return -1; } }

        let ns = req.hdr_buf.len;
        req.hdr_buf.append(hname);
        let vs = req.hdr_buf.len;
        req.hdr_buf.append(hval);
        req.headers.push(HeaderSpan { name_start: ns, name_len: hname.len, val_start: vs, val_len: hval.len });

        if eq_ci(hname, "content-length") {
            if has_cl { return -1; } // Reject duplicate Content-Length (RFC 9112 §6.3)
            let n, ok = parse_dec_u64(hval);
            if !ok || n < 0 { return -1; }
            has_cl = true;
            cl_val = n;
        } else if eq_ci(hname, "transfer-encoding") {
            has_te = true;
            if contains_ci(hval, "chunked") { is_chunked = true; }
        } else if eq_ci(hname, "host") {
            has_host = true;
        } else if eq_ci(hname, "connection") {
            if contains_ci(hval, "close") { req.keep_alive = false; }
            else if contains_ci(hval, "keep-alive") { req.keep_alive = true; }
        }
        pos = next_end + 2;
    }

    // RFC 9112 §3.2 & §6.3: HTTP/1.1 requires Host; never accept both CL and TE.
    if ver == "HTTP/1.1" && !has_host { return -1; }
    if has_cl && has_te { return -1; }
    if has_te && !is_chunked { return -1; }

    let body_start = hdr_end + 4;
    if is_chunked {
        var cons: i64 = 0;
        let rc = decode_chunked(raw, body_start, max_body_bytes, req.body, cons);
        if rc <= 0 { return rc; }
        req.consumed = cons;
        return 1;
    }
    if has_cl {
        if cl_val > max_body_bytes { return -1; }
        if body_start + cl_val > raw.len { return 0; }
        req.body.append(raw[body_start..body_start + cl_val]);
        req.consumed = body_start + cl_val;
        return 1;
    }
    req.consumed = body_start;
    return 1;
}

// Serialize `resp` as an HTTP/1.1 wire response into `out`.
fn format_response(resp: Response&, out: u8[>..]&) {
    out.append("HTTP/1.1 ");
    format(out, resp.status);
    out.push(' ');
    out.append(status_reason(resp.status));
    out.append("\r\n");

    var has_cl = false;
    var has_conn = false;
    for i in resp.headers.len {
        let h = resp.headers[i];
        let hn = resp.hdr_buf[h.name_start..h.name_start + h.name_len];
        let hv = resp.hdr_buf[h.val_start..h.val_start + h.val_len];
        if eq_ci(hn, "content-length") { has_cl = true; }
        if eq_ci(hn, "connection") { has_conn = true; }
        out.append(hn);
        out.append(": ");
        out.append(hv);
        out.append("\r\n");
    }
    if !has_cl {
        out.append("Content-Length: ");
        format(out, resp.body.len);
        out.append("\r\n");
    }
    if !has_conn {
        out.append(if resp.close { "Connection: close\r\n" } else { "Connection: keep-alive\r\n" });
    }
    out.append("\r\n");
    out.append(resp.body[..]);
}

// Serve HTTP/1.1 requests over an accepted `net` socket `fd` with keep-alive support.
// Invokes trailing block `{ req, resp => ... }` for each parsed request; closes `fd` when done.
fn serve_conn<Handler>(fd: i64, max_header_bytes: i64 = 65536, max_body_bytes: i64 = 16777216,
                       read_timeout_ms: i32 = 5000) {
    let _ = net::set_timeout(fd, read_timeout_ms, read_timeout_ms);
    var buf: u8[>..] = [];
    var req = Request { .. };
    var resp = Response { .. };
    var wire: u8[>..] = [];
    loop {
        let rc = parse_request(buf[..], req, max_header_bytes, max_body_bytes);
        if rc == 0 {
            let n = net::read(fd, buf, 16384);
            if n <= 0 { break; }
            continue;
        }
        if rc < 0 {
            resp_text(resp, 400, "Bad Request");
            resp.close = true;
            wire.clear();
            format_response(resp, wire);
            let _ = net::write_all(fd, wire[..]);
            break;
        }
        // Shift unconsumed pipelined bytes to front of buffer
        let rem = buf.len - req.consumed;
        if rem > 0 {
            for k in rem { buf[k] = buf[req.consumed + k]; }
        }
        buf.resize(rem);

        resp_reset(resp);
        resp.close = !req.keep_alive;
        Handler(req, resp);
        if !req.keep_alive { resp.close = true; }
        wire.clear();
        format_response(resp, wire);
        if !net::write_all(fd, wire[..]) { break; }
        if resp.close { break; }
    }
    net::close(fd);
}

struct ServerConfig {
    max_header_bytes: i64 = 65536,
    max_body_bytes:   i64 = 16777216,
    read_timeout_ms:  i32 = 5000,
    accept_poll_ms:   i32 = 50,
    max_conns:        i64 = 0,
}

struct ServerStats {
    accepted:     i64 = 0,
    requests:     i64 = 0,
    bad_requests: i64 = 0,
}

fn normalize_config(cfg: const ServerConfig&) -> ServerConfig {
    return ServerConfig {
        max_header_bytes: if cfg.max_header_bytes > 0 { cfg.max_header_bytes } else { 65536 },
        max_body_bytes:   if cfg.max_body_bytes > 0 { cfg.max_body_bytes } else { 16777216 },
        read_timeout_ms:  if cfg.read_timeout_ms > 0 { cfg.read_timeout_ms } else { 5000 },
        accept_poll_ms:   if cfg.accept_poll_ms > 0 { cfg.accept_poll_ms } else { 50 },
        max_conns:        if cfg.max_conns > 0 { cfg.max_conns } else { 0 },
    };
}

// Read and frame the next complete HTTP/1.1 request over an established pure-K RFC 8446 TLS 1.3 channel.
// Copies the exact framed request bytes into `frame_out` (ready for `parse_request`) and keeps
// any pipelined unread bytes in `buf`.
// Returns: 1 = complete request framed; 0 = clean EOF; -1 = malformed (400 response sent).
async fn tls13_read_frame(fd: i64, ch: tls::Channel&, buf: u8[>..]&, frame_out: u8[>..]&,
                          max_header_bytes: i64 = 65536, max_body_bytes: i64 = 16777216,
                          timeout_ms: i32 = 5000) -> i32 {
    frame_out.clear();
    var chunk: u8[>..] = [];
    var probe = Request { .. };
    loop {
        let rc = parse_request(buf[..], probe, max_header_bytes, max_body_bytes);
        if rc == 0 {
            chunk.clear();
            if !(await tls::receive_async(fd, ch, chunk, timeout_ms)) || chunk.len == 0 {
                return 0;
            }
            buf.append(chunk[..]);
            continue;
        }
        if rc < 0 {
            var bad = Response { .. };
            resp_text(bad, 400, "Bad Request");
            bad.close = true;
            var wire: u8[>..] = [];
            format_response(bad, wire);
            let _ = await tls::send_async(fd, ch, wire[..], timeout_ms);
            return -1;
        }
        let consumed = probe.consumed;
        frame_out.append(buf[..consumed]);
        let rem = buf.len - consumed;
        if rem > 0 {
            for k in rem { buf[k] = buf[consumed + k]; }
        }
        buf.resize(rem);
        return 1;
    }
}

// Send a pre-formatted HTTP/1.1 wire response over an established pure-K RFC 8446 TLS 1.3 channel.
async fn tls13_write_wire(fd: i64, ch: tls::Channel&, wire: const u8[:],
                          timeout_ms: i32 = 5000) -> bool {
    return await tls::send_async(fd, ch, wire, timeout_ms);
}

// Accept and serve HTTP/1.1 connections on `listener` until `stop` is cancelled or `max_conns` is reached.
fn serve_listener<Handler>(listener: i64, stop: sync::CancelToken, cfg_in: const ServerConfig&,
                           stats: ServerStats&) -> bool {
    if listener < 0 { return false; }
    let cfg = normalize_config(cfg_in);
    stats = ServerStats { .. };
    while !sync::cancel_token_is_canceled(stop) {
        if cfg.max_conns > 0 && stats.accepted >= cfg.max_conns { break; }
        let fd = net::accept(listener, cfg.accept_poll_ms);
        if fd < 0 { continue; }
        stats.accepted += 1;
        let _ = net::set_timeout(fd, cfg.read_timeout_ms, cfg.read_timeout_ms);
        var buf: u8[>..] = [];
        var req = Request { .. };
        var resp = Response { .. };
        var wire: u8[>..] = [];
        loop {
            let rc = parse_request(buf[..], req, cfg.max_header_bytes, cfg.max_body_bytes);
            if rc == 0 {
                let n = net::read(fd, buf, 16384);
                if n <= 0 { break; }
                continue;
            }
            if rc < 0 {
                stats.bad_requests += 1;
                resp_text(resp, 400, "Bad Request");
                resp.close = true;
                wire.clear();
                format_response(resp, wire);
                let _ = net::write_all(fd, wire[..]);
                break;
            }
            let rem = buf.len - req.consumed;
            if rem > 0 {
                for k in rem { buf[k] = buf[req.consumed + k]; }
            }
            buf.resize(rem);

            resp_reset(resp);
            resp.close = !req.keep_alive;
            Handler(req, resp);
            if !req.keep_alive { resp.close = true; }
            wire.clear();
            format_response(resp, wire);
            if !net::write_all(fd, wire[..]) { break; }
            stats.requests += 1;
            if resp.close || sync::cancel_token_is_canceled(stop) { break; }
        }
        net::close(fd);
    }
    return true;
}
