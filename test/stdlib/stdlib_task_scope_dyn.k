import std;
import os;
import channel;

struct ServerCfg {
    port: i32,
    node_name: u8[..63],
    secret: u8[..127],
}

var g_running: i64 = 0;
var g_peak: i64 = 0;
var g_completed: i64 = 0;

async fn bounded_worker(id: i64, delay: i64) {
    g_running += 1;
    if g_running > g_peak { g_peak = g_running; }
    let _ = await delay_ms(delay);
    g_running -= 1;
    g_completed += 1;
    let _ = id;
}

async fn slow_cancel_worker(ch: channel::Channel<i64>) {
    let _, _ = await channel::recv_async<i64>(ch);
}

async fn read_cfg_across_await(cfg: const ServerCfg&) -> i64 {
    let p0 = cfg.port;
    let _ = await delay_ms(10);
    return p0 + cfg.node_name.len + cfg.secret.len;
}

fn main() {
    // 1. Dynamic task_scope() with concurrency limit (backpressure).
    g_running = 0;
    g_peak = 0;
    g_completed = 0;
    task_scope() { scope =>
        for i in 12 {
            assert(scope.spawn(bounded_worker(i, 15), 3));
            assert(scope.active() <= 3);
        }
        scope.join_all();
        assert(scope.active() == 0);
    }
    assert(g_completed == 12);
    assert(g_running == 0);
    assert(g_peak >= 2 && g_peak <= 3);

    // 2. Dynamic scope early exit cancels & drains all spawned tasks immediately.
    let ch = channel::open<i64>(4);
    defer channel::release(ch);
    let t0 = clock_ns();
    task_scope() { scope =>
        for _ in 5 {
            assert(scope.spawn(slow_cancel_worker(ch)));
        }
        assert(scope.active() == 5);
        let _ = scope.step();
        // Exit scope without join_all: all 5 blocked workers must cancel and drain cleanly.
    }
    let elapsed_ms = (clock_ns() - t0) / 1000000;
    assert(elapsed_ms < 500);

    // 3. Read-only `const T&` pure-value fixed-layout struct (with inline limited arrays `u8[..N]`) across await.
    let cfg = ServerCfg { port: 6443, node_name: "k3s-node-1", secret: "zero-copy-secret" };
    var sum: i64 = 0;
    task_scope(read_cfg_across_await(cfg), read_cfg_across_await(cfg)) { scope =>
        sum = scope.join(0) + scope.join(1);
    }
    assert(sum == (6443 + 10 + 16) * 2);

    print("ok");
}
