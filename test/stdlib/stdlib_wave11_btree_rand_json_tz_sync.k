import std;
import os;
import sync;
import time;
import time.tz;
import rand;
import json.stream;
import collections.btree;

fn test_sync_primitives() {
    // Single-threaded API & edge-case coverage (multi-threaded contention is in test/threads/stdlib_sync_primitives.k)
    var o = sync::once_new();
    assert(!sync::once_is_done(o));
    assert(sync::once_begin(o));
    sync::once_finish(o);
    assert(sync::once_is_done(o) && !sync::once_begin(o));
    sync::once_free(o);

    var wg = sync::wg_new();
    assert(sync::wg_wait(wg, 10) && !sync::wg_done(wg) && !sync::wg_add(wg, 0));
    assert(sync::wg_add(wg, 2) && sync::wg_count(wg) == 2);
    assert(!sync::wg_wait(wg, 2));
    assert(sync::wg_done(wg) && sync::wg_count(wg) == 1);
    assert(sync::wg_done(wg) && sync::wg_count(wg) == 0);
    assert(sync::wg_wait(wg, 10));
    sync::wg_free(wg);

    var s_clamp = sync::sem_new(99, 0);
    assert(sync::sem_available(s_clamp) == 1);
    sync::sem_free(s_clamp);
    var s_neg = sync::sem_new(-5, 2);
    assert(sync::sem_available(s_neg) == 0);
    sync::sem_free(s_neg);

    var sem = sync::sem_new(1, 2);
    assert(sync::sem_try_acquire(sem) && !sync::sem_try_acquire(sem));
    assert(!sync::sem_acquire(sem, 3));
    assert(sync::sem_release(sem) && sync::sem_release(sem) && !sync::sem_release(sem));
    assert(sync::sem_acquire(sem, 10));
    assert(sync::sem_release(sem) && sync::sem_available(sem) == 2);
    sync::sem_free(sem);

    var rw = sync::rwlock_new();
    assert(!sync::rwlock_read_unlock(rw) && !sync::rwlock_write_unlock(rw));
    assert(sync::rwlock_try_read_lock(rw) && sync::rwlock_try_read_lock(rw));
    assert(!sync::rwlock_try_write_lock(rw));
    assert(sync::rwlock_read_unlock(rw) && sync::rwlock_read_unlock(rw));
    assert(sync::rwlock_try_write_lock(rw) && !sync::rwlock_try_read_lock(rw));
    assert(sync::rwlock_write_unlock(rw));
    sync::rwlock_read_lock(rw);
    assert(sync::rwlock_read_unlock(rw));
    sync::rwlock_write_lock(rw);
    assert(sync::rwlock_write_unlock(rw));
    sync::rwlock_free(rw);
    print("sync: ok");
}

fn test_btree() {
    var m = btree::new_map();
    assert(btree::is_empty(m) && btree::len(m) == 0 && btree::verify_invariants(m));
    let _, _, e_min = btree::min_key(m);
    let _, _, e_max = btree::max_key(m);
    assert(!e_min && !e_max && !btree::remove(m, 1) && !btree::contains(m, 1));
    var rks: i64[>..] = [];
    var rvs: i64[>..] = [];
    btree::range_query(m, 1, 10, rks, rvs);
    assert(rks.len == 0);

    // Insert 120 keys in scrambled order -> forces multi-level splits (depth >= 2)
    for i in 120 {
        let k = (i * 73 + 19) % 120;
        assert(btree::insert(m, k, k * 10));
    }
    assert(btree::len(m) == 120 && !btree::is_empty(m) && btree::verify_invariants(m));
    // Upsert existing key
    assert(!btree::insert(m, 42, 4200));
    let v42, ok42 = btree::get(m, 42);
    assert(ok42 && v42 == 4200);
    let mk, mv, okmin = btree::min_key(m);
    let xk, xv, okmax = btree::max_key(m);
    assert(okmin && mk == 0 && mv == 0 && okmax && xk == 119 && xv == 1190);

    // lower_bound / upper_bound / range_query (exact hit, below-min, above-max)
    let lbk, _, oklb = btree::lower_bound(m, 50);
    let lbm, _, oklbm = btree::lower_bound(m, -1);
    let _, _, no_lb = btree::lower_bound(m, 999);
    let ubk, _, okub = btree::upper_bound(m, 50);
    assert(oklb && lbk == 50 && oklbm && lbm == 0 && !no_lb && okub && ubk == 51);
    let _, _, no_ub = btree::upper_bound(m, 119);
    assert(!no_ub);
    btree::range_query(m, 20, 35, rks, rvs);
    assert(rks.len == 16 && rks[0] == 20 && rks[15] == 35);

    // Delete in multiple patterns to hit predecessor, successor, borrow_prev, borrow_next, merge, and root collapse
    for i in 0..60 {
        let k = (i * 37 + 5) % 120;
        if btree::contains(m, k) { assert(btree::remove(m, k)); }
    }
    assert(btree::verify_invariants(m));
    // Delete all remaining keys sequentially from high to low and low to high
    for k in 0..120 {
        let _ = btree::remove(m, k);
    }
    assert(btree::is_empty(m) && btree::len(m) == 0 && btree::verify_invariants(m));

    // Also test reverse deletion from full tree (exercises borrow_from_prev and rightmost merge)
    for k in 0..100 { assert(btree::insert(m, k, k)); }
    assert(btree::verify_invariants(m));
    var k = 99;
    while k >= 0 {
        assert(btree::remove(m, k));
        k -= 1;
    }
    assert(btree::is_empty(m) && btree::verify_invariants(m));
    print("btree: ok");
}

fn test_rand() {
    var r1 = rand::from_seed(12345);
    var r2 = rand::from_seed(12345);
    assert(rand::next_u64(r1) == rand::next_u64(r2));
    var ros, okos = rand::from_os();
    assert(okos);
    let _ = rand::next_u64(ros);

    assert(rand::next_u64_bound(r1, 1) == 0);
    assert(rand::range_i64(r1, 5, 5) == 5);
    for _ in 50 {
        let x = rand::range_i64(r1, -10, 10);
        assert(x >= -10 && x < 10);
    }
    let u = rand::uniform_f64(r1, 2.0, 5.0);
    assert(u >= 2.0 && u < 5.0);
    assert(!rand::bernoulli(r1, 0.0) && rand::bernoulli(r1, 1.0));
    let _ = rand::bernoulli(r1, 0.5);
    let _ = rand::normal_f64(r1, 0.0, 1.0);
    assert(rand::exp_f64(r1, 0.0) == 0.0 && rand::exp_f64(r1, 2.0) >= 0.0);

    var arr: i64[8] = [0, 1, 2, 3, 4, 5, 6, 7];
    rand::shuffle_i64(r1, arr[..]);
    var sum: i64 = 0;
    for i in 8 { sum += arr[i]; }
    assert(sum == 28);

    let bad_w: f64[2] = [0.0, -1.0];
    assert(rand::weighted_index(r1, bad_w[..]) == -1);
    let ws: f64[3] = [1.0, 2.0, 7.0];
    let wi = rand::weighted_index(r1, ws[..]);
    assert(wi >= 0 && wi < 3);

    var smp: i64[>..] = [];
    assert(!rand::sample_k(r1, 5, 6, smp));
    assert(rand::sample_k(r1, 10, 5, smp) && smp.len == 5);
    for i in 5 {
        for j in (i + 1)..5 { assert(smp[i] != smp[j]); }
    }
    print("rand: ok");
}

fn test_json_stream() {
    let doc = "{\"a\": [1, -2.5e+1, true, false, null, {}], \"b\": \"hi\\n\\t\\r\\b\\f\\\"\\\\\\/\\u0041\\u00e9\\u4e2d\\uD83D\\uDE00\", \"skip\": {\"x\":[1,2,3]}, \"end\": []}";
    var r = json_stream::reader_new();
    let t0 = json_stream::next_token(r, doc); assert(t0.kind == json_stream::TOK_OBJ_START);
    let k1 = json_stream::next_token(r, doc); assert(k1.kind == json_stream::TOK_KEY && json_stream::token_slice(k1, doc) == "a");
    assert(json_stream::skip_value(r, doc)); // skips entire array + nested empty object
    let k2 = json_stream::next_token(r, doc); assert(k2.kind == json_stream::TOK_KEY && json_stream::token_slice(k2, doc) == "b");
    let v2 = json_stream::next_token(r, doc); assert(v2.kind == json_stream::TOK_STRING);
    var dec: u8[>..] = [];
    assert(json_stream::unescape_string(json_stream::token_slice(v2, doc), dec) && dec.len > 10);
    let k3 = json_stream::next_token(r, doc); assert(k3.kind == json_stream::TOK_KEY && json_stream::token_slice(k3, doc) == "skip");
    assert(json_stream::skip_value(r, doc));
    let k4 = json_stream::next_token(r, doc); assert(k4.kind == json_stream::TOK_KEY);
    let v4a = json_stream::next_token(r, doc); assert(v4a.kind == json_stream::TOK_ARR_START);
    let v4b = json_stream::next_token(r, doc); assert(v4b.kind == json_stream::TOK_ARR_END);
    let tend = json_stream::next_token(r, doc); assert(tend.kind == json_stream::TOK_OBJ_END);
    let teof = json_stream::next_token(r, doc); assert(teof.kind == json_stream::TOK_EOF);

    // Explicit scalar skip & array iteration
    var r2 = json_stream::reader_new();
    assert(json_stream::skip_value(r2, "123"));
    assert(json_stream::next_token(r2, "123").kind == json_stream::TOK_EOF);
    var r3 = json_stream::reader_new();
    let arr_s = "[0, 1.25e-2, true, false, null]";
    assert(json_stream::next_token(r3, arr_s).kind == json_stream::TOK_ARR_START);
    assert(json_stream::next_token(r3, arr_s).kind == json_stream::TOK_NUMBER);
    assert(json_stream::next_token(r3, arr_s).kind == json_stream::TOK_NUMBER);
    let bt = json_stream::next_token(r3, arr_s); assert(bt.kind == json_stream::TOK_BOOL && bt.bool_val);
    let bf = json_stream::next_token(r3, arr_s); assert(bf.kind == json_stream::TOK_BOOL && !bf.bool_val);
    assert(json_stream::next_token(r3, arr_s).kind == json_stream::TOK_NULL);
    assert(json_stream::next_token(r3, arr_s).kind == json_stream::TOK_ARR_END);

    // Strict error rejections (leading zero, bad escape, bad surrogate, trailing garbage, max depth, bad syntax)
    let bad_inputs: const u8[:][14] = [
        "", "01", "1.", "1e", "-", "\"\x01\"", "\"\\q\"", "\"\\u123\"",
        "{1:2}", "{\"a\" 1}", "{\"a\":1 2}", "[1 2]", "123 456", "@",
    ];
    for i in 14 {
        var rb = json_stream::reader_new();
        var saw_err = false;
        for _ in 16 {
            let tk = json_stream::next_token(rb, bad_inputs[i]);
            if tk.kind == json_stream::TOK_ERROR { saw_err = true; break; }
            if tk.kind == json_stream::TOK_EOF { break; }
        }
        assert(saw_err);
    }
    // Depth > MAX_DEPTH (65 nested '[' and '{')
    var deep_a: u8[>..] = [];
    var deep_o: u8[>..] = [];
    for _ in 65 { deep_a.push('['); deep_o.append("{\"a\":"); }
    var rda = json_stream::reader_new();
    assert(!json_stream::skip_value(rda, deep_a[..]));
    var rdo = json_stream::reader_new();
    assert(!json_stream::skip_value(rdo, deep_o[..]));

    // Unescape error cases (trailing \, bad escape, bad hex, lone high/low surrogate)
    var uout: u8[>..] = [];
    assert(!json_stream::unescape_string("\\", uout));
    assert(!json_stream::unescape_string("\\x", uout));
    assert(!json_stream::unescape_string("\\u12", uout));
    assert(!json_stream::unescape_string("\\u123G", uout));
    assert(!json_stream::unescape_string("\\uD800", uout));
    assert(!json_stream::unescape_string("\\uD800\\u0041", uout));
    assert(!json_stream::unescape_string("\\uDC00", uout));

    // NDJSON iterator
    let nd = "{\"n\":1}\r\n\n{\"n\":2}\n";
    var np: i64 = 0;
    let l1, ok_l1 = json_stream::ndjson_next(nd, np);
    let l2, ok_l2 = json_stream::ndjson_next(nd, np);
    let _, ok_l3 = json_stream::ndjson_next(nd, np);
    assert(ok_l1 && l1 == "{\"n\":1}" && ok_l2 && l2 == "{\"n\":2}" && !ok_l3);
    print("json_stream: ok");
}

fn push_be32(out: u8[>..]&, v: i32) {
    let u = v as! u32;
    out.push(((u >> 24) & 0xff) as! u8);
    out.push(((u >> 16) & 0xff) as! u8);
    out.push(((u >> 8) & 0xff) as! u8);
    out.push((u & 0xff) as! u8);
}

fn push_be64(out: u8[>..]&, v: i64) {
    let u = v as! u64;
    for i in 8 { out.push(((u >> ((56 - i * 8) as u64)) & 0xff) as! u8); }
}

fn build_synthetic_tzif_v2(out: u8[>..]&) {
    // Minimal valid v1 block (0 transitions, 1 type, 4-byte abbr "EST\0")
    out.append("TZif2");
    for _ in 15 { out.push(0); }
    push_be32(out, 0); push_be32(out, 0); push_be32(out, 0);
    push_be32(out, 0); push_be32(out, 1); push_be32(out, 4);
    push_be32(out, -18000); out.push(0); out.push(0);
    out.append("EST"); out.push(0);

    // v2 64-bit block: 2 transitions (t0=1000000 -> type 1 EDT -14400; t1=10000000 -> type 0 EST -18000)
    out.append("TZif2");
    for _ in 15 { out.push(0); }
    push_be32(out, 0); push_be32(out, 0); push_be32(out, 0);
    push_be32(out, 2); push_be32(out, 2); push_be32(out, 8);
    push_be64(out, 1000000);
    push_be64(out, 10000000);
    out.push(1);
    out.push(0);
    // type 0: EST (-18000, dst=0, abbr=0)
    push_be32(out, -18000); out.push(0); out.push(0);
    // type 1: EDT (-14400, dst=1, abbr=4)
    push_be32(out, -14400); out.push(1); out.push(4);
    out.append("EST"); out.push(0);
    out.append("EDT"); out.push(0);
}

fn test_time_tz() {
    var loc = tz::Location { .. };
    // Empty location safety
    let eo, ed = tz::offset_at(loc, 0);
    assert(eo == 0 && !ed);
    var ab: u8[>..] = [];
    tz::abbr_at(loc, 0, ab);
    assert(ab.len == 0);

    // Fixed offsets
    assert(tz::parse_fixed_offset("UTC", loc));
    let o0, d0 = tz::offset_at(loc, 0);
    assert(o0 == 0 && !d0);
    assert(tz::parse_fixed_offset("UTC+08:00", loc));
    let o8, _ = tz::offset_at(loc, 0);
    assert(o8 == 28800);
    assert(tz::parse_fixed_offset("-05:30", loc));
    let om, _ = tz::offset_at(loc, 0);
    assert(om == -(5 * 3600 + 30 * 60));
    assert(!tz::parse_fixed_offset("BAD", loc));
    assert(!tz::parse_fixed_offset("+25:00", loc));
    assert(!tz::parse_fixed_offset("+0a:00", loc));
    assert(!tz::parse_fixed_offset("*01:00", loc));

    // Synthetic TZif v2 binary parse + binary search before/between/after transitions + to_local/from_local
    var v2: u8[>..] = [];
    build_synthetic_tzif_v2(v2);
    assert(tz::parse_tzif("Test/EST", v2[..], loc));
    let ob, db = tz::offset_at(loc, 500000);
    assert(ob == -18000 && !db);
    let omid, dmid = tz::offset_at(loc, 2000000);
    assert(omid == -14400 && dmid);
    ab.clear();
    tz::abbr_at(loc, 2000000, ab);
    assert(ab[..] == "EDT");
    let oa, da = tz::offset_at(loc, 12000000);
    assert(oa == -18000 && !da);

    let ldt, loff, ldst = tz::to_local(loc, 2000000);
    assert(loff == -14400 && ldst && tz::from_local(loc, ldt) == 2000000);

    // Synthetic TZif v1 parse
    var v1: u8[>..] = [];
    v1.append("TZif"); v1.push(0);
    for _ in 15 { v1.push(0); }
    push_be32(v1, 0); push_be32(v1, 0); push_be32(v1, 0);
    push_be32(v1, 1); push_be32(v1, 1); push_be32(v1, 4);
    push_be32(v1, 100); v1.push(0);
    push_be32(v1, 3600); v1.push(0); v1.push(0);
    v1.append("CET"); v1.push(0);
    assert(tz::parse_tzif("Test/v1", v1[..], loc));

    // Malformed TZif rejections
    assert(!tz::parse_tzif("bad", "short", loc));
    var bad_ver: u8[>..] = []; bad_ver.append(v1[..]); bad_ver[4] = '9';
    assert(!tz::parse_tzif("bad", bad_ver[..], loc));
    var bad_trunc: u8[>..] = []; bad_trunc.append(v1[..48]);
    assert(!tz::parse_tzif("bad", bad_trunc[..], loc));
    var bad_v2_hdr: u8[>..] = []; bad_v2_hdr.append(v2[..50]);
    assert(!tz::parse_tzif("bad", bad_v2_hdr[..], loc));

    // load_location (fixed, traversal rejection, nonexistent, and OS zoneinfo if present)
    assert(!tz::load_location("", loc));
    assert(!tz::load_location("/etc/passwd", loc));
    assert(!tz::load_location("../etc/passwd", loc));
    assert(tz::load_location("UTC+08:00", loc));
    assert(!tz::load_location("NoSuchZone/NeverExists", loc));
    let _ = tz::load_location("UTC", loc);
    let _ = tz::load_location("America/New_York", loc);
    print("time_tz: ok");
}

fn main() {
    test_sync_primitives();
    test_btree();
    test_rand();
    test_json_stream();
    test_time_tz();
}
