// Production CLI & data pipeline sample:
// Demonstrates `cli` flag parsing, zero-allocation `functional` combinators,
// O(1)-memory `json.stream` tokenization, atomic RFC 6902 `json.patch`,
// structured `errors` chains, and built-in `testing` suites.

import std;
import cli;
import errors;
import functional;
import json.patch;
import json.stream;
import testing;

fn main() {
    // 1. CLI flag specification & parsing
    var spec = cli::Spec { .. };
    let f_replicas = cli::add_i64(spec, "replicas", 'r', 1, "desired replica count");
    let f_canary = cli::add_bool(spec, "canary", 'c', false, "enable canary rollout");
    var args = cli::Args { .. };
    cli::args_push(args, "--replicas=5");
    cli::args_push(args, "-c");
    cli::args_push(args, "gateway");
    var parsed = cli::Parsed { .. };
    assert(cli::parse(spec, args, parsed));

    // 2. Zero-allocation functional slice pipeline
    let latencies_ms: i64[6] = [12, 18, 45, 9, 120, 22];
    let total_ms = functional::fold(latencies_ms[..], 0) { acc, x => acc + x };
    var fast: i64[>..] = [];
    var slow: i64[>..] = [];
    functional::partition_into(latencies_ms[..], fast, slow) { x => x <= 30 };

    // 3. Streaming JSON scan + atomic RFC 6902 JSON Patch
    let base_doc = "{\"service\":\"gateway\",\"replicas\":3,\"canary\":false}";
    var rdr = json_stream::reader_new();
    var tok_count: i64 = 0;
    loop {
        let tok = json_stream::next_token(rdr, base_doc);
        if tok.kind == json_stream::TOK_EOF { break; }
        assert(tok.kind != json_stream::TOK_ERROR);
        tok_count += 1;
    }

    var patch_ops: u8[>..] = [];
    format(patch_ops, "[{\"op\":\"replace\",\"path\":\"/replicas\",\"value\":",
           cli::get_i64(parsed, f_replicas),
           "},{\"op\":\"replace\",\"path\":\"/canary\",\"value\":",
           if cli::get_bool(parsed, f_canary) { "true" } else { "false" }, "}]");
    var patched: u8[>..] = [];
    assert(json_patch::apply_patch(base_doc, patch_ops[..], patched, 16));

    // 4. Structured error chain & unit test suite summary
    var err = errors::Error { .. };
    let _ = err.set(errors::DEADLINE, "deploy.rollout", "upstream timeout")
        .wrap("cli.apply", "rollout aborted");
    var suite = testing::Suite { .. };
    assert(testing::expect_eq_i64(suite, total_ms, 226, "latency sum"));
    assert(testing::expect_eq_i64(suite, err.http_code(), 504, "deadline http status"));

    print("target=", cli::pos_at(parsed, 0), " fast=", fast.len, " slow=", slow.len, " tokens=", tok_count);
    print("patched=", patched[..]);
    print("suite passed=", suite.passed, " failed=", suite.failed);
}
