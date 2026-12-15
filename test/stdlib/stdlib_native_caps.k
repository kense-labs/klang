import std;
import os;
import time;
import sync;
import sys;
import crypto;
import crypto.sha256;
import compress.gzip;
import hex;

fn test_sha256() {
    // FIPS 180-4 vectors via both crypto:: and sha256:: namespaces
    var h0: u8[>..] = [];
    sha256::hex_digest("", h0);
    assert(h0[..] == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");

    var h1: u8[>..] = [];
    sha256::hex_digest("abc", h1);
    assert(h1[..] == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");

    // Multi-block streaming update across unaligned chunk boundaries
    var st = sha256::init();
    var chunk: u8[>..] = [];
    for i in 1000 { chunk.push('a'); }
    for r in 1000 { sha256::update(st, chunk[..]); }
    let d = sha256::final(st);
    var h2: u8[>..] = [];
    hex::encode(h2, d[..]);
    assert(h2[..] == "cdc76e5c9914fb9281a1c7e284d73e67f1809a48a497200e046d39ccc7112cd0");
    print("sha256: ok");
}

fn test_gzip() {
    // Empty input roundtrip
    var gz0: u8[>..] = [];
    assert(gzip::compress("", 6, gz0));
    var out0: u8[>..] = [];
    assert(gzip::decompress(gz0[..], 1024, out0) == 0);
    assert(out0.len == 0);

    // Repetitive text across levels 0, 1, 6, 9
    var src: u8[>..] = [];
    for i in 500 {
        src.append("The quick brown fox jumps over the lazy dog 0123456789! ");
    }
    var levels: i32[4] = [0, 1, 6, 9];
    for li in 4 {
        var gz: u8[>..] = [];
        assert(gzip::compress(src[..], levels[li], gz));
        if levels[li] > 0 { assert(gz.len < src.len / 10); }
        var dec: u8[>..] = [];
        let n = gzip::decompress(gz[..], src.len + 16, dec);
        assert(n == src.len);
        assert(dec[..] == src[..]);
    }

    // Zip-bomb cap enforcement: max_output smaller than uncompressed size must fail
    var gz_big: u8[>..] = [];
    assert(gzip::compress(src[..], 6, gz_big));
    var capped: u8[>..] = [];
    assert(gzip::decompress(gz_big[..], 100, capped) == -1);
    assert(capped.len == 0);

    // Trailing unconsumed garbage rejection
    var gz_bad: u8[>..] = [];
    gz_bad.append(gz_big[..]);
    gz_bad.push(0x42);
    var dec_bad: u8[>..] = [];
    assert(gzip::decompress(gz_bad[..], src.len + 64, dec_bad) == -1);

    // Corrupted CRC rejection
    var gz_crc: u8[>..] = [];
    gz_crc.append(gz_big[..]);
    gz_crc[gz_crc.len - 6] ^= 0xff;
    var dec_crc: u8[>..] = [];
    assert(gzip::decompress(gz_crc[..], src.len + 64, dec_crc) == -1);

    print("gzip: ok");
}

fn test_time_and_sync() {
    let t0 = time::monotonic_ns();
    sleep_ms(5);
    let t1 = time::monotonic_ns();
    assert(t1 > t0);
    assert(t1 - t0 >= 1000000);

    var ai = sync::atomic_i64_new(10);
    assert(sync::atomic_i64_load(ai) == 10);
    assert(sync::atomic_i64_fetch_add(ai, 5) == 10);
    assert(sync::atomic_i64_load(ai) == 15);
    assert(!sync::atomic_i64_cas(ai, 14, 20));
    assert(sync::atomic_i64_cas(ai, 15, 42));
    assert(sync::atomic_i64_load(ai) == 42);
    sync::atomic_i64_store(ai, 99);
    assert(sync::atomic_i64_load(ai) == 99);
    sync::atomic_i64_free(ai);

    var ab = sync::atomic_bool_new(false);
    assert(!sync::atomic_bool_load(ab));
    assert(sync::atomic_bool_cas(ab, false, true));
    assert(sync::atomic_bool_load(ab));
    sync::atomic_bool_free(ab);

    var hos: u8[>..] = [];
    let is_win = host_os(hos) && hos[..] == "windows";

    var tok = sync::cancel_token_new();
    assert(sync::cancel_token_valid(tok));
    assert(!sync::cancel_token_is_canceled(tok));
    if !is_win { assert(sync::cancel_token_poll_fd(tok) > 0); }
    var tok2 = sync::cancel_token_clone(tok);
    sync::cancel_token_cancel(tok);
    assert(sync::cancel_token_is_canceled(tok2));
    sync::cancel_token_mark_done(tok2);
    assert(sync::cancel_token_wait_done(tok, 1000));
    sync::cancel_token_release(tok2);
    sync::cancel_token_release(tok);

    print("time_sync: ok");
}

fn dir_bytes_safe(root: const u8[:], max_depth: i32) -> i64 {
    let rst, rok = os::lstat(root);
    if !rok || rst.kind == 3 { return 0; }
    if rst.kind == 1 { return rst.size; }
    if rst.kind != 2 { return 0; }
    var buf:    u8[>..]  = [];
    var starts: i64[>..] = [];
    var lens:   i64[>..] = [];
    var depths: i32[>..] = [];
    starts.push(0);
    lens.push(root.len);
    depths.push(0);
    buf.append(root);
    var total:   i64               = 0;
    var cur:     u8[>..]           = [];
    var entries: os::DirEntry[>..] = [];
    while starts.len > 0 {
        let top = starts.len - 1;
        let s = starts[top];
        let n = lens[top];
        let d = depths[top];
        starts.pop();
        lens.pop();
        depths.pop();
        cur.clear();
        cur.append(buf[s..s + n]);
        buf.resize(s);
        if d > max_depth { continue; }
        entries.clear();
        if !os::read_dir(cur[..], entries) { continue; }
        for i in entries.len {
            let child = str(cur[..], "/", entries[i].name[..]);
            let cst, cok = os::lstat(child[..]);
            if !cok || cst.kind == 3 { continue; } // never follow symlinks
            if cst.kind == 1 {
                total += cst.size;
            } else if cst.kind == 2 && d < max_depth {
                starts.push(buf.len);
                lens.push(child.len);
                depths.push(d + 1);
                buf.append(child[..]);
            }
        }
    }
    return total;
}

fn test_sys_and_symlink_safety() {
    var rel: u8[>..] = [];
    assert(os::uname_release(rel) && rel.len > 0);
    assert(os::cpu_count() >= 1);
    assert(os::mem_total_bytes() > 0);
    assert(os::mem_available_bytes() >= 0);
    let ds, ok_ds = os::disk_stats(".");
    assert(ok_ds && ds.total_bytes > 0);
    var uid: u8[>..] = [];
    let _ = os::host_uuid(uid);
    let _ = sys::apple_gpu_wired_limit_mb();

    // Symlink escape guard test: symlink inside dir pointing to a large outside file must NOT be counted
    var tmp: u8[>..] = [];
    assert(os::create_temp_dir("k_caps_", tmp));
    let inner = str(tmp[..], "/inner");
    let outer = str(tmp[..], "/outer.bin");
    assert(os::make_dir(inner[..]));
    var big: u8[>..] = [];
    big.resize(8192, 'X');
    assert(os::write_file(outer[..], big[..]));
    assert(os::write_file(str(inner[..], "/real.txt")[..], "hello12345"));
    var hos: u8[>..] = [];
    let is_win = host_os(hos) && hos[..] == "windows";
    if !is_win {
        assert(symlink(outer[..], str(inner[..], "/escape_link")[..]));
        assert(symlink(tmp[..], str(inner[..], "/loop_link")[..]));

        let lst, lok = os::lstat(str(inner[..], "/escape_link")[..]);
        assert(lok && lst.kind == 3);
    }
    let bytes = dir_bytes_safe(inner[..], 16);
    assert(bytes == 10);
    let _ = os::remove_dir_all(tmp[..]);
    print("sys_fs: ok");
}

fn main() {
    test_sha256();
    test_gzip();
    test_time_and_sync();
    test_sys_and_symlink_safety();
}
