// End-to-end test & coverage-guided fuzzing suite for `diag.fuzz` (AFL-style
// EdgeMap, bucketing, crossover splice, guided_observe), `diag.pprof` (online
// lock contention dump & symbolized stack frames), and newly verified helpers
// in `encoding.cbor`, `encoding.bech32`, `encoding.base58`, `archive.tar`.

import std;
import diag.fuzz;
import diag.pprof;
import encoding.cbor;
import encoding.bech32;
import encoding.base58;
import encoding.asn1;
import encoding.leb128;
import compress.rle;
import compress.lz4;
import archive.tar;

fn fuzz_target_decoders(inp: const u8[:], m: fuzz::EdgeMap&) {
    fuzz::edge_map_clear(m);
    fuzz::edge_record(m, 1);
    if inp.len == 0 {
        fuzz::edge_record(m, 2);
        return;
    }
    fuzz::edge_record(m, 3 + (inp[0] & 7));

    // 1. CBOR streaming decoder
    var dec = cbor::decoder_new(inp);
    let maj = cbor::cbor_head_major(inp[0]);
    let inf = cbor::cbor_head_info(inp[0]);
    if maj <= 7 && inf <= 31 { fuzz::edge_record(m, 10 + maj); }
    let ok_skip = cbor::skip_value(dec);
    fuzz::edge_record(m, if ok_skip { 20 } else { 21 });

    // 2. ASN.1 DER decoder
    var tlv = asn1::Tlv {};
    let ok_asn = asn1::read_tlv(inp, 0, tlv);
    fuzz::edge_record(m, if ok_asn { 30 } else { 31 });

    // 3. LEB128 decoder
    var lpos: i64 = 0;
    var lval: u64 = 0;
    let ok_leb = leb128::decode_u64(inp, lpos, lval);
    fuzz::edge_record(m, if ok_leb { 40 } else { 41 });

    // 4. RLE & LZ4 decompression
    var out: u8[>..] = [];
    let ok_rle = rle::decode(inp, out);
    fuzz::edge_record(m, if ok_rle { 50 } else { 51 });
    out.clear();
    let ok_lz4 = lz4::decompress_block(inp, 512, out);
    fuzz::edge_record(m, if ok_lz4 >= 0 { 60 } else { 61 });

    // 5. Base58 & Bech32 decoders
    out.clear();
    let ok_b58 = base58::decode(inp, out);
    fuzz::edge_record(m, if ok_b58 { 70 } else { 71 });
    var hrp: u8[>..] = [];
    var data: u8[>..] = [];
    var spec_out: u32 = 0;
    let ok_b32 = bech32::decode(inp, hrp, data, spec_out);
    fuzz::edge_record(m, if ok_b32 { 80 } else { 81 });

    // 6. POSIX USTAR tar reader
    var ar = tar::Archive {};
    let ok_tar = tar::parse(inp, ar);
    fuzz::edge_record(m, if ok_tar { 90 } else { 91 });
}

fn main() {
    // 1. Unit tests for `fuzz_edge_slot` and `fuzz_hit_bucket` (all 9 buckets covered).
    let slot0 = fuzz::fuzz_edge_slot(0, 0);
    assert(slot0 == 0);
    let slot1 = fuzz::fuzz_edge_slot(1234, 5678);
    assert(slot1 >= 0 && slot1 < fuzz::EDGE_MAP_SIZE);
    assert(fuzz::fuzz_hit_bucket(0) == 0);
    assert(fuzz::fuzz_hit_bucket(1) == 1);
    assert(fuzz::fuzz_hit_bucket(2) == 2);
    assert(fuzz::fuzz_hit_bucket(3) == 4);
    assert(fuzz::fuzz_hit_bucket(5) == 8);
    assert(fuzz::fuzz_hit_bucket(10) == 16);
    assert(fuzz::fuzz_hit_bucket(20) == 32);
    assert(fuzz::fuzz_hit_bucket(64) == 64);
    assert(fuzz::fuzz_hit_bucket(200) == 128);

    // 2. Coverage-guided fuzzing loop with single-seed fallback + multi-seed crossover splice.
    var rng = fuzz::rng_init(42);
    var corpus = fuzz::Corpus {};
    var global_map = fuzz::EdgeMap {};
    var run_map = fuzz::EdgeMap {};
    var stats = fuzz::FuzzStats {};
    var cand: u8[>..] = [];

    // Single-seed splice fallback path
    fuzz::corpus_add(corpus, "\x01");
    fuzz::corpus_splice(corpus, rng, 64, cand);
    fuzz_target_decoders(cand[..], run_map);
    let _ = fuzz::guided_observe(corpus, global_map, run_map, cand[..], stats);

    // Seed diverse protocol/codec inputs
    fuzz::corpus_add(corpus, "");
    fuzz::corpus_add(corpus, "\x30\x00");
    fuzz::corpus_add(corpus, "\x80\x01");
    fuzz::corpus_add(corpus, "bc1qw508d6qejxtdg4y5r3zarvary0c5xw7kv8f3t4");
    fuzz::corpus_add(corpus, "3yQ");

    // Seed initial coverage directly from seeds
    for si in fuzz::corpus_len(corpus) {
        let s = fuzz::corpus_pick(corpus, rng);
        fuzz_target_decoders(s, run_map);
        let _ = fuzz::guided_observe(corpus, global_map, run_map, s, stats);
    }

    // Run 120 guided iterations exercising splice + mutate + edge bitmap discovery
    for it in 120 {
        if (it & 1) == 0 {
            fuzz::corpus_splice(corpus, rng, 64, cand);
        } else {
            let s = fuzz::corpus_pick(corpus, rng);
            fuzz::mutate_bytes(s, rng, 64, cand);
        }
        fuzz_target_decoders(cand[..], run_map);
        let _ = fuzz::guided_observe(corpus, global_map, run_map, cand[..], stats);
    }
    assert(stats.execs >= 120);
    assert(stats.unique_edges >= 5);
    assert(stats.corpus_adds >= 1);
    assert(fuzz::edge_covered_count(global_map) == stats.unique_edges);

    // Saturating edge_record check (hits == 255 stays 255)
    var sat_m = fuzz::EdgeMap {};
    for _ in 260 {
        sat_m.prev_loc = 0;
        fuzz::edge_record(sat_m, 7);
    }
    assert(sat_m.hits[fuzz::fuzz_edge_slot(0, 7)] == 255);

    // 3. `diag.pprof` online contention dump & symbolized crash stack frames
    var cd = pprof::ContentionDump {};
    pprof::contention_init(cd);
    assert(!pprof::contention_record(cd, "", 10));
    assert(!pprof::contention_record(cd, "pool.mu", -1));
    assert(pprof::contention_record(cd, "pool.mu", 120));
    assert(pprof::contention_record(cd, "pool.mu", 80));
    assert(pprof::contention_record(cd, "wal.mu", 50));
    assert(cd.total_wait_us == 250);
    assert(pprof::pprof_avg_wait_us(200, 2) == 100);
    var cjson: u8[>..] = [];
    pprof::contention_export_json(cd, cjson);
    assert(cjson.len > 30);

    var sym: u8[>..] = [];
    pprof::format_symbolized_frame(0, "kv_store::put", "stdlib/storage/kv_store.k", 103, sym);
    pprof::format_symbolized_frame(-1, "main", "app.k", -1, sym);
    assert(sym.len > 20);

    // 4. Exercise newly verified helpers in `cbor`, `bech32`, `tar`
    assert(cbor::cbor_head_major(0xE5) == 7);
    assert(cbor::cbor_head_info(0xE5) == 5);
    assert(cbor::cbor_valid_depth(0));
    assert(cbor::cbor_valid_depth(64));
    assert(!cbor::cbor_valid_depth(-1));
    assert(!cbor::cbor_valid_depth(65));

    assert(bech32::bech32_valid_bits(5));
    assert(!bech32::bech32_valid_bits(0));
    assert(!bech32::bech32_valid_bits(9));
    assert(bech32::bech32_hrp_high('b') == 3);
    assert(bech32::bech32_hrp_low('b') == 2);

    assert(tar::tar_padded_size(0) == 0);
    assert(tar::tar_padded_size(1) == 512);
    assert(tar::tar_padded_size(512) == 512);
    assert(tar::tar_padded_size(513) == 1024);

    // 5. Exercise all linear guard branches of `base58::decode_digit`
    assert(base58::decode_digit('0') == -1);
    assert(base58::decode_digit('1') == 0);
    assert(base58::decode_digit('9') == 8);
    assert(base58::decode_digit('@') == -1);
    assert(base58::decode_digit('A') == 9);
    assert(base58::decode_digit('I') == -1);
    assert(base58::decode_digit('J') == 17);
    assert(base58::decode_digit('O') == -1);
    assert(base58::decode_digit('P') == 22);
    assert(base58::decode_digit('[') == -1);
    assert(base58::decode_digit('a') == 33);
    assert(base58::decode_digit('l') == -1);
    assert(base58::decode_digit('m') == 44);
    assert(base58::decode_digit('z') == 57);
    assert(base58::decode_digit('{') == -1);

    print("stdlib_fuzz_guided ok");
}
