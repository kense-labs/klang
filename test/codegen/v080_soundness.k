// runtime-debug: v0.8.0 compiler soundness: large static local >= K_STACK_GAP,
// unsigned relative-pointer range check, BCE slice mutation, async #stage0 ebind.
import std;

struct BigBuf {
    data: u8[1048576],
    tag:  i64,
}

fn use_big() -> i64 {
    var b = BigBuf { data: [0; 1048576], tag: 42 };
    b.data[0] = 7;
    b.data[1048575] = 9;
    return b.data[0] + b.data[1048575] + b.tag;
}

fn grow_and_idx(xs: i64[>..]&) -> i64 {
    xs.push(50);
    return 0;
}

fn bce_slice_mut() -> i64 {
    var xs: i64[>..] = [10, 20, 30, 40];
    let s = xs[grow_and_idx(xs)..4];
    return s.len;
}

async fn stage0_no_await(x: i64) -> i64 {
    return x + 1;
}

fn main() {
    assert(use_big() == 58);
    assert(bce_slice_mut() == 4);
    var r: i64 = 0;
    task_scope(stage0_no_await(41)) { scope => r = scope.join(0); }
    assert(r == 42);
    print("v080_soundness ok");
}
