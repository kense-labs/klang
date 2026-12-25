// Transparent Scoped Service Injection (`provide { Net = lb }`) with `http::Loopback`
// including thread-local isolation and child-thread inheritance.
import std;
import http.client;

thread_fn net_worker(dummy: i64) {
    let _ = dummy;
    var req = http::Request { method: "GET", url: "http://local.test/users/42", .. };
    var resp = http::Response { .. };
    var err: u8[>..] = [];
    assert(http::request(req, resp, err));
    assert(resp.status == 200);
    assert(resp.body[..] == "{\"id\":42,\"name\":\"Ada\"}");
}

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

        // Spawned worker thread inherits `provide { Net = lb }` cleanly without data races
        let t1 = thread_spawn(net_worker, 1);
        let t2 = thread_spawn(net_worker, 2);
        thread_wait(t1);
        thread_wait(t2);
    }
    assert(lb.hits == 5);
}

fn main() {
    test_provide_http_loopback();
    print("provide_net_loopback_test ok");
}
