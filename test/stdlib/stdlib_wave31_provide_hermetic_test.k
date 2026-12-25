// Wave 31: Transparent Scoped Service Injection (`provide { Fs, Clock, Net }`)
// Verifies zero-overhead-when-inactive hermetic testing across:
//   1. `provide { Fs = &mem }` transparent VFS hooks for unmodified `os::*` calls + nested shadowing
//   2. `provide { Clock = &clk }` virtual clock + instant deterministic `tasks::race` / `tasks::timeout`
//   3. `provide { Net = &lb }` zero-socket in-memory `http::Loopback` dispatch
import std;
import os;
import tasks;
import testing;
import http.client;

// Unmodified production helper calling real `os::read_file` & `os::write_file`
fn read_page_size(path: const u8[:]) -> i64 needs { Fs } {
    var txt: u8[>..] = [];
    if !read_file(path, txt) { return 25; }
    var acc: i64 = 0;
    var any = false;
    for i in txt.len {
        let c = txt[i];
        if c >= '0' && c <= '9' {
            acc = acc * 10 + (c - '0');
            any = true;
        } else if any {
            break;
        }
    }
    return if any { acc } else { 25 };
}

fn test_provide_memfs_transparent() {
    assert(testing::provide_depth_valid(0));
    assert(testing::provide_depth_valid(16));
    assert(!testing::provide_depth_valid(17));

    var mem = testing::MemFs { .. };
    assert(testing::memfs_write_text(mem, "page_size.txt", "50\n"));

    provide { Fs = mem } {
        // Unmodified production function sees pre-populated MemFs entry
        assert(read_page_size("page_size.txt") == 50);
        assert(read_page_size("missing.txt") == 25);

        // Transparent os::write_file / append / atomic / rename / remove / dirs / list_dir
        assert(write_file("a.txt", "hello"));
        assert(append_file("a.txt", " world"));
        assert(file_exists("a.txt"));
        var buf: u8[>..] = [];
        assert(read_file("a.txt", buf) && buf[..] == "hello world");

        // Single source of truth: testing::memfs_* inside provide sees live VFS writes
        buf.clear();
        assert(testing::memfs_exists(Fs, "a.txt"));
        assert(testing::memfs_read_text(Fs, "a.txt", buf) && buf[..] == "hello world");
        assert(testing::memfs_write_text(Fs, "from_memfs.txt", "ok"));
        buf.clear();
        assert(read_file("from_memfs.txt", buf) && buf[..] == "ok");

        assert(write_file_atomic("a.txt", "atomic"));
        assert(write_file("b.txt", "old"));
        assert(rename_file("a.txt", "b.txt"));
        assert(!file_exists("a.txt") && file_exists("b.txt"));
        assert(delete_file("b.txt") && !file_exists("b.txt"));
        assert(!delete_file("b.txt"));

        assert(make_dir("sub"));
        assert(is_dir("sub"));
        assert(write_file("sub/item1.txt", "1"));
        assert(write_file("sub/item2.txt", "2"));
        assert(write_file("/root_only.txt", "r"));
        var listing: u8[>..] = [];
        assert(list_dir("sub", listing));
        assert(listing.len > 0);
        listing.clear();
        assert(list_dir(".", listing));
        listing.clear();
        assert(list_dir("/", listing));
        assert(delete_file("/root_only.txt"));
        assert(delete_file("sub/item1.txt"));
        assert(delete_file("sub/item2.txt"));
        assert(delete_dir("sub") && !is_dir("sub"));

        // Nested provide shadows outer MemFs and restores cleanly on defer exit
        var inner = testing::MemFs { .. };
        provide { Fs = inner } {
            assert(!file_exists("page_size.txt"));
            assert(write_file("page_size.txt", "99\n"));
            assert(read_page_size("page_size.txt") == 99);
        }
        assert(read_page_size("page_size.txt") == 50);
    }

    // After provide exits, modified VFS entries are synced back into `mem`
    var after: u8[>..] = [];
    assert(testing::memfs_read_text(mem, "from_memfs.txt", after) && after[..] == "ok");
}

async fn slow_replica() -> i32 {
    let _ = await delay_ms(40);
    return 100;
}

async fn fast_replica() -> i32 {
    let _ = await delay_ms(10);
    return 200;
}

async fn run_det_race() -> i32, i32 {
    return await tasks::race(slow_replica(), fast_replica());
}

async fn run_det_timeout() -> i32, bool {
    return await tasks::timeout(slow_replica(), 15);
}

fn test_provide_virtual_clock_and_det_async() {
    let wall_t0 = clock_ns();
    var clk = testing::FakeClock { now_ns: 1000000 };

    provide { Clock = &clk } {
        assert(clock_ns() == 1000000);
        assert(testing::fake_clock_now_ns(Clock) == 1000000);

        // Instant virtual sleep (10 seconds in virtual time, 0 ms wall time!)
        sleep_ms(10000);
        assert(clock_ns() == 10001000000);

        // Manual advance via FakeClock inside provide
        assert(testing::fake_clock_advance(Clock, 500000) == 10001500000);
        assert(clock_ns() == 10001500000);

        // Deterministic async race: 10ms replica ALWAYS beats 40ms primary instantaneously
        let base_ns = clock_ns();
        var win_val: i32 = 0;
        var win_idx: i32 = -1;
        task_scope(run_det_race()) { sc =>
            win_val, win_idx = sc.join(0);
        }
        assert(win_val == 200 && win_idx == 1);
        assert(clock_ns() == base_ns + 10000000);

        // Deterministic async timeout: 15ms timeout beats 40ms task instantaneously
        let base2 = clock_ns();
        var tv: i32 = -1;
        var tok = true;
        task_scope(run_det_timeout()) { sc =>
            tv, tok = sc.join(0);
        }
        assert(!tok && tv == 0);
        assert(clock_ns() == base2 + 15000000);
    }

    // Virtual clock elapsed time synced back to `clk`; real wall clock barely moved!
    assert(clk.now_ns == 10026500000);
    let wall_elapsed_ms = (clock_ns() - wall_t0) / 1000000;
    assert(wall_elapsed_ms < 2000);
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
    }
    assert(lb.hits == 3);
}

fn main() {
    test_provide_memfs_transparent();
    test_provide_virtual_clock_and_det_async();
    test_provide_http_loopback();
    print("stdlib_wave31_provide_hermetic_test ok");
}
