import std;
import storage.btree_page;
import storage.cuckoo;
import compress.rle;
import compress.huffman;
import encoding.netstring;

fn main() {
    // 1. storage.btree_page
    assert(btree_page::bt_slot_dir_end(0) == 16);
    assert(btree_page::bt_free_bytes(16, 4096) == 4080);
    assert(btree_page::bt_can_fit(100, 96) && !btree_page::bt_can_fit(100, 97));

    var page = btree_page::SlottedPage { .. };
    btree_page::init(page);
    assert(btree_page::live_count(page) == 0 && btree_page::free_space(page) == 4080);
    assert(btree_page::insert(page, "") == -1);
    let s0 = btree_page::insert(page, "alpha");
    let s1 = btree_page::insert(page, "beta-record");
    let s2 = btree_page::insert(page, "gamma");
    assert(s0 == 0 && s1 == 1 && s2 == 2 && btree_page::live_count(page) == 3);

    var rec: u8[>..] = [];
    assert(btree_page::get(page, s1, rec) && rec[..] == "beta-record");
    assert(!btree_page::get(page, 99, rec));
    assert(btree_page::remove(page, s1));
    assert(!btree_page::remove(page, s1));
    assert(!btree_page::remove(page, -1));
    assert(!btree_page::get(page, s1, rec));
    assert(btree_page::live_count(page) == 2);

    let free_before = btree_page::free_space(page);
    btree_page::compact(page);
    assert(btree_page::free_space(page) == free_before + 11);
    rec.clear();
    assert(btree_page::get(page, s0, rec) && rec[..] == "alpha");
    rec.clear();
    assert(btree_page::get(page, s2, rec) && rec[..] == "gamma");

    // Exhaust page capacity to exercise bt_can_fit false branch
    var big: u8[>..] = [];
    big.resize(4060, 'x');
    assert(btree_page::insert(page, big[..]) == -1);

    // 2. storage.cuckoo
    assert(cuckoo::cuckoo_nonzero_fp(0) == 1 && cuckoo::cuckoo_nonzero_fp(42) == 42);
    assert(cuckoo::cuckoo_valid_bucket(0, 8) && !cuckoo::cuckoo_valid_bucket(8, 8));
    assert(cuckoo::cuckoo_slot_offset(2, 3) == 11);

    var cf_empty = cuckoo::CuckooFilter { .. };
    assert(!cuckoo::insert(cf_empty, "a"));
    assert(!cuckoo::contains(cf_empty, "a"));
    assert(!cuckoo::remove(cf_empty, "a"));
    assert(!cuckoo::init(cf_empty, 0));

    var cf = cuckoo::CuckooFilter { .. };
    assert(cuckoo::init(cf, 3)); // rounds up to 4 buckets (16 slots)
    assert(cuckoo::insert(cf, "k0"));
    assert(cuckoo::insert(cf, "k1"));
    assert(cuckoo::insert(cf, "k2"));
    assert(cuckoo::contains(cf, "k0") && cuckoo::contains(cf, "k2"));
    assert(!cuckoo::contains(cf, "absent-key-xyz"));
    assert(cuckoo::count(cf) == 3);
    assert(cuckoo::remove(cf, "k1") && cuckoo::count(cf) == 2);
    assert(!cuckoo::remove(cf, "absent-key-xyz"));

    // Overfill tiny 1-bucket filter to exercise kick loop and full rejection,
    // plus fill a 2-bucket filter so a kick succeeds in relocating to the alternate bucket.
    var reloc = cuckoo::CuckooFilter { .. };
    assert(cuckoo::init(reloc, 32));
    for i in 125 {
        var kb2: u8[>..] = [];
        format(kb2, "reloc-key-", i);
        let _ = cuckoo::insert(reloc, kb2[..]);
    }
    assert(cuckoo::count(reloc) >= 100);
    var tiny = cuckoo::CuckooFilter { .. };
    assert(cuckoo::init(tiny, 1));
    var inserted: i64 = 0;
    var failed_full = false;
    for i in 12 {
        var kb: u8[>..] = [];
        format(kb, "item-", i);
        if cuckoo::insert(tiny, kb[..]) { inserted += 1; } else { failed_full = true; }
    }
    assert(inserted == 4 && failed_full);

    // 3. compress.rle
    assert(rle::rle_max_run(200) == 128 && rle::rle_max_run(10) == 10);
    assert(rle::rle_is_repeat_ctrl(128) && !rle::rle_is_repeat_ctrl(127));
    assert(rle::rle_run_len_from_ctrl(0) == 1 && rle::rle_run_len_from_ctrl(130) == 3);

    var raw_rle: u8[>..] = [];
    raw_rle.append("AB");
    for _ in 10 { raw_rle.push('Z'); }
    raw_rle.append("CD");
    var comp: u8[>..] = [];
    rle::encode(raw_rle[..], comp);
    assert(comp.len < raw_rle.len);
    var decomp: u8[>..] = [];
    assert(rle::decode(comp[..], decomp) && decomp[..] == raw_rle[..]);

    // Truncated repeat & literal negative tests
    var bad_rep: u8[1] = [130];
    assert(!rle::decode(bad_rep[..], decomp));
    var bad_lit: u8[2] = [5, 'a'];
    assert(!rle::decode(bad_lit[..], decomp));

    // 4. compress.huffman
    assert(huffman::huff_valid_bitlen(1) && !huffman::huff_valid_bitlen(17));
    assert(huffman::huff_kraft_weight(1) == 32768);
    assert(huffman::huff_bytes_for_bits(0) == 0 && huffman::huff_bytes_for_bits(9) == 2);

    var lens: u8[256] = [0; 256];
    lens['A' as i64] = 1; // 0
    lens['B' as i64] = 2; // 10
    lens['C' as i64] = 2; // 11
    var tbl = huffman::CodeTable { .. };
    assert(huffman::build_canonical(lens[..], tbl));

    var hbits: u8[>..] = [];
    var nbits: i64     = 0;
    assert(huffman::encode(tbl, "ABACABAC", hbits, nbits));
    assert(nbits == 12 && hbits.len == 2);
    var hout: u8[>..] = [];
    assert(huffman::decode(tbl, hbits[..], nbits, hout) && hout[..] == "ABACABAC");

    // Exact byte-aligned message (nbits == 8) + invalid table/input paths
    hbits.clear();
    assert(huffman::encode(tbl, "AAAABBBB", hbits, nbits) && nbits == 12);
    hbits.clear();
    assert(huffman::encode(tbl, "AAAA", hbits, nbits) && nbits == 4);
    hbits.clear();
    assert(huffman::encode(tbl, "AAAAAAAA", hbits, nbits) && nbits == 8);
    assert(!huffman::encode(tbl, "Z", hbits, nbits));
    assert(!huffman::decode(tbl, hbits[..], 999, hout));
    // Unmatched max-length code in incomplete table
    var inc_lens: u8[256] = [0; 256];
    inc_lens['A' as i64] = 2; // only code 00 exists
    var inc_tbl = huffman::CodeTable { .. };
    assert(huffman::build_canonical(inc_lens[..], inc_tbl));
    var bad_bits: u8[1] = [0xFF];
    assert(!huffman::decode(inc_tbl, bad_bits[..], 2, hout));
    var short_lens: u8[4] = [1, 1, 0, 0];
    assert(!huffman::build_canonical(short_lens[..], inc_tbl));
    var bad_bl: u8[256] = [0; 256];
    bad_bl[0] = 20;
    assert(!huffman::build_canonical(bad_bl[..], inc_tbl));
    var over_kraft: u8[256] = [0; 256];
    over_kraft[0] = 1;
    over_kraft[1] = 1;
    over_kraft[2] = 1;
    assert(!huffman::build_canonical(over_kraft[..], inc_tbl));

    // 5. encoding.netstring
    assert(netstring::ns_wire_len(1, 5) == 8);
    assert(netstring::ns_payload_end(2, 5) == 7);
    assert(netstring::ns_has_complete_frame(8, 2, 5));

    var ns_buf: u8[>..] = [];
    let w1 = netstring::encode("hello", ns_buf);
    let w2 = netstring::encode("", ns_buf);
    assert(w1 == 8 && w2 == 3 && ns_buf[..] == "5:hello,0:,");
    assert(netstring::count_frames(ns_buf[..]) == 2);

    var dec_ns: u8[>..] = [];
    var np:     i64     = 0;
    assert(netstring::decode_one(ns_buf[..], 0, dec_ns, np) && dec_ns[..] == "hello" && np == 8);
    assert(!netstring::decode_one(ns_buf[..], -1, dec_ns, np));
    assert(!netstring::decode_one("05:hello,", 0, dec_ns, np));
    assert(!netstring::decode_one("1234567890:a,", 0, dec_ns, np));
    assert(!netstring::decode_one(":a,", 0, dec_ns, np));
    assert(!netstring::decode_one("5:hi,", 0, dec_ns, np));
    assert(!netstring::decode_one("5:hello!", 0, dec_ns, np));
    assert(netstring::count_frames("5:bad!") == -1);

    print("wave18 ok");
}
