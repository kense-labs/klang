import std;
import os;
import net;
import tasks;

async fn trigger_cancel_soon() {
    let _ = await delay_ms(30);
    os::request_cancel();
}

async fn accept_or_cancel(lfd: i64) -> i32 {
    match await tasks::select2(net::accept_async(lfd, -1), os::wait_cancel_async()) {
        First _ => { return 1; },
        Second s => { return if s.value { 2 } else { 3 }; },
    }
}

fn main() {
    // 1. create_temp_dir + make_dir_all + copy_file + sync_file + os:: qualified aliases.
    var root: u8[>..] = [];
    assert(os::create_temp_dir("k_os_ext_", root));
    assert(os::is_dir(root[..]));

    var nested: u8[>..] = [];
    format(nested, root[..], "/a/b/c");
    assert(os::make_dir_all(nested[..]));
    assert(os::is_dir(nested[..]));
    // Idempotent second call.
    assert(make_dir_all(nested[..]));

    var src: u8[>..] = [];
    format(src, nested[..], "/src.bin");
    var payload: u8[>..] = [];
    for i in 70000 { payload.push((i * 31 & 255) as u8); }
    assert(os::write_file(src[..], payload[..]));
    assert(os::sync_file(src[..]));

    var dst: u8[>..] = [];
    format(dst, root[..], "/dst.bin");
    assert(os::copy_file(src[..], dst[..]));
    var copied: u8[>..] = [];
    assert(os::read_file(dst[..], copied));
    assert(copied[..] == payload[..]);
    // Same-file copy must succeed without truncating content.
    assert(os::copy_file(dst[..], dst[..]));
    copied.clear();
    assert(os::read_file(dst[..], copied));
    assert(copied[..] == payload[..]);
    // UNC root prefix parser path (Windows) & cached args() stability.
    var host_os_pre: u8[>..] = [];
    assert(host_os(host_os_pre));
    if host_os_pre[..] == "windows" {
        assert(!os::make_dir_all("\\\\.\\NUL/sub"));
    } else {
        var colon_dir: u8[>..] = [];
        format(colon_dir, root[..], "/a:b/c");
        assert(os::make_dir_all(colon_dir[..]));
        assert(os::is_dir(colon_dir[..]));
    }
    let a1 = args();
    let a2 = args();
    assert(a1.len == a2.len && a1.len > 0 && a1[0] == a2[0]);

    // 2. remove_dir_all must NOT follow symlinks outside the tree.
    var outside: u8[>..] = [];
    assert(create_temp_dir("k_os_keep_", outside));
    var keep_file: u8[>..] = [];
    format(keep_file, outside[..], "/keep.txt");
    assert(write_file(keep_file[..], "must-survive"));

    var host_os_name: u8[>..] = [];
    assert(host_os(host_os_name));

    var link_path: u8[>..] = [];
    format(link_path, nested[..], "/ext_link");
    if !symlink(outside[..], link_path[..]) {
        assert(host_os_name[..] == "windows");
    }

    assert(os::remove_dir_all(root[..]));
    assert(!os::is_dir(root[..]));
    // Symlink target outside MUST still exist!
    assert(file_exists(keep_file[..]));
    var keep_data: u8[>..] = [];
    assert(read_file(keep_file[..], keep_data));
    assert(keep_data[..] == "must-survive");
    assert(remove_dir_all(outside[..]));
    assert(!is_dir(outside[..]));

    // Removing a regular file via remove_dir_all deletes it cleanly.
    var single_f: u8[>..] = [];
    assert(create_temp_dir("k_os_f_", single_f));
    var fpath: u8[>..] = [];
    format(fpath, single_f[..], "/only.txt");
    assert(write_file(fpath[..], "x"));
    assert(os::remove_dir_all(fpath[..]));
    assert(!file_exists(fpath[..]));
    assert(os::remove_dir_all(single_f[..]));

    // Removing non-existent path returns true; empty path returns false.
    assert(remove_dir_all(root[..]));
    assert(!remove_dir_all(""));
    assert(!make_dir_all(""));
    assert(!sync_file(root[..]));

    // 3. SIGHUP reload & last_signal (on POSIX).
    os::install_cancel_handlers();
    os::clear_reload();
    assert(!os::reload_requested());
    if host_os_name[..] != "windows" {
        var pid_str: u8[>..] = [];
        format(pid_str, getpid());
        var argv: u8[>..] = [];
        argv.append("/bin/kill"); argv.push(0);
        argv.append("-HUP"); argv.push(0);
        argv.append(pid_str[..]); argv.push(0);
        argv.push(0);
        let cid = spawn(argv[..], "", "", 5000);
        assert(cid >= 0);
        let st = wait(cid as u64);
        child_close(cid as u64);
        assert(st == 0);
        assert(os::reload_requested());
        assert(os::last_signal() == 1);
        assert(!os::is_cancelled());
        os::clear_reload();
        assert(!os::reload_requested());
    }

    // 4. Zero-poll cancel wake via tasks::select2(accept_async, wait_cancel_async).
    os::reset_cancel();
    let lfd = net::listen_tcp("127.0.0.1", 0);
    assert(lfd > 0);
    defer net::close(lfd);

    let t0 = clock_ns();
    var res: i32 = 0;
    task_scope(accept_or_cancel(lfd), trigger_cancel_soon()) { scope =>
        let r0 = scope.join(0);
        scope.join(1);
        res = r0;
    }
    let elapsed_ms = (clock_ns() - t0) / 1000000;
    assert(res == 2);
    assert(os::is_cancelled());
    assert(elapsed_ms < 500);
    os::reset_cancel();

    print("ok");
}
