struct Pair<A, B> {
    first: A,
    second: B,
}

async fn delayed_add<T>(a: T, b: T) -> T {
    await yield_now();
    a + b
}

async fn immediate_id<T>(x: T) -> T {
    x
}

async fn inferred_double<T>(x: T) {
    await yield_now();
    x + x
}

async fn make_zero<T>() -> T {
    await yield_now();
    default<T>()
}

async fn sum_slice<T>(xs: const T[:]) -> T {
    var acc: T = default<T>();
    for x in xs {
        await yield_now();
        acc += x;
    }
    acc
}

async fn swap_pair<A, B>(a: A, b: B) -> Pair<B, A> {
    let x = await immediate_id(a);
    let y = await immediate_id(b);
    await yield_now();
    Pair<B, A> { first: y, second: x }
}

async fn chain_add<T>(a: T, b: T, c: T) -> T {
    let ab = await delayed_add(a, b);
    await delayed_add(ab, c)
}

async fn cancellable<T>(tag: T) -> T {
    defer { print("cleanup ", tag); }
    await yield_now();
    tag
}

fn main() {
    print("i32 ", delayed_add<i32>(10, 20).join());
    print("i64 ", delayed_add(100, 250).join());
    print("f64 ", delayed_add(1.5, 2.25).join());
    print("id ", immediate_id<i32>(77).join());
    print("dbl ", inferred_double<i32>(21).join());
    print("zero ", make_zero<i32>().join());

    let nums: i32[4] = [1, 2, 3, 4];
    print("sum ", sum_slice(nums[..]).join());

    let p = swap_pair<i32, bool>(9, true).join();
    print("swap ", p.first, " ", p.second);

    print("chain ", chain_add<i32>(2, 3, 5).join());

    task_scope(delayed_add<i32>(3, 4), delayed_add<f64>(0.5, 1.5)) { scope =>
        let r0 = scope.join(0);
        let r1 = scope.join(1);
        print("scope ", r0, " ", r1);
    }

    task_scope(cancellable<i32>(99)) { scope =>
        assert(scope.step());
        scope.cancel(0);
    }
}
