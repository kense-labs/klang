import std;
import os;
import regex;
import dictionary;

fn main() {
    // 1. Zero-instruction nested repeat DoS must finish immediately (not 10^12 steps).
    var err: u8[>..] = [];
    let t0 = clock_ns();
    let r1 = regex::compile("(?:(?:(?:(?:){1000}){1000}){1000}){1000}", err);
    let dt_ms = (clock_ns() - t0) / 1000000;
    assert(err.len == 0 && dt_ms < 500);
    assert(regex::matches(r1, ""));

    // 2. Huge nested repeat inside {0} must not overflow i64 or abort in fixed_len().
    err.clear();
    let r2 = regex::compile("(?:(?:(?:(?:(?:(?:(?:a{1000}){1000}){1000}){1000}){1000}){1000}){1000}){0}(b)", err);
    assert(err.len == 0);
    assert(regex::matches(r2, "b") && !regex::matches(r2, "a"));

    // 3. Deep nesting (>256) returns a clean error instead of stack overflow.
    var deep: u8[>..] = [];
    for _ in 300 { deep.push('('); }
    deep.push('a');
    for _ in 300 { deep.push(')'); }
    err.clear();
    let _ = regex::compile(deep[..], err);
    assert(err.len > 0);

    // 4. Long alternation chain compiles iteratively without stack overflow.
    var alts: u8[>..] = [];
    for i in 1500 {
        if i > 0 { alts.push('|'); }
        alts.push('a');
    }
    err.clear();
    let r4 = regex::compile(alts[..], err);
    assert(err.len == 0 && regex::matches(r4, "a"));

    // 5. Large non-placed capture match exceeding MAX_BT_BITS (1024*1024) uses bounded-memory PikeVM
    // and preserves exact leftmost-first capture semantics (greedy, alternation, optional group).
    err.clear();
    let r5 = regex::compile("(a|b|c|d|e|f|g|h|i|j|k|l|m|n|o|p|q|r|s|t)+(x)?(y+)", err);
    assert(err.len == 0);
    var big: u8[>..] = [];
    for _ in 30000 { big.push('a'); }
    big.append("yyy");
    var caps_seen: i64 = 0;
    var g1_s: i64 = -1;
    var g2_s: i64 = -1;
    var g3_len: i64 = -1;
    regex::each_captures(r5, big[..]) { c =>
        caps_seen += 1;
        g1_s = c.slots[2];
        g2_s = c.slots[4];
        g3_len = c.slots[7] - c.slots[6];
    };
    assert(caps_seen == 1 && g1_s == 29999 && g2_s == -1 && g3_len == 3);

    // Also test PikeVM when optional group matches & leftmost-first alternation stops early.
    err.clear();
    let r6 = regex::compile("(a|b|c|d|e|f|g|h|i|j|k|l|m|n|o|p|q|r|s|t)+?(x|xy)(y*)", err);
    assert(err.len == 0);
    big.clear();
    for _ in 30000 { big.push('b'); }
    big.append("xyy");
    var g2_len6: i64 = -1;
    var g3_len6: i64 = -1;
    regex::each_captures(r6, big[..]) { c =>
        g2_len6 = c.slots[5] - c.slots[4];
        g3_len6 = c.slots[7] - c.slots[6];
    };
    assert(g2_len6 == 1 && g3_len6 == 2);

    // 6. dictionary::reserve ignores non-positive counts cleanly & dictionary::each iterates all entries.
    var d = dictionary<i64, i64> {};
    d.reserve(-10);
    d.reserve(0);
    assert(d.insert(1, 99));
    assert(d.insert(2, 1));
    let v = d.get(1);
    assert(v != null && v == 99);
    var sum: i64 = 0;
    d.each() { k, pv => sum += k + pv; };
    assert(sum == 103);

    print("ok");
}
