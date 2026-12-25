// Wave 32: First-Class Property-Based Testing + Integrated Choice-Stream Shrinking & Replay
import std;
import os;
import testing;

fn buggy_page_count(rows: u64) -> u64 {
    return rows / 25;
}

fn fixed_page_count(rows: u64) -> u64 {
    return (rows + 24) / 25;
}

fn check_buggy_pages(t: testing::ShrinkTape&) -> bool {
    let rows = testing::shrink_tape_pick_u64(t, 1000);
    return buggy_page_count(rows) * 25 >= rows;
}

fn check_fixed_pages(t: testing::ShrinkTape&) -> bool {
    let rows = testing::shrink_tape_pick_u64(t, 1000);
    return fixed_page_count(rows) * 25 >= rows;
}

fn check_i64_and_bytes(t: testing::ShrinkTape&) -> bool {
    let x = testing::shrink_tape_pick_i64(t, -50, 50);
    let b = testing::shrink_tape_pick_bool(t);
    var bs: u8[>..] = [];
    testing::shrink_tape_pick_bytes(t, 12, bs);
    return x >= -50 && x <= 50 && (b || !b) && bs.len <= 12;
}

fn check_bytes_fail_len3(t: testing::ShrinkTape&) -> bool {
    var bs: u8[>..] = [];
    testing::shrink_tape_pick_bytes(t, 16, bs);
    return bs.len < 3;
}

fn main() {
    // 1. Formally verified pure helpers
    assert(testing::shrink_mid_u64(0, 10) == 5);
    assert(testing::shrink_mid_u64(7, 7) == 7);
    assert(testing::prop_valid_iters(200));
    assert(!testing::prop_valid_iters(0));
    assert(testing::replay_hex_nibble('0') == 0);
    assert(testing::replay_hex_nibble('a') == 10);
    assert(testing::replay_hex_nibble('F') == 15);
    assert(testing::replay_hex_nibble('z') == -1);

    // 2. Replay hex encode/decode roundtrip + negative checks
    var cs:  u64[>..] = [0, 1, 255, 0x1234abcd];
    var enc: u8[>..]  = [];
    testing::replay_encode(cs[..], enc);
    assert(enc[..] == "0-1-ff-1234abcd");
    var dec: u64[>..] = [];
    assert(testing::replay_decode(enc[..], dec));
    assert(dec.len == 4 && dec[0] == 0 && dec[1] == 1 && dec[2] == 255 && dec[3] == 0x1234abcd);
    assert(!testing::replay_decode("", dec));
    assert(!testing::replay_decode("1-zz", dec));
    assert(!testing::replay_decode("-1", dec));

    // 3. Direct choice-stream shrinking: 535 rows shrinks strictly to minimal counterexample `1`
    var failing: u64[>..] = [535, 999, 888];
    let steps = testing::prop_shrink_choices(failing) { t => check_buggy_pages(t) };
    assert(steps > 0);
    assert(failing.len == 1 && failing[0] == 1);

    // 4. Byte-sequence shrinking: length-12 failing vector shrinks to `[3, 0, 0, 0]`!
    var bfail: u64[>..] = [6, 77, 88, 99, 11, 22, 33];
    let bsteps = testing::prop_shrink_choices(bfail) { t => check_bytes_fail_len3(t) };
    assert(bsteps > 0);
    assert(bfail.len == 4 && bfail[0] == 3 && bfail[1] == 0 && bfail[2] == 0 && bfail[3] == 0);

    // 5. Passing properties via `prop_assert`
    testing::prop_assert("fixed_pages", 100) { t => check_fixed_pages(t) };
    testing::prop_assert("i64_and_bytes", 50) { t => check_i64_and_bytes(t) };

    // 6. Replay env path: passing replay & failing replay
    let _ = setenv("K_TEST_REPLAY", "0");
    assert(testing::prop_check("buggy_pages_zero_ok", 10) { t => check_buggy_pages(t) });
    let _ = setenv("K_TEST_REPLAY", "1");
    assert(!testing::prop_check("buggy_pages_one_fail", 10) { t => check_buggy_pages(t) });
    let _ = unsetenv("K_TEST_REPLAY");

    // 7. Failing property auto-shrinks via `prop_check` + custom K_TEST_PROP_ITERS
    let _ = setenv("K_TEST_PROP_ITERS", "50");
    assert(!testing::prop_check("buggy_pages_auto", 50) { t => check_buggy_pages(t) });
    let _ = setenv("K_TEST_PROP_ITERS", "bad");
    assert(testing::prop_env_iters(42) == 42);
    let _ = unsetenv("K_TEST_PROP_ITERS");

    // 8. Zero-len bytes edge
    var st0 = testing::ShrinkTape { .. };
    var empty_b: u8[>..] = [];
    testing::shrink_tape_pick_bytes(st0, 0, empty_b);
    assert(empty_b.len == 0);

    print("stdlib_wave32_prop_shrink_test ok");
}
