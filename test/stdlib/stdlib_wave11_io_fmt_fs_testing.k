import std;
import os;
import path;
import io;
import fmt;
import fs;
import testing;

fn test_io() {
    let data = "alpha\r\nbeta\ngamma,delta";
    var r = io::reader_new(data);
    assert(io::reader_remaining(r) == data.len && !io::reader_eof(r));

    let pk, ok_pk = io::reader_peek_byte(r, data);
    assert(ok_pk && pk == 'a');
    let rb, ok_rb = io::reader_read_byte(r, data);
    assert(ok_rb && rb == 'a');

    // Seek SET / CUR / END + invalid whence & out-of-bounds rejection
    let p0, ok0 = io::reader_seek(r, 0, io::SEEK_SET);
    assert(ok0 && p0 == 0);
    let p1, ok1 = io::reader_seek(r, 2, io::SEEK_CUR);
    assert(ok1 && p1 == 2);
    let p2, ok2 = io::reader_seek(r, -5, io::SEEK_END);
    assert(ok2 && p2 == data.len - 5);
    let _, bad_w = io::reader_seek(r, 0, 99);
    assert(!bad_w);
    let _, bad_lo = io::reader_seek(r, -1, io::SEEK_SET);
    assert(!bad_lo);
    let _, bad_hi = io::reader_seek(r, 100, io::SEEK_END);
    assert(!bad_hi);
    let _, ok_rst = io::reader_seek(r, 0, io::SEEK_SET);
    assert(ok_rst);

    // read_line (CRLF + LF) & read_until & read_exact & read & EOF paths
    var line: u8[>..] = [];
    assert(io::reader_read_line(r, data, line) && line[..] == "alpha");
    line.clear();
    assert(io::reader_read_line(r, data, line) && line[..] == "beta");
    var tok: u8[>..] = [];
    assert(io::reader_read_until(r, data, ',', tok) && tok[..] == "gamma,");
    var ex: u8[>..] = [];
    assert(io::reader_read_exact(r, data, ex, 5) && ex[..] == "delta");
    assert(!io::reader_read_exact(r, data, ex, 1));
    assert(io::reader_eof(r) && io::reader_remaining(r) == 0);
    let _, eof_pk = io::reader_peek_byte(r, data);
    let _, eof_rb = io::reader_read_byte(r, data);
    assert(!eof_pk && !eof_rb);
    assert(!io::reader_read_until(r, data, ',', tok));
    assert(!io::reader_read_line(r, data, line));
    assert(io::reader_read(r, data, ex, 4) == 0);

    // LimitReader
    var lr_neg = io::limit_reader_new("abcdef", -1);
    var lout: u8[>..] = [];
    assert(io::limit_reader_read(lr_neg, "abcdef", lout, 4) == 0);
    var lr = io::limit_reader_new("abcdef", 4);
    assert(io::limit_reader_read(lr, "abcdef", lout, 2) == 2);
    assert(io::limit_reader_read(lr, "abcdef", lout, 10) == 2);
    assert(io::limit_reader_read(lr, "abcdef", lout, 10) == 0);
    assert(lout[..] == "abcd");

    // BufWriter (small flush cap, large direct write, byte flush, write_line, empty write)
    var sink: u8[>..] = [];
    var wdef = io::writer_new(0);
    assert(wdef.flush_cap == 4096);
    var w = io::writer_new(8);
    assert(io::writer_write(w, "", sink) == 0);
    assert(io::writer_write(w, "hi", sink) == 2 && io::writer_buffered(w) == 2);
    assert(io::writer_write(w, "0123456789", sink) == 10 && sink[..] == "hi0123456789");
    io::writer_write_line(w, "abc", sink);
    for _ in 5 { io::writer_write_byte(w, 'x', sink); }
    let _ = io::writer_flush(w, sink);
    assert(sink[..] == "hi0123456789abc\nxxxxx" && w.total_written == sink.len);

    // LineScanner (chunked CRLF, trailing line without LF, max_token overflow)
    var sc_def = io::scanner_new('\n', 0);
    assert(sc_def.max_token == 65536);
    var sc = io::scanner_new('\n', 8);
    var out: u8[>..] = [];
    assert(io::scanner_feed(sc, "one\r"));
    assert(!io::scanner_next(sc, out));
    assert(io::scanner_feed(sc, "\ntwo\nlast"));
    assert(io::scanner_next(sc, out) && out[..] == "one");
    assert(io::scanner_next(sc, out) && out[..] == "two");
    assert(!io::scanner_next(sc, out));
    assert(io::scanner_finish(sc, out) && out[..] == "last");
    assert(!io::scanner_finish(sc, out));

    // Scanner overflow cases: without delim, with delim, and at finish
    var sc_o1 = io::scanner_new('\n', 4);
    assert(io::scanner_feed(sc_o1, "12345"));
    assert(!io::scanner_next(sc_o1, out) && sc_o1.overflow);
    assert(!io::scanner_feed(sc_o1, "x") && !io::scanner_next(sc_o1, out));
    var sc_o2 = io::scanner_new('\n', 4);
    assert(io::scanner_feed(sc_o2, "12345\n"));
    assert(!io::scanner_next(sc_o2, out) && sc_o2.overflow);
    var sc_o3 = io::scanner_new('\n', 4);
    assert(io::scanner_feed(sc_o3, "12345"));
    assert(!io::scanner_finish(sc_o3, out) && sc_o3.overflow);

    // copy_file_chunked
    var tmp: u8[>..] = [];
    assert(os::create_temp_dir("k_io_", tmp));
    let f1 = str(tmp[..], "/src.bin");
    let f2 = str(tmp[..], "/dst.bin");
    assert(os::write_file(f1[..], "chunked-stream-payload-1234567890"));
    let ncp, okcp = io::copy_file_chunked(f1[..], f2[..], 7);
    assert(okcp && ncp == 33);
    var read_back: u8[>..] = [];
    assert(os::read_file(f2[..], read_back) && read_back[..] == "chunked-stream-payload-1234567890");
    let _, bad_src = io::copy_file_chunked(str(tmp[..], "/missing")[..], f2[..], 0);
    assert(!bad_src);
    let _, bad_dst = io::copy_file_chunked(f1[..], str(tmp[..], "/no_dir/x")[..], 8);
    assert(!bad_dst);
    let _ = os::remove_dir_all(tmp[..]);
    print("io: ok");
}

fn test_fmt() {
    // parse_i64_base: decimal, signs, base 0 (0x/0b/0o), base 36, INT64_MAX, INT64_MIN, overflow & errors
    let v1, ok1 = fmt::parse_i64_base("+42", 10);
    assert(ok1 && v1 == 42);
    let v2, ok2 = fmt::parse_i64_base("-9223372036854775808", 10);
    assert(ok2 && v2 == (-fmt::I64_MAX) - 1);
    let v3, ok3 = fmt::parse_i64_base("9223372036854775807", 10);
    assert(ok3 && v3 == fmt::I64_MAX);
    let _, ov_pos = fmt::parse_i64_base("9223372036854775808", 10);
    let _, ov_neg = fmt::parse_i64_base("-9223372036854775809", 10);
    assert(!ov_pos && !ov_neg);
    let vx, okx = fmt::parse_i64_base("0xFF", 0);
    let vb, okb = fmt::parse_i64_base("0b1010", 0);
    let vo, oko = fmt::parse_i64_base("0o755", 0);
    let v36, ok36 = fmt::parse_i64_base("Zz", 36);
    assert(okx && vx == 255 && okb && vb == 10 && oko && vo == 493 && ok36 && v36 == 35 * 36 + 35);
    let _, bad_e = fmt::parse_i64_base("", 10);
    let _, bad_b = fmt::parse_i64_base("1", 37);
    let _, bad_s = fmt::parse_i64_base("-", 10);
    let _, bad_p = fmt::parse_i64_base("0x", 0);
    let _, bad_d = fmt::parse_i64_base("12g", 16);
    assert(!bad_e && !bad_b && !bad_s && !bad_p && !bad_d);

    // parse_u64_base
    let u1, oku1 = fmt::parse_u64_base("+18446744073709551615", 10);
    assert(oku1 && u1 == 18446744073709551615);
    let _, uov = fmt::parse_u64_base("18446744073709551616", 10);
    let ux, okux = fmt::parse_u64_base("0X10", 0);
    let ub, okub = fmt::parse_u64_base("0B11", 0);
    let uo, okuo = fmt::parse_u64_base("0O10", 0);
    assert(!uov && okux && ux == 16 && okub && ub == 3 && okuo && uo == 8);
    let _, ub1 = fmt::parse_u64_base("", 10);
    let _, ub2 = fmt::parse_u64_base("+", 10);
    let _, ub3 = fmt::parse_u64_base("0x", 0);
    let _, ub4 = fmt::parse_u64_base("9", 8);
    assert(!ub1 && !ub2 && !ub3 && !ub4);

    // parse_f64
    let f1, okf1 = fmt::parse_f64("-12.5e+2");
    let f2, okf2 = fmt::parse_f64("+3.25E-1");
    assert(okf1 && f1 == -1250.0 && okf2 && f2 == 0.325);
    let _, bf1 = fmt::parse_f64("");
    let _, bf2 = fmt::parse_f64("-");
    let _, bf3 = fmt::parse_f64(".");
    let _, bf4 = fmt::parse_f64("1e");
    let _, bf5 = fmt::parse_f64("1e9999");
    let _, bf6 = fmt::parse_f64("1.2x");
    assert(!bf1 && !bf2 && !bf3 && !bf4 && !bf5 && !bf6);

    // parse_bool
    let b_t, ok_bt = fmt::parse_bool("yes");
    let b_f, ok_bf = fmt::parse_bool("off");
    let _, ok_bb = fmt::parse_bool("maybe");
    assert(ok_bt && b_t && ok_bf && !b_f && !ok_bb);

    // Padding, grouping, fixed float, human bytes
    var buf: u8[>..] = [];
    fmt::pad_left("42", 5, '0', buf);
    assert(buf[..] == "00042");
    buf.clear();
    fmt::pad_right("hi", 5, '.', buf);
    assert(buf[..] == "hi...");
    buf.clear();
    fmt::center("ok", 6, '-', buf);
    assert(buf[..] == "--ok--");
    buf.clear();
    fmt::center("long", 2, '-', buf);
    assert(buf[..] == "long");
    buf.clear();
    fmt::format_int_grouped(-1234567, ',', buf);
    assert(buf[..] == "-1,234,567");
    buf.clear();
    fmt::format_float_fixed(-3.14159, 2, buf);
    assert(buf[..] == "-3.14");
    buf.clear();
    fmt::format_float_fixed(7.4, -1, buf);
    assert(buf[..] == "7");
    buf.clear();
    fmt::format_float_fixed(1.0, 20, buf);
    assert(buf[..] == "1.000000000000");

    buf.clear(); fmt::format_bytes_human(-512, buf); assert(buf[..] == "-512 B");
    buf.clear(); fmt::format_bytes_human(1536, buf); assert(buf[..] == "1.50 KiB");
    buf.clear(); fmt::format_bytes_human(2 * 1048576, buf); assert(buf[..] == "2.00 MiB");
    buf.clear(); fmt::format_bytes_human(3 * 1073741824, buf); assert(buf[..] == "3.00 GiB");
    buf.clear(); fmt::format_bytes_human(2 * 1099511627776, buf); assert(buf[..] == "2.00 TiB");

    // Template formatting
    var a = fmt::Args { .. };
    fmt::args_str(a, "K");
    fmt::args_i64(a, 42);
    fmt::args_u64(a, 255, 16);
    fmt::args_f64(a, 1.5, 2);
    fmt::args_bool(a, true);
    fmt::args_bool(a, false);
    buf.clear();
    assert(fmt::format("{{}} lang={} n={:04} hex={:>4} f={:^6} b={:*<5} b2={5} }}", a, buf));
    assert(buf[..] == "{} lang=K n=0042 hex=  ff f= 1.50  b=true* b2=false }");
    // Malformed format errors
    assert(!fmt::format("{unclosed", a, buf));
    assert(!fmt::format("{bad}", a, buf));
    assert(!fmt::format("{99}", a, buf));
    assert(!fmt::format("lone}", a, buf));
    print("fmt: ok");
}

fn test_fs() {
    var tmp: u8[>..] = [];
    assert(os::create_temp_dir("k_fs_", tmp));
    let sub = str(tmp[..], "/sub");
    let deep = str(tmp[..], "/sub/deep");
    assert(os::make_dir_all(deep[..]));
    assert(os::write_file(str(tmp[..], "/b.txt")[..], "12345"));
    assert(os::write_file(str(tmp[..], "/a.k")[..], "fn main() {}"));
    assert(os::write_file(str(sub[..], "/c.k")[..], "hello"));
    assert(os::write_file(str(deep[..], "/d.txt")[..], "world!!"));

    // walk_dir (deterministic sorted order)
    var wr = fs::WalkResult { .. };
    assert(fs::walk_dir(tmp[..], 8, wr));
    assert(wr.entries.len == 6);
    assert(fs::walk_name(wr, 0) == "a.k");
    assert(fs::walk_name(wr, 1) == "b.txt");
    assert(fs::walk_name(wr, 2) == "sub");
    assert(!fs::walk_dir(str(tmp[..], "/missing")[..], 8, wr));

    // glob_walk (basename pattern and relative-path pattern)
    var gw = fs::WalkResult { .. };
    assert(fs::glob_walk(tmp[..], "*.k", 8, gw) && gw.entries.len == 2);
    assert(fs::walk_rel(gw, 0) == "a.k" && fs::walk_rel(gw, 1) == "sub/c.k");
    assert(fs::glob_walk(tmp[..], "sub/*.k", 8, gw) && gw.entries.len == 1 && fs::walk_rel(gw, 0) == "sub/c.k");
    assert(!fs::glob_walk(str(tmp[..], "/missing")[..], "*.k", 8, gw));

    // dir_size_bytes (dir, single file, missing)
    let sz, oksz = fs::dir_size_bytes(tmp[..]);
    assert(oksz && sz == 5 + 12 + 5 + 7);
    let fsz, okfsz = fs::dir_size_bytes(str(tmp[..], "/b.txt")[..]);
    assert(okfsz && fsz == 5);
    let _, badsz = fs::dir_size_bytes(str(tmp[..], "/missing")[..]);
    assert(!badsz);

    // copy_tree
    let dst = str(tmp[..], "_copy");
    assert(fs::copy_tree(tmp[..], dst[..]));
    let csz, okcsz = fs::dir_size_bytes(dst[..]);
    assert(okcsz && csz == sz);
    assert(!fs::copy_tree(str(tmp[..], "/missing")[..], dst[..]));

    // find_up (normalized via path::join for Windows & POSIX compatibility)
    var found:  u8[>..] = [];
    var want_a: u8[>..] = [];
    path::join(tmp[..], "a.k", want_a);
    assert(fs::find_up(deep[..], "a.k", found) && found[..] == want_a[..]);
    assert(!fs::find_up(deep[..], "definitely_not_here_xyz_999", found));
    assert(!fs::find_up("", "a.k", found));

    // temp_file
    var tf: u8[>..] = [];
    assert(fs::temp_file("k_tf_", ".tmp", tf) && os::file_exists(tf[..]));
    let _ = os::delete_file(tf[..]);

    let _ = os::remove_dir_all(dst[..]);
    let _ = os::remove_dir_all(tmp[..]);
    print("fs: ok");
}

fn test_testing() {
    var s = testing::Suite { .. };
    testing::suite_init(s, "demo");
    assert(testing::expect(s, true, "t1"));
    assert(!testing::expect(s, false, "t2"));
    assert(testing::expect_eq_i64(s, 10, 10, "i1"));
    assert(!testing::expect_eq_i64(s, 10, 11, "i2"));
    assert(testing::expect_eq_u64(s, 5, 5, "u1"));
    assert(!testing::expect_eq_u64(s, 5, 6, "u2"));
    assert(testing::expect_eq_f64(s, 1.001, 1.000, 0.01, "f1"));
    assert(!testing::expect_eq_f64(s, 1.0, 2.0, 0.01, "f2"));
    assert(testing::expect_eq_str(s, "abc", "abc", "s1"));
    assert(!testing::expect_eq_str(s, "abx", "aby", "s2"));
    assert(testing::expect_contains(s, "hello world", "", "c0"));
    assert(testing::expect_contains(s, "hello world", "world", "c1"));
    assert(!testing::expect_contains(s, "hello world", "xyz", "c2"));
    assert(!testing::all_passed(s) && s.passed == 7 && s.failed == 6);
    var sum: u8[>..] = [];
    testing::format_summary(s, sum);
    assert(sum.len > 40);

    var empty_samples: i64[0] = [];
    let _, bad_b = testing::bench_compute(empty_samples[..], 0);
    assert(!bad_b);
    let samples: i64[5] = [500, 100, 300, 200, 400];
    let br, ok_b = testing::bench_compute(samples[..], 1024);
    assert(ok_b && br.min_ns == 100 && br.max_ns == 500 && br.p50_ns == 300 && br.mb_per_sec > 0.0);
    var bout: u8[>..] = [];
    testing::bench_format("sha256_1k", br, bout);
    assert(bout.len > 30);
    let zeros: i64[2] = [-5, 0];
    let br0, ok0 = testing::bench_compute(zeros[..], 0);
    assert(ok0 && br0.ops_per_sec == 0.0);

    // Deterministic M4 testing primitives: Tape, FakeClock, MemFs, CaptureConsole
    let t0 = testing::tape_from_seed(0);
    assert(t0.state != 0);
    let _ = unsetenv("K_TEST_SEED");
    assert(testing::tape_seed_from_env(17) == 17);
    let _ = setenv("K_TEST_SEED", "42x");
    assert(testing::tape_seed_from_env(17) == 42);
    let _ = setenv("K_TEST_SEED", "abc");
    assert(testing::tape_seed_from_env(17) == 17);
    let _ = unsetenv("K_TEST_SEED");
    var t = testing::tape_default(99);
    assert(testing::tape_step_u64(0) != 0);
    let u = testing::tape_pick_u64(t, 100);
    assert(u < 100);
    let rv = testing::tape_pick_i64(t, -10, 10);
    assert(rv >= -10 && rv <= 10);
    let _ = testing::tape_pick_bool(t);
    var rnd_bytes: u8[>..] = [];
    testing::tape_fill_bytes(t, rnd_bytes, 0);
    testing::tape_fill_bytes(t, rnd_bytes, 8);
    assert(rnd_bytes.len == 8);

    var clk = testing::FakeClock { now_ns: 100 };
    assert(testing::fake_clock_advance(clk, 0) == 100);
    assert(testing::fake_clock_advance(clk, 50) == 150);
    testing::fake_clock_sleep_ms(clk, 0);
    testing::fake_clock_sleep_ms(clk, 2);
    assert(testing::fake_clock_now_ns(clk) == 2000150);

    var mfs = testing::MemFs { .. };
    assert(!testing::memfs_exists(mfs, "/a"));
    var mbuf: u8[>..] = [];
    assert(!testing::memfs_read_text(mfs, "/a", mbuf));
    assert(testing::memfs_write_text(mfs, "/a", "hello"));
    assert(testing::memfs_exists(mfs, "/a"));
    assert(testing::memfs_write_text(mfs, "/a", "hi"));
    assert(testing::memfs_write_text(mfs, "/a", "hello world!"));
    assert(testing::memfs_read_text(mfs, "/a", mbuf) && mbuf[..] == "hello world!");

    var cc = testing::CaptureConsole { .. };
    testing::capture_console_write(cc, "out");
    testing::capture_console_write_err(cc, "err");
    assert(cc.stdout_buf[..] == "out" && cc.stderr_buf[..] == "err");

    print("testing: ok");
}

fn main() {
    test_io();
    test_fmt();
    test_fs();
    test_testing();
}
