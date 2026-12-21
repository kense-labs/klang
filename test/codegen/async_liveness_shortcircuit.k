// Regression test for tc_task_liveness.k short-circuit / 0-iteration bypass edges:
// funval body (may run 0 times), optional call `?.`, and null-coalesce `??`.
struct Box { v: i64 }
fn consume(b: Box, arg: i64) -> i64 { return b.v + arg; }
fn overwrite(x: i64&, v: i64) -> i64 { x = v; return 0; }

fn maybe_run<F>(c: bool) {
    if c { F(); }
}

async fn test_fv() -> i64 {
    var x: i64 = 42;
    await yield_now();
    maybe_run(false) { x = 99; };
    return x;
}

async fn test_opt(p: Box?) -> i64 {
    var x: i64 = 42;
    await yield_now();
    let _ = p?.consume(overwrite(x, 1));
    return x;
}

async fn test_qq(opt: const i64?) -> i64 {
    var x: i64 = 42;
    await yield_now();
    let _ = opt ?? overwrite(x, 77);
    return x;
}

fn main() {
    let a = test_fv().join();
    let b = test_opt(null).join();
    var five: i64 = 5;
    let c = test_qq(five).join();
    print(a, " ", b, " ", c);
}
