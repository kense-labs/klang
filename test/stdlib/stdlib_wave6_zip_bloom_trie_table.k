// Wave 6 stdlib tests: archive.zip, collections.bloom, collections.trie, text.table.

import std;
import archive.zip;
import collections.bloom;
import collections.trie;
import text.table;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_zip() {
    // Empty archive roundtrip.
    var w0 = zip::Writer { .. };
    var raw0: u8[>..] = [];
    zip::writer_finish(w0, raw0);
    var a0 = zip::Archive { .. };
    assert(zip::parse(raw0[..], a0));
    assert(zip::entry_count(a0) == 0);

    // Multi-entry archive roundtrip (empty file + nested path + binary).
    var w = zip::Writer { .. };
    assert(zip::writer_add_stored(w, "hello.txt", "Hello, K ZIP!"));
    assert(zip::writer_add_stored(w, "dir/sub/empty.bin", ""));
    assert(zip::writer_add_stored(w, "dir/sub/data.txt", "0123456789abcdef"));

    // Anti-Zip-Slip writer rejections.
    assert(!zip::writer_add_stored(w, "", "x"));
    assert(!zip::writer_add_stored(w, "/etc/passwd", "x"));
    assert(!zip::writer_add_stored(w, "\\win", "x"));
    assert(!zip::writer_add_stored(w, "a\\b", "x"));
    assert(!zip::writer_add_stored(w, "C:drive", "x"));
    assert(!zip::writer_add_stored(w, "a/../b", "x"));
    assert(!zip::writer_add_stored(w, "a/..", "x"));

    var raw: u8[>..] = [];
    zip::writer_finish(w, raw);

    var arch = zip::Archive { .. };
    assert(zip::parse(raw[..], arch));
    assert(zip::entry_count(arch) == 3);
    assert(eq_bytes(zip::entry_name(arch, 0), "hello.txt"));
    assert(eq_bytes(zip::entry_data(raw[..], arch, 0), "Hello, K ZIP!"));
    assert(eq_bytes(zip::entry_name(arch, 1), "dir/sub/empty.bin"));
    assert(zip::entry_data(raw[..], arch, 1).len == 0);
    assert(eq_bytes(zip::entry_name(arch, 2), "dir/sub/data.txt"));
    assert(eq_bytes(zip::entry_data(raw[..], arch, 2), "0123456789abcdef"));

    // EOCD with trailing archive comment.
    var with_comment: u8[>..] = [];
    with_comment.append(raw[..]);
    with_comment[with_comment.len - 2] = 3;
    with_comment.append("abc");
    assert(zip::parse(with_comment[..], arch));
    assert(zip::entry_count(arch) == 3);

    // Corruption & security failure modes.
    let too_short: u8[10] = [0; 10];
    assert(!zip::parse(too_short[..], arch));

    // Missing EOCD.
    var no_eocd: u8[>..] = [];
    no_eocd.append(raw[..]);
    no_eocd[no_eocd.len - 22] = 0;
    assert(!zip::parse(no_eocd[..], arch));

    // CRC-32 mismatch (flip 1 payload byte).
    var bad_crc: u8[>..] = [];
    bad_crc.append(raw[..]);
    bad_crc[39] ^= 0x01;
    assert(!zip::parse(bad_crc[..], arch));

    // Corrupt CD offset beyond EOCD.
    var bad_cd_off: u8[>..] = [];
    bad_cd_off.append(raw[..]);
    bad_cd_off[bad_cd_off.len - 6] = 0xff;
    assert(!zip::parse(bad_cd_off[..], arch));

    // Corrupt CD entry count (triggers cur + 46 > cd_end).
    var bad_cnt: u8[>..] = [];
    bad_cnt.append(raw[..]);
    bad_cnt[bad_cnt.len - 12] = 99;
    assert(!zip::parse(bad_cnt[..], arch));

    // Corrupt CD signature, method, size mismatch, name len, unsafe CD name, local off, local sig, data oob.
    let cd_pos = raw.len - 22 - (46 * 3 + 9 + 17 + 16);
    var bad_sig: u8[>..] = [];
    bad_sig.append(raw[..]);
    bad_sig[cd_pos] = 0;
    assert(!zip::parse(bad_sig[..], arch));

    var bad_meth: u8[>..] = [];
    bad_meth.append(raw[..]);
    bad_meth[cd_pos + 10] = 8;
    assert(!zip::parse(bad_meth[..], arch));

    var bad_sz: u8[>..] = [];
    bad_sz.append(raw[..]);
    bad_sz[cd_pos + 20] = 99;
    assert(!zip::parse(bad_sz[..], arch));

    var bad_nlen: u8[>..] = [];
    bad_nlen.append(raw[..]);
    bad_nlen[cd_pos + 28] = 250;
    assert(!zip::parse(bad_nlen[..], arch));

    var bad_zipslip: u8[>..] = [];
    bad_zipslip.append(raw[..]);
    bad_zipslip[cd_pos + 46] = '/';
    assert(!zip::parse(bad_zipslip[..], arch));

    var bad_loff: u8[>..] = [];
    bad_loff.append(raw[..]);
    bad_loff[cd_pos + 42] = 0xff;
    assert(!zip::parse(bad_loff[..], arch));

    var bad_lsig: u8[>..] = [];
    bad_lsig.append(raw[..]);
    bad_lsig[0] = 0;
    assert(!zip::parse(bad_lsig[..], arch));

    var bad_doob: u8[>..] = [];
    bad_doob.append(raw[..]);
    bad_doob[28] = 200; // inflate local extra len so data_off + size > cd_off
    assert(!zip::parse(bad_doob[..], arch));

    print("zip ok");
}

fn test_bloom() {
    var f = bloom::Filter { .. };
    assert(!bloom::might_contain(f, "x"));
    bloom::add(f, "ignored");
    assert(bloom::fill_ratio(f) == 0.0);

    assert(!bloom::init(f, 0, 3));
    assert(!bloom::init(f, 128, 0));
    assert(!bloom::init(f, 128, 33));
    assert(bloom::init(f, 1024, 5));

    bloom::add(f, "alpha");
    bloom::add(f, "beta");
    bloom::add(f, "gamma");
    assert(f.count == 3);
    assert(bloom::might_contain(f, "alpha"));
    assert(bloom::might_contain(f, "beta"));
    assert(bloom::might_contain(f, "gamma"));
    assert(!bloom::might_contain(f, "definitely-not-inserted-key-999"));
    assert(bloom::bit_count(f) > 0);
    assert(bloom::fill_ratio(f) > 0.0 && bloom::fill_ratio(f) < 0.2);

    var g = bloom::Filter { .. };
    assert(bloom::init(g, 1024, 5));
    bloom::add(g, "delta");
    assert(bloom::union_with(f, g));
    assert(bloom::might_contain(f, "delta"));
    assert(bloom::might_contain(f, "alpha"));
    assert(f.count == 4);

    var mismatch = bloom::Filter { .. };
    assert(bloom::init(mismatch, 512, 5));
    assert(!bloom::union_with(f, mismatch));

    bloom::clear(f);
    assert(f.count == 0 && bloom::bit_count(f) == 0);
    assert(!bloom::might_contain(f, "alpha"));
    print("bloom ok");
}

fn test_trie() {
    var t = trie::Trie { .. };
    var v:    i64 = 0;
    var plen: i64 = 0;
    assert(trie::size(t) == 0);
    assert(!trie::get(t, "a", v));
    assert(!trie::remove(t, "a"));
    assert(trie::count_with_prefix(t, "a") == 0);
    assert(!trie::has_prefix(t, "a"));
    assert(!trie::longest_prefix(t, "apple", plen, v));

    // Auto-init on insert.
    assert(trie::insert(t, "app", 10));
    assert(trie::insert(t, "apple", 20));
    assert(trie::insert(t, "apply", 30));
    assert(trie::insert(t, "bat", 40));
    assert(!trie::insert(t, "apple", 25)); // update existing
    assert(trie::size(t) == 4);

    assert(trie::get(t, "apple", v) && v == 25);
    assert(!trie::get(t, "ap", v));
    assert(!trie::get(t, "zebra", v));

    assert(trie::count_with_prefix(t, "app") == 3);
    assert(trie::count_with_prefix(t, "z") == 0);
    assert(trie::has_prefix(t, "ap"));
    assert(!trie::has_prefix(t, "cat"));

    assert(trie::longest_prefix(t, "applesauce", plen, v));
    assert(plen == 5 && v == 25);
    assert(trie::longest_prefix(t, "application", plen, v));
    assert(plen == 3 && v == 10);
    assert(!trie::longest_prefix(t, "dog", plen, v));

    // Empty key as root fallback.
    assert(trie::insert(t, "", 1));
    assert(trie::longest_prefix(t, "dog", plen, v) && plen == 0 && v == 1);

    // Removal.
    assert(!trie::remove(t, "ap"));
    assert(!trie::remove(t, "zzz"));
    assert(trie::remove(t, "apple"));
    assert(trie::size(t) == 4);
    assert(trie::count_with_prefix(t, "app") == 2);
    assert(!trie::get(t, "apple", v));
    print("trie ok");
}

fn test_table() {
    var empty = table::Table { .. };
    var out: u8[>..] = [];
    assert(!table::render(empty, table::STYLE_ASCII, out));

    var tbl = table::Table { .. };
    table::add_column(tbl, "Item", table::ALIGN_LEFT);
    table::add_column(tbl, "Qty", table::ALIGN_RIGHT);
    table::add_cell(tbl, "café");
    table::add_cell(tbl, "12");
    table::add_cell(tbl, "tea");
    // Deliberately omit last cell to test incomplete-row padding.

    assert(!table::render(tbl, 99, out));

    out.resize(0);
    assert(table::render(tbl, table::STYLE_ASCII, out));
    let exp_ascii = "+------+-----+\n| Item | Qty |\n+------+-----+\n| café |  12 |\n| tea  |     |\n+------+-----+\n";
    assert(eq_bytes(out[..], exp_ascii));

    out.resize(0);
    assert(table::render(tbl, table::STYLE_UNICODE, out));
    let exp_uni = "┌──────┬─────┐\n│ Item │ Qty │\n├──────┼─────┤\n│ café │  12 │\n│ tea  │     │\n└──────┴─────┘\n";
    assert(eq_bytes(out[..], exp_uni));

    out.resize(0);
    assert(table::render(tbl, table::STYLE_MARKDOWN, out));
    let exp_md = "| Item | Qty |\n| ---- | --: |\n| café |  12 |\n| tea  |     |\n";
    assert(eq_bytes(out[..], exp_md));
    print("table ok");
}

fn main() {
    test_zip();
    test_bloom();
    test_trie();
    test_table();
}
