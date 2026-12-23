// Wave 25 E2E test (206 pure-K stdlib modules / 83 verified):
// `security.attest` (SLSA/in-toto Ed25519 signed artifact attestation),
// `sync.backoff` (bounded exponential backoff with symbolic-modulo jitter),
// and `storage.kv_store` (crash-safe WAL-backed KV engine with torn-tail
// recovery and live WAL compaction).

import std;
import crypto.ed25519;
import security.attest;
import sync.backoff;
import storage.kv_store;

fn test_attest() {
    var seed: u8[32] = [0; 32];
    for i in 32 { seed[i] = (i + 1) as! u8; }
    var pub: u8[32] = [0; 32];
    assert(ed25519::public_key(seed[..], pub[..]));

    let sha = "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855";
    let bad_sha = "zzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzzz";
    var env = attest::Envelope { .. };

    // Error paths
    assert(!attest::sign_artifact("short", "k", "0.9.1", sha, "gh-actions", 1700000000, env));
    assert(!attest::sign_artifact(seed[..], "", "0.9.1", sha, "gh-actions", 1700000000, env));
    assert(!attest::sign_artifact(seed[..], "k", "0.9.1", bad_sha, "gh-actions", 1700000000, env));
    assert(!attest::sign_artifact(seed[..], "k", "0.9.1", sha, "gh-actions", -1, env));

    // Sign & verify valid envelope (including built_sec == 0 branch in append_dec)
    assert(attest::sign_artifact(seed[..], "k-darwin-arm64", "0.9.1", sha, "github-actions", 0, env));
    assert(attest::verify_artifact(pub[..], env));

    assert(attest::sign_artifact(seed[..], "k-linux-x64", "0.9.1", sha, "github-actions", 1700000123, env));
    assert(env.sig_hex.len == 128);
    assert(attest::verify_artifact(pub[..], env));

    var js: u8[>..] = [];
    attest::format_json(env, js);
    assert(js.len > 220);

    // Tamper detection: mutate 1 char of version -> verify MUST fail!
    env.version[0] = '9';
    assert(!attest::verify_artifact(pub[..], env));
    env.version[0] = '0';
    assert(attest::verify_artifact(pub[..], env));

    // Malformed envelope checks
    assert(!attest::verify_artifact("short", env));
    env.sha256_hex[0] = 'z';
    assert(!attest::verify_artifact(pub[..], env));
    env.sha256_hex[0] = 'e';
    env.sig_hex[0] = 'z';
    assert(!attest::verify_artifact(pub[..], env));
    env.sig_hex.pop_n(2);
    assert(!attest::verify_artifact(pub[..], env));
    print("security_attest: ok");
}

fn test_backoff() {
    // Invalid policy falls back to safe defaults (100..30000, 8 attempts) + seed==0 fallback
    var def_st = backoff::init(0, 10, 0, 0);
    assert(def_st.policy.base_ms == 100 && def_st.policy.max_ms == 30000 && def_st.policy.max_attempts == 8);

    var st = backoff::init(50, 200, 5, 42);
    assert(!backoff::exhausted(st));
    for _ in 5 {
        let d = backoff::next_delay_ms(st);
        assert(50 <= d && d <= 200);
    }
    assert(backoff::exhausted(st));
    assert(backoff::next_delay_ms(st) == -1);

    backoff::reset(st);
    assert(!backoff::exhausted(st));
    let d0 = backoff::next_delay_ms(st);
    assert(d0 == 50); // first cap == base_ms == 50
    print("sync_backoff: ok");
}

fn test_kv_store() {
    var db = kv_store::KvStore { .. };
    var out: u8[>..] = [];
    assert(!kv_store::put(db, "", "v"));
    assert(!kv_store::del(db, ""));
    assert(!kv_store::get(db, "missing", out));

    assert(kv_store::put(db, "user:1", "alice"));
    assert(kv_store::put(db, "user:2", "bob"));
    assert(kv_store::put(db, "user:1", "alice-v2")); // overwrite
    assert(kv_store::live_count(db) == 2);
    assert(kv_store::get(db, "user:1", out) && out[..] == "alice-v2");

    assert(kv_store::del(db, "user:2"));
    assert(!kv_store::del(db, "user:2")); // already deleted
    assert(kv_store::live_count(db) == 1);
    assert(!kv_store::get(db, "user:2", out));

    // Re-insert previously deleted key
    assert(kv_store::put(db, "user:2", "bob-reborn"));
    assert(kv_store::live_count(db) == 2);
    assert(kv_store::del(db, "user:2"));
    assert(kv_store::live_count(db) == 1);

    // Simulate crash with torn tail bytes appended to WAL
    var crashed_wal: u8[>..] = [];
    crashed_wal.append(db.wal_buf[..]);
    crashed_wal.append("\xde\xad\xbe\xef\x01"); // torn partial frame
    var recovered = kv_store::KvStore { .. };
    let applied = kv_store::recover_from_wal(recovered, crashed_wal[..]);
    assert(applied == 7);
    assert(kv_store::live_count(recovered) == 1);
    assert(kv_store::get(recovered, "user:1", out) && out[..] == "alice-v2");
    assert(!kv_store::get(recovered, "user:2", out));

    // Compact WAL -> shrinks both WAL and in-memory key/value pools to only 1 live record
    let pre_wal_len = recovered.wal_buf.len;
    let pre_vpool_len = recovered.val_pool.len;
    assert(kv_store::compact_wal(recovered) == 1);
    assert(recovered.wal_buf.len < pre_wal_len);
    assert(recovered.val_pool.len < pre_vpool_len);
    assert(recovered.key_offs.len == 1);
    // Repeated same-size overwrite stays O(1) in val_pool; larger overwrite expands and compacts
    let steady_vpool = recovered.val_pool.len;
    for _ in 100 {
        assert(kv_store::put(recovered, "user:1", "alice-v3"));
    }
    assert(recovered.val_pool.len == steady_vpool);
    assert(kv_store::put(recovered, "user:1", "alice-v4-longer-value"));
    assert(kv_store::put(recovered, "user:1", "alice-v2"));
    assert(kv_store::compact_wal(recovered) == 1);
    var after_compact = kv_store::KvStore { .. };
    assert(kv_store::recover_from_wal(after_compact, recovered.wal_buf[..]) == 1);
    assert(kv_store::get(after_compact, "user:1", out) && out[..] == "alice-v2");
    print("storage_kv_store: ok");
}

fn main() {
    test_attest();
    test_backoff();
    test_kv_store();
}
