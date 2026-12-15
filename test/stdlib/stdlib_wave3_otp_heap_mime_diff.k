import std;
import crypto.otp;
import heap;
import http.mime;
import text.diff;

fn str_eq(a: const u8[:], b: const u8[:]) -> bool {
    if a.len != b.len { return false; }
    for i in a.len { if a[i] != b[i] { return false; } }
    return true;
}

fn test_otp() {
    // RFC 4226 Appendix D HOTP test vectors (SHA-1, 6 digits)
    let sec1 = "12345678901234567890";
    let expected: i64[10] = [
        755224, 287082, 359152, 969429, 338314,
        254676, 287922, 162583, 399871, 520489,
    ];
    for c in 10 {
        let code = otp::hotp(sec1, c as u64, 6, otp::ALGO_SHA1);
        assert(code == expected[c]);
    }

    // Long key (> 64 bytes) exercises HMAC-SHA1 key-hashing branch
    var long_key: u8[>..] = [];
    for _ in 70 { long_key.push('K'); }
    assert(otp::hotp(long_key[..], 1, 6, otp::ALGO_SHA1) >= 0);

    // RFC 6238 Appendix B TOTP test vectors (period=30, 8 digits)
    let sec256 = "12345678901234567890123456789012";
    let sec512 = "1234567890123456789012345678901234567890123456789012345678901234";
    assert(otp::totp(sec1, 59, 30, 8, otp::ALGO_SHA1) == 94287082);
    assert(otp::totp(sec1, 1111111109, 30, 8, otp::ALGO_SHA1) == 7081804);
    assert(otp::totp(sec256, 59, 30, 8, otp::ALGO_SHA256) == 46119246);
    assert(otp::totp(sec512, 59, 30, 8, otp::ALGO_SHA512) == 90693936);

    // Leading-zero formatting & constant-time verify with skew window
    var fbuf: u8[>..] = [];
    otp::format_code(7081804, 8, fbuf);
    assert(str_eq(fbuf[..], "07081804"));
    fbuf.clear();
    otp::format_code(-1, 6, fbuf);
    assert(str_eq(fbuf[..], "000000"));

    assert(otp::verify_totp(sec1, "07081804", 1111111109, 30, 8, 0, otp::ALGO_SHA1));
    assert(otp::verify_totp(sec1, "07081804", 1111111139, 30, 8, 1, otp::ALGO_SHA1));
    assert(!otp::verify_totp(sec1, "07081804", 1111111199, 30, 8, 1, otp::ALGO_SHA1));
    assert(!otp::verify_totp(sec1, "00000000", 1111111109, 30, 8, 1, otp::ALGO_SHA1));
    assert(!otp::verify_totp(sec1, "123", 1111111109, 30, 8, 1, otp::ALGO_SHA1));
    assert(!otp::verify_totp(sec1, "07081804", -1, 30, 8, 1, otp::ALGO_SHA1));
    assert(!otp::verify_totp(sec1, "07081804", 0, 30, 8, 1, 999));

    // Invalid params
    assert(otp::hotp(sec1, 0, 5, otp::ALGO_SHA1) == -1);
    assert(otp::hotp(sec1, 0, 6, 999) == -1);
    assert(otp::totp(sec1, -1, 30, 6, otp::ALGO_SHA1) == -1);

    // otpauth:// URI formatting (SHA1, SHA256, SHA512)
    var uri: u8[>..] = [];
    otp::format_otpauth_uri("Acme", "alice@example.com", "foobar", 6, 30, otp::ALGO_SHA1, uri);
    assert(str_eq(uri[..], "otpauth://totp/Acme:alice%40example.com?secret=MZXW6YTBOI&issuer=Acme&algorithm=SHA1&digits=6&period=30"));
    uri.clear();
    otp::format_otpauth_uri("K", "u", "f", 8, 30, otp::ALGO_SHA256, uri);
    assert(str_eq(uri[..], "otpauth://totp/K:u?secret=MY&issuer=K&algorithm=SHA256&digits=8&period=30"));
    uri.clear();
    otp::format_otpauth_uri("K", "u", "f", 8, 30, otp::ALGO_SHA512, uri);
    assert(str_eq(uri[..], "otpauth://totp/K:u?secret=MY&issuer=K&algorithm=SHA512&digits=8&period=30"));
}

fn test_heap() {
    // Generic slice heapify + push + pop with trailing-block comparator
    var arr: i64[>..] = [];
    arr.push(5); arr.push(1); arr.push(9); arr.push(3); arr.push(7); arr.push(2);
    heap::heapify(arr[..]) { a, b => a < b };
    heap::push(arr, 4) { a, b => a < b };
    heap::push(arr, 0) { a, b => a < b };

    var prev: i64 = -1;
    while arr.len > 0 {
        let v = heap::pop(arr) { a, b => a < b };
        assert(v > prev);
        prev = v;
    }
    // Single-element heapify no-op
    var one: i64[>..] = [];
    one.push(42);
    heap::heapify(one[..]) { a, b => a < b };
    assert(heap::pop(one) { a, b => a < b } == 42);

    // Deterministic FIFO PriorityQueue<i64>
    var pq = heap::PriorityQueue<i64> { .. };
    assert(heap::pq_is_empty(pq));
    heap::pq_push(pq, 20, 100);
    heap::pq_push(pq, 10, 201);
    heap::pq_push(pq, 10, 202);
    heap::pq_push(pq, 10, 203);
    heap::pq_push(pq, 5, 300);
    heap::pq_push(pq, 15, 400);
    assert(heap::pq_len(pq) == 6 && heap::pq_peek_priority(pq) == 5);

    let e0 = heap::pq_pop(pq); assert(e0.priority == 5 && e0.value == 300);
    let e1 = heap::pq_pop(pq); assert(e1.priority == 10 && e1.value == 201);
    let e2 = heap::pq_pop(pq); assert(e2.priority == 10 && e2.value == 202);
    let e3 = heap::pq_pop(pq); assert(e3.priority == 10 && e3.value == 203);
    let e4 = heap::pq_pop(pq); assert(e4.priority == 15 && e4.value == 400);
    let e5 = heap::pq_pop(pq); assert(e5.priority == 20 && e5.value == 100);
    assert(heap::pq_is_empty(pq));

    heap::pq_push(pq, 1, 9);
    heap::pq_clear(pq);
    assert(heap::pq_is_empty(pq));
}

fn test_mime() {
    assert(str_eq(mime::from_ext(".html"), "text/html; charset=utf-8"));
    assert(str_eq(mime::from_ext("CSS"), "text/css; charset=utf-8"));
    assert(str_eq(mime::from_ext(".mjs"), "text/javascript; charset=utf-8"));
    assert(str_eq(mime::from_ext(".json"), "application/json"));
    assert(str_eq(mime::from_ext(".txt"), "text/plain; charset=utf-8"));
    assert(str_eq(mime::from_ext(".xml"), "application/xml"));
    assert(str_eq(mime::from_ext(".csv"), "text/csv; charset=utf-8"));
    assert(str_eq(mime::from_ext(".toml"), "application/toml"));
    assert(str_eq(mime::from_ext(".wasm"), "application/wasm"));
    assert(str_eq(mime::from_ext(".svg"), "image/svg+xml"));
    assert(str_eq(mime::from_ext(".png"), "image/png"));
    assert(str_eq(mime::from_ext(".jpg"), "image/jpeg"));
    assert(str_eq(mime::from_ext(".webp"), "image/webp"));
    assert(str_eq(mime::from_ext(".gif"), "image/gif"));
    assert(str_eq(mime::from_ext(".pdf"), "application/pdf"));
    assert(str_eq(mime::from_ext(".gz"), "application/gzip"));
    assert(str_eq(mime::from_ext(".tar"), "application/x-tar"));
    assert(str_eq(mime::from_ext(".zip"), "application/zip"));
    assert(str_eq(mime::from_ext(".woff2"), "font/woff2"));
    assert(str_eq(mime::from_ext(".mp4"), "video/mp4"));
    assert(str_eq(mime::from_ext(".mp3"), "audio/mpeg"));
    assert(str_eq(mime::from_ext(".unknown"), "application/octet-stream"));

    // Media type & parameter parsing
    var mt: u8[>..] = [];
    var pv: u8[>..] = [];
    assert(mime::parse_media_type("Multipart/Form-Data; charset=utf-8; boundary=\"k\\\"b\"", mt, "boundary", pv));
    assert(str_eq(mt[..], "multipart/form-data"));
    assert(str_eq(pv[..], "k\"b"));

    assert(mime::parse_media_type("text/html; bare; charset=utf-8", mt, "charset", pv));
    assert(str_eq(mt[..], "text/html") && str_eq(pv[..], "utf-8"));
    assert(mime::parse_media_type("application/json", mt, "", pv));
    assert(!mime::parse_media_type("invalid", mt, "", pv));
    assert(!mime::parse_media_type("", mt, "", pv));
    assert(!mime::parse_media_type("text/plain; a=1", mt, "missing", pv));

    // Multipart form-data roundtrip (fields + file with quoted chars)
    var body: u8[>..] = [];
    let bnd = "KBoundary123";
    mime::multipart_append_field(body, bnd, "user", "alice");
    mime::multipart_append_file(body, bnd, "upload", "a\"b.txt", "text/plain", "file-bytes\r\nline2");
    mime::multipart_finish(body, bnd);

    var pos: i64 = 0;
    var part = mime::MultipartPart { .. };
    assert(mime::multipart_next(body[..], bnd, pos, part));
    assert(str_eq(part.name[..], "user") && str_eq(part.filename[..], "") && str_eq(part.data[..], "alice"));

    assert(mime::multipart_next(body[..], bnd, pos, part));
    assert(str_eq(part.name[..], "upload") && str_eq(part.filename[..], "a\"b.txt"));
    assert(str_eq(part.content_type[..], "text/plain"));
    assert(str_eq(part.data[..], "file-bytes\r\nline2"));

    assert(!mime::multipart_next(body[..], bnd, pos, part));

    // LF-only multipart + malformed inputs
    var lf_pos: i64 = 0;
    let lf_body = "--B\nContent-Disposition: form-data; name=x\n\nval\n--B--\n";
    assert(mime::multipart_next(lf_body, "B", lf_pos, part));
    assert(str_eq(part.name[..], "x") && str_eq(part.data[..], "val"));
    assert(!mime::multipart_next(lf_body, "B", lf_pos, part));

    var bad_pos: i64 = 0;
    assert(!mime::multipart_next("no boundary", "", bad_pos, part));
    assert(!mime::multipart_next("no boundary", "B", bad_pos, part));
    assert(!mime::multipart_next("--Bxyz", "B", bad_pos, part));
    assert(!mime::multipart_next("--B\r\n\r\nunterminated", "B", bad_pos, part));
}

fn test_diff() {
    // Levenshtein edit distance
    assert(diff::levenshtein("", "") == 0);
    assert(diff::levenshtein("", "abc") == 3);
    assert(diff::levenshtein("abc", "") == 3);
    assert(diff::levenshtein("kitten", "sitting") == 3);
    assert(diff::levenshtein("flaw", "lawn") == 2);
    assert(diff::levenshtein("same", "same") == 0);

    // Unified diff: identical inputs return false
    var out: u8[>..] = [];
    assert(!diff::format_unified("a\nb\n", "a\r\nb\r\n", "a.txt", "b.txt", 3, out));
    assert(out.len == 0);

    // Unified diff: two separated hunks + deletion/addition/trailing lines
    let doc_a = "L1\nL2\nL3\nL4\nL5\nL6\nL7\nL8\n";
    let doc_b = "L1\nL2_mod\nL3\nL4\nL5\nL6\nL7\nL8\nL9_new\n";
    assert(diff::format_unified(doc_a, doc_b, "a.txt", "b.txt", 1, out));
    assert(out.len > 0);
    // Verify unified header & both hunks present
    let expected = "--- a.txt\n+++ b.txt\n@@ -1,3 +1,3 @@\n L1\n-L2\n+L2_mod\n L3\n@@ -8,1 +8,2 @@\n L8\n+L9_new\n";
    assert(str_eq(out[..], expected));

    // Merged hunk when two changes are within 2*context lines + pure deletion at end
    out.clear();
    assert(diff::format_unified("a\nb\nc\nd\n", "a\nB\nc\n", "old", "new", 1, out));
    assert(str_eq(out[..], "--- old\n+++ new\n@@ -1,4 +1,3 @@\n a\n-b\n+B\n c\n-d\n"));

    // Insertion into empty file (old_count == 0) + negative context clamped to 0
    out.clear();
    assert(diff::format_unified("", "only\n", "empty", "new", -1, out));
    assert(str_eq(out[..], "--- empty\n+++ new\n@@ -0,0 +1,1 @@\n+only\n"));
}

fn main() {
    test_otp();
    test_heap();
    test_mime();
    test_diff();
    print("wave3_otp_heap_mime_diff ok");
}
