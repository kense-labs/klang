// Wave 15 stdlib tests (100% line/branch coverage):
// collections.skip_list, collections.rope, collections.bitvec,
// text.aho_corasick, sync.crdt.

import std;
import collections.skip_list;
import collections.rope;
import collections.bitvec;
import text.aho_corasick;
import sync.crdt;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_skip_list() {
    assert(skip_list::sl_valid_level(0) && !skip_list::sl_valid_level(12));
    assert(skip_list::sl_clamp_level(0) == 1);
    assert(skip_list::sl_clamp_level(99) == 12);
    assert(skip_list::sl_clamp_level(5) == 5);
    assert(skip_list::sl_next_count(3, true) == 4 && skip_list::sl_next_count(3, false) == 3);

    var sl = skip_list::SkipList {};
    skip_list::init(sl, 0); // default seed branch
    skip_list::init(sl, 42);
    var i: i64 = 1;
    while i <= 25 {
        let k = (i * 7) % 25;
        assert(skip_list::insert(sl, k, k * 10));
        i += 1;
    }
    // Upsert existing key
    assert(!skip_list::insert(sl, 10, 999));
    assert(skip_list::len(sl) == 25);

    let v10, ok10 = skip_list::get(sl, 10);
    assert(ok10 && v10 == 999);
    let _, miss = skip_list::get(sl, 777);
    assert(!miss);

    assert(skip_list::range_count(sl, 10, 5) == 0);
    assert(skip_list::range_count(sl, 5, 14) == 10);

    // Remove all elements to also trigger level-shrink loop
    assert(!skip_list::remove(sl, 999));
    var k: i64 = 0;
    while k < 25 {
        assert(skip_list::remove(sl, k));
        k += 1;
    }
    assert(skip_list::len(sl) == 0);
    print("skip_list ok");
}

fn test_rope() {
    assert(rope::rope_valid_index(0, 5) && !rope::rope_valid_index(5, 5));
    assert(rope::rope_clamp_pos(-1, 5) == 0);
    assert(rope::rope_clamp_pos(9, 5) == 5);
    assert(rope::rope_clamp_pos(3, 5) == 3);
    assert(rope::rope_combined_len(3, 4) == 7);

    var rp = rope::Rope {};
    rope::init(rp, "");
    assert(rope::len(rp) == 0);
    var emp: u8[>..] = [];
    rope::to_bytes(rp, emp);
    assert(emp.len == 0);

    rope::append_bytes(rp, "hello");
    rope::append_bytes(rp, " world");
    assert(rope::len(rp) == 11);
    let b0, ok0 = rope::byte_at(rp, 0);
    let b6, ok6 = rope::byte_at(rp, 6);
    let _, bad_b = rope::byte_at(rp, 99);
    assert(ok0 && b0 == 'h' && ok6 && b6 == 'w' && !bad_b);

    // Insert empty (no-op), insert at left, insert in middle, insert at end
    rope::insert_at(rp, 2, "");
    rope::insert_at(rp, 0, "[");
    rope::insert_at(rp, 6, ",");
    rope::insert_at(rp, 100, "]");
    var out1: u8[>..] = [];
    rope::to_bytes(rp, out1);
    assert(eq_bytes(out1[..], "[hello, world]"));

    // Delete empty range (no-op) + real delete across internal node boundary + mid-leaf split
    rope::delete_range(rp, 5, 5);
    rope::delete_range(rp, 1, 7); // removes "hello,"
    rope::insert_at(rp, 4, "!"); // splits leaf " world" in middle!
    var out2: u8[>..] = [];
    rope::to_bytes(rp, out2);
    assert(eq_bytes(out2[..], "[ wo!rld]"));
    print("rope ok");
}

fn test_bitvec() {
    assert(bitvec::bv_word_index(130) == 2);
    assert(bitvec::bv_bit_offset(130) == 2);
    assert(bitvec::bv_words_needed(130) == 3);

    var bv = bitvec::BitVec {};
    bitvec::init(bv, 130);
    assert(bitvec::len(bv) == 130);
    assert(!bitvec::set(bv, -1) && !bitvec::clear(bv, 200) && !bitvec::toggle(bv, 200) && !bitvec::get(bv, 200));

    assert(bitvec::set(bv, 3));
    assert(bitvec::set(bv, 64));
    assert(bitvec::set(bv, 129));
    assert(bitvec::get(bv, 64) && !bitvec::get(bv, 65));
    assert(bitvec::popcount(bv) == 3);
    assert(bitvec::rank1(bv, 0) == 0);
    assert(bitvec::rank1(bv, 65) == 2);
    assert(bitvec::rank1(bv, 200) == 3);
    assert(bitvec::select1(bv, -1) == -1);
    assert(bitvec::select1(bv, 0) == 3);
    assert(bitvec::select1(bv, 1) == 64);
    assert(bitvec::select1(bv, 2) == 129);
    assert(bitvec::select1(bv, 3) == -1);

    assert(bitvec::toggle(bv, 64));
    assert(!bitvec::get(bv, 64));
    assert(bitvec::clear(bv, 3));
    assert(bitvec::popcount(bv) == 1);

    var bv2 = bitvec::BitVec {};
    bitvec::init(bv2, 130);
    let _ = bitvec::set(bv2, 10);
    let _ = bitvec::set(bv2, 129);
    bitvec::or_with(bv, bv2);
    assert(bitvec::popcount(bv) == 2);
    bitvec::and_with(bv, bv2);
    assert(bitvec::popcount(bv) == 2 && bitvec::get(bv, 10) && bitvec::get(bv, 129));
    print("bitvec ok");
}

fn test_aho_corasick() {
    assert(aho_corasick::ac_valid_state(0, 5) && !aho_corasick::ac_valid_state(5, 5));
    assert(aho_corasick::ac_match_start(4, 2) == 3);
    assert(aho_corasick::ac_next_state_id(3) == 4);

    var ac = aho_corasick::Automaton {};
    aho_corasick::init(ac);
    assert(aho_corasick::add_pattern(ac, "") == -1);
    let p0 = aho_corasick::add_pattern(ac, "he");
    let p1 = aho_corasick::add_pattern(ac, "she");
    let p2 = aho_corasick::add_pattern(ac, "his");
    let p3 = aho_corasick::add_pattern(ac, "hers");
    assert(p0 == 0 && p1 == 1 && p2 == 2 && p3 == 3);
    aho_corasick::build(ac);

    // Classic Aho-Corasick vector: "ushers" matches "she", "he" (via out_link!), "hers" = 3 matches!
    assert(aho_corasick::count_matches(ac, "ushers") == 3);
    assert(aho_corasick::count_matches(ac, "xyz") == 0);
    let m1 = aho_corasick::find_first(ac, "ushers");
    assert(m1.ok && m1.pattern_id == p1 && m1.start == 1 && m1.end == 4);
    let m2 = aho_corasick::find_first(ac, "xxhe");
    assert(m2.ok && m2.pattern_id == p0 && m2.start == 2 && m2.end == 4);
    let m_none = aho_corasick::find_first(ac, "zzzz");
    assert(!m_none.ok);
    // Test suffix-link hit on find_first (e.g. "xshers" hits "she" first, while "ashei" hits "she" directly; add "ab" & "b" for out_link hit)
    var ac2 = aho_corasick::Automaton {};
    aho_corasick::init(ac2);
    let _ = aho_corasick::add_pattern(ac2, "b");
    let _ = aho_corasick::add_pattern(ac2, "abc");
    aho_corasick::build(ac2);
    let m_ol = aho_corasick::find_first(ac2, "abz");
    assert(m_ol.ok && m_ol.pattern_id == 0 && m_ol.start == 1 && m_ol.end == 2);
    print("aho_corasick ok");
}

fn test_crdt() {
    assert(crdt::crdt_g_merge_slot(3, 7) == 7 && crdt::crdt_g_merge_slot(9, 2) == 9);
    assert(crdt::crdt_pn_diff(10, 4) == 6);
    assert(crdt::crdt_lww_beats(5, 1, 4, 9));
    assert(crdt::crdt_lww_beats(5, 2, 5, 1));
    assert(!crdt::crdt_lww_beats(5, 1, 5, 2));

    // GCounter: commutative + idempotent merge + auto-grow
    var g1 = crdt::GCounter {};
    var g2 = crdt::GCounter {};
    crdt::gcounter_init(g1, 2);
    crdt::gcounter_init(g2, 3);
    assert(!crdt::gcounter_inc(g1, -1, 1));
    assert(crdt::gcounter_inc(g1, 0, 5));
    assert(crdt::gcounter_inc(g2, 1, 3));
    assert(crdt::gcounter_inc(g2, 2, 4));
    crdt::gcounter_merge(g1, g2);
    assert(crdt::gcounter_value(g1) == 12);

    // PNCounter
    var pn1 = crdt::PNCounter {};
    var pn2 = crdt::PNCounter {};
    crdt::pncounter_init(pn1, 2);
    crdt::pncounter_init(pn2, 2);
    assert(crdt::pncounter_inc(pn1, 0, 10));
    assert(crdt::pncounter_dec(pn2, 1, 4));
    crdt::pncounter_merge(pn1, pn2);
    assert(crdt::pncounter_value(pn1) == 6);

    // LWWRegister
    var r1 = crdt::LWWRegister {};
    var r2 = crdt::LWWRegister {};
    assert(crdt::lww_write(r1, 100, 10, 1));
    assert(!crdt::lww_write(r1, 50, 9, 2));
    assert(crdt::lww_write(r2, 200, 10, 2));
    crdt::lww_merge(r1, r2);
    assert(r1.val == 200 && r1.replica == 2);

    // ORSet: add-wins concurrent add/remove
    var s1 = crdt::ORSet {};
    var s2 = crdt::ORSet {};
    crdt::orset_add(s1, 42, 1);
    crdt::orset_merge(s2, s1);
    assert(crdt::orset_contains(s2, 42));
    crdt::orset_remove(s1, 42);
    assert(!crdt::orset_contains(s1, 42));
    crdt::orset_add(s2, 42, 2); // concurrent add on replica 2
    crdt::orset_merge(s1, s2);
    crdt::orset_merge(s2, s1);
    assert(crdt::orset_contains(s1, 42) && crdt::orset_contains(s2, 42));
    assert(!crdt::orset_contains(s1, 999));
    print("crdt ok");
}

fn main() {
    test_skip_list();
    test_rope();
    test_bitvec();
    test_aho_corasick();
    test_crdt();
}
