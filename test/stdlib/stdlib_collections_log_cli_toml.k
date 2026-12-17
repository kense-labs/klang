import std;
import os;
import collections;
import log;
import cli;
import toml;

fn test_collections() {
    // Deque<i64>
    var dq = collections::Deque<i64> { .. };
    assert(collections::deque_is_empty(dq) && collections::deque_len(dq) == 0);
    let _, empty_pf = collections::deque_pop_front(dq);
    let _, empty_pb = collections::deque_pop_back(dq);
    let _, empty_fr = collections::deque_front(dq);
    let _, empty_bk = collections::deque_back(dq);
    let _, empty_gt = collections::deque_get(dq, 0);
    assert(!empty_pf && !empty_pb && !empty_fr && !empty_bk && !empty_gt);

    for i in 20 { collections::deque_push_back(dq, i); }
    collections::deque_push_front(dq, -1);
    collections::deque_push_front(dq, -2);
    assert(collections::deque_len(dq) == 22);
    let fr, ok_fr = collections::deque_front(dq);
    let bk, ok_bk = collections::deque_back(dq);
    let mid, ok_mid = collections::deque_get(dq, 2);
    assert(ok_fr && fr == -2 && ok_bk && bk == 19 && ok_mid && mid == 0);
    let pf, ok_pf = collections::deque_pop_front(dq);
    let pb, ok_pb = collections::deque_pop_back(dq);
    assert(ok_pf && pf == -2 && ok_pb && pb == 19 && collections::deque_len(dq) == 20);
    collections::deque_clear(dq);
    assert(collections::deque_is_empty(dq));

    // Set<i64>
    var s = collections::Set<i64> { .. };
    assert(collections::set_is_empty(s));
    assert(collections::set_insert(s, 10));
    assert(!collections::set_insert(s, 10));
    assert(collections::set_insert(s, 20));
    assert(collections::set_len(s) == 2 && collections::set_contains(s, 10) && !collections::set_contains(s, 30));
    assert(collections::set_remove(s, 10) && !collections::set_remove(s, 10));
    collections::set_clear(s);
    assert(collections::set_is_empty(s));

    // BitSet
    var b1 = collections::BitSet { .. };
    var b2 = collections::BitSet { .. };
    assert(!collections::bitset_test(b1, -1) && !collections::bitset_test(b1, 5));
    collections::bitset_unset(b1, -1);
    collections::bitset_unset(b1, 5);
    collections::bitset_set(b1, 0);
    collections::bitset_set(b1, 65);
    collections::bitset_set(b1, 130);
    assert(collections::bitset_test(b1, 65) && collections::bitset_count(b1) == 3);
    collections::bitset_toggle(b1, 65);
    assert(!collections::bitset_test(b1, 65) && collections::bitset_count(b1) == 2);
    collections::bitset_unset(b1, 130);
    assert(collections::bitset_count(b1) == 1);
    collections::bitset_set(b2, 0);
    collections::bitset_set(b2, 70);
    collections::bitset_set(b2, 200);
    collections::bitset_union(b1, b2);
    assert(collections::bitset_count(b1) == 3);
    assert(collections::bitset_next_set(b1, -5) == 0);
    assert(collections::bitset_next_set(b1, 1) == 70);
    assert(collections::bitset_next_set(b1, 71) == 200);
    assert(collections::bitset_next_set(b1, 201) == -1);
    assert(collections::bitset_next_set(b1, 999) == -1);
    var b3 = collections::BitSet { .. };
    collections::bitset_set(b3, 70);
    collections::bitset_intersect(b1, b3);
    assert(collections::bitset_count(b1) == 1 && collections::bitset_test(b1, 70));
    collections::bitset_clear(b1);
    assert(collections::bitset_count(b1) == 0);

    // LruCache<i64, i64>
    var lru = collections::LruCache<i64, i64> { .. };
    collections::lru_init(lru, 2);
    assert(collections::lru_capacity(lru) == 2 && collections::lru_len(lru) == 0);
    let _, miss = collections::lru_get(lru, 1);
    assert(!miss && !collections::lru_remove(lru, 1));
    collections::lru_put(lru, 1, 100);
    collections::lru_put(lru, 2, 200);
    let v1, ok1 = collections::lru_get(lru, 1); // 1 becomes MRU, 2 becomes LRU
    assert(ok1 && v1 == 100);
    collections::lru_put(lru, 3, 300); // evicts 2
    assert(!collections::lru_contains(lru, 2) && collections::lru_contains(lru, 1) && collections::lru_contains(lru, 3));
    collections::lru_put(lru, 1, 111); // update existing non-head
    let v1b, ok1b = collections::lru_get(lru, 1);
    assert(ok1b && v1b == 111);
    assert(collections::lru_remove(lru, 1));
    collections::lru_put(lru, 4, 400); // reuses free_list slot
    assert(collections::lru_len(lru) == 2 && collections::lru_contains(lru, 4));
    collections::lru_clear(lru);
    assert(collections::lru_len(lru) == 0);
    print("collections: ok");
}

fn test_log() {
    let lv1, ok1 = log::parse_level("debug");
    let lv2, ok2 = log::parse_level("INFO");
    let lv3, ok3 = log::parse_level("warning");
    let lv4, ok4 = log::parse_level("ERROR");
    let _, bad = log::parse_level("nope");
    assert(ok1 && lv1 == log::DEBUG && ok2 && lv2 == log::INFO);
    assert(ok3 && lv3 == log::WARN && ok4 && lv4 == log::ERROR && !bad);
    assert(log::level_name(log::DEBUG) == "DEBUG" && log::level_name(log::INFO) == "INFO");
    assert(log::level_name(log::WARN) == "WARN" && log::level_name(log::ERROR) == "ERROR");

    var fields: log::Field[4] = [
        log::str_field("path", "/api/v1"),
        log::i64_field("status", 200),
        log::bool_field("ok", true),
        log::f64_field("ms", 1.5),
    ];
    let lg_txt = log::Logger { min_level: log::INFO, format: log::FMT_TEXT, include_time: true };
    var out: u8[>..] = [];
    log::format_record(lg_txt, log::INFO, "request done", fields[..], out, 0);
    assert(out[..] == "time=1970-01-01T00:00:00Z level=INFO msg=\"request done\" path=/api/v1 status=200 ok=true ms=1.5\n");

    let lg_json = log::Logger { min_level: log::WARN, format: log::FMT_JSON, include_time: true };
    var f_esc: log::Field[4] = [
        log::str_field("q", "a\"b\\c\n\r\t\x01"),
        log::i64_field("n", -7),
        log::bool_field("flag", false),
        log::f64_field("ratio", 0.25),
    ];
    out.clear();
    log::format_record(lg_json, log::ERROR, "", f_esc[..], out, 0);
    assert(out[..] == "{\"time\":\"1970-01-01T00:00:00Z\",\"level\":\"ERROR\",\"msg\":\"\",\"q\":\"a\\\"b\\\\c\\n\\r\\t\\u0001\",\"n\":-7,\"flag\":false,\"ratio\":0.25}\n");

    // Emit at INFO level to stderr (stdout remains unaffected) and below-threshold no-ops
    log::info(lg_txt, "boot", fields[..]);
    let lg_quiet = log::Logger { min_level: log::ERROR + 1, format: log::FMT_TEXT, include_time: false };
    log::debug(lg_quiet, "d", fields[..]);
    log::info(lg_quiet, "i", fields[..]);
    log::warn(lg_quiet, "w", fields[..]);
    log::error(lg_quiet, "e", fields[..]);
    print("log: ok");
}

fn test_cli() {
    var spec = cli::Spec { .. };
    let f_verb = cli::add_bool(spec, "verbose", 'v', false, "enable verbose logs");
    let f_color = cli::add_bool(spec, "color", 'c', true, "color output");
    let f_port = cli::add_i64(spec, "port", 'p', 8080, "listen port");
    let f_host = cli::add_str(spec, "host", 'h', "127.0.0.1", "bind host");
    let f_longonly = cli::add_bool(spec, "dry-run", 0, false, "dry run");

    var args = cli::Args { .. };
    cli::args_push(args, "-vc");
    cli::args_push(args, "--no-color");
    cli::args_push(args, "--port=9090");
    cli::args_push(args, "-h");
    cli::args_push(args, "0.0.0.0");
    cli::args_push(args, "--dry-run=true");
    cli::args_push(args, "--");
    cli::args_push(args, "--literal-pos");
    cli::args_push(args, "input.k");

    var p = cli::Parsed { .. };
    assert(cli::parse(spec, args, p));
    assert(cli::is_set(p, f_verb) && cli::get_bool(p, f_verb));
    assert(cli::is_set(p, f_color) && !cli::get_bool(p, f_color));
    assert(cli::get_i64(p, f_port) == 9090);
    assert(cli::get_str(p, f_host) == "0.0.0.0");
    assert(cli::get_bool(p, f_longonly));
    assert(cli::pos_count(p) == 2 && cli::pos_at(p, 0) == "--literal-pos" && cli::pos_at(p, 1) == "input.k");

    // Short inline value `-p7070` and long spaced value `--host ::1` and bool `--verbose`
    var args2 = cli::Args { .. };
    cli::args_push(args2, "-p7070");
    cli::args_push(args2, "--host");
    cli::args_push(args2, "::1");
    cli::args_push(args2, "--verbose");
    cli::args_push(args2, "--dry-run=no");
    assert(cli::parse(spec, args2, p));
    assert(cli::get_i64(p, f_port) == 7070 && cli::get_str(p, f_host) == "::1" && !cli::get_bool(p, f_longonly));

    // Error paths
    var bad = cli::Args { .. };
    cli::args_push(bad, "--unknown");
    assert(!cli::parse(spec, bad, p) && p.error.len > 0);
    var bad2 = cli::Args { .. };
    cli::args_push(bad2, "-z");
    assert(!cli::parse(spec, bad2, p));
    var bad3 = cli::Args { .. };
    cli::args_push(bad3, "--port");
    assert(!cli::parse(spec, bad3, p));
    var bad4 = cli::Args { .. };
    cli::args_push(bad4, "-p");
    assert(!cli::parse(spec, bad4, p));
    var bad5 = cli::Args { .. };
    cli::args_push(bad5, "--port=abc");
    assert(!cli::parse(spec, bad5, p));
    var bad6 = cli::Args { .. };
    cli::args_push(bad6, "--verbose=maybe");
    assert(!cli::parse(spec, bad6, p));

    var os_a = cli::Args { .. };
    cli::args_from_os(os_a);
    var exe: u8[>..] = [];
    arg(0, exe);
    if has_substring(exe[..], "stdlib_collections_log_cli_toml") {
        flush_stdout();
        var av: u8[>..] = [];
        av.append(exe[..]); av.push(0);
        av.append("--cov-arg"); av.push(0);
        av.append("ok"); av.push(0);
        av.push(0);
        let cid = spawn(av[..], "", "", 10000);
        if cid > 0 {
            let rc = wait(cid as! u64);
            child_close(cid as! u64);
            assert(rc == 0);
        }
    }
    var help: u8[>..] = [];
    cli::format_help(spec, "myapp", help);
    assert(help.len > 40);
    print("cli: ok");
}

fn test_toml() {
    let src = "# top comment\nname = \"klang\\nv1\\t\\\"ok\\\"\\\\\\r\"\nlit = 'raw\\path'\ndotted.key = 1_000\nhex = 0x1a\noct = 0o75\nbin = 0b1010\npi = 3.14\nenabled = true\nempty_arr = []\n\n[server]\nhost = \"127.0.0.1\"\nports = [80, 443, 8080]\ntags = [\n  \"alpha\", # inline comment\n  'beta',\n]\ndebug = false\n";
    var doc = toml::Doc { .. };
    assert(toml::parse(src, doc));
    assert(toml::has(doc, "name") && !toml::has(doc, "missing"));
    assert(toml::kind(doc, "name") == toml::VAL_STR && toml::kind(doc, "missing") == 0);

    var s: u8[>..] = [];
    assert(toml::get_str(doc, "name", s) && s[..] == "klang\nv1\t\"ok\"\\\r");
    s.clear();
    assert(toml::get_str(doc, "lit", s) && s[..] == "raw\\path");
    assert(!toml::get_str(doc, "dotted.key", s));

    let dk, ok_dk = toml::get_i64(doc, "dotted.key");
    let hx, ok_hx = toml::get_i64(doc, "hex");
    let oc, ok_oc = toml::get_i64(doc, "oct");
    let bn, ok_bn = toml::get_i64(doc, "bin");
    let _, bad_i = toml::get_i64(doc, "name");
    assert(ok_dk && dk == 1000 && ok_hx && hx == 26 && ok_oc && oc == 61 && ok_bn && bn == 10 && !bad_i);

    let pi, ok_pi = toml::get_f64(doc, "pi");
    let _, bad_f = toml::get_f64(doc, "name");
    assert(ok_pi && pi > 3.13 && pi < 3.15 && !bad_f);

    let en, ok_en = toml::get_bool(doc, "enabled");
    let db, ok_db = toml::get_bool(doc, "server.debug");
    let _, bad_b = toml::get_bool(doc, "name");
    assert(ok_en && en && ok_db && !db && !bad_b);

    assert(toml::array_len(doc, "server.ports") == 3 && toml::array_len(doc, "name") == -1 && toml::array_len(doc, "missing") == -1);
    let p1, ok_p1 = toml::array_get_i64(doc, "server.ports", 1);
    let _, bad_p = toml::array_get_i64(doc, "server.ports", 9);
    assert(ok_p1 && p1 == 443 && !bad_p);

    assert(toml::array_len(doc, "server.tags") == 2);
    s.clear();
    assert(toml::array_get_str(doc, "server.tags", 0, s) && s[..] == "alpha");
    s.clear();
    assert(toml::array_get_str(doc, "server.tags", 1, s) && s[..] == "beta");
    assert(!toml::array_get_str(doc, "server.tags", 5, s));

    // Error paths
    assert(!toml::parse("[]\n", doc) && doc.error_line == 1);
    assert(!toml::parse("[sec\n", doc));
    assert(!toml::parse("[sec] extra\n", doc));
    assert(!toml::parse("= 1\n", doc));
    assert(!toml::parse("a 1\n", doc));
    assert(!toml::parse("a = 1\na = 2\n", doc) && doc.error_line == 2);
    assert(!toml::parse("a =", doc));
    assert(!toml::parse("a = \"unclosed\n", doc));
    assert(!toml::parse("a = \"\\q\"\n", doc));
    assert(!toml::parse("a = 'unclosed\n", doc));
    assert(!toml::parse("a = [1, 2", doc));
    assert(!toml::parse("a = [1, \"x\"]", doc));
    assert(!toml::parse("a = [\"x\", 1]", doc));
    assert(!toml::parse("a = [1 2]", doc));
    assert(!toml::parse("a = [\"bad\n\"]", doc));
    assert(!toml::parse("a = [0b2]", doc));
    assert(!toml::parse("a = 1__2\n", doc));
    assert(!toml::parse("a = 1.2.3\n", doc));
    assert(!toml::parse("a = nope\n", doc));
    assert(!toml::parse("a = 1 extra\n", doc));
    assert(!toml::parse("\"a\" = 1\n'b' = 2\n", doc) || toml::has(doc, "a"));
    print("toml: ok");
}

fn has_substring(hay: const u8[:], needle: const u8[:]) -> bool {
    if needle.len == 0 || needle.len > hay.len { return false; }
    for i in 0..(hay.len - needle.len + 1) {
        if hay[i..i + needle.len] == needle { return true; }
    }
    return false;
}

fn main() {
    if arg_count() == 3 {
        var a1: u8[>..] = [];
        var a2: u8[>..] = [];
        arg(1, a1);
        arg(2, a2);
        if a1[..] == "--cov-arg" && a2[..] == "ok" {
            var os_a = cli::Args { .. };
            cli::args_from_os(os_a);
            assert(cli::args_count(os_a) == 2 && cli::args_at(os_a, 0) == "--cov-arg" && cli::args_at(os_a, 1) == "ok");
            return;
        }
    }
    test_collections();
    test_log();
    test_cli();
    test_toml();
}
