import std;
import encoding.ini;
import text.template;
import archive.tar;
import compress.gzip;
import net.ws;

fn test_ini() {
    let src = "; header comment\nglobal = ok\n\n[db] ; section comment\nhost = \"127.0.0.1\"\nport = 5432 # inline\ntls = yes\nreadonly = off\nquoted = 'a b'\n\n[db]\nport = 5433\n";
    var doc = ini::Doc { .. };
    assert(ini::parse(src, doc));
    assert(ini::has(doc, "", "global") && ini::has(doc, "db", "host") && !ini::has(doc, "db", "nope"));
    var s: u8[>..] = [];
    assert(ini::get(doc, "db", "host", s) && s[..] == "127.0.0.1");
    s.clear();
    assert(ini::get(doc, "db", "quoted", s) && s[..] == "a b");
    assert(!ini::get(doc, "db", "nope", s));
    let port, ok_p = ini::get_i64(doc, "db", "port");
    let _, bad_p = ini::get_i64(doc, "db", "nope");
    assert(ok_p && port == 5433 && !bad_p);
    let b1, ok_b1 = ini::get_bool(doc, "db", "tls");
    let b2, ok_b2 = ini::get_bool(doc, "db", "readonly");
    let _, bad_b1 = ini::get_bool(doc, "db", "host");
    let _, bad_b2 = ini::get_bool(doc, "db", "nope");
    assert(ok_b1 && b1 && ok_b2 && !b2 && !bad_b1 && !bad_b2);

    ini::set(doc, "cache", "size", "64");
    var out: u8[>..] = [];
    ini::format(doc, out);
    var doc2 = ini::Doc { .. };
    assert(ini::parse(out[..], doc2));
    let sz, ok_sz = ini::get_i64(doc2, "cache", "size");
    assert(ok_sz && sz == 64);

    // Error paths
    assert(!ini::parse("[]\n", doc) && doc.err_line == 1);
    assert(!ini::parse("[sec] junk\n", doc));
    assert(!ini::parse("no_equals\n", doc));
    assert(!ini::parse(" = val\n", doc));
    print("ini: ok");
}

fn test_template() {
    var ctx = template::Context { .. };
    template::set_str(ctx, "name", "<Alice & 'Bob'>\"");
    template::set_str(ctx, "raw", "<b>bold</b>");
    template::set_bool(ctx, "show", true);
    template::set_bool(ctx, "hide", false);
    template::set_i64(ctx, "count", 3);
    template::set_str(ctx, "name", "<Alice & 'Bob'>\""); // overwrite existing var

    var out: u8[>..] = [];
    var err: u8[>..] = [];
    let tmpl = "{{! comment }}Hi {{ name }}! {{{ raw }}} {{#show}}n={{count}}{{/show}}{{^hide}}!hidden{{/hide}}{{#hide}}SKIP{{/hide}}{{missing}}";
    assert(template::render(tmpl, ctx, out, err));
    assert(out[..] == "Hi &lt;Alice &amp; &#39;Bob&#39;&gt;&quot;! <b>bold</b> n=3!hidden");

    // Error paths
    assert(!template::render("{{{ unclosed", ctx, out, err) && err.len > 0);
    assert(!template::render("{{ unclosed", ctx, out, err));
    assert(!template::render("{{ }}", ctx, out, err));
    assert(!template::render("{{# }}", ctx, out, err));
    assert(!template::render("{{/orphan}}", ctx, out, err));
    assert(!template::render("{{#show}}{{/wrong}}", ctx, out, err));
    assert(!template::render("{{#show}}unclosed", ctx, out, err));
    print("template: ok");
}

fn test_tar_gzip() {
    var archive: u8[>..] = [];
    assert(!tar::add_file(archive, "", "x"));
    assert(tar::add_dir(archive, "pkg/"));
    assert(tar::add_file(archive, "pkg/hello.txt", "Hello USTAR Tar!", 0644, 1700000000));
    // Long path > 100 bytes exercising USTAR prefix split
    var long_name: u8[>..] = [];
    for i in 12 { long_name.append("segment01/"); }
    long_name.append("deep.txt");
    assert(tar::add_file(archive, long_name[..], "deep-data"));
    // Unsplittable >100-byte single segment rejected
    var bad_name: u8[>..] = [];
    bad_name.resize(110, 'x');
    assert(!tar::add_file(archive, bad_name[..], "x"));
    tar::finish(archive);

    // Full .tar.gz roundtrip via compress.gzip!
    var tgz: u8[>..] = [];
    assert(gzip::compress(archive[..], 6, tgz));
    var raw: u8[>..] = [];
    assert(gzip::decompress(tgz[..], 1048576, raw) == archive.len);

    var arch = tar::Archive { .. };
    assert(tar::parse(raw[..], arch));
    assert(tar::entry_count(arch) == 3);
    assert(tar::entry_name(arch, 0) == "pkg/" && arch.entries[0].typeflag == tar::TYPE_DIR);
    assert(tar::entry_name(arch, 1) == "pkg/hello.txt" && tar::entry_data(raw[..], arch, 1) == "Hello USTAR Tar!");
    assert(tar::entry_name(arch, 2) == long_name[..] && tar::entry_data(raw[..], arch, 2) == "deep-data");

    // Corrupt checksum & truncated archive rejection
    assert(!tar::parse("short", arch));
    var bad_buf: u8[>..] = [];
    bad_buf.append(raw[..]);
    bad_buf[10] ^= 0xff;
    assert(!tar::parse(bad_buf[..], arch));
    var bad_oct: u8[>..] = [];
    bad_oct.append(raw[..]);
    bad_oct[150] = '9';
    assert(!tar::parse(bad_oct[..], arch));
    print("tar_gzip: ok");
}

fn test_ws() {
    // Official RFC 6455 §1.3 Sec-WebSocket-Accept vector
    var acc: u8[>..] = [];
    ws::accept_key("dGhlIHNhbXBsZSBub25jZQ==", acc);
    assert(acc[..] == "s3pPLMBiTxaQ9kYGzzhZRbK+xOo=");

    // 7-bit masked text frame
    var wire: u8[>..] = [];
    var mk:   u8[4]   = [0x37, 0xfa, 0x21, 0x3d];
    ws::encode_frame(ws::OP_TEXT, "Hello WS!", true, true, mk, wire);
    var fr = ws::Frame { .. };
    assert(ws::decode_frame(wire[..1], 1024, fr) == 0);
    assert(ws::decode_frame(wire[..3], 1024, fr) == 0);
    assert(ws::decode_frame(wire[..wire.len - 1], 1024, fr) == 0);
    assert(ws::decode_frame(wire[..], 1024, fr) == 1);
    assert(fr.fin && fr.opcode == ws::OP_TEXT && fr.masked && fr.payload[..] == "Hello WS!" && fr.consumed == wire.len);

    // 16-bit unmasked binary frame (200 bytes)
    var p200: u8[>..] = [];
    p200.resize(200, 0x5a);
    wire.clear();
    ws::encode_frame(ws::OP_BINARY, p200[..], false, false, mk, wire);
    assert(ws::decode_frame(wire[..3], 1024, fr) == 0);
    assert(ws::decode_frame(wire[..], 1024, fr) == 1);
    assert(!fr.fin && fr.opcode == ws::OP_BINARY && !fr.masked && fr.payload[..] == p200[..]);

    // 64-bit length frame (70000 bytes)
    var p70k: u8[>..] = [];
    p70k.resize(70000, 'k');
    wire.clear();
    ws::encode_frame(ws::OP_BINARY, p70k[..], true, false, mk, wire);
    assert(ws::decode_frame(wire[..5], 100000, fr) == 0);
    assert(ws::decode_frame(wire[..], 1000, fr) == -1); // exceeds max_payload
    assert(ws::decode_frame(wire[..], 100000, fr) == 1 && fr.payload.len == 70000);

    // Close frame
    wire.clear();
    ws::encode_close(1000, "bye", true, mk, wire);
    assert(ws::decode_frame(wire[..], 1024, fr) == 1 && fr.opcode == ws::OP_CLOSE && fr.payload.len == 5);

    // Protocol violations: RSV bit, fragmented control, oversized control, non-minimal 16/64-bit, MSB set
    var bad1: u8[2] = [0xc1, 0x00]; // RSV1 set
    assert(ws::decode_frame(bad1[..], 1024, fr) == -1);
    var bad2: u8[2] = [0x09, 0x00]; // fragmented PING
    assert(ws::decode_frame(bad2[..], 1024, fr) == -1);
    var bad3: u8[4] = [0x89, 126, 0, 126]; // control payload > 125
    assert(ws::decode_frame(bad3[..], 1024, fr) == -1);
    var bad4: u8[4] = [0x81, 126, 0, 10]; // non-minimal 16-bit
    assert(ws::decode_frame(bad4[..], 1024, fr) == -1);
    var bad5: u8[10] = [0x81, 127, 0, 0, 0, 0, 0, 0, 0, 10]; // non-minimal 64-bit
    assert(ws::decode_frame(bad5[..], 1024, fr) == -1);
    var bad6: u8[10] = [0x81, 127, 0x80, 0, 0, 0, 0, 0, 0, 10]; // MSB set
    assert(ws::decode_frame(bad6[..], 1024, fr) == -1);
    var bad7: u8[4] = [0x81, 126, 0x01, 0x00]; // 256 > max_payload(100)
    assert(ws::decode_frame(bad7[..], 100, fr) == -1);
    print("ws: ok");
}

fn main() {
    test_ini();
    test_template();
    test_tar_gzip();
    test_ws();
}
