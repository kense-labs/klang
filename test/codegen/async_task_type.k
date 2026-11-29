import os;
import std;

var ran_flag: i64 = 0;

async fn fast_add(x: i64) -> i64 {
    return x + 10;
}

async fn slow_mul(x: i64) -> i64 {
    await yield_now();
    await yield_now();
    return x * 3;
}

async fn mark_void(delta: i64) {
    await yield_now();
    ran_flag += delta;
}

async fn pair_a(x: i64) -> i64, bool {
    await yield_now();
    return x + 1, x > 0;
}

async fn pair_b(x: i64) -> i64, bool {
    return x * 2, false;
}

async fn make_text_a(n: i64) -> u8[>..] {
    await yield_now();
    var out: u8[>..] = [];
    out.append("alpha:");
    format(out, n);
    return out;
}

async fn make_text_b(n: i64) -> u8[>..] {
    var out: u8[>..] = [];
    out.append("beta:");
    format(out, n);
    return out;
}

fn pick_num(fast: bool, x: i64) -> task<i64> {
    if fast { return fast_add(x); }
    return slow_mul(x);
}

fn pick_pair(first: bool, x: i64) -> task<i64, bool> {
    if first { return pair_a(x); }
    return pair_b(x);
}

fn pick_text(first: bool, n: i64) -> task<u8[>..]> {
    if first { return make_text_a(n); }
    return make_text_b(n);
}

fn drive_num(t: task<i64>) -> i64 {
    return t.join();
}

fn drive_generic<T>(t: task<T>) -> T {
    return t.join();
}

async fn run_two(a: task<i64>, b: task<i64>) -> i64 {
    let x = await a;
    let y = await b;
    return x + y;
}

async fn wait_then_run(blocker: task<i32>, next: task<>) -> i32 {
    let r = await blocker;
    await next;
    return r;
}

fn main() {
    // Polymorphic task<i64> selection, direct join, non-generic & generic params.
    let a = drive_num(pick_num(true, 7));
    let b = drive_num(pick_num(false, 7));
    let c = drive_generic(fast_add(5));
    let d = drive_generic(pick_num(false, 4));
    print("num ", a, " ", b, " ", c, " ", d);

    // Explicit own_task with inferred and explicit task<...> types, plus if-expression boxing.
    let t_own = own_task(slow_mul(6));
    let t_exp = own_task<task<i64>>(fast_add(2));
    let t_if: task<i64> = if a > b { fast_add(1) } else { slow_mul(2) };
    print("own ", t_own.join(), " ", t_exp.join(), " ", t_if.join());

    // Void task<> + explicit .cancel() leaves body unexecuted.
    let v_run: task<> = mark_void(5);
    v_run.join();
    let v_cancel: task<> = mark_void(100);
    v_cancel.cancel();
    print("void ", ran_flag);

    // Multi-return task<i64, bool>.
    let p1, ok1 = pick_pair(true, 9).join();
    let p2, ok2 = pick_pair(false, 9).join();
    print("pair ", p1, " ", ok1, " ", p2, " ", ok2);

    // Resizable result task<u8[>..]>.
    let s1 = pick_text(true, 11).join();
    let s2 = pick_text(false, 22).join();
    print("text ", s1, " ", s2);

    // Nested boxing + await of task<...>.
    let nested: task<i64> = run_two(pick_num(true, 3), pick_num(false, 5));
    print("nested ", nested.join());

    // Hosted readiness + instant cancellation through boxed native_task / delay_ms.
    let t0 = clock_ns();
    var r_fast: i32 = -1;
    let boxed_slow: task<i32> = delay_ms(5000);
    let boxed_native: task<i32> = native_task<i32>(timer_open(5000));
    task_scope(delay_ms(25), boxed_slow, boxed_native) { scope =>
        r_fast = scope.join(0);
        scope.cancel(1);
        scope.cancel(2);
    }
    let dt_ms = (clock_ns() - t0) / 1000000;
    print("cancel_wait ", r_fast, " ", dt_ms >= 15 && dt_ms < 1500);

    // Auto-cancel of unstarted task<> held across an earlier await when outer task is cancelled.
    task_scope(delay_ms(20), wait_then_run(delay_ms(5000), mark_void(500))) { scope =>
        let _ = scope.join(0);
        scope.cancel(1);
    }
    // Auto-cancel of unstarted task<> param when outer task is cancelled before first poll.
    task_scope(wait_then_run(delay_ms(5000), mark_void(700))) { scope =>
        scope.cancel(0);
    }
    print("auto_cancel ", ran_flag);
}
