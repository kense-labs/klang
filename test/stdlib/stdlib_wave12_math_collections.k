// Wave 12 stdlib tests (100% branch/line coverage):
// math.checked, math.linalg, collections.sparse_set, collections.piece_table, collections.consistent_hash.

import std;
import math.checked;
import math.linalg;
import collections.sparse_set;
import collections.piece_table;
import collections.consistent_hash;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn near(a: f64, b: f64) -> bool { return abs(a - b) < 1e-9; }

fn test_checked() {
    let imax = checked::I64_MAX;
    let imin = checked::I64_MIN;
    let umax = checked::U64_MAX;

    let s1, ok1 = checked::add_i64(10, 20);
    assert(ok1 && s1 == 30);
    let _, ok2 = checked::add_i64(imax, 1);
    assert(!ok2);
    let _, ok3 = checked::add_i64(imin, -1);
    assert(!ok3);

    let d1, ok4 = checked::sub_i64(20, 7);
    assert(ok4 && d1 == 13);
    let _, ok5 = checked::sub_i64(imax, -1);
    assert(!ok5);
    let _, ok6 = checked::sub_i64(imin, 1);
    assert(!ok6);

    let q1, ok7 = checked::div_i64(42, 6);
    assert(ok7 && q1 == 7);
    let _, ok8 = checked::div_i64(10, 0);
    assert(!ok8);
    let _, ok9 = checked::div_i64(imin, -1);
    assert(!ok9);

    let m0, okm0 = checked::mul_i64(0, 99);
    assert(okm0 && m0 == 0);
    let m1, okm1 = checked::mul_i64(7, 6);
    assert(okm1 && m1 == 42);
    let m2, okm2 = checked::mul_i64(-7, 6);
    assert(okm2 && m2 == -42);
    let m3, okm3 = checked::mul_i64(imin, 1);
    assert(okm3 && m3 == imin);
    let _, okm4 = checked::mul_i64(imin, -1);
    assert(!okm4);
    let _, okm5 = checked::mul_i64(imax, 2);
    assert(!okm5);
    let _, okm6 = checked::mul_i64(-imax, 2);
    assert(!okm6);
    let _, okm7 = checked::mul_i64(10000000000, 10000000000);
    assert(!okm7);

    let ua1, oku1 = checked::add_u64(10, 5);
    assert(oku1 && ua1 == 15);
    let _, oku2 = checked::add_u64(umax, 1);
    assert(!oku2);

    let us1, oku3 = checked::sub_u64(10, 4);
    assert(oku3 && us1 == 6);
    let _, oku4 = checked::sub_u64(3, 4);
    assert(!oku4);

    let um1, oku5 = checked::mul_u64(100, 200);
    assert(oku5 && um1 == 20000);
    let _, oku6 = checked::mul_u64(umax, 2);
    assert(!oku6);

    let sh1, oksh1 = checked::shl_u64(1, 10);
    assert(oksh1 && sh1 == 1024);
    let _, oksh2 = checked::shl_u64(1, -1);
    assert(!oksh2);
    let _, oksh3 = checked::shl_u64(1, 64);
    assert(!oksh3);
    let sh4, oksh4 = checked::shl_u64(umax, 63);
    assert(oksh4 && sh4 == 0x8000000000000000);
    let sh5, oksh5 = checked::shl_u64(umax, 0);
    assert(oksh5 && sh5 == umax);
    let sh6, oksh6 = checked::shl_u64(0x8000000000000000, 1);
    assert(oksh6 && sh6 == 0);

    assert(checked::sat_add_i64(5, 7) == 12);
    assert(checked::sat_add_i64(imax, 10) == imax);
    assert(checked::sat_add_i64(imin, -10) == imin);

    assert(checked::sat_sub_i64(10, 3) == 7);
    assert(checked::sat_sub_i64(imax, -5) == imax);
    assert(checked::sat_sub_i64(imin, 5) == imin);

    assert(checked::sat_add_u64(10, 20) == 30);
    assert(checked::sat_add_u64(umax, 5) == umax);
    assert(checked::sat_sub_u64(10, 3) == 7);
    assert(checked::sat_sub_u64(3, 10) == 0);
    print("checked ok");
}

fn test_linalg() {
    var m = linalg::Matrix { .. };
    assert(!linalg::init(m, 0, 2));
    assert(!linalg::init(m, 2, 0));
    assert(!linalg::init(m, 10001, 1));
    assert(!linalg::identity(m, 0));
    assert(linalg::identity(m, 3));
    assert(near(linalg::get(m, 0, 0), 1.0));
    assert(near(linalg::get(m, 0, 1), 0.0));
    assert(near(linalg::get(m, -1, 0), 0.0));
    assert(near(linalg::get(m, 3, 0), 0.0));
    assert(!linalg::set(m, -1, 0, 1.0));
    assert(!linalg::set(m, 0, 3, 1.0));
    assert(linalg::set(m, 1, 2, 4.0));
    assert(near(linalg::get(m, 1, 2), 4.0));

    let v1: f64[3] = [3.0, 4.0, 0.0];
    let v2: f64[3] = [1.0, 2.0, 5.0];
    let v3: f64[2] = [1.0, 2.0];
    let d, okd = linalg::dot(v1[..], v2[..]);
    assert(okd && near(d, 11.0));
    let _, okd2 = linalg::dot(v1[..], v3[..]);
    assert(!okd2);
    assert(near(linalg::norm2(v1[..]), 5.0));

    var a = linalg::Matrix { .. };
    var b = linalg::Matrix { .. };
    var c = linalg::Matrix { .. };
    var empty = linalg::Matrix { .. };
    assert(linalg::init(a, 2, 3));
    assert(linalg::init(b, 2, 3));
    assert(linalg::set(a, 0, 0, 1.0) && linalg::set(a, 0, 1, 2.0) && linalg::set(a, 0, 2, 3.0));
    assert(linalg::set(a, 1, 0, 4.0) && linalg::set(a, 1, 1, 5.0) && linalg::set(a, 1, 2, 6.0));
    assert(linalg::set(b, 0, 0, 10.0) && linalg::set(b, 1, 2, 20.0));
    assert(!linalg::add(a, m, c));
    assert(!linalg::add(empty, empty, c));
    assert(linalg::add(a, b, c));
    assert(near(linalg::get(c, 0, 0), 11.0) && near(linalg::get(c, 1, 2), 26.0));

    var at = linalg::Matrix { .. };
    assert(!linalg::transpose(empty, at));
    assert(linalg::transpose(a, at));
    assert(at.rows == 3 && at.cols == 2 && near(linalg::get(at, 2, 1), 6.0));

    var prod = linalg::Matrix { .. };
    assert(!linalg::matmul(a, b, prod));
    assert(!linalg::matmul(empty, at, prod));
    assert(linalg::matmul(a, at, prod));
    assert(prod.rows == 2 && prod.cols == 2 && near(linalg::get(prod, 0, 0), 14.0) && near(linalg::get(prod, 1, 1), 77.0));

    // Partial-pivot LU solve: row 0 starts with 0.0 to force pivot swap!
    var sys = linalg::Matrix { .. };
    assert(linalg::init(sys, 3, 3));
    let _ = linalg::set(sys, 0, 0, 0.0);
    let _ = linalg::set(sys, 0, 1, 2.0);
    let _ = linalg::set(sys, 0, 2, 1.0);
    let _ = linalg::set(sys, 1, 0, 1.0);
    let _ = linalg::set(sys, 1, 1, -2.0);
    let _ = linalg::set(sys, 1, 2, -3.0);
    let _ = linalg::set(sys, 2, 0, -1.0);
    let _ = linalg::set(sys, 2, 1, 1.0);
    let _ = linalg::set(sys, 2, 2, 2.0);
    let rhs: f64[3] = [8.0, -11.0, 3.0];
    var sol: f64[>..] = [];
    assert(!linalg::solve_lu(a, rhs[..], sol));
    assert(!linalg::solve_lu(sys, v3[..], sol));
    assert(linalg::solve_lu(sys, rhs[..], sol));
    // Verify A * sol == rhs
    for r in 3 {
        var acc = 0.0;
        for col in 3 { acc += linalg::get(sys, r, col) * sol[col]; }
        assert(near(acc, rhs[r]));
    }
    let dt, okdt = linalg::det(sys);
    assert(okdt && near(dt, 1.0));
    let _, okdt_bad = linalg::det(a);
    assert(!okdt_bad);

    // Singular matrix rejected by solve_lu and det == 0.0
    var sing = linalg::Matrix { .. };
    assert(linalg::init(sing, 2, 2));
    let _ = linalg::set(sing, 0, 0, 1.0);
    let _ = linalg::set(sing, 0, 1, 2.0);
    let _ = linalg::set(sing, 1, 0, 2.0);
    let _ = linalg::set(sing, 1, 1, 4.0);
    let rhs2: f64[2] = [3.0, 6.0];
    assert(!linalg::solve_lu(sing, rhs2[..], sol));
    let dsing, oksing = linalg::det(sing);
    assert(oksing && near(dsing, 0.0));
    print("linalg ok");
}

fn test_sparse_set() {
    var s = sparse_set::SparseSet { .. };
    assert(!sparse_set::init(s, 0));
    assert(sparse_set::init(s, 16));
    assert(sparse_set::capacity(s) == 16 && sparse_set::len(s) == 0 && sparse_set::is_empty(s));
    assert(!sparse_set::contains(s, -1));
    assert(!sparse_set::contains(s, 16));
    assert(!sparse_set::contains(s, 5));
    assert(!sparse_set::insert(s, -1));
    assert(!sparse_set::insert(s, 16));

    assert(sparse_set::insert(s, 5));
    assert(sparse_set::insert(s, 2));
    assert(sparse_set::insert(s, 11));
    assert(!sparse_set::insert(s, 5));
    assert(sparse_set::len(s) == 3 && !sparse_set::is_empty(s));
    assert(sparse_set::contains(s, 5) && sparse_set::contains(s, 2) && sparse_set::contains(s, 11));
    let ds = sparse_set::dense_slice(s);
    assert(ds.len == 3);

    assert(!sparse_set::remove(s, 7));
    assert(sparse_set::remove(s, 2));
    assert(!sparse_set::contains(s, 2) && sparse_set::contains(s, 11) && sparse_set::len(s) == 2);
    assert(sparse_set::remove(s, 5));
    assert(sparse_set::remove(s, 11));
    assert(sparse_set::is_empty(s));

    assert(sparse_set::insert(s, 3) && sparse_set::insert(s, 9));
    sparse_set::clear(s);
    assert(sparse_set::is_empty(s) && !sparse_set::contains(s, 3) && !sparse_set::contains(s, 9));
    print("sparse_set ok");
}

fn test_piece_table() {
    var pt = piece_table::PieceTable { .. };
    piece_table::init(pt, "");
    assert(piece_table::len(pt) == 0 && piece_table::piece_count(pt) == 0);
    assert(!piece_table::insert(pt, -1, "x"));
    assert(!piece_table::insert(pt, 1, "x"));
    assert(piece_table::insert(pt, 0, ""));
    assert(piece_table::insert(pt, 0, "abc"));
    assert(piece_table::len(pt) == 3 && piece_table::piece_count(pt) == 1);

    piece_table::init(pt, "hello world");
    assert(piece_table::len(pt) == 11 && piece_table::piece_count(pt) == 1);
    assert(piece_table::insert(pt, 5, " brave"));
    assert(piece_table::insert(pt, 0, ">> "));
    assert(piece_table::insert(pt, piece_table::len(pt), "!"));
    var out: u8[>..] = [];
    piece_table::materialize(pt, out);
    assert(eq_bytes(out[..], ">> hello brave world!"));

    var sub: u8[>..] = [];
    assert(!piece_table::slice(pt, -1, 2, sub));
    assert(!piece_table::slice(pt, 0, 100, sub));
    assert(piece_table::slice(pt, 0, 0, sub) && sub.len == 0);
    assert(piece_table::slice(pt, 1, 14, sub));
    assert(eq_bytes(sub[..], "> hello brave "));

    assert(!piece_table::delete_range(pt, -1, 1));
    assert(!piece_table::delete_range(pt, 0, 100));
    assert(piece_table::delete_range(pt, 0, 0));
    // Delete across piece boundaries (partial prefix + full middle + partial suffix)
    assert(piece_table::delete_range(pt, 2, 13));
    out.resize(0);
    piece_table::materialize(pt, out);
    assert(eq_bytes(out[..], ">>world!"));
    // Delete entire remaining document
    assert(piece_table::delete_range(pt, 0, piece_table::len(pt)));
    assert(piece_table::len(pt) == 0 && piece_table::piece_count(pt) == 0);
    print("piece_table ok");
}

fn test_consistent_hash() {
    assert(consistent_hash::jump_hash(12345, 0) == -1);
    let b1 = consistent_hash::jump_hash(987654321, 16);
    assert(b1 >= 0 && b1 < 16);
    assert(consistent_hash::jump_hash(987654321, 16) == b1);

    var r = consistent_hash::HashRing { .. };
    let _, ok_empty = consistent_hash::lookup(r, "k1");
    assert(!ok_empty);
    var reps: i32[>..] = [];
    assert(consistent_hash::lookup_n(r, "k1", 2, reps) == 0);

    assert(!consistent_hash::add_node(r, 1, 0));
    assert(consistent_hash::add_node(r, 10, 8));
    assert(consistent_hash::add_node(r, 20, 8));
    assert(consistent_hash::add_node(r, 30, 8));
    assert(consistent_hash::vnode_count(r) == 24);
    // Test wrap-around explicitly via ring_pick_index
    assert(consistent_hash::ring_pick_index(24, 24) == 0);

    let nid, ok_l = consistent_hash::lookup(r, "user:42");
    assert(ok_l && (nid == 10 || nid == 20 || nid == 30));
    // Also exercise wrap-around in lookup_pos by probing multiple keys
    for i in 64 {
        var kb: u8[>..] = "key-";
        kb.push(('0' + (i % 10)) as! u8);
        kb.push(('a' + ((i / 10) % 26)) as! u8);
        let n2, ok2 = consistent_hash::lookup(r, kb[..]);
        assert(ok2 && (n2 == 10 || n2 == 20 || n2 == 30));
    }

    assert(consistent_hash::lookup_n(r, "user:42", 0, reps) == 0);
    let got2 = consistent_hash::lookup_n(r, "user:42", 2, reps);
    assert(got2 == 2 && reps.len == 2 && reps[0] != reps[1]);
    reps.resize(0);
    let got5 = consistent_hash::lookup_n(r, "user:42", 5, reps);
    assert(got5 == 3 && reps[0] != reps[1] && reps[1] != reps[2] && reps[0] != reps[2]);

    assert(!consistent_hash::remove_node(r, 999));
    assert(consistent_hash::remove_node(r, 20));
    assert(consistent_hash::vnode_count(r) == 16);
    assert(consistent_hash::remove_node(r, 10));
    assert(consistent_hash::remove_node(r, 30));
    assert(consistent_hash::vnode_count(r) == 0);
    print("consistent_hash ok");
}

fn main() {
    test_checked();
    test_linalg();
    test_sparse_set();
    test_piece_table();
    test_consistent_hash();
}
