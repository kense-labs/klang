struct Packet {
    tag: i32,
    bytes: u8[>..],
}

enum Expr {
    Num { value: i64 },
    Sum { vals: i64[varint] },
}

fn eval_expr(e: const Expr..&) -> i64 {
    match e {
        Num n => n.value,
        Sum s => {
            var total: i64 = 0;
            for v in s.vals { total += v; }
            total
        },
    }
}

async fn make_msg_sync(n: i32) -> u8[>..] {
    var out: u8[>..] = [];
    out.push('s');
    out.push(('0' + n) as u8);
    return out;
}

async fn make_msg(prefix: u8, count: i32) -> u8[>..] {
    var out: u8[>..] = [prefix];
    await yield_now();
    var i: i32 = 0;
    while i < count {
        out.push(('a' + i) as u8);
        if i == 1 { await yield_now(); }
        i += 1;
    }
    return out;
}

async fn make_nums(base: i32) -> i32[>..] {
    var out: i32[>..] = [];
    out.push(base);
    await yield_now();
    out.push(base + 10);
    out.push(base + 20);
    return out;
}

async fn make_packet(tag: i32) -> Packet {
    var payload: u8[>..] = [];
    payload.push('p');
    await yield_now();
    payload.push(('0' + tag) as u8);
    return Packet { tag: tag, bytes: payload };
}

async fn make_expr(a: i64, b: i64) -> Expr.. {
    await yield_now();
    return Expr.Sum { vals: [a, b, a + b] };
}

async fn make_var_array(n: i32) -> i32[] {
    await yield_now();
    var out: i32[>..] = [];
    var i: i32 = 0;
    while i < n {
        out.push((i + 1) * 5);
        i += 1;
    }
    return out;
}

async fn make_pair(seed: i32) -> u8[>..], i32 {
    let msg = await make_msg('P', 2);
    return msg, seed * 3;
}

async fn make_two_var(a: i64) -> u8[>..], Expr.. {
    let msg = await make_msg('V', 1);
    let expr = await make_expr(a, a + 1);
    return msg, expr;
}

async fn forward_pair(seed: i32) -> u8[>..], i32 {
    return await make_pair(seed);
}

async fn generic_list<T>(a: T, b: T) -> T[>..] {
    var out: T[>..] = [a];
    await yield_now();
    out.push(b);
    return out;
}

decorator TraceAsync() on async fn {
    wrap {
        await yield_now();
        return await next();
    }
}

@TraceAsync
async fn decorated_msg() -> u8[>..] {
    var out: u8[>..] = [];
    out.push('D');
    await yield_now();
    out.push('!');
    return out;
}

async fn chain_and_branch(flag: bool) -> u8[>..] {
    // Result NOT live across a later await (stack-initializing local)
    let first = await make_msg('A', 2);
    let first_len = first.len;
    // Result LIVE across a later await (task-resident stack local)
    let kept = await make_msg('B', 3);
    await yield_now();
    // Conditional branch with await producing resizable
    let picked: u8[>..] = if flag { await make_msg('T', 1) } else { await make_msg('F', 2) };
    // Variable-array result constructed into a varint-length array (exercises EmitReprefix)
    let reprefixed: i32[varint] = await make_var_array(3);
    var out: u8[>..] = [];
    out.push(('0' + first_len) as u8);
    out.push(('0' + reprefixed.len) as u8);
    for b in kept { out.push(b); }
    for b in picked { out.push(b); }
    return out;
}

async fn fill_bytes(n: i64, value: u8) -> u8[>..] {
    var data: u8[>..] = [];
    data.resize(n, value);
    return data;
}

var writes = 0;
async fn scratch_bytes(n: i64) -> u8[>..] {
    writes += 1;
    var scratch: u8[>..] = [];
    scratch.resize(n, 13);
    var data: u8[>..] = [];
    data.resize(n, 27);
    for b in scratch { assert(b == 13); }
    return data;
}

let sizes: i64[6] = [0, 1, 16385, 7, 131073, 0];

async fn repeat_results() -> i64 {
    // Keep a live local and previous results while the child changes type,
    // suspends, and returns both empty and multi-page payloads.
    let first = await fill_bytes(513, 77);
    var total = 0;
    for i in 6 {
        let n = sizes[i];
        let data = await fill_bytes(n, 89);
        let other = await scratch_bytes(n);
        assert(other.len == n);
        for b in other { assert(b == 27); }
        let packet = await make_packet(4);
        let expr = await make_expr(n, 2);
        assert(data.len == n && packet.tag == 4 && packet.bytes == "p4");
        assert(eval_expr(expr) == 2 * (n + 2));
        for b in data { assert(b == 89); }
        total += n;
    }
    assert(first.len == 513 && first[0] == 77 && first[512] == 77);
    return total;
}

var progress = 0;
async fn cancel_results(parent_waits: bool) {
    let data = await fill_bytes(4097, 33);
    assert(data.len == 4097 && data[0] == 33);
    // Prime the reusable stack through a child that really suspends.
    let warm = await make_msg('W', 1);
    assert(warm == "Wa");
    progress = 1;
    if parent_waits { await yield_now(); }
    let next = await make_msg('C', 4);
    assert(next == "Cabcd");
    let after = await scratch_bytes(2);
    assert(after.len == 2);
    progress = 2;
}

fn main() {
    assert(repeat_results().join() == 147466);
    for pause in [true, false] {
        progress = 0;
        task_scope(cancel_results(pause)) { scope =>
            assert(scope.step());
            assert(progress == 0);
            assert(scope.step());
            assert(progress == 1);
            scope.cancel(0);
        }
        assert(progress == 1);
    }
    assert(writes == 6);
    let s0 = make_msg_sync(7).join();
    print("sync ", s0);

    let s1 = make_msg('M', 3).join();
    print("msg ", s1);

    let nums = make_nums(5).join();
    print("nums ", nums.len, " ", nums[0], " ", nums[1], " ", nums[2]);

    let pkt = make_packet(4).join();
    print("pkt ", pkt.tag, " ", pkt.bytes);

    let ex = make_expr(10, 20).join();
    print("expr ", eval_expr(ex));

    let va = make_var_array(4).join();
    print("vararr ", va.len, " ", va[0], " ", va[3]);

    let pmsg, pnum = forward_pair(9).join();
    print("pair ", pmsg, " ", pnum);

    let vmsg, vexpr = make_two_var(3).join();
    print("twovar ", vmsg, " ", eval_expr(vexpr));

    let gb = generic_list<u8>('G', 'K').join();
    let gi = generic_list<i32>(11, 22).join();
    print("generic ", gb, " ", gi[0], " ", gi[1]);

    let dm = decorated_msg().join();
    print("decorated ", dm);

    print("chainT ", chain_and_branch(true).join());
    print("chainF ", chain_and_branch(false).join());

    // task_scope: join, multi-return join, cancel before start, cancel while suspended, unjoined after finish
    task_scope(make_msg('S', 2), make_pair(4), make_nums(1), make_expr(2, 5)) { scope =>
        assert(scope.step());
        scope.cancel(2);
        let sm = scope.join(0);
        let pm, pn = scope.join(1);
        // Leave slot 3 unjoined (may finish during join(0)/join(1)): scope close must clean up its stack.
        print("scope ", sm, " ", pm, " ", pn);
    }

    task_scope(make_msg('U', 3)) { scope =>
        // Cancel before first poll.
        scope.cancel(0);
    }
    print("done");
}
