import std;
import tasks;

struct Packet {
    tag: i32,
    bytes: u8[],
}

enum FixedChoice {
    Left { n: i64 },
    Right { flag: bool },
}

enum VarChoice {
    Data { pkt: Packet },
    Pair { a: i64, b: bool },
    Empty,
}

async fn yield_once() {
    await yield_now();
}

async fn yield_n(k: i64, v: i64) -> i64 {
    var i: i64 = 0;
    while i < k {
        await yield_once();
        i += 1;
    }
    return v;
}

async fn yield_pair(k: i64, a: i64, b: bool) -> i64, bool {
    var i: i64 = 0;
    while i < k {
        await yield_once();
        i += 1;
    }
    return a, b;
}

async fn yield_void(k: i64) {
    var i: i64 = 0;
    while i < k {
        await yield_once();
        i += 1;
    }
}

async fn yield_buf(k: i64, prefix: u8) -> u8[>..] {
    var out: u8[>..] = [];
    out.push(prefix);
    var i: i64 = 0;
    while i < k {
        await yield_once();
        out.push(('a' + i) as u8);
        i += 1;
    }
    return out;
}

async fn yield_packet(k: i64, tag: i32) -> Packet {
    var i: i64 = 0;
    while i < k {
        await yield_once();
        i += 1;
    }
    return Packet { tag: tag, bytes: "payload" };
}

async fn nested_comb(x: i64) -> i64 {
    // Nested task_join inside async fn, combined with task_select!
    let a, b = await task_join(yield_n(2, x + 1), yield_n(1, x + 2));
    let c = match await task_select<FixedChoice>(yield_n(3, a + b), async -> bool {
        await yield_once();
        return true;
    }) {
        Left l => l.n,
        Right r => if r.flag { 100 } else { 0 },
    };
    return a + b + c;
}

fn main() {
    // 1. Direct task_join: 2-way, 3-way, void, resizable, multi-return flattening, zero-param child.
    let j1, j2 = task_join(yield_n(2, 10), yield_n(1, 20)).join();
    print("join2 ", j1, " ", j2);

    let a, b, c = task_join(yield_n(1, 1), yield_n(3, 2), yield_n(2, 3)).join();
    print("join3 ", a, " ", b, " ", c);

    task_join(yield_once(), yield_void(2)).join();
    print("join_void ok");

    let buf, num = task_join(yield_buf(2, 'X'), yield_n(1, 77)).join();
    print("join_resz ", buf, " ", num);

    let p1, ok1, p2, ok2 = task_join(yield_pair(1, 5, true), yield_pair(2, 9, false)).join();
    print("join_flat ", p1, " ", ok1, " ", p2, " ", ok2);

    // 2. Boxed task_join & unstarted .cancel().
    let boxed_j: task<i64, i64> = task_join(yield_n(1, 30), yield_n(2, 40));
    let bj1, bj2 = boxed_j.join();
    let dropped_j: task<i64, i64> = task_join(yield_n(5, 1), yield_n(5, 2));
    dropped_j.cancel();
    print("boxed_join ", bj1, " ", bj2);

    // 3. Fixed-mode task_select<FixedChoice>.
    let f1 = match task_select<FixedChoice>(yield_n(0, 55), async -> bool {
        await yield_once();
        await yield_once();
        return false;
    }).join() {
        Left l => l.n,
        Right _ => -1,
    };
    let f2 = match task_select<FixedChoice>(yield_n(4, 55), async -> bool {
        return true;
    }).join() {
        Left _ => -1,
        Right r => if r.flag { 88 } else { 0 },
    };
    print("fixed_select ", f1, " ", f2);

    // 4. Variable-mode task_select<VarChoice..> with variable struct, multi-return pair, and void arm.
    match task_select<VarChoice..>(yield_packet(0, 7), yield_pair(5, 1, false), yield_void(5)).join() {
        Data d => print("var_pkt ", d.pkt.tag, " ", d.pkt.bytes),
        _ => print("var_pkt bad"),
    }
    match task_select<VarChoice..>(yield_packet(5, 7), yield_pair(0, 42, true), yield_void(5)).join() {
        Pair p => print("var_pair ", p.a, " ", p.b),
        _ => print("var_pair bad"),
    }
    match task_select<VarChoice..>(yield_packet(5, 7), yield_pair(5, 1, false), yield_void(0)).join() {
        Empty => print("var_empty ok"),
        _ => print("var_empty bad"),
    }

    // 5. stdlib/tasks.k: join2, join3, join2_void, race, race_any, select2, select3.
    let sj1, sj2 = tasks::join2(yield_n(1, 3), yield_buf(2, 'Y')).join();
    let t1, t2, t3 = tasks::join3(yield_n(1, 4), yield_n(2, 5), yield_n(1, 6)).join();
    tasks::join2_void(yield_void(1), yield_void(2)).join();
    print("stdlib_join ", sj1, " ", sj2, " ", t1 + t2 + t3);

    let rv, rwho = tasks::race(yield_n(5, 100), yield_n(0, 200)).join();
    print("stdlib_race ", rv, " ", rwho);

    match tasks::race_any(yield_packet(0, 9), yield_packet(5, 10)).join() {
        First f => print("stdlib_race_any ", f.value.tag, " ", f.value.bytes),
        Second _ => print("stdlib_race_any bad"),
    }

    match tasks::select2(yield_n(5, 1), yield_packet(0, 12)).join() {
        First _ => print("stdlib_select2 bad"),
        Second s => print("stdlib_select2 ", s.value.tag, " ", s.value.bytes),
    }

    match tasks::select3(yield_n(5, 1), yield_n(5, 2), yield_packet(0, 33)).join() {
        Third th => print("stdlib_select3 ", th.value.tag, " ", th.value.bytes),
        _ => print("stdlib_select3 bad"),
    }

    // 6. Deep nesting: nested_comb inside task_join!
    let n1, n2 = task_join(nested_comb(10), nested_comb(20)).join();
    print("nested ", n1, " ", n2);
}
