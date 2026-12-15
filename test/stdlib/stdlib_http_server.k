import std;
import os;
import net;
import http.server;

fn test_http_server_codec() {
    var req = http_server::Request { .. };

    // Incomplete request returns 0
    assert(http_server::parse_request("GET / HTTP/1.1\r\nHost: x\r\n", req) == 0);
    // Oversized header returns -1
    assert(http_server::parse_request("GET / HTTP/1.1\r\nHost: verylong\r\n\r\n", req, 10, 100) == -1);
    // Standard GET with query and headers
    let r1 = "GET /v1/users?active=1 HTTP/1.1\r\nHost: api.local\r\nX-Custom:  hello  \r\nConnection: keep-alive\r\n\r\n";
    assert(http_server::parse_request(r1, req) == 1);
    assert(req.method[..] == "GET" && req.path[..] == "/v1/users" && req.query[..] == "active=1");
    assert(req.version[..] == "HTTP/1.1" && req.keep_alive && req.consumed == r1.len);
    var hv: u8[>..] = [];
    assert(http_server::req_header(req, "x-custom", hv) && hv[..] == "hello");
    assert(!http_server::req_header(req, "missing", hv));

    // POST with Content-Length + Connection: close
    let r2 = "POST /items HTTP/1.1\r\nHost: api.local\r\nContent-Length: 5\r\nConnection: close\r\n\r\nhelloEXTRA";
    assert(http_server::parse_request(r2, req) == 1);
    assert(req.body[..] == "hello" && !req.keep_alive && req.consumed == r2.len - 5);
    // Incomplete body returns 0; oversized body returns -1
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nContent-Length: 10\r\n\r\nhi", req) == 0);
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nContent-Length: 100\r\n\r\n", req, 1024, 10) == -1);

    // Chunked transfer decoding with chunk extension + trailer
    let r3 = "POST /stream HTTP/1.1\r\nHost: api.local\r\nTransfer-Encoding: chunked\r\n\r\n5;ext=1\r\nhello\r\n6\r\n world\r\n0\r\nX-Trailer: ok\r\n\r\n";
    assert(http_server::parse_request(r3, req) == 1);
    assert(req.body[..] == "hello world" && req.consumed == r3.len);
    // Incomplete chunked returns 0; oversized or bad chunked returns -1
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhe", req) == 0);
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n5", req) == 0);
    var long_chunk: u8[>..] = [];
    long_chunk.append("POST / HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n");
    for k in 1030 { long_chunk.push('1'); }
    assert(http_server::parse_request(long_chunk[..], req) == -1);
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhelloXX", req) == -1);
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\nZZ\r\n\r\n", req) == -1);
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n5\r\nhello\r\n0\r\n\r\n", req, 1024, 3) == -1);

    // RFC 9112 smuggling & malformed request rejections
    assert(http_server::parse_request("GET / HTTP/1.1\r\n\r\n", req) == -1); // missing Host
    assert(http_server::parse_request("GET / HTTP/1.0\r\n\r\n", req) == 1 && !req.keep_alive); // HTTP/1.0 no Host ok
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nContent-Length: 1\r\nTransfer-Encoding: chunked\r\n\r\n", req) == -1); // CL+TE smuggling
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nContent-Length: 1\r\nContent-Length: 2\r\n\r\n", req) == -1); // dup CL
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nContent-Length: abc\r\n\r\n", req) == -1);
    assert(http_server::parse_request("POST / HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: gzip\r\n\r\n", req) == -1);
    assert(http_server::parse_request("BAD\r\nHost: x\r\n\r\n", req) == -1);
    assert(http_server::parse_request("GET / HTTP/2.0\r\nHost: x\r\n\r\n", req) == -1);
    assert(http_server::parse_request("GET / HTTP/1.1\r\nBadHeaderNoColon\r\n\r\n", req) == -1);
    assert(http_server::parse_request("GET / HTTP/1.1\r\nBad Name: v\r\n\r\n", req) == -1);

    // Response builder & CRLF injection protection
    var resp = http_server::Response { .. };
    http_server::resp_text(resp, 200, "ok");
    assert(http_server::resp_add_header(resp, "X-Test", "1"));
    assert(!http_server::resp_add_header(resp, "", "1"));
    assert(!http_server::resp_add_header(resp, "Bad Name", "1"));
    assert(!http_server::resp_add_header(resp, "X-Inj", "v\r\nEvil: 1"));
    var wire: u8[>..] = [];
    http_server::format_response(resp, wire);
    assert(wire[..] == "HTTP/1.1 200 OK\r\nContent-Type: text/plain; charset=utf-8\r\nX-Test: 1\r\nContent-Length: 2\r\nConnection: keep-alive\r\n\r\nok");

    http_server::resp_json(resp, 201, "{\"ok\":true}");
    resp.close = true;
    wire.clear();
    http_server::format_response(resp, wire);
    assert(wire[..] == "HTTP/1.1 201 Created\r\nContent-Type: application/json\r\nContent-Length: 11\r\nConnection: close\r\n\r\n{\"ok\":true}");

    // Exercise status_reason table
    var codes: i32[17] = [200, 201, 204, 206, 301, 302, 304, 400, 401, 403, 404, 405, 408, 413, 429, 500, 503];
    for i in 17 { assert(http_server::status_reason(codes[i]).len > 0); }
    assert(http_server::status_reason(502) == "Bad Gateway");
    assert(http_server::status_reason(299) == "OK");
    print("http_server_codec: ok");
}

fn test_http_loopback() {
    var hos: u8[>..] = [];
    let is_win = host_os(hos) && hos[..] == "windows";
    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    let port = net::local_port(lst);
    assert(port > 0);

    // Test pipelined keep-alive + Connection: close over loopback TCP (zero threads, JIT-safe)
    let cli = if is_win { net::connect_tcp("127.0.0.1", port, 2000) } else { net::connect_ip("127.0.0.1", port, 2000, 0) };
    assert(cli > 0);
    let srv = net::accept(lst, 2000);
    assert(srv > 0);
    let reqs = "GET /ping HTTP/1.1\r\nHost: localhost\r\n\r\nGET /miss HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n";
    assert(net::write_all(cli, reqs));
    http_server::serve_conn(srv) { req, resp =>
        if req.path[..] == "/ping" {
            http_server::resp_text(resp, 200, "pong");
        } else {
            http_server::resp_json(resp, 404, "{\"err\":\"not_found\"}");
            resp.close = true;
        }
    };
    var raw: u8[>..] = [];
    loop {
        let n = net::read(cli, raw, 4096);
        if n <= 0 { break; }
    }
    net::close(cli);
    assert(http_server::contains_ci(raw[..], "HTTP/1.1 200 OK"));
    assert(http_server::contains_ci(raw[..], "pong"));
    assert(http_server::contains_ci(raw[..], "HTTP/1.1 404 Not Found"));
    assert(http_server::contains_ci(raw[..], "{\"err\":\"not_found\"}"));

    // Also test malformed request -> 400 Bad Request path in serve_conn
    let cli2 = if is_win { net::connect_tcp("127.0.0.1", port, 2000) } else { net::connect_ip("127.0.0.1", port, 2000, 0) };
    assert(cli2 > 0);
    let srv2 = net::accept(lst, 2000);
    assert(srv2 > 0);
    assert(net::write_all(cli2, "BAD\r\n\r\n"));
    http_server::serve_conn(srv2) { req, resp =>
        http_server::resp_text(resp, 200, "unreachable");
    };
    raw.clear();
    loop {
        let n = net::read(cli2, raw, 4096);
        if n <= 0 { break; }
    }
    net::close(cli2);
    assert(http_server::contains_ci(raw[..], "HTTP/1.1 400 Bad Request"));
    net::close(lst);
    print("http_loopback: ok");
}

fn main() {
    test_http_server_codec();
    test_http_loopback();
}
