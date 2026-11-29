async fn divmod(a: i32, b: i32) -> i32, i32 {
    await yield_now();
    return a / b, a % b;
}

async fn immediate_pair(x: i32) -> i32, i32 {
    return x, x * 10;
}

async fn swap_two<A, B>(a: A, b: B) -> B, A {
    await yield_now();
    return b, a;
}

async fn inferred_triple(x: i32) {
    await yield_now();
    return x, x + 1, x + 2;
}

async fn forward_divmod(a: i32, b: i32) -> i32, i32 {
    return await divmod(a, b);
}

async fn bind_and_combine(a: i32, b: i32) -> i32, i32 {
    let q, r = await divmod(a, b);
    let x, y = await immediate_pair(q);
    return x + r, y;
}

fn main() {
    let q0, r0 = divmod(17, 5).join();
    print("divmod ", q0, " ", r0);

    let p0, p1 = immediate_pair(4).join();
    print("imm ", p0, " ", p1);

    let s0, s1 = swap_two<i32, bool>(7, true).join();
    print("swap ", s0, " ", s1);

    let t0, t1, t2 = inferred_triple(10).join();
    print("triple ", t0, " ", t1, " ", t2);

    let f0, f1 = forward_divmod(23, 6).join();
    print("fwd ", f0, " ", f1);

    let c0, c1 = bind_and_combine(17, 5).join();
    print("comb ", c0, " ", c1);

    task_scope(divmod(29, 4), swap_two<i64, i32>(100, 3)) { scope =>
        let sq, sr = scope.join(0);
        let sa, sb = scope.join(1);
        print("scope ", sq, " ", sr, " ", sa, " ", sb);
    }
}
