// Wave 13 stdlib tests (100% branch/line coverage):
// text.glob, text.scanner, compress.columnar, encoding.json_schema, fsm.

import std;
import text.glob;
import text.scanner;
import compress.columnar;
import encoding.json_schema;
import fsm;

fn eq_bytes(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len {
        if a[i] != b[i] { return false; }
    }
    return true;
}

fn test_glob() {
    assert(glob::matches("*.k", "main.k"));
    assert(glob::matches("a*b", "a/x/b"));
    assert(!glob::matches("*.k", "main.c"));
    assert(glob::matches("a?c", "abc"));
    assert(!glob::matches("a?c", "ac"));
    assert(glob::matches("[a-z][0-9]", "k7"));
    assert(!glob::matches("[a-z][0-9]", "A7"));
    assert(glob::matches("[!0-9]", "x"));
    assert(!glob::matches("[!0-9]", "5"));
    assert(glob::matches("[abc]", "b"));
    assert(!glob::matches("[abc", "a"));
    assert(!glob::matches("[", "a"));
    assert(glob::matches("\\*a", "*a"));
    assert(!glob::matches("\\*a", "ba"));
    assert(!glob::matches("abc", "ab"));

    assert(glob::match_path("src/*.k", "src/main.k"));
    assert(!glob::match_path("src/*.k", "src/sub/main.k"));
    assert(glob::match_path("src/**/*.k", "src/main.k"));
    assert(glob::match_path("src/**/*.k", "src/a/b/main.k"));
    assert(!glob::match_path("src/**/*.k", "src/a/b/main.c"));
    assert(glob::match_path("src/**", "src/a/b/c"));
    assert(!glob::match_path("a?b", "a/b"));
    assert(!glob::match_path("a[a-/]b", "a/b"));
    print("glob ok");
}

fn test_scanner() {
    var sc = scanner::new("  foo_1 = -42\nbar:baz");
    assert(!scanner::eof(sc) && scanner::remaining(sc) == 21);
    assert(scanner::skip_ws(sc) == 2);
    assert(eq_bytes(scanner::take_ident(sc), "foo_1"));
    assert(eq_bytes(scanner::take_ident(sc), ""));
    let _ = scanner::skip_ws(sc);
    assert(!scanner::eat_char(sc, '+'));
    assert(scanner::eat_char(sc, '='));
    let _ = scanner::skip_ws(sc);
    let n1, ok1 = scanner::take_int(sc);
    assert(ok1 && n1 == -42);
    assert(scanner::advance(sc) == '\n');
    assert(sc.line == 2 && sc.col == 1);
    assert(!scanner::eat_prefix(sc, "qux"));
    assert(!scanner::eat_prefix(sc, "very_long_prefix_beyond_end"));
    assert(scanner::eat_prefix(sc, "bar"));
    let _, ok_bad = scanner::take_int(sc);
    assert(!ok_bad);
    assert(scanner::eat_char(sc, ':'));
    assert(eq_bytes(scanner::take_until(sc, ';'), "baz"));
    assert(scanner::eof(sc));
    assert(scanner::peek(sc) == 0);
    assert(scanner::advance(sc) == 0);

    var sc2 = scanner::new("-x 123");
    let _, ok_neg_bad = scanner::take_int(sc2);
    assert(!ok_neg_bad && sc2.pos == 0);
    assert(scanner::eat_prefix(sc2, "-x "));
    let n2, ok2 = scanner::take_int(sc2);
    assert(ok2 && n2 == 123);
    print("scanner ok");
}

fn test_columnar() {
    assert(columnar::zigzag_encode(0) == 0);
    assert(columnar::zigzag_encode(-1) == 1);
    assert(columnar::zigzag_encode(1) == 2);
    assert(columnar::zigzag_encode(-2) == 3);
    assert(columnar::zigzag_decode(columnar::zigzag_encode(0)) == 0);
    assert(columnar::zigzag_decode(columnar::zigzag_encode(-1)) == -1);
    assert(columnar::zigzag_decode(columnar::zigzag_encode(123456789)) == 123456789);
    assert(columnar::zigzag_decode(columnar::zigzag_encode(-9223372036854775807 - 1)) == -9223372036854775807 - 1);
    assert(columnar::zigzag_roundtrip_i32(0) == 0);
    assert(columnar::zigzag_roundtrip_i32(-1) == -1);
    assert(columnar::zigzag_roundtrip_i32(-2147483647 - 1) == -2147483647 - 1);
    assert(columnar::zigzag_roundtrip_i32(2147483647) == 2147483647);

    // Multi-byte varint + error paths (truncated & overflow)
    var vb: u8[>..] = [];
    columnar::encode_varint_u64(300, vb);
    var pos: i64 = 0;
    let v300, ok300 = columnar::decode_varint_u64(vb[..], pos);
    assert(ok300 && v300 == 300 && pos == vb.len);
    let bad_trunc: u8[1] = [0x80];
    pos = 0;
    let _, ok_tr = columnar::decode_varint_u64(bad_trunc[..], pos);
    assert(!ok_tr);
    let bad_ovf: u8[10] = [0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x80, 0x02];
    pos = 0;
    let _, ok_ovf = columnar::decode_varint_u64(bad_ovf[..], pos);
    assert(!ok_ovf);

    // Delta-Varint roundtrip + corrupt inputs
    let src: i64[6] = [100, 102, 105, 101, 101, 2000];
    var enc: u8[>..] = [];
    columnar::delta_encode(src[..], enc);
    var dec: i64[>..] = [];
    assert(columnar::delta_decode(enc[..], dec));
    assert(dec.len == 6 && dec[0] == 100 && dec[3] == 101 && dec[5] == 2000);
    dec.resize(0);
    assert(!columnar::delta_decode(bad_trunc[..], dec));
    let bad_delta_body: u8[2] = [0x02, 0x80];
    assert(!columnar::delta_decode(bad_delta_body[..], dec));

    // RLE roundtrip + corrupt inputs
    let rsrc: i64[7] = [5, 5, 5, -3, -3, 9, 9];
    var renc: u8[>..] = [];
    columnar::rle_encode_i64(rsrc[..], renc);
    var rdec: i64[>..] = [];
    assert(columnar::rle_decode_i64(renc[..], rdec));
    assert(rdec.len == 7 && rdec[0] == 5 && rdec[3] == -3 && rdec[6] == 9);
    rdec.resize(0);
    assert(!columnar::rle_decode_i64(bad_trunc[..], rdec));
    let bad_rle_zero: u8[3] = [0x03, 0x00, 0x00];
    assert(!columnar::rle_decode_i64(bad_rle_zero[..], rdec));
    print("columnar ok");
}

fn test_json_schema() {
    var err: u8[>..] = [];
    let sch = "{\"type\":\"object\",\"required\":[\"name\",\"age\",\"tags\",\"role\"],\"properties\":{\"name\":{\"type\":\"string\",\"minLength\":2,\"maxLength\":10},\"age\":{\"type\":\"integer\",\"minimum\":0,\"maximum\":120},\"score\":{\"type\":\"number\",\"minimum\":0.0,\"maximum\":100.0},\"active\":{\"type\":\"boolean\"},\"extra\":{\"type\":\"null\"},\"role\":{\"enum\":[\"admin\",\"user\",1,true,null,1.5]},\"tags\":{\"type\":\"array\",\"minItems\":1,\"maxItems\":3,\"items\":{\"type\":\"string\"}}}}";
    let ok_doc = "{\"name\":\"alice\",\"age\":30,\"score\":95.5,\"active\":true,\"extra\":null,\"role\":\"admin\",\"tags\":[\"k\",\"sys\"]}";
    assert(json_schema::validate(sch, ok_doc, err));
    assert(err.len == 0);

    // Invalid schema & invalid instance JSON
    err.resize(0);
    assert(!json_schema::validate("{bad", "{}", err) && err.len > 0);
    err.resize(0);
    assert(!json_schema::validate("{}", "{bad", err) && err.len > 0);

    // Type mismatch
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"string\"}", "123", err));
    // Enum checks across all scalar JSON types + non-scalar mismatch
    err.resize(0);
    assert(json_schema::validate("{\"enum\":[null]}", "null", err));
    assert(json_schema::validate("{\"enum\":[true]}", "true", err));
    assert(json_schema::validate("{\"enum\":[7]}", "7", err));
    assert(json_schema::validate("{\"enum\":[2.5]}", "2.5", err));
    assert(!json_schema::validate("{\"enum\":[1,2]}", "3", err));
    err.resize(0);
    assert(!json_schema::validate("{\"enum\":[1]}", "[]", err));
    err.resize(0);
    assert(!json_schema::validate("{\"enum\":[null]}", "1", err));
    err.resize(0);
    assert(!json_schema::validate("{\"enum\":[true]}", "1", err));
    err.resize(0);
    assert(!json_schema::validate("{\"enum\":[1]}", "\"x\"", err));
    err.resize(0);
    assert(!json_schema::validate("{\"enum\":[1.5]}", "1", err));
    err.resize(0);
    assert(!json_schema::validate("{\"enum\":[\"a\"]}", "1", err));

    // Numeric minimum / maximum failures
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"integer\",\"minimum\":5}", "2", err));
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"integer\",\"maximum\":5}", "9", err));

    // String minLength / maxLength failures
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"string\",\"minLength\":3}", "\"hi\"", err));
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"string\",\"maxLength\":2}", "\"hey\"", err));

    // Array minItems / maxItems / items failures
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"array\",\"minItems\":2}", "[1]", err));
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"array\",\"maxItems\":1}", "[1,2]", err));
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"array\",\"items\":{\"type\":\"integer\"}}", "[1,\"bad\"]", err));

    // Object missing required & bad property value
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"object\",\"required\":[\"id\"]}", "{}", err));
    err.resize(0);
    assert(!json_schema::validate("{\"type\":\"object\",\"properties\":{\"id\":{\"type\":\"integer\"}}}", "{\"id\":\"no\"}", err));
    print("json_schema ok");
}

fn test_fsm() {
    var m = fsm::Machine { .. };
    assert(!fsm::init(m, 0, 0));
    assert(!fsm::init(m, 3, -1));
    assert(!fsm::init(m, 3, 3));
    // States: 0=Idle, 1=Running, 2=Done, 3=Unreachable
    assert(fsm::init(m, 4, 0));
    assert(fsm::current(m) == 0);
    assert(!fsm::add_transition(m, -1, 1, 1));
    assert(!fsm::add_transition(m, 0, 1, 9));
    assert(fsm::add_transition(m, 0, 10, 1));
    assert(!fsm::add_transition(m, 0, 10, 2)); // duplicate (from, event)
    assert(fsm::add_transition(m, 1, 20, 2));

    assert(fsm::can_step(m, 10));
    assert(!fsm::can_step(m, 99));
    assert(fsm::is_reachable(m, 0));
    assert(fsm::is_reachable(m, 2));
    assert(!fsm::is_reachable(m, 3));
    assert(!fsm::is_reachable(m, -1));

    assert(!fsm::step(m, 99));
    assert(fsm::step(m, 10) && fsm::current(m) == 1);
    assert(fsm::step(m, 20) && fsm::current(m) == 2);
    let h = fsm::history_slice(m);
    assert(h.len == 3 && h[0] == 0 && h[1] == 1 && h[2] == 2);

    fsm::reset(m);
    assert(fsm::current(m) == 0 && fsm::history_slice(m).len == 1);
    print("fsm ok");
}

fn main() {
    test_glob();
    test_scanner();
    test_columnar();
    test_json_schema();
    test_fsm();
}
