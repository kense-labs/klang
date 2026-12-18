// Production HTTP/1.1 API server sample:
// Demonstrates fluent `http.server` Response builders, `http.router` path params,
// `http.cors` policy validation, `http.cache` ETag + Cache-Control evaluation,
// and `sync::CancelToken` graceful shutdown over loopback TCP (zero threads, JIT-safe).

import std;
import http.server;
import http.router;
import http.cors;
import http.cache;
import net;
import sync;

fn main() {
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

    var etag = http_cache::ETag { .. };
    assert(http_cache::parse_etag("\"v1-item-42\"", etag));
    var etag_hdr: u8[>..] = [];
    etag.format_etag(etag_hdr);

    var r = router::Router { .. };
    router::add(r, "GET", "/v1/items/:id", 1);

    let lst = net::listen_tcp("127.0.0.1", 0);
    assert(lst > 0);
    defer net::close(lst);
    let port = net::local_port(lst);

    // Client sends two pipelined requests: 1st fetches resource (200), 2nd validates ETag (304)
    let cli = net::connect_tcp("127.0.0.1", port, 2000);
    assert(cli > 0);
    defer net::close(cli);
    let wire = "GET /v1/items/42 HTTP/1.1\r\nHost: localhost\r\n\r\nGET /v1/items/42 HTTP/1.1\r\nHost: localhost\r\nIf-None-Match: W/\"v1-item-42\"\r\nConnection: close\r\n\r\n";
    assert(net::write_all(cli, wire));

    var stop = sync::cancel_token_new();
    defer sync::cancel_token_release(stop);
    let cfg = http_server::ServerConfig { max_conns: 1, accept_poll_ms: 20, .. };
    var stats = http_server::ServerStats { .. };

    assert(http_server::serve_listener(lst, stop, cfg, stats) { req, resp =>
        var params = router::Params { .. };
        var allow: u8[>..] = [];
        let st, hid = router::dispatch(r, req.method[..], req.path[..], params, allow);
        if st == 200 && hid == 1 {
            var inm: u8[>..] = [];
            if http_server::req_header(req, "If-None-Match", inm) &&
               http_cache::match_if_none_match(inm[..], etag) {
                let _ = resp.set_status(304)
                    .header("ETag", etag_hdr[..])
                    .header("Cache-Control", cc_hdr[..]);
            } else {
                var id: u8[>..] = [];
                let _ = router::param_get(params, "id", id);
                var body: u8[>..] = [];
                format(body, "{\"id\":\"", id[..], "\",\"status\":\"active\"}");
                let _ = resp.set_status(200)
                    .header("ETag", etag_hdr[..])
                    .header("Cache-Control", cc_hdr[..])
                    .json(200, body[..]);
            }
        } else {
            let _ = resp.text(404, "not found");
        }
    });

    var resp_raw: u8[>..] = [];
    loop {
        let n = net::read(cli, resp_raw, 4096);
        if n <= 0 { break; }
    }
    assert(http_server::contains_ci(resp_raw[..], "HTTP/1.1 200 OK"));
    assert(http_server::contains_ci(resp_raw[..], "{\"id\":\"42\",\"status\":\"active\"}"));
    assert(http_server::contains_ci(resp_raw[..], "HTTP/1.1 304 Not Modified"));
    print("served conns=", stats.accepted, " reqs=", stats.requests, " bad=", stats.bad_requests);
    print("cache-control=", cc_hdr[..]);
}
