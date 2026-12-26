// Wave 40: v1.6 Vibe-Native K — f"..." interpolation, match guards & inclusive `..=` ranges,
// @derive(Default), checkfree BCE, native SMT `--cross-check`, and testing::check_eq_str diffs.
import std;
import testing;

@derive(Eq, Default, Debug, Hash)
struct Point2 {
    x: i64 = 10,
    y: i64 = 20,
}

enum Outcome {
    Ok { val: i64 },
    Err { code: i64 },
}

checkfree fn classify_ascii(b: u8) -> i64
    ensures bounded: 0 <= result && result <= 4
{
    return match b {
        '0'..='9' => 1,
        'a'..='z', 'A'..='Z' => 2,
        c if c == '_' || c == '-' => 3,
        _ if b == '/' => 4,
        _ => 0,
    };
}

checkfree fn classify_range_excl(x: i64) -> i64
    ensures bounded: 0 <= result && result <= 2
{
    return match x {
        0..10 => 1,
        10..=20 => 2,
        _ => 0,
    };
}

fn score_outcome(o: Outcome) -> i64
    ensures nonneg: result >= 0
{
    return match o {
        Ok v if v.val > 100 => 100,
        Ok v if v.val >= 0 => v.val,
        Ok _ => 0,
        Err e if e.code == 404 => 1,
        _ => 0,
    };
}

checkfree fn route_guarded(req: const u8[:]) -> i64
    ensures valid: 0 <= result && result <= 3
{
    return match req {
        "POST ", ..body if body.len >= 2 => 1,
        [0x16, 0x03, ver, ..rest] if ver >= 3 && rest.len >= 1 => 2,
        _ if req.len == 0 => 3,
        _ => 0,
    };
}

fn test_fstring_interpolation() {
    let name: const u8[:] = "K";
    let a: i64 = 6;
    let b: i64 = 7;
    let s1 = f"hello {name}, {a}*{b}={a * b}!";
    testing::expect_eq_str(s1[..], "hello K, 6*7=42!");

    let escaped = f"{{json}}: \"ok\"\t{a + 1}";
    testing::expect_eq_str(escaped[..], "{json}: \"ok\"\t7");

    let empty = f"";
    testing::expect_eq_str(empty[..], "");

    let plain = f"plain text";
    testing::expect_eq_str(plain[..], "plain text");
}

fn test_match_guards_and_ranges() {
    assert(classify_ascii('0') == 1);
    assert(classify_ascii('9') == 1);
    assert(classify_ascii('a') == 2);
    assert(classify_ascii('Z') == 2);
    assert(classify_ascii('_') == 3);
    assert(classify_ascii('-') == 3);
    assert(classify_ascii('/') == 4);
    assert(classify_ascii('!') == 0);

    assert(classify_range_excl(0) == 1);
    assert(classify_range_excl(9) == 1);
    assert(classify_range_excl(10) == 2);
    assert(classify_range_excl(20) == 2);
    assert(classify_range_excl(21) == 0);

    assert(score_outcome(Outcome.Ok { val: 250 }) == 100);
    assert(score_outcome(Outcome.Ok { val: 42 }) == 42);
    assert(score_outcome(Outcome.Ok { val: -5 }) == 0);
    assert(score_outcome(Outcome.Err { code: 404 }) == 1);
    assert(score_outcome(Outcome.Err { code: 500 }) == 0);

    assert(route_guarded("POST hi") == 1);
    assert(route_guarded("POST x") == 0);
    let tls_pkt: u8[4] = [0x16, 0x03, 0x03, 0xAA];
    assert(route_guarded(tls_pkt[..]) == 2);
    let old_pkt: u8[4] = [0x16, 0x03, 0x01, 0xAA];
    assert(route_guarded(old_pkt[..]) == 0);
    assert(route_guarded("") == 3);
}

fn test_derive_default_and_testing_diff() {
    let p = Point2_default();
    assert(p.x == 10 && p.y == 20);
    assert(Point2_eq(p, Point2 { x: 10, y: 20 }));

    // Exercise mismatch & JSON-escape paths (captured cleanly via hermetic Console provider)
    assert(testing::check_eq_str("ok", "ok"));
    var cap = testing::CaptureConsole { .. };
    provide { Console = cap } {
        assert(!testing::check_eq_str("a\"b\\c\n\r\t", "expected"));
    }
    assert(cap.stdout_buf.len > 0);
}

fn main() {
    test_fstring_interpolation();
    test_match_guards_and_ranges();
    test_derive_default_and_testing_diff();
    print("WAVE40_OK");
}
