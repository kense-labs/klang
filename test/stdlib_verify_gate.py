#!/usr/bin/env python3
"""Fail-closed formal verification gate for K's verified core standard library.

Runs `k verify --solver builtin --no-cache --json --only @manifest --check-freeze <dir>`
against a harness exercising every formally verified core stdlib contract across:
  std, binary, collections.ringbuf, collections.fenwick, collections.union_find,
  collections.interval, heap, math.rational, time, resilience (+ Wave 12/13 modules).

Pass `--update-lock` when intentionally strengthening or adding stdlib contracts.
"""

from __future__ import annotations

import json
import os
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOCK = ROOT / "test" / "stdlib_verify.lock"

HARNESS = """import std;
import binary;
import collections.ringbuf;
import collections.fenwick;
import collections.union_find;
import collections.interval;
import heap;
import math.rational;
import time;
import resilience;
import math.checked;
import math.linalg;
import collections.sparse_set;
import collections.piece_table;
import collections.consistent_hash;
import text.glob;
import text.scanner;
import compress.columnar;
import encoding.json_schema;
import fsm;
import sync.lease;
import rate;
import encoding.leb128;
import hash;
import http.headers;
import net.resp;
import net.pgwire;
import net.mqtt;
import storage.wal;
import storage.lsm;
import collections.skip_list;
import collections.rope;
import collections.bitvec;
import text.aho_corasick;
import sync.crdt;
import math.fft;
import math.geom2d;
import math.poly;
import security.oauth2;
import diag.pprof;
import tls;
import sql;
import cache;
import slot_pool;
import collections.bloom;
import http.cache;
import net.socks5;
import net.stomp;
import net.cidr;
import http.etag;
import http.problem;
import storage.btree_page;
import storage.cuckoo;
import compress.rle;
import compress.huffman;
import encoding.netstring;
import collections.treap;
import collections.lru_k;
import collections.dag;
import sync.raft_log;
import sync.gcra;
import math.interp;
import math.fixed;
import math.kalman;
import security.rbac;
import diag.histogram;
import net.redis;
import crypto.ocsp;
import diag.fuzz;
import net.pg;
import security.secret;
import http.health;
import diag.audit;
import net.amqp;
import net.kafka;
import security.policy;
import http.idempotency;
import diag.slo;
import net.mysql;
import diag.sbom;
import diag.span;
import security.attest;
import sync.backoff;
import storage.kv_store;
import net.pool_mgr;
import http.webhook;
import diag.watchdog;
import collections.cms;
import collections.hll;
import collections.trie;
import compress.lz4;
import encoding.base32;
import base64;
import encoding.base58;
import encoding.cbor;
import encoding.bech32;
import archive.tar;
import testing;
import verify.model;

fn main() {
    // 1. std
    let _ = midpoint_i64(0, 10);
    // 2. binary
    var buf: u8[4] = [1, 2, 3, 4];
    let _ = binary::range_ok(buf[..], 0, 2);
    let _, _ = binary::read_u8(buf[..], 0);
    let _, _ = binary::read_i8(buf[..], 0);
    // 3. collections.ringbuf
    let _ = ringbuf::ring_wrap_add(0, 3, 8);
    let _, _ = ringbuf::ring_split_chunks(5, 4, 8);
    // 4. collections.fenwick
    let _ = fenwick::fenwick_valid_idx(1, 8);
    let _ = fenwick::fenwick_clamp_count(4, 8);
    // 5. collections.union_find
    let _ = union_find::uf_valid_elem(1, 8);
    let _ = union_find::uf_merged_comps(4);
    // 6. collections.interval
    let iv_a = interval::Interval { start: 0, end: 5 };
    let iv_b = interval::Interval { start: 5, end: 10 };
    let _ = interval::interval_valid(0, 5);
    let _ = interval::interval_contains(iv_a, 3);
    let _ = interval::interval_disjoint(iv_a, iv_b);
    // 7. heap
    let _ = heap::heap_parent(3);
    let _ = heap::heap_left(1);
    let _ = heap::entry_before_keys(1, 0, 2, 0);
    // 8. math.rational
    let _, _ = rational::add_checked(1, 2);
    let r1 = rational::from_i64(3);
    let r2 = rational::from_i64(3);
    let _ = rational::eq(r1, r2);
    // 9. time
    let _ = time::is_leap_year(2024);
    let _ = time::days_in_month(2024, 2);
    // 10. resilience
    var cb = resilience::CircuitBreaker {};
    resilience::cb_reset(cb);
    let _ = resilience::cb_state_at(cb, 0);
    var b = resilience::RetryBudget {};
    resilience::budget_init(b, 100, 1, 5);
    resilience::budget_deposit(b);
    let _ = resilience::budget_try_retry(b);
    let _ = resilience::budget_tokens(b);
    // 11. math.checked (Wave 12)
    let _, _ = checked::add_i64(1, 2);
    let _, _ = checked::sub_i64(5, 2);
    let _, _ = checked::div_i64(10, 2);
    let _, _ = checked::add_u64(1, 2);
    let _, _ = checked::sub_u64(5, 2);
    let _, _ = checked::shl_u64(1, 3);
    let _ = checked::sat_add_i64(1, 2);
    let _ = checked::sat_sub_i64(5, 2);
    let _ = checked::sat_add_u64(1, 2);
    let _ = checked::sat_sub_u64(5, 2);
    // 12. math.linalg (Wave 12)
    let _ = linalg::mat_index(1, 2, 4, 4);
    // 13. collections.sparse_set (Wave 12)
    let _ = sparse_set::ss_valid_id(1, 16);
    // 14. collections.piece_table (Wave 12)
    let _ = piece_table::pt_valid_pos(2, 10);
    // 15. collections.consistent_hash (Wave 12)
    let _ = consistent_hash::ch_valid_buckets(8);
    let _ = consistent_hash::ring_pick_index(3, 8);
    // 16. text.glob (Wave 13)
    let _ = glob::in_char_range('k', 'a', 'z');
    // 17. text.scanner (Wave 13)
    let _ = scanner::scan_remaining(2, 10);
    // 18. compress.columnar (Wave 13)
    let _ = columnar::zigzag_encode(5);
    let _ = columnar::zigzag_decode(10);
    let _ = columnar::zigzag_encode_i32(-3);
    let _ = columnar::zigzag_decode_i32(5);
    let _ = columnar::zigzag_roundtrip_i32(-3);
    // 19. encoding.json_schema (Wave 13)
    let _ = json_schema::len_in_bounds(5, 1, 10);
    // 20. fsm (Wave 13)
    let _ = fsm::fsm_valid_state(1, 4);
    // 21. sync.lease (M5)
    let _ = lease::sat_add_ms(10, 20);
    // 22. rate (M5 + V21 void early return)
    let _ = rate::backoff_delay_ms(3, 10, 100);
    var cb_r = rate::cb_init(3, 2, 1000);
    let _ = rate::cb_state(cb_r);
    rate::cb_on_success(cb_r);
    rate::cb_on_failure(cb_r, 5000);
    // 23. encoding.leb128 (M5)
    let _ = leb128::zigzag_encode(-3);
    let _ = leb128::zigzag_decode(5);
    // 24. hash (M5)
    let _ = hash::crc32_init();
    let _ = hash::crc32c_init();
    let _ = hash::adler32_init();
    let hf = hash::fnv1a_init();
    let _ = hash::fnv1a_final(hf);
    // 25. http.headers (M5)
    let _ = http_headers::to_lower(65);
    // 26. net.resp (Wave 14 + Wave 21 RESP3/PubSub/Pipeline)
    let _ = resp::resp_kind_valid(resp::RESP_SIMPLE);
    let _ = resp::resp_valid_pipeline_count(4);
    let _ = resp::resp_valid_pubsub_argc(3);
    let _ = resp::resp_frame_remaining(2, 5);
    let _ = resp::resp_valid_array_count(3, 10);
    // 27. net.pgwire (Wave 14 + Wave 21 Extended Query / SCRAM-SHA-256)
    let _ = pgwire::pg_body_len(10);
    let _ = pgwire::pg_frame_total_len(6);
    let _ = pgwire::pg_tx_status_valid('I');
    let _ = pgwire::pg_valid_scram_iters(4096);
    let _ = pgwire::pg_valid_auth_kind(pgwire::PG_AUTH_SASL);
    let _ = pgwire::pg_field_slice_ok(2, 4, 10);
    // 28. net.mqtt (Wave 14)
    let _ = mqtt::mqtt_varint_len(128);
    let _ = mqtt::mqtt_pack_fixed_hdr(mqtt::MQTT_PUBLISH, 2);
    let _ = mqtt::mqtt_valid_qos(1);
    // 29. storage.wal (Wave 14)
    let _ = wal::wal_record_wire_size(10);
    let _ = wal::wal_next_lsn(5);
    let _ = wal::wal_can_read_header(0, 20);
    // 30. storage.lsm (Wave 14)
    let _ = lsm::lsm_valid_slot(0, 3);
    let _ = lsm::lsm_merge_upper_bound(3, 4);
    let _ = lsm::lsm_midpoint(0, 10);
    // 31. collections.skip_list (Wave 15)
    let _ = skip_list::sl_valid_level(0);
    let _ = skip_list::sl_clamp_level(5);
    let _ = skip_list::sl_next_count(3, true);
    // 32. collections.rope (Wave 15)
    let _ = rope::rope_valid_index(0, 5);
    let _ = rope::rope_clamp_pos(3, 5);
    let _ = rope::rope_combined_len(3, 4);
    // 33. collections.bitvec (Wave 15)
    let _ = bitvec::bv_word_index(130);
    let _ = bitvec::bv_bit_offset(130);
    let _ = bitvec::bv_words_needed(130);
    // 34. text.aho_corasick (Wave 15)
    let _ = aho_corasick::ac_valid_state(0, 5);
    let _ = aho_corasick::ac_match_start(4, 2);
    let _ = aho_corasick::ac_next_state_id(3);
    // 35. sync.crdt (Wave 15)
    let _ = crdt::crdt_g_merge_slot(3, 7);
    let _ = crdt::crdt_pn_diff(10, 4);
    let _ = crdt::crdt_lww_beats(5, 2, 5, 1);
    // 36. math.fft (Wave 16)
    let _ = fft::fft_is_pow2(8);
    let _ = fft::fft_half_len(8);
    let _ = fft::fft_butterfly_partner(1, 4);
    // 37. math.geom2d (Wave 16 — V17 builtin finite-float!)
    let gb = geom2d::aabb_make(0.0, 0.0, 10.0, 5.0);
    let _ = geom2d::aabb_width(gb);
    let _ = geom2d::aabb_height(gb);
    let _ = geom2d::lerp_f64(2.0, 10.0, 0.25);
    // 38. math.poly (Wave 16)
    let _ = poly::poly_add_len(2, 5);
    let _ = poly::poly_mul_len(2, 3);
    let _ = poly::poly_deriv_len(4);
    // 39. security.oauth2 (Wave 16)
    let _ = oauth2::pkce_valid_verifier_len(43);
    let _ = oauth2::pkce_is_unreserved('A');
    let _ = oauth2::oauth_token_expired(1060, 1000, 60);
    // 40. diag.pprof (Wave 16 + V23 scaled-ratio + v0.9.3 M2.4 contention + GA-3 sampler)
    let _ = pprof::pprof_valid_weight(1);
    let _ = pprof::pprof_add_total(10, 5);
    let _ = pprof::pprof_percent_x100(25, 100);
    let _ = pprof::pprof_avg_wait_us(100, 4);
    let _ = pprof::pprof_valid_hz(99);
    // 40b. tls (GA-2a TrustStore & RevocationPolicy)
    let _ = tls::tls_valid_revocation_policy(tls::REVOCATION_CRL);
    let _ = tls::tls_trust_store_has_roots(1);
    // 41. sql (M5 + GA-1)
    let _ = sql::sql_valid_param_idx(0, 4);
    let _ = sql::sql_is_ident_head('a');
    let _ = sql::sql_can_push_savepoint(sql::TX_ACTIVE, 0);
    let _ = sql::sql_pool_has_capacity(1, 0, 4);
    // 42. cache (M5)
    let _ = cache::cache_clamp_limit(10);
    let _ = cache::cache_fits_budget(4, 8, 64);
    let _ = cache::cache_need_evict(1, 4, 12, 8, 64);
    // 43. slot_pool (M5)
    let _ = slot_valid_index(0, 4);
    let _ = slot_has_free(1);
    // 44. collections.bloom (M5)
    let _ = bloom::bloom_valid_params(64, 3);
    let _ = bloom::bloom_word_count(65);
    let _ = bloom::bloom_word_idx(129);
    let _ = bloom::bloom_bit_offset(129);
    // 45. http.cache (M5)
    let _ = http_cache::to_lower('A');
    let _ = http_cache::freshness_sec(false, false, false, false, 0, true, 60, true);
    // 46. net.socks5 (Wave 17)
    let _ = socks5::socks5_valid_cmd(socks5::CMD_CONNECT);
    let _ = socks5::socks5_addr_wire_len(socks5::ATYP_IPV4, 0);
    let _ = socks5::socks5_request_wire_len(socks5::ATYP_DOMAIN, 10);
    // 47. net.stomp (Wave 17)
    let _ = stomp::stomp_valid_cmd_id(stomp::STOMP_SEND);
    let _ = stomp::stomp_frame_body_len(20, 10);
    let _ = stomp::stomp_escape_worst_len(12);
    // 48. net.cidr (Wave 17)
    let _ = cidr::cidr_valid_v4_prefix(24);
    let _ = cidr::cidr_valid_v6_prefix(64);
    let _ = cidr::cidr_v4_host_bits(24);
    let _ = cidr::cidr_is_subnet_prefix(24, 16);
    // 49. http.etag (Wave 17)
    let _ = etag::etag_strong_eq_flags(false, false, true);
    let _ = etag::etag_weak_eq_flags(true);
    let _ = etag::etag_wire_len(8, false);
    let _ = etag::etag_is_valid_byte('!');
    // 50. http.problem (Wave 17)
    let _ = problem::problem_valid_status(404);
    let _ = problem::problem_is_error_status(500);
    let _ = problem::problem_clamp_status(422);
    // 51. storage.btree_page (Wave 18)
    let _ = btree_page::bt_slot_dir_end(4);
    let _ = btree_page::bt_free_bytes(32, 4096);
    let _ = btree_page::bt_can_fit(100, 32);
    // 52. storage.cuckoo (Wave 18)
    let _ = cuckoo::cuckoo_nonzero_fp(0);
    let _ = cuckoo::cuckoo_valid_bucket(1, 8);
    let _ = cuckoo::cuckoo_slot_offset(2, 3);
    // 53. compress.rle (Wave 18)
    let _ = rle::rle_max_run(200);
    let _ = rle::rle_is_repeat_ctrl(128);
    let _ = rle::rle_run_len_from_ctrl(130);
    // 54. compress.huffman (Wave 18)
    let _ = huffman::huff_valid_bitlen(8);
    let _ = huffman::huff_kraft_weight(4);
    let _ = huffman::huff_bytes_for_bits(12);
    // 55. encoding.netstring (Wave 18)
    let _ = netstring::ns_wire_len(1, 5);
    let _ = netstring::ns_payload_end(2, 5);
    let _ = netstring::ns_has_complete_frame(8, 2, 5);
    // 56. collections.treap (Wave 19)
    let _ = treap::treap_valid_node(0, 5);
    let _ = treap::treap_subtree_size(2, 3);
    let _ = treap::treap_heap_ok(10, 5);
    // 57. collections.lru_k (Wave 19)
    let _ = lru_k::lruk_valid_k(2);
    let _ = lru_k::lruk_valid_cap(16);
    let _ = lru_k::lruk_backward_dist(10, 4);
    // 58. collections.dag (Wave 19)
    let _ = dag::dag_valid_node(0, 4);
    let _ = dag::dag_valid_edge(0, 1, 4);
    let _ = dag::dag_is_acyclic_order(4, 4);
    // 59. sync.raft_log (Wave 19)
    let _ = raft_log::raft_valid_term(1);
    let _ = raft_log::raft_term_monotonic(1, 2);
    let _ = raft_log::raft_next_commit(1, 5, 3);
    // 60. sync.gcra (Wave 19)
    let _ = gcra::gcra_valid_params(100, 3);
    let _ = gcra::gcra_burst_window(100, 3);
    let _ = gcra::gcra_next_tat(0, 1000, 100);
    let _ = gcra::gcra_retry_wait(1200, 1000);
    // 61. math.interp (Wave 20 — V23 SOS smoothstep)
    let _ = interp::interp_clamp01(0.5);
    let _ = interp::interp_smoothstep(0.5);
    let _ = interp::interp_lerp(0.0, 10.0, 0.25);
    // 62. math.fixed (Wave 20 — V23 native clamp/abs)
    let _ = fixed::fixed_from_int(3);
    let _ = fixed::fixed_add(65536, 65536);
    let _ = fixed::fixed_clamp(10, 0, 5);
    let _ = fixed::fixed_abs(-5);
    // 63. math.kalman (Wave 20 — V23 unit gain + contraction)
    let _ = kalman::kalman_gain(1.0, 0.25);
    let _ = kalman::kalman_post_var(1.0, 0.8);
    let _ = kalman::kalman_pred_var(1.0, 0.01);
    // 64. security.rbac (Wave 20 — V23 ~x + bitmask)
    let _ = rbac::rbac_valid_perm(3);
    let _ = rbac::rbac_mask_bounded(255, 15);
    let _ = rbac::rbac_complement_u8(15);
    let _ = rbac::rbac_revoke_mask_u8(15, 3);
    // 65. diag.histogram (Wave 20 — V23 scaled-ratio HDR)
    let _ = histogram::hdr_valid_bucket(4);
    let _ = histogram::hdr_share_bps(25, 100);
    let _ = histogram::hdr_target_rank(100, 9500);
    // 66. net.redis (Wave 21 + GA-1)
    let _ = redis::redis_valid_port(6379);
    let _ = redis::redis_valid_timeout(5000);
    let _ = redis::redis_buf_avail(16, 4);
    let _ = redis::redis_effective_timeout_ms(5000, true, 1000);
    // 67. crypto.ocsp (Wave 21 — GA-2 RFC 6960 OCSP codec)
    let _ = ocsp::ocsp_valid_resp_status(ocsp::RESP_SUCCESSFUL);
    let _ = ocsp::ocsp_valid_cert_status(ocsp::CERT_GOOD);
    let _ = ocsp::ocsp_within_validity(100, 50, 200, 10);
    // 68. diag.fuzz (Wave 21 — GA-3 symbolic modulo + v0.9.3 M2.4 edge-map BV)
    let _ = fuzz::fuzz_valid_budget(1000, 256);
    let _ = fuzz::fuzz_pick_index(42, 10);
    let _ = fuzz::fuzz_clamp_len(12, 64);
    let _ = fuzz::fuzz_edge_slot(12, 34);
    let _ = fuzz::fuzz_hit_bucket(5);
    // 69. net.pg (Wave 22 + GA-1 TLS & Context)
    let _ = pg::pg_valid_port(5432);
    let _ = pg::pg_valid_timeout(5000);
    let _ = pg::pg_buf_avail(32, 8);
    let _ = pg::pg_ssl_upgrade_ok('S');
    let _ = pg::pg_effective_timeout_ms(5000, true, 1000);
    // 70. security.secret (Wave 22 — GA-4 zero-leak secret & key rotation)
    let _ = secret::secret_valid_len(32);
    let _ = secret::secret_redact_visible(20, 4);
    let _ = secret::secret_epoch_valid(2, 1, 10);
    // 71. http.health (Wave 22 — GA-4 K8s health/readiness semilattice)
    let _ = health::health_valid_status(health::STATUS_UP);
    let _ = health::health_aggregate(health::STATUS_UP, health::STATUS_DEGRADED);
    let _ = health::health_http_code(health::STATUS_UP, false);
    // 72. diag.audit (Wave 22 — GA-4 tamper-evident hash-chained audit log)
    let _ = audit::audit_next_seq(0);
    let _ = audit::audit_valid_index(0, 1);
    let _ = audit::audit_hash_offset(2);
    // 73. net.amqp (Wave 23 — AMQP 0-9-1 wire codec)
    let _ = amqp::amqp_valid_frame_type(amqp::FRAME_METHOD);
    let _ = amqp::amqp_valid_channel(0, amqp::FRAME_HEARTBEAT);
    let _ = amqp::amqp_frame_wire_len(16);
    // 74. net.kafka (Wave 23 + GA-1 live client)
    let _ = kafka::kafka_valid_api_key(kafka::API_PRODUCE);
    let _ = kafka::kafka_valid_corr_id(1);
    let _ = kafka::kafka_frame_total_len(16);
    let _ = kafka::kafka_valid_port(9092);
    let _ = kafka::kafka_valid_timeout(5000);
    let _ = kafka::kafka_next_corr_id(1);
    // 75. security.policy (Wave 23 — Zero-Trust ABAC deny-overrides-allow)
    let _ = policy::policy_valid_effect(policy::EFFECT_ALLOW);
    let _ = policy::policy_valid_risk(50);
    let _ = policy::policy_combine_effects(policy::EFFECT_ALLOW, policy::EFFECT_DENY);
    // 76. http.idempotency (Wave 23 — HTTP Idempotency-Key store)
    let _ = idempotency::idem_valid_state(idempotency::STATE_MISS);
    let _ = idempotency::idem_key_len_ok(16);
    let _ = idempotency::idem_is_expired(100, 200);
    // 77. diag.slo (Wave 23 — SRE SLO error-budget & burn-rate)
    let _ = slo::slo_valid_target_bps(9990);
    let _ = slo::slo_error_budget_bps(9990);
    let _ = slo::slo_error_rate_bps(5, 1000);
    let _ = slo::slo_alert_level(250, 200, 1440);
    // 78. net.mysql (Wave 24 + Wave 26 + GA-1 TLS/Context)
    let _ = mysql::mysql_valid_payload_len(64);
    let _ = mysql::mysql_packet_wire_len(64);
    let _ = mysql::mysql_valid_cmd(mysql::CMD_QUERY);
    let _ = mysql::mysql_valid_port(3306);
    let _ = mysql::mysql_valid_timeout(5000);
    let _ = mysql::mysql_effective_timeout_ms(5000, true, 1000);
    // 79. diag.sbom (Wave 24 — CycloneDX 1.5 SBOM generator)
    let _ = sbom::sbom_valid_spec_minor(5);
    let _ = sbom::sbom_is_hex_digit('a');
    let _ = sbom::sbom_valid_sha256_len(64);
    // 80. diag.span (Wave 24 — OTLP/JSON distributed tracing)
    let _ = span::span_valid_status(span::STATUS_OK);
    let _ = span::span_valid_ids(32, 16, 0);
    let _ = span::span_duration_ns(10, 50);
    // 81. security.attest (Wave 25 — SLSA Ed25519 artifact attestation)
    let _ = attest::attest_valid_built_sec(1700000000);
    let _ = attest::attest_valid_sha256_len(64);
    let _ = attest::attest_valid_sig_hex_len(128);
    // 82. sync.backoff (Wave 25 — bounded exponential backoff + symbolic VN_MOD jitter)
    let _ = backoff::backoff_valid_policy(100, 30000, 8);
    let _ = backoff::backoff_double_capped(100, 30000);
    let _ = backoff::backoff_pick_jitter(100, 400, 12345);
    // 83. storage.kv_store (Wave 25 — crash-safe WAL KV engine)
    let _ = kv_store::kv_valid_op(kv_store::OP_PUT);
    let _ = kv_store::kv_valid_key_len(16);
    let _ = kv_store::kv_put_payload_len(16, 32);
    // 84. net.pool_mgr (Wave 26 — generic bounded connection pool conservation)
    let _ = pool_mgr::pool_valid_bounds(16, 8);
    let _ = pool_mgr::pool_conservation(4, 4, 16);
    let _ = pool_mgr::pool_util_bps(4, 16);
    // 85. http.webhook (Wave 26 — HMAC-SHA256 anti-replay webhook verifier)
    let _ = webhook::webhook_valid_skew(300);
    let _ = webhook::webhook_timestamp_fresh(1000, 950, 300);
    let _ = webhook::webhook_sig_hex_len(64);
    // 86. diag.watchdog (Wave 26 — worker liveness watchdog)
    let _ = watchdog::wd_valid_timeout(5000);
    let _ = watchdog::wd_is_expired(2000, 1000, 500);
    let _ = watchdog::wd_remaining_ms(1200, 1000, 500);
    // 87. collections.cms (v0.9.2 M1 — Count-Min Sketch bounds + proof fn)
    let _ = cms::cms_valid_width(64);
    let _ = cms::cms_slot_index(1, 5, 64);
    // 88. collections.hll (v0.9.2 M1 — HyperLogLog register merge + zero count + proof fn)
    let _ = hll::hll_merge_reg(3, 7);
    let _ = hll::hll_zero_inc(10, 0);
    // 89. collections.trie (v0.9.2 M1 — Trie node bounds + subtree count + proof fn)
    let _ = trie::trie_valid_node(0, 4);
    let _ = trie::trie_next_count(3, 1);
    // 90. compress.lz4 (v0.9.2 M1 — LZ4 nibble & offset bounds + proof fn)
    let _ = lz4::lz4_nibble(12);
    let _ = lz4::lz4_valid_offset(4, 16);
    // 91. encoding.base32 (v0.9.2 M1 — RFC 4648 Base32 decode range & chunk chars + proof fn)
    let _ = base32::std_val('A');
    let _ = base32::hex_val('0');
    let _ = base32::b32_chunk_chars(5);
    // 92. base64 (v0.9.2 M1 — RFC 4648 Base64 encoded/decoded length + opaque/broadcast proof)
    let _ = base64::b64_encoded_len(10);
    let _ = base64::b64_decoded_len(8, 1);
    // 93. encoding.base58 (v0.9.3 M2.5 — Bitcoin Base58 decode_digit bounds)
    let _ = base58::decode_digit('1');
    // 94. encoding.cbor (v0.9.3 M2.5 — RFC 8949 CBOR header BV + depth bounds)
    let _ = cbor::cbor_head_major(0x18);
    let _ = cbor::cbor_head_info(0x18);
    let _ = cbor::cbor_valid_depth(4);
    // 95. encoding.bech32 (v0.9.3 M2.5 — BIP-173/350 HRP BV + bit-width bounds)
    let _ = bech32::bech32_valid_bits(5);
    let _ = bech32::bech32_hrp_high('b');
    let _ = bech32::bech32_hrp_low('b');
    // 96. archive.tar (v0.9.3 M2.5 — POSIX ustar 512-byte block alignment)
    let _ = tar::tar_padded_size(100);
    // 97. testing (v1.2 — provide depth, Tape, FakeClock, ShrinkTape & replay bounds)
    let _ = testing::provide_depth_valid(4);
    let _ = testing::shrink_mid_u64(0, 100);
    let _ = testing::prop_valid_iters(200);
    let _ = testing::replay_hex_nibble(65);
    let _ = testing::fake_rng_effective_seed(0);
    // 98. sql (v1.2 — typed Row column index bounds)
    let _ = sql::sql_valid_col_idx(0, 4);
    // 99. verify.model (v1.2 — bounded finite-state model checker bounds)
    let _ = verify::model_config_valid(64, 16);
    let _ = verify::model_next_depth(0, 16);
    let _ = verify::model_bucket_index(123, 15);
}
"""

# (prefix passed to --only, list of required SMT-Verified function names)
TARGETS: list[tuple[str, list[str]]] = [
    ("midpoint_i64", ["midpoint_i64"]),
    ("binary::range_ok", ["binary::range_ok"]),
    ("binary::read_u8", ["binary::read_u8"]),
    ("binary::read_i8", ["binary::read_i8"]),
    ("ringbuf::ring_", ["ringbuf::ring_wrap_add", "ringbuf::ring_split_chunks"]),
    ("ringbuf::ringbuf_", ["ringbuf::ringbuf_seq_refinement", "ringbuf::ringbuf_view_write_refines"]),
    ("fenwick::fenwick_", ["fenwick::fenwick_valid_idx", "fenwick::fenwick_clamp_count"]),
    ("union_find::uf_", ["union_find::uf_valid_elem", "union_find::uf_merged_comps"]),
    ("interval::interval_", ["interval::interval_valid", "interval::interval_contains", "interval::interval_disjoint"]),
    ("heap::heap_", ["heap::heap_parent", "heap::heap_left"]),
    ("heap::entry_before_keys", ["heap::entry_before_keys"]),
    ("rational::add_checked", ["rational::add_checked"]),
    ("rational::from_i64", ["rational::from_i64"]),
    ("rational::eq", ["rational::eq"]),
    ("time::is_leap_year", ["time::is_leap_year"]),
    ("time::days_in_month", ["time::days_in_month"]),
    ("resilience::cb_reset", ["resilience::cb_reset"]),
    ("resilience::cb_state_at", ["resilience::cb_state_at"]),
    ("resilience::budget_", ["resilience::budget_init", "resilience::budget_deposit", "resilience::budget_try_retry", "resilience::budget_tokens"]),
    ("checked::add_i64", ["checked::add_i64"]),
    ("checked::sub_i64", ["checked::sub_i64"]),
    ("checked::div_i64", ["checked::div_i64"]),
    ("checked::add_u64", ["checked::add_u64"]),
    ("checked::sub_u64", ["checked::sub_u64"]),
    ("checked::shl_u64", ["checked::shl_u64"]),
    ("checked::sat_", ["checked::sat_add_i64", "checked::sat_sub_i64", "checked::sat_add_u64", "checked::sat_sub_u64"]),
    ("linalg::mat_index", ["linalg::mat_index"]),
    ("sparse_set::ss_valid_id", ["sparse_set::ss_valid_id"]),
    ("piece_table::pt_valid_pos", ["piece_table::pt_valid_pos"]),
    ("consistent_hash::ch_valid_buckets", ["consistent_hash::ch_valid_buckets"]),
    ("consistent_hash::ring_pick_index", ["consistent_hash::ring_pick_index"]),
    ("glob::in_char_range", ["glob::in_char_range"]),
    ("scanner::scan_remaining", ["scanner::scan_remaining"]),
    ("columnar::zigzag", ["columnar::zigzag_encode", "columnar::zigzag_decode", "columnar::zigzag_encode_i32", "columnar::zigzag_decode_i32", "columnar::zigzag_roundtrip_i32"]),
    ("json_schema::len_in_bounds", ["json_schema::len_in_bounds"]),
    ("fsm::fsm_valid_state", ["fsm::fsm_valid_state"]),
    ("lease::sat_add_ms", ["lease::sat_add_ms"]),
    ("rate::backoff_delay_ms", ["rate::backoff_delay_ms"]),
    ("rate::cb_init", ["rate::cb_init"]),
    ("rate::cb_state", ["rate::cb_state"]),
    ("rate::cb_on_", ["rate::cb_on_success", "rate::cb_on_failure"]),
    ("leb128::zigzag_", ["leb128::zigzag_encode", "leb128::zigzag_decode"]),
    ("hash::crc32_init", ["hash::crc32_init"]),
    ("hash::crc32c_init", ["hash::crc32c_init"]),
    ("hash::adler32_init", ["hash::adler32_init"]),
    ("hash::fnv1a_init", ["hash::fnv1a_init"]),
    ("hash::fnv1a_final", ["hash::fnv1a_final"]),
    ("http_headers::to_lower", ["http_headers::to_lower"]),
    ("resp::resp_", ["resp::resp_kind_valid", "resp::resp_valid_pipeline_count", "resp::resp_valid_pubsub_argc", "resp::resp_frame_remaining", "resp::resp_valid_array_count"]),
    ("pgwire::pg_", ["pgwire::pg_body_len", "pgwire::pg_frame_total_len", "pgwire::pg_tx_status_valid", "pgwire::pg_valid_scram_iters", "pgwire::pg_valid_auth_kind", "pgwire::pg_field_slice_ok"]),
    ("mqtt::mqtt_", ["mqtt::mqtt_varint_len", "mqtt::mqtt_pack_fixed_hdr", "mqtt::mqtt_valid_qos"]),
    ("wal::wal_", ["wal::wal_record_wire_size", "wal::wal_next_lsn", "wal::wal_can_read_header"]),
    ("lsm::lsm_", ["lsm::lsm_valid_slot", "lsm::lsm_merge_upper_bound", "lsm::lsm_midpoint"]),
    ("skip_list::sl_", ["skip_list::sl_valid_level", "skip_list::sl_clamp_level", "skip_list::sl_next_count"]),
    ("rope::rope_", ["rope::rope_valid_index", "rope::rope_clamp_pos", "rope::rope_combined_len"]),
    ("bitvec::bv_", ["bitvec::bv_word_index", "bitvec::bv_bit_offset", "bitvec::bv_words_needed"]),
    ("aho_corasick::ac_", ["aho_corasick::ac_valid_state", "aho_corasick::ac_match_start", "aho_corasick::ac_next_state_id"]),
    ("crdt::crdt_", ["crdt::crdt_g_merge_slot", "crdt::crdt_pn_diff", "crdt::crdt_lww_beats"]),
    ("fft::fft_", ["fft::fft_is_pow2", "fft::fft_half_len", "fft::fft_butterfly_partner"]),
    ("geom2d::aabb_make", ["geom2d::aabb_make"]),
    ("geom2d::aabb_width", ["geom2d::aabb_width"]),
    ("geom2d::aabb_height", ["geom2d::aabb_height"]),
    ("geom2d::lerp_f64", ["geom2d::lerp_f64"]),
    ("poly::poly_", ["poly::poly_add_len", "poly::poly_mul_len", "poly::poly_deriv_len", "poly::poly_degree_subadd", "poly::poly_mul_comm_len"]),
    ("oauth2::pkce_valid", ["oauth2::pkce_valid_verifier_len"]),
    ("oauth2::pkce_is_unreserved", ["oauth2::pkce_is_unreserved"]),
    ("oauth2::oauth_token_expired", ["oauth2::oauth_token_expired"]),
    ("pprof::pprof_", ["pprof::pprof_valid_weight", "pprof::pprof_add_total", "pprof::pprof_percent_x100", "pprof::pprof_avg_wait_us", "pprof::pprof_valid_hz"]),
    ("tls::tls_", ["tls::tls_valid_revocation_policy", "tls::tls_trust_store_has_roots"]),
    ("sql::sql_", ["sql::sql_valid_param_idx", "sql::sql_is_ident_head", "sql::sql_can_push_savepoint", "sql::sql_pool_has_capacity"]),
    ("cache::cache_clamp_limit", ["cache::cache_clamp_limit"]),
    ("cache::cache_fits_budget", ["cache::cache_fits_budget"]),
    ("cache::cache_need_evict", ["cache::cache_need_evict"]),
    ("slot_valid_index", ["slot_valid_index"]),
    ("slot_has_free", ["slot_has_free"]),
    ("bloom::bloom_", ["bloom::bloom_valid_params", "bloom::bloom_word_count", "bloom::bloom_word_idx", "bloom::bloom_bit_offset"]),
    ("http_cache::to_lower", ["http_cache::to_lower"]),
    ("http_cache::freshness_sec", ["http_cache::freshness_sec"]),
    ("socks5::socks5_", ["socks5::socks5_valid_cmd", "socks5::socks5_addr_wire_len", "socks5::socks5_request_wire_len"]),
    ("stomp::stomp_", ["stomp::stomp_valid_cmd_id", "stomp::stomp_frame_body_len", "stomp::stomp_escape_worst_len"]),
    ("cidr::cidr_", ["cidr::cidr_valid_v4_prefix", "cidr::cidr_valid_v6_prefix", "cidr::cidr_v4_host_bits", "cidr::cidr_is_subnet_prefix"]),
    ("etag::etag_", ["etag::etag_strong_eq_flags", "etag::etag_weak_eq_flags", "etag::etag_wire_len", "etag::etag_is_valid_byte"]),
    ("problem::problem_", ["problem::problem_valid_status", "problem::problem_is_error_status", "problem::problem_clamp_status"]),
    ("btree_page::bt_", ["btree_page::bt_slot_dir_end", "btree_page::bt_free_bytes", "btree_page::bt_can_fit", "btree_page::bt_insert_preserves_space"]),
    ("btree_page::btree_", ["btree_page::btree_insert_view_refinement", "btree_page::btree_slot_seq_refinement"]),
    ("cuckoo::cuckoo_", ["cuckoo::cuckoo_nonzero_fp", "cuckoo::cuckoo_valid_bucket", "cuckoo::cuckoo_slot_offset"]),
    ("rle::rle_", ["rle::rle_max_run", "rle::rle_is_repeat_ctrl", "rle::rle_run_len_from_ctrl"]),
    ("huffman::huff_", ["huffman::huff_valid_bitlen", "huffman::huff_kraft_weight", "huffman::huff_bytes_for_bits", "huffman::huff_min_bytes_covers"]),
    ("netstring::ns_", ["netstring::ns_wire_len", "netstring::ns_payload_end", "netstring::ns_has_complete_frame"]),
    ("treap::treap_", ["treap::treap_valid_node", "treap::treap_subtree_size", "treap::treap_heap_ok", "treap::treap_size_pos", "treap::treap_heap_transitive"]),
    ("lru_k::lruk_", ["lru_k::lruk_valid_k", "lru_k::lruk_valid_cap", "lru_k::lruk_backward_dist", "lru_k::lruk_cache_map_refinement", "lru_k::lruk_hist_seq_refinement"]),
    ("dag::dag_", ["dag::dag_valid_node", "dag::dag_valid_edge", "dag::dag_is_acyclic_order"]),
    ("raft_log::raft_", ["raft_log::raft_valid_term", "raft_log::raft_term_monotonic", "raft_log::raft_next_commit", "raft_log::raft_term_trans_lemma", "raft_log::raft_commit_monotone_lemma"]),
    ("gcra::gcra_", ["gcra::gcra_valid_params", "gcra::gcra_burst_window", "gcra::gcra_next_tat", "gcra::gcra_retry_wait"]),
    ("interp::interp_", ["interp::interp_clamp01", "interp::interp_smoothstep", "interp::interp_lerp"]),
    ("fixed::fixed_", ["fixed::fixed_from_int", "fixed::fixed_add", "fixed::fixed_clamp", "fixed::fixed_abs"]),
    ("kalman::kalman_", ["kalman::kalman_gain", "kalman::kalman_post_var", "kalman::kalman_pred_var"]),
    ("rbac::rbac_valid_perm", ["rbac::rbac_valid_perm"]),
    ("rbac::rbac_mask_bounded", ["rbac::rbac_mask_bounded"]),
    ("rbac::rbac_complement_u8", ["rbac::rbac_complement_u8"]),
    ("rbac::rbac_revoke_mask_u8", ["rbac::rbac_revoke_mask_u8"]),
    ("histogram::hdr_", ["histogram::hdr_valid_bucket", "histogram::hdr_share_bps", "histogram::hdr_target_rank"]),
    ("redis::redis_", ["redis::redis_valid_port", "redis::redis_valid_timeout", "redis::redis_buf_avail", "redis::redis_effective_timeout_ms"]),
    ("ocsp::ocsp_", ["ocsp::ocsp_valid_resp_status", "ocsp::ocsp_valid_cert_status", "ocsp::ocsp_within_validity"]),
    ("fuzz::fuzz_", ["fuzz::fuzz_valid_budget", "fuzz::fuzz_pick_index", "fuzz::fuzz_clamp_len", "fuzz::fuzz_edge_slot", "fuzz::fuzz_hit_bucket"]),
    ("pg::pg_", ["pg::pg_valid_port", "pg::pg_valid_timeout", "pg::pg_buf_avail", "pg::pg_ssl_upgrade_ok", "pg::pg_effective_timeout_ms"]),
    ("secret::secret_", ["secret::secret_valid_len", "secret::secret_redact_visible", "secret::secret_epoch_valid"]),
    ("health::health_", ["health::health_valid_status", "health::health_aggregate", "health::health_http_code"]),
    ("audit::audit_", ["audit::audit_next_seq", "audit::audit_valid_index", "audit::audit_hash_offset"]),
    ("amqp::amqp_", ["amqp::amqp_valid_frame_type", "amqp::amqp_valid_channel", "amqp::amqp_frame_wire_len"]),
    ("kafka::kafka_", ["kafka::kafka_valid_api_key", "kafka::kafka_valid_corr_id", "kafka::kafka_frame_total_len", "kafka::kafka_valid_port", "kafka::kafka_valid_timeout", "kafka::kafka_next_corr_id"]),
    ("policy::policy_", ["policy::policy_valid_effect", "policy::policy_valid_risk", "policy::policy_combine_effects"]),
    ("idempotency::idem_", ["idempotency::idem_valid_state", "idempotency::idem_key_len_ok", "idempotency::idem_is_expired"]),
    ("slo::slo_", ["slo::slo_valid_target_bps", "slo::slo_error_budget_bps", "slo::slo_error_rate_bps", "slo::slo_alert_level"]),
    ("mysql::mysql_", ["mysql::mysql_valid_payload_len", "mysql::mysql_packet_wire_len", "mysql::mysql_valid_cmd", "mysql::mysql_valid_port", "mysql::mysql_valid_timeout", "mysql::mysql_effective_timeout_ms"]),
    ("sbom::sbom_", ["sbom::sbom_valid_spec_minor", "sbom::sbom_is_hex_digit", "sbom::sbom_valid_sha256_len"]),
    ("span::span_", ["span::span_valid_status", "span::span_valid_ids", "span::span_duration_ns"]),
    ("attest::attest_", ["attest::attest_valid_built_sec", "attest::attest_valid_sha256_len", "attest::attest_valid_sig_hex_len"]),
    ("backoff::backoff_", ["backoff::backoff_valid_policy", "backoff::backoff_double_capped", "backoff::backoff_pick_jitter"]),
    ("kv_store::kv_", ["kv_store::kv_valid_op", "kv_store::kv_valid_key_len", "kv_store::kv_put_payload_len", "kv_store::kv_put_get_refinement", "kv_store::kv_del_refinement", "kv_store::kv_empty_refinement"]),
    ("pool_mgr::pool_", ["pool_mgr::pool_valid_bounds", "pool_mgr::pool_conservation", "pool_mgr::pool_util_bps", "pool_mgr::pool_view_acquire_reuse_refines", "pool_mgr::pool_view_acquire_new_refines", "pool_mgr::pool_view_release_idle_refines", "pool_mgr::pool_view_evict_refines"]),
    ("webhook::webhook_", ["webhook::webhook_valid_skew", "webhook::webhook_timestamp_fresh", "webhook::webhook_sig_hex_len"]),
    ("watchdog::wd_", ["watchdog::wd_valid_timeout", "watchdog::wd_is_expired", "watchdog::wd_remaining_ms"]),
    ("cms::cms_", ["cms::cms_valid_width", "cms::cms_slot_index", "cms::cms_estimate_monotone"]),
    ("hll::hll_", ["hll::hll_merge_reg", "hll::hll_zero_inc", "hll::hll_merge_monotone"]),
    ("trie::trie_", ["trie::trie_valid_node", "trie::trie_next_count", "trie::trie_depth_nonneg"]),
    ("lz4::lz4_", ["lz4::lz4_nibble", "lz4::lz4_valid_offset", "lz4::lz4_min_match_ge4"]),
    ("base32::std_val", ["base32::std_val"]),
    ("base32::hex_val", ["base32::hex_val"]),
    ("base32::b32_", ["base32::b32_chunk_chars", "base32::b32_bits_cover"]),
    ("base64::b64_", ["base64::b64_encoded_len", "base64::b64_decoded_len", "base64::b64_groups_covers", "base64::b64_encoded_monotone"]),
    ("base58::decode_", ["base58::decode_upper_1", "base58::decode_upper", "base58::decode_lower", "base58::decode_alpha", "base58::decode_digit"]),
    ("cbor::cbor_", ["cbor::cbor_head_major", "cbor::cbor_head_info", "cbor::cbor_valid_depth"]),
    ("bech32::bech32_", ["bech32::bech32_valid_bits", "bech32::bech32_hrp_high", "bech32::bech32_hrp_low"]),
    ("tar::tar_padded_size", ["tar::tar_padded_size"]),
    ("testing::provide_depth_valid", ["testing::provide_depth_valid"]),
    ("testing::shrink_mid_u64", ["testing::shrink_mid_u64"]),
    ("testing::prop_valid_iters", ["testing::prop_valid_iters"]),
    ("testing::replay_hex_nibble", ["testing::replay_hex_nibble"]),
    ("testing::fake_rng_effective_seed", ["testing::fake_rng_effective_seed"]),
    ("sql::sql_valid_col_idx", ["sql::sql_valid_col_idx"]),
    ("verify::model_", ["verify::model_config_valid", "verify::model_next_depth", "verify::model_bucket_index"]),
]


def main() -> None:
    args = sys.argv[1:]
    serial = "--serial" in args
    if serial:
        args.remove("--serial")
    compare = "--compare" in args
    if compare:
        args.remove("--compare")
    update_lock = False
    if "--update-lock" in args:
        update_lock = True
        args.remove("--update-lock")
    if len(args) != 1 or (compare and (serial or update_lock)):
        raise SystemExit(f"usage: {sys.argv[0]} [--serial | --compare | --update-lock] <path/to/k>")
    exe = Path(args[0]).resolve()

    existing_locks: dict[str, str] = {}
    if not update_lock:
        if not LOCK.exists():
            raise SystemExit(f"Missing freeze lockfile {LOCK}; run with --update-lock first")
        existing_locks = json.loads(LOCK.read_text(encoding="utf-8"))

    new_locks: dict[str, str] = {}
    total_verified = 0

    with tempfile.TemporaryDirectory(prefix="k_stdlib_verify_") as td:
        tdp = Path(td)
        harness_path = tdp / "stdlib_verify_harness.k"
        harness_path.write_text(HARNESS, encoding="utf-8")
        env = dict(os.environ)
        env["K_HOME"] = str(tdp / "khome")

        base = [str(exe), "verify", "--stdlib", str(ROOT / "stdlib"),
                "--solver", "builtin", "--no-cache", "--json"]
        manifest = tdp / "prefixes.txt"
        prefixes = [prefix for prefix, _ in TARGETS]
        manifest.write_text("".join(prefix + "\n" for prefix in prefixes), encoding="utf-8")
        if not update_lock:
            for idx, prefix in enumerate(prefixes):
                if prefix not in existing_locks:
                    raise SystemExit(f"Missing lock entry for prefix {prefix!r} in {LOCK}")
                (tdp / f"mod_{idx}.lock").write_bytes(
                    existing_locks[prefix].replace("\r\n", "\n").encode("utf-8"))

        def invoke(selector, lock):
            cmd = [*base, "--only", selector, "--freeze" if update_lock else "--check-freeze",
                   str(lock), str(harness_path)]
            result = subprocess.run(cmd, capture_output=True, text=True, env=env)
            if not result.stdout.strip():
                raise SystemExit(f"stdlib_verify_gate FAILED on {selector}: {result.stderr}")
            return result, json.loads(result.stdout)

        scopes = None
        if not serial and not update_lock:
            r, batch = invoke("@" + str(manifest), tdp)
            scopes = batch.get("scopes", [])
            if [scope["prefix"] for scope in scopes] != prefixes:
                raise SystemExit(f"Wrong verification scopes: {batch.get('error', 'missing or reordered')}")
            if r.returncode != 0 or batch.get("ok") is not True:
                failed = [scope["prefix"] for scope in scopes if not scope["result"].get("ok")]
                raise SystemExit(f"stdlib batch FAILED: {failed}, rc={r.returncode}, {r.stderr}")

        for idx, (prefix, expected_fns) in enumerate(TARGETS):
            mod_lock = tdp / f"mod_{idx}.lock"
            if scopes is None:
                r, doc = invoke(prefix, mod_lock)
            else:
                doc = scopes[idx]["result"]
                if compare:
                    single, reference = invoke(prefix, mod_lock)
                    if single.returncode != 0 or doc != reference:
                        raise SystemExit(f"Batch and serial verification disagree for {prefix}")
            summary = doc.get("summary", {})
            if r.returncode != 0 or not doc.get("ok"):
                raise SystemExit(
                    f"stdlib_verify_gate FAILED on {prefix} (rc={r.returncode}):\n"
                    f"summary={summary}\nescape_hatches={doc.get('escape_hatches')}\n"
                    f"functions={doc.get('functions')}\nstderr={r.stderr}"
                )
            verified_fns = {
                fn["name"]
                for fn in doc.get("functions", [])
                if any(ob.get("tier") in ("SMT-Verified", "Compiler-Proved") for ob in fn.get("obligations", []))
            }
            missing = [f for f in expected_fns if f not in verified_fns]
            if missing:
                raise SystemExit(f"stdlib_verify_gate MISSING verified proof for {prefix}: {missing} (got {verified_fns})")
            assert summary["counterexamples"] == 0 and summary["vacuous"] == 0 and summary["weak_spec"] == 0 and summary["unknown"] == 0, (prefix, summary)
            assert summary["freeze_ok"] is True, (prefix, summary)
            total_verified += summary["smt_verified"] + summary["compiler_proved"]
            if update_lock:
                new_locks[prefix] = mod_lock.read_bytes().decode("utf-8").replace("\r\n", "\n")

    if update_lock:
        LOCK.write_bytes((json.dumps(new_locks, indent=2, sort_keys=True) + "\n").encode("utf-8"))

    mode = "LOCK UPDATED & VERIFIED" if update_lock else "FREEZE VERIFIED"
    print(
        f"stdlib_verify_gate.py: {mode} — {total_verified} core stdlib obligations across {len(TARGETS)} target groups "
        f"SMT-Verified on pure-K builtin solver (0 counterexamples, 0 vacuous, 0 weak-spec, 0 unknown)"
    )


if __name__ == "__main__":
    main()
