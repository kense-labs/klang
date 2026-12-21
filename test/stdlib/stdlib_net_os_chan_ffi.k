// Comprehensive stdlib coverage test for net, os, channel, ffi, tensor, json, and std.
import std;
import os;
import net;
import channel;
import ffi;
import tensor;
import json;

struct VarMsg {
    body: u8[..],
}

async fn net_async_echo(listener: i64) -> bool {
    let srv = await net::accept_async(listener, 2000);
    if srv <= 0 { return false; }
    var buf: u8[>..] = [];
    let n = await net::read_async(srv, buf, 64, 2000);
    if n <= 0 || buf != "async-ping" {
        net::close(srv);
        return false;
    }
    let w = await net::write_async(srv, "async-pong", 2000);
    net::shutdown_write(srv);
    net::close(srv);
    return w == 10;
}

async fn net_async_client(port: i32) -> bool {
    let cli = await net::connect_tcp_async("127.0.0.1", port, 2000);
    if cli <= 0 { return false; }
    let w0 = await net::write_async(cli, "", 500);
    if w0 != 0 { net::close(cli); return false; }
    let w = await net::write_async(cli, "async-ping", 2000);
    if w != 10 { net::close(cli); return false; }
    var buf: u8[>..] = [];
    let r0 = await net::read_async(cli, buf, 0, 500);
    if r0 != 0 { net::close(cli); return false; }
    let n = await net::read_async(cli, buf, 64, 2000);
    net::close(cli);
    return n == 10 && buf == "async-pong";
}

async fn chan_producer(ch: channel::ByteChannel, typed: channel::Channel<i64>,
                       var_ch: channel::Channel<VarMsg>) -> bool {
    let _ = await delay_ms(2);
    let ok1 = await channel::send_async(ch, "chunk1");
    let _ = await delay_ms(2);
    let ok2 = await channel::send_async(ch, "chunk2");
    let _ = await delay_ms(2);
    channel::close(ch);
    let _ = await delay_ms(2);
    let tok = await channel::send_async<i64>(typed, 77);
    let _ = await delay_ms(2);
    channel::close<i64>(typed);
    let _ = await delay_ms(2);
    let vok = await channel::send_async<VarMsg>(var_ch, VarMsg { body: "var-item" });
    let _ = await delay_ms(2);
    channel::close<VarMsg>(var_ch);
    return ok1 && ok2 && tok && vok;
}

async fn chan_consumer(ch: channel::ByteChannel, typed: channel::Channel<i64>,
                       var_ch: channel::Channel<VarMsg>) -> bool {
    var b1: u8[>..] = [];
    let got1 = await channel::recv_async(ch, b1);
    let b2, got2 = await channel::recv_async(ch);
    var b3: u8[>..] = [];
    let got3 = await channel::recv_async(ch, b3);
    let b4, got4 = await channel::recv_async(ch);

    let tv, tok = await channel::recv_async<i64>(typed);
    let tv2, tok2 = await channel::recv_async<i64>(typed);

    let vr1 = await channel::recv_any_async<VarMsg>(var_ch);
    var v1_ok = false;
    match vr1 {
        Value v => { v1_ok = v.item.body == "var-item"; },
        Empty => {},
        Closed => {},
    }
    let vr2 = await channel::recv_any_async<VarMsg>(var_ch);
    var v2_closed = false;
    match vr2 {
        Value _ => {},
        Empty => {},
        Closed => { v2_closed = true; },
    }
    return got1 && b1 == "chunk1" && got2 && b2 == "chunk2" && !got3 && !got4 &&
           tok && tv == 77 && !tok2 && tv2 == 0 && v1_ok && v2_closed;
}

async fn close_bridges_soon(b1: ffi::CallbackBridge, b2: ffi::CallbackBridge) {
    let _ = await delay_ms(10);
    ffi::close_callback_bridge(b1);
    ffi::close_callback_bridge(b2);
}

async fn test_net_and_channel() -> bool {
    // 1. Synchronous TCP loopback + outbound_ip + error paths
    var ip: u8[>..] = [];
    assert(net::outbound_ip(ip) && ip.len > 0);
    assert(net::connect_unix("/nonexistent/k_unix_test.sock") < 0);
    assert(net::connect_pipe("/nonexistent/k_pipe_test.sock", 10) < 0);

    let l = net::listen_tcp("127.0.0.1", 0);
    assert(l > 0);
    let port = net::local_port(l);
    assert(port > 0);
    // Non-blocking accept timeout -> 0
    assert(net::accept(l, 5) == 0);

    let c = net::connect_tcp("127.0.0.1", port, 2000);
    assert(c > 0);
    let s = net::accept(l, 2000);
    assert(s > 0);
    assert(net::set_timeout(s, 500, 500));
    assert(net::poll_read(s, 5) == 0);
    assert(net::write_all(c, "hello-sync"));
    assert(net::poll_read(s, 500) == 1);
    var sbuf: u8[>..] = [];
    let rn = net::read(s, sbuf, 64);
    assert(rn == 10 && sbuf == "hello-sync");
    assert(net::write(s, "ok") == 2);
    assert(net::shutdown_write(s));
    var cbuf: u8[>..] = [];
    assert(net::read(c, cbuf, 64) == 2 && cbuf == "ok");
    assert(net::read(c, cbuf, 64) == 0);
    net::close(c);
    net::close(s);

    // 2. Async TCP echo + error/timeout branches
    var bad_buf: u8[>..] = [];
    assert(await net::read_async(-1, bad_buf, 8, 10) == -1);
    assert(await net::write_async(-1, "x", 10) == -1);
    let t_srv = net_async_echo(l);
    let t_cli = net_async_client(port);
    let srv_ok, cli_ok = await task_join(t_srv, t_cli);
    assert(srv_ok && cli_ok);
    // Accept timeout via async
    assert(await net::accept_async(l, 10) == 0);
    net::close(l);

    // 3. Channels: sync + async (ByteChannel, Channel<i64>, Channel<u8[>..]>)
    let bch = channel::open_bytes(2, 1024);
    assert(channel::capacity(bch) == 2 && channel::len(bch) == 0 && !channel::is_closed(bch));
    assert(channel::try_send(bch, "a") == 1);
    assert(channel::len(bch) == 1);
    var out_b: u8[>..] = [];
    assert(channel::try_recv(bch, out_b) == 1 && out_b == "a");
    assert(channel::try_recv(bch, out_b) == 0);

    let tch = channel::open<i64>(2);
    assert(channel::capacity<i64>(tch) == 2 && channel::len<i64>(tch) == 0 && !channel::is_closed<i64>(tch));
    assert(channel::try_send<i64>(tch, 123) == 1);
    let tv0, ts0 = channel::try_recv<i64>(tch);
    assert(ts0 == 1 && tv0 == 123);
    let tv_empty, ts_empty = channel::try_recv<i64>(tch);
    assert(ts_empty == 0 && tv_empty == 0);

    let vch = channel::open<VarMsg>(2);
    let r_empty = channel::try_recv_any<VarMsg>(vch);
    match r_empty {
        Empty => {},
        _ => { assert(false); },
    }
    assert(channel::try_send<VarMsg>(vch, VarMsg { body: "hi" }) == 1);
    let r_val = channel::try_recv_any<VarMsg>(vch);
    match r_val {
        Value v => { assert(v.item.body == "hi"); },
        _ => { assert(false); },
    }

    let c_ok, p_ok = await task_join(chan_consumer(bch, tch, vch), chan_producer(bch, tch, vch));
    assert(p_ok && c_ok);
    assert(channel::is_closed(bch) && channel::is_closed<i64>(tch));
    let r_closed = channel::try_recv_any<VarMsg>(vch);
    match r_closed {
        Closed => {},
        _ => { assert(false); },
    }
    channel::release(bch);
    channel::release<i64>(tch);
    channel::release<VarMsg>(vch);

    // 4. FFI null safety, callback gates, callback bridge (sync + async)
    let empty_cs = ffi::cstr(0);
    let empty_bs = ffi::bytes(0, 4);
    assert(empty_cs.len == 0 && empty_bs.len == 0);
    ffi::bind_callback_thread();
    assert(ffi::is_callback_owner_thread());
    assert(ffi::callback_host_api() != 0);

    let g1 = ffi::open_nonreentrant_gate();
    assert(ffi::enter_callback(g1) == ffi::CB_OK);
    assert(ffi::callback_depth(g1) == 1);
    assert(ffi::enter_callback(g1) == ffi::CB_ERR_REENTRANT);
    assert(ffi::callback_rejected_reentry(g1) == 1);
    assert(ffi::callback_rejected_thread(g1) == 0);
    ffi::leave_callback(g1);
    let g1_id = ffi::callback_gate_id(g1);
    assert(ffi::enter_callback_id(g1_id) == ffi::CB_OK);
    ffi::leave_callback_id(g1_id);
    ffi::close_callback_gate(g1);

    let g2 = ffi::open_reentrant_gate(2);
    assert(ffi::enter_callback(g2) == ffi::CB_OK);
    assert(ffi::enter_callback(g2) == ffi::CB_OK);
    assert(ffi::enter_callback(g2) == ffi::CB_ERR_DEPTH_LIMIT);
    ffi::leave_callback(g2);
    ffi::leave_callback(g2);
    ffi::close_callback_gate(g2);

    let br = ffi::open_callback_bridge(4);
    var br_out: u8[>..] = [];
    let t0, st0 = ffi::try_recv_callback(br, br_out);
    assert(t0 == 0 && st0 == 0);
    // Parked recv_callback_async wakes cleanly on close (both overloads)
    let br2 = ffi::open_callback_bridge(4);
    var br2_out: u8[>..] = [];
    var pk1_ok = true;
    var pk2_ok = true;
    task_scope(
        ffi::recv_callback_async(br, br_out),
        ffi::recv_callback_async(br2),
        close_bridges_soon(br, br2),
    ) { scope =>
        let _, o1 = scope.join(0);
        let _, _, o2 = scope.join(1);
        scope.join(2);
        pk1_ok = o1;
        pk2_ok = o2;
    }
    assert(!pk1_ok && !pk2_ok);
    let t1, ok1 = await ffi::recv_callback_async(br, br_out);
    assert(t1 == 0 && !ok1);
    let t2, b_own, ok2 = await ffi::recv_callback_async(br);
    assert(t2 == 0 && b_own.len == 0 && !ok2);
    ffi::release_callback_bridge(br);
    ffi::release_callback_bridge(br2);

    // 5. Async os helpers: delay_ms, write_file_async, write_file_atomic_async, read_file_async, spawn_async
    assert(await delay_ms(1) == 0);
    var td: u8[>..] = [];
    assert(temp_dir(td) && td.len > 0);
    var fpath: u8[>..] = [];
    fpath.append(td);
    fpath.append("/k_cov_std_async_");
    format(fpath, getpid());
    fpath.append(".tmp");
    assert(await write_file_async(fpath, "alpha"));
    assert(await write_file_atomic_async(fpath, "beta"));
    var rdata: u8[>..] = [];
    assert(await read_file_async(fpath, rdata) && rdata == "beta");
    var miss_path: u8[>..] = [];
    miss_path.append(fpath);
    miss_path.append(".missing");
    assert(!await read_file_async(miss_path, rdata));
    assert(delete_file(fpath));

    return true;
}

fn test_os_extended() {
    var orig_cwd: u8[>..] = [];
    assert(cwd(orig_cwd) && orig_cwd.len > 0);
    var td: u8[>..] = [];
    assert(temp_dir(td) && td.len > 0);

    var work: u8[>..] = [];
    work.append(td);
    work.append("/k_cov_os_ext_");
    format(work, getpid());
    assert(make_dir(work));
    assert(chdir(work));
    assert(chdir(orig_cwd));

    var f1: u8[>..] = [];
    f1.append(work); f1.append("/a.txt");
    var l1: u8[>..] = [];
    l1.append(work); l1.append("/a.link");
    assert(write_file(f1, "hello"));
    assert(chmod(f1, 420)); // 0644
    assert(utimes(f1, 1700000000));
    assert(stat_kind(f1, true) == 1);
    assert(stat_mode(f1, true) > 0);
    assert(stat_size(f1, true) == 5);
    assert(stat_mtime(f1, true) == 1700000000);

    var rp: u8[>..] = [];
    assert(realpath(f1, rp) && rp.len > 0);
    var rl: u8[>..] = [];
    let has_sym = symlink(f1, l1);
    if has_sym {
        assert(stat_kind(l1, false) == 3);
        assert(readlink(l1, rl) && rl == f1);
    } else {
        assert(!readlink(l1, rl));
    }
    var read_seen: u8[>..] = [];
    let opened = with_read_file(f1) {
        let n = it(read_seen, 64);
        assert(n == 5);
    };
    assert(opened && read_seen == "hello");
    assert(!with_read_file("/nonexistent/k_cov_missing_file") {});
    if has_sym {
        assert(delete_file(l1));
    }
    var missing_library: u8[>..] = [];
    missing_library.append(work);
    missing_library.append("/missing-library");
    assert(ffi::dlopen(missing_library) == 0);
    var load_error: u8[>..] = [];
    ffi::dlerror(load_error);
    assert(load_error.len > 0);
    assert(ffi::dlopen_global(missing_library) == 0);
    load_error.clear();
    ffi::dlerror(load_error);
    assert(load_error.len > 0);
    assert(ffi::dlsym(0, "missing_symbol") == 0);
    load_error.clear();
    ffi::dlerror(load_error);
    assert(load_error.len == 0);
    ffi::dlclose(0);
    assert(delete_file(f1));
    assert(delete_dir(work));

    // Host info, env, pid/uid/gid, time/clock/sleep, random, resource_dir, args, cancel slots, stdout lock
    assert(getpid() > 0 && getuid() >= 0 && getgid() >= 0);
    let _ = is_tty(0);
    flush_stderr();
    stdout_lock();
    stdout_unlock();
    assert(setenv("K_COV_TEST_VAR", "val123"));
    var ev: u8[>..] = [];
    assert(env("K_COV_TEST_VAR", ev) && ev == "val123");
    var all_env: u8[>..] = [];
    assert(env_all(all_env) && all_env.len > 0);
    assert(unsetenv("K_COV_TEST_VAR"));
    var ho: u8[>..] = [];
    var ha: u8[>..] = [];
    var hn: u8[>..] = [];
    assert(host_os(ho) && ho.len > 0);
    assert(host_arch(ha) && ha.len > 0);
    assert(hostname(hn) && hn.len > 0);
    assert(time() > 0.0 && clock() >= 0.0);
    sleep(0.001);
    let _ = random_seed();
    var rbytes: u8[8] = [0, 0, 0, 0, 0, 0, 0, 0];
    assert(random_bytes(rbytes));
    let rd_str = resource_dir();
    assert(rd_str.len > 0);
    let argv_list = args();
    assert(argv_list.len >= 1);

    install_cancel_handlers();
    reset_cancel();
    assert(!is_cancelled());
    request_cancel();
    assert(is_cancelled());
    reset_cancel();
    assert(!is_cancelled());
    let slot = cancel_slot_alloc();
    assert(slot >= 0 && !cancel_slot_get(slot));
    cancel_slot_set(slot);
    assert(cancel_slot_get(slot));
    cancel_slot_free(slot);

    // proc_spawn_ex: stdin -> stdout & stderr pipes, poll, read_out, read_err, wait, close, kill
    var hos: u8[>..] = [];
    host_os(hos);
    var sh_argv: u8[>..] = [];
    if hos == "windows" {
        sh_argv.append("cmd.exe"); sh_argv.push(0);
        sh_argv.append("/c"); sh_argv.push(0);
        sh_argv.append("echo from-stdin& echo errline>&2"); sh_argv.push(0);
        sh_argv.push(0);
    } else {
        sh_argv.append("/bin/sh"); sh_argv.push(0);
        sh_argv.append("-c"); sh_argv.push(0);
        sh_argv.append("cat; echo errline >&2"); sh_argv.push(0);
        sh_argv.push(0);
    }
    var custom_env: u8[>..] = [];
    custom_env.append("K_CHILD_TAG=ok"); custom_env.push(0);
    custom_env.push(0);
    let pid = proc_spawn_ex(sh_argv, orig_cwd, custom_env, true, "from-stdin", true, true);
    assert(pid > 0);
    var pout: u8[>..] = [];
    var perr: u8[>..] = [];
    var out_eof = false;
    var err_eof = false;
    while !out_eof || !err_eof {
        let _ = proc_poll(pid, 100);
        if !out_eof {
            let n = proc_read_out(pid, pout, 64);
            if n == 0 || n == -1 { out_eof = true; }
        }
        if !err_eof {
            let n = proc_read_err(pid, perr, 64);
            if n == 0 || n == -1 { err_eof = true; }
        }
    }
    assert(proc_wait(pid) == 0);
    assert(starts_with(pout, "from-stdin") && starts_with(perr, "errline"));
    proc_close(pid);

    // proc_kill on sleeping child
    var slp_argv: u8[>..] = [];
    if hos == "windows" {
        slp_argv.append("cmd.exe"); slp_argv.push(0);
        slp_argv.append("/c"); slp_argv.push(0);
        slp_argv.append("ping -n 10 127.0.0.1"); slp_argv.push(0);
        slp_argv.push(0);
    } else {
        slp_argv.append("/bin/sleep"); slp_argv.push(0);
        slp_argv.append("10"); slp_argv.push(0);
        slp_argv.push(0);
    }
    let spid = proc_spawn_ex(slp_argv, "", "", true, "", false, false);
    assert(spid > 0);
    assert(proc_kill(spid, 9));
    let _ = proc_wait(spid);
    proc_close(spid);
}

fn test_ffi_memory_and_sync() {
    assert(ffi::alloc(0) == 0);
    let raw = ffi::alloc(16);
    assert(raw != 0 && ffi::load_u64(raw) == 0);
    assert(!ffi::write_bytes(0, "x"));
    assert(ffi::write_bytes(0, ""));
    assert(ffi::write_bytes(raw, "hello\0"));
    assert(ffi::cstr(raw) == "hello");
    ffi::memcpy(raw + 8, raw, 6);
    assert(ffi::bytes(raw + 8, 5) == "hello");
    ffi::store_u8(raw, 0);
    assert(ffi::load_u8(raw) == 0);
    ffi::store_i32(raw, -23);
    assert(ffi::load_i32(raw) == -23);
    ffi::store_u32(raw, 49);
    assert(ffi::load_u32(raw) == 49);
    ffi::store_i64(raw, -601);
    assert(ffi::load_i64(raw) == -601);
    ffi::store_u64(raw, 714);
    assert(ffi::load_u64(raw) == 714);
    ffi::store_f32(raw, 1.25);
    assert(ffi::load_f32(raw) == 1.25);
    ffi::store_f64(raw, -2.5);
    assert(ffi::load_f64(raw) == -2.5);
    let grown = ffi::realloc(raw, 32);
    assert(grown != 0 && ffi::load_f64(grown) == -2.5);
    assert(ffi::realloc(grown, 0) == 0);

    let mutex = ffi::mutex_new();
    let cond = ffi::cond_new();
    assert(mutex != 0 && cond != 0);
    ffi::mutex_lock(mutex);
    assert(!ffi::cond_timedwait_ms(cond, mutex, 0));
    ffi::cond_signal(cond);
    ffi::cond_broadcast(cond);
    ffi::mutex_unlock(mutex);
    ffi::cond_free(cond);
    ffi::mutex_free(mutex);
}

fn test_tensor_std_json_gaps() {
    // std.k gaps: format_flt_exact carrying past leading 9s, each_split with empty sep, format_replaced with empty old
    var fbuf: u8[>..] = [];
    format_flt_exact(fbuf, 9.99, 1);
    assert(fbuf == "10.0");
    var sp_cnt = 0;
    each_split("abc", "") {
        assert(it == "abc");
        sp_cnt += 1;
    };
    assert(sp_cnt == 1);
    var rbuf: u8[>..] = [];
    format_replaced(rbuf, "abc", "", "x");
    assert(rbuf == "abc");

    // json.k gap: exact vm_exact multiple-of-10 float (m = 2^52 + 2, e = 2 -> 18014398509481992.0)
    var jbuf: u8[>..] = [];
    json::format_number(jbuf, 18014398509481992.0);
    assert(jbuf.len > 0);

    // tensor.k gaps: rank > 8, from_* length mismatch, reshape mismatch, 0-D scalar copy_to_f32, negative stride slice
    var big_shape: i64[9] = [1, 1, 1, 1, 1, 1, 1, 1, 1];
    let bad_rank = tensor::alloc_cpu(tensor::dtype_f32(), big_shape);
    assert(!tensor::is_valid(bad_rank));
    tensor::release(bad_rank);

    var sh2:   i64[1] = [2];
    var f32_1: f32[1] = [1.0];
    var f64_1: f64[1] = [1.0];
    var i64_1: i64[1] = [1];
    var i32_1: i32[1] = [1];
    var u8_1:  u8[1]  = [1];
    let bf32 = tensor::from_f32(sh2, f32_1); assert(!tensor::is_valid(bf32)); tensor::release(bf32);
    let bf64 = tensor::from_f64(sh2, f64_1); assert(!tensor::is_valid(bf64)); tensor::release(bf64);
    let bi64 = tensor::from_i64(sh2, i64_1); assert(!tensor::is_valid(bi64)); tensor::release(bi64);
    let bi32 = tensor::from_i32(sh2, i32_1); assert(!tensor::is_valid(bi32)); tensor::release(bi32);
    let bu8 = tensor::from_u8(sh2, u8_1);    assert(!tensor::is_valid(bu8));  tensor::release(bu8);

    var sh0: i64[0] = [];
    let sc = tensor::from_f32(sh0, f32_1);
    assert(tensor::is_valid(sc));
    var out_sc: f32[>..] = [];
    assert(tensor::copy_to_f32(sc, tensor::view(sc), out_sc) && out_sc.len == 1 && out_sc[0] == 1.0);
    var bad_rsh: i64[1] = [5];
    let _, rsh_ok = tensor::reshape(tensor::view(sc), bad_rsh);
    assert(!rsh_ok);
    tensor::release(sc);

    // Negative stride slice (both valid and underflow byte_offset)
    var vals4: f32[4] = [10.0, 20.0, 30.0, 40.0];
    var sh4:   i64[1] = [4];
    let t4 = tensor::from_f32(sh4, vals4);
    var vneg = tensor::view(t4);
    vneg.strides[0] = -1;
    vneg.byte_offset = 12;
    let _, neg_ok = tensor::slice_axis(vneg, 0, 1, 3, 1);
    assert(neg_ok);
    vneg.byte_offset = 0;
    let _, neg_bad = tensor::slice_axis(vneg, 0, 1, 3, 1);
    assert(!neg_bad);
    tensor::release(t4);
}

fn main() {
    // Both returned images must outlive the decode scratch and the channel.
    let queued = channel::open<VarMsg>(2);
    assert(channel::try_send(queued, VarMsg { body: "first" }) == 1);
    assert(channel::try_send(queued, VarMsg { body: "a longer second message" }) == 1);
    channel::close(queued);
    let first = channel::recv_any_async(queued).join();
    let second = channel::recv_any_async(queued).join();
    let end = channel::recv_any_async(queued).join();
    channel::release(queued);
    match first {
        Value v => { assert(v.item.body == "first"); },
        _ => { assert(false); },
    }
    match second {
        Value v => { assert(v.item.body == "a longer second message"); },
        _ => { assert(false); },
    }
    match end {
        Closed => {},
        _ => { assert(false); },
    }

    let draining = channel::open<i64>(2);
    assert(channel::try_send(draining, 11) == 1);
    assert(channel::try_send(draining, 22) == 1);
    assert(channel::try_send(draining, 33) == 0);
    channel::close(draining);
    assert(channel::try_send(draining, 44) < 0);
    for expected in [11, 22] {
        let item, received = channel::recv_async(draining).join();
        assert(received && item == expected);
    }
    let _, more = channel::recv_async(draining).join();
    assert(!more);
    channel::release(draining);

    test_os_extended();
    test_ffi_memory_and_sync();
    test_tensor_std_json_gaps();
    let ok = test_net_and_channel().join();
    assert(ok);
    print("stdlib_net_os_chan_ffi ok");
}
