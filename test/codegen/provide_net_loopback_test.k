// Transparent Scoped Service Injection (`provide { Net = lb }`) with `http::Loopback`.
import std;
import http.client;

fn test_provide_http_loopback() {
    var lb = http::Loopback { .. };
    http::loopback_route(lb, "GET", "/users/42", 200, "application/json", "{\"id\":42,\"name\":\"Ada\"}");
    http::loopback_route(lb, "POST", "/orders", 201, "application/json", "{\"ok\":true}");

    provide { Net = lb } {
        var req = http::Request { method: "GET", url: "http://local.test/users/42", .. };
        var resp = http::Response { .. };
        var err: u8[>..] = [];
        assert(http::request(req, resp, err));
        assert(resp.status == 200);
        assert(resp.content_type[..] == "application/json");
        assert(resp.body[..] == "{\"id\":42,\"name\":\"Ada\"}");

        var req2 = http::Request { method: "POST", url: "http://local.test/orders", .. };
        assert(http::request(req2, resp, err));
        assert(resp.status == 201 && resp.body[..] == "{\"ok\":true}");

        var req404 = http::Request { method: "GET", url: "http://local.test/nope", .. };
        assert(http::request(req404, resp, err));
        assert(resp.status == 404);

        var bad = http::Request { method: "GET", url: "not-a-url", .. };
        assert(!http::request(bad, resp, err));
        assert(err.len > 0);

        // Nested provide shadows outer routes and restores cleanly on exit
        var inner = http::Loopback { .. };
        http::loopback_route(inner, "*", "/users/42", 200, "text/plain", "shadow");
        provide { Net = inner } {
            var r_in = http::Request { method: "GET", url: "http://local.test/users/42", .. };
            var resp_in = http::Response { .. };
            var err_in: u8[>..] = [];
            assert(http::request(r_in, resp_in, err_in));
            assert(resp_in.status == 200 && resp_in.body[..] == "shadow");
        }
        assert(inner.hits == 1);
    }
    assert(lb.hits == 3);
}

fn main() {
    test_provide_http_loopback();
    print("provide_net_loopback_test ok");
}
