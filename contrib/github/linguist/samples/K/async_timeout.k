// SPDX-License-Identifier: MIT
// Structured async task cancellation and timeout racing with delay_ms.
import os;

async fn compute_with_delay(ms: i64, value: i64) -> i64 {
    let rc = await delay_ms(ms);
    if rc < 0 {
        return -1;
    }
    value * 2
}

fn run_race() -> i64 {
    var winner: i64 = 0;
    task_scope(compute_with_delay(10, 21), compute_with_delay(5000, 99)) { scope =>
        winner = scope.join(0);
        scope.cancel(1);
    }
    winner
}

fn main() {
    let result = run_race();
    assert(result == 42);
}
