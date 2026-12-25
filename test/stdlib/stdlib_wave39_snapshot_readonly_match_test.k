// Wave 39: v1.5 MoonBit-inspired Inline Snapshots, `readonly` Encapsulation,
// and Byte-Slice `match` Pattern Matching (with `checkfree` BCE + Native SMT).

namespace ledger;

import std;
import os;
import testing;

readonly struct Account {
    id:      i64 = 0,
    balance: i64 = 0,
}

struct MixedWallet {
    readonly balance: i64 = 0,
    label:            i64 = 0,
}

// Contextual keyword backwards-compatibility: a field literally named `readonly` stays valid!
struct LegacyFlags {
    readonly: bool = false,
    count:    i64  = 0,
}

fn account_new(id: i64, balance: i64) -> Account {
    return Account { id: id, balance: balance };
}

fn wallet_deposit(w: MixedWallet&, delta: i64) {
    w.balance += delta;
}

const TLS_HANDSHAKE: u8 = 0x16;

// `checkfree` proves ZERO kept bounds checks across string, prefix+rest, and byte-slice patterns!
checkfree fn classify_http(req: const u8[:]) -> i64
    requires fit: req.len <= 1000000
    ensures valid_code: result >= -1
{
    return match req {
        "GET", "HEAD" => 1,
        "POST ", ..rest => 100 + rest.len,
        "PUT ", .. => 2,
        "" => 0,
        _ => -1,
    };
}

checkfree fn parse_frame(buf: const u8[:]) -> i64
    requires fit: buf.len <= 1000000
    ensures bounded: result >= -1
{
    return match buf {
        [TLS_HANDSHAKE, 0x03, ver, ..body] => 1000 + (ver as i64) + body.len,
        ['O', 'K'] => 200,
        [_, b1, ..] => b1,
        [] => 0,
        _ => -1,
    };
}

fn ::main() {
    // 1. Inline snapshot testing (100% line coverage of testing::*snapshot* helpers, hermetic)
    testing::expect_snapshot("ok_direct", "hello-v15", "hello-v15");
    assert(testing::check_snapshot("ok_check", "abc", "abc"));

    var cap = testing::CaptureConsole { .. };
    var mem = testing::MemFs { .. };
    var fenv = testing::FakeEnv { .. };
    var ok_miss = true;
    provide { Console = cap } {
        ok_miss = testing::check_snapshot("miss_no_env", "actual_val", "expected_val");
    }
    assert(!ok_miss);
    assert(cap.stdout_buf.len > 0);

    // Record update via K_TEST_SNAPSHOT_OUT into MemFs
    assert(testing::fake_env_set(fenv, "K_TEST_SNAPSHOT_OUT", "/mem/snap.dat"));
    var ok_upd = false;
    var s = testing::Suite { .. };
    testing::suite_init(s, "snap_suite");
    assert(testing::suite_expect_snapshot(s, "suite_ok", "v1", "v1"));
    assert(!testing::suite_expect_snapshot(s, "suite_miss", "v2", "v1"));
    provide { Fs = mem, Env = fenv } {
        ok_upd = testing::check_snapshot("upd_id", "new_val", "old_val");
        assert(testing::suite_expect_snapshot(s, "suite_upd", "fresh", "stale"));
    }
    assert(ok_upd);
    assert(s.passed == 2 && s.failed == 1);
    var recorded: u8[>..] = [];
    assert(testing::memfs_read_text(mem, "/mem/snap.dat", recorded));
    assert(recorded[..] == "6:upd_id7:new_val\n9:suite_upd5:fresh\n");

    // 2. `readonly` struct, field-level `readonly`, and contextual field named `readonly`
    let acct = ledger::account_new(7, 500);
    assert(acct.id == 7 && acct.balance == 500);
    var w = ledger::MixedWallet { balance: 10, label: 1 };
    ledger::wallet_deposit(w, 25);
    w.label = 2;
    assert(w.balance == 35 && w.label == 2);
    var lf = ledger::LegacyFlags { readonly: true, count: 3 };
    lf.readonly = false;
    assert(!lf.readonly && lf.count == 3);

    // 3. Byte-slice & byte-array `match` pattern matching
    assert(ledger::classify_http("GET") == 1);
    assert(ledger::classify_http("HEAD") == 1);
    assert(ledger::classify_http("POST /items") == 106);
    assert(ledger::classify_http("PUT /x") == 2);
    assert(ledger::classify_http("") == 0);
    assert(ledger::classify_http("DELETE") == -1);

    let tls: u8[5] = [0x16, 0x03, 0x04, 0xAA, 0xBB];
    assert(ledger::parse_frame(tls[..]) == 1006);
    assert(ledger::parse_frame("OK") == 200);
    let pair: u8[3] = [0x01, 0x2A, 0x99];
    assert(ledger::parse_frame(pair[..]) == 42);
    let empty: u8[0] = [];
    assert(ledger::parse_frame(empty[..]) == 0);
    let single: u8[1] = [0x09];
    assert(ledger::parse_frame(single[..]) == -1);

    // Direct match on fixed array `u8[4]` and dynamic array `u8[>..]`
    let arr4: u8[4] = ['P', 'I', 'N', 'G'];
    let r_arr = match arr4 {
        "PING" => 11,
        _ => 0,
    };
    assert(r_arr == 11);
    var dyn_buf: u8[>..] = "CMD ok";
    let r_dyn = match dyn_buf {
        "CMD ", ..arg => arg.len,
        _ => -1,
    };
    assert(r_dyn == 2);

    print("wave39 snapshot+readonly+match ok");
}
