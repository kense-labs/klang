// error: pure fn cannot call impure function clock_ns
import os;

pure fn now() -> i64 {
    return clock_ns();
}

fn main() {
    print(now());
}
