struct Box {
    tag: i32,
    call: fn[16](i64) -> i64,
}

fn square(x: i64) -> i64 { x * x }

fn choose(add: bool) -> fn[16](i64) -> i64 {
    if add {
        return own_callable<fn[16](i64) -> i64>(fn[delta: i64 = 5](n: i64) -> i64 { n + delta });
    }
    return own_callable<fn[16](i64) -> i64>(fn[scale: i64 = 3, off: i64 = 2](n: i64) -> i64 { scale * n + off });
}

async fn apply_owned(cb: fn[16](i64) -> i64, x: i64) -> i64 {
    await yield_now();
    let a = cb(x);
    await yield_now();
    return a + cb(x + 1);
}

async fn apply_borrowed(cb: fn&(i64) -> i64, x: i64) -> i64 {
    await yield_now();
    return cb(x) * 2;
}

async fn apply_box(b: Box, x: i64) -> i64 {
    await yield_now();
    return b.tag + b.call(x);
}

async fn local_callables_across_await(seed: i64) -> i64 {
    var base: i64 = seed;
    let cl_val = fn[k: i64 = 4](n: i64) -> i64 { n + k };
    let cl_ref = fn[b: const i64& = base](n: i64) -> i64 { b + n };
    let own_ref: fn[8](i64) -> i64 = own_callable(cl_ref);
    let bor_val: fn&(i64) -> i64 = borrow_callable(cl_val);
    let bor_ref: fn&(i64) -> i64 = borrow_callable(cl_ref);
    let alts = [choose(true), choose(false)];
    var idx: i64 = 1;
    await yield_now();
    base = seed + 10;
    let r1 = own_ref(2);
    let r2 = bor_val(3);
    let r3 = bor_ref(4);
    let r4 = alts[idx](5);
    let r5 = await apply_borrowed(bor_ref, 1);
    return r1 + r2 + r3 + r4 + r5;
}

async fn loop_callable(cb: fn[16](i64) -> i64, count: i64) -> i64 {
    var total: i64 = 0;
    var i: i64 = 0;
    while i < count {
        await yield_now();
        total += cb(i);
        i += 1;
    }
    return total;
}

fn main() {
    let f1 = choose(true);
    let f2 = choose(false);
    print("owned ", apply_owned(f1, 10).join(), " ", apply_owned(f2, 10).join());

    var factor: i64 = 7;
    let cl = fn[f: const i64& = factor](n: i64) -> i64 { n * f };
    let bcb: fn&(i64) -> i64 = borrow_callable(cl);
    let ocb: fn[16](i64) -> i64 = own_callable(cl);
    let sq: fn&(i64) -> i64 = borrow_callable(square);
    task_scope(apply_borrowed(bcb, 3), apply_owned(ocb, 2), apply_borrowed(sq, 4)) { scope =>
        assert(scope.step());
        factor = 10;
        let a = scope.join(0);
        let b = scope.join(1);
        let c = scope.join(2);
        print("scoped ", a, " ", b, " ", c);
    }

    let boxed = Box { tag: 100, call: f1 };
    print("box ", apply_box(boxed, 7).join());
    print("local ", local_callables_across_await(5).join());
    print("loop ", loop_callable(f2, 4).join());
}
