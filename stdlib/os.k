// The K standard library: `os` (docs/stdlib.md): a thin layer over the
// C in src/runtime/runtime_os.h (spec §7.10) -- enough to write tools and
// benchmarks. Text goes into builders the caller passes (§2.2 of the
// design); two-outcome calls return a trailing bool.

import std;

// Return unused complete pages of this thread program's data stacks to the
// OS. Live values, limited-array capacity and virtual reservations remain;
// future growth still works. Call after a large workload, not for every
// temporary. False means an OS request failed.
extern fn trim_memory() -> bool = "k_trim_memory";

// Files. Paths are UTF-8 everywhere, Windows included.
extern fn read_file(path: const u8[:], out: u8[>..]&) -> bool = "k_os_read_file";    // appends the whole file
extern fn write_file(path: const u8[:], data: const u8[:]) -> bool = "k_os_write_file";
// All or nothing: a new file beside `path`, flushed to disk and renamed over it.
extern fn write_file_atomic(path: const u8[:], data: const u8[:]) -> bool = "k_os_write_file_atomic";
extern fn append_file(path: const u8[:], data: const u8[:]) -> bool = "k_os_append_file";
extern fn file_exists(path: const u8[:]) -> bool = "k_os_file_exists";    // a file, not a directory
extern fn delete_file(path: const u8[:]) -> bool = "k_os_remove_file";
// Replaces `to`, if there is one, in a single step.
extern fn rename_file(from: const u8[:], to: const u8[:]) -> bool = "k_os_rename_file";

extern fn os_reader::open(path: const u8[:]) -> u64 = "k_os_reader_open";
extern fn os_reader::read(id: u64, out: u8[>..]&, max: i64) -> i64 = "k_os_reader_read";
extern fn os_reader::close(id: u64) = "k_os_reader_close";

// Child processes. argv is a flat byte string of NUL-terminated arguments,
// with a final empty argument to end the list; an argument cannot itself
// contain NUL. out/err are files to redirect into, or empty to inherit the
// parent's streams. spawn returns a process id for wait/close, or -1 on
// failure; wait returns the exit status, or 128 + signal on a signal death.
// timeout_ms kills a child that has not exited by then. close waits for
// the child and releases its record.
extern fn spawn(argv: const u8[:], out: const u8[:], err: const u8[:], timeout_ms: i64) -> i64 = "k_os_spawn";
extern fn wait(id: u64) -> i32 = "k_os_wait";
extern fn child_close(id: u64) = "k_os_child_close";

// Open a binary stream and lend Body a reader(out, max) operation. The
// stream belongs to this call and closes as the scope exits, including
// when the block returns from its enclosing function or throws.
fn with_read_file<Body>(path: const u8[:]) -> bool {
    let id = os_reader::open(path);
    if id == 0 { return false; }
    defer os_reader::close(id);
    fn read(out: u8[>..]&, max: i64 = 65536) -> i64 {
        return os_reader::read(id, out, max);
    }
    Body(read);
    return true;
}

// Directories.
extern fn make_dir(path: const u8[:]) -> bool = "k_os_make_dir";         // true if one is there afterwards
extern fn os_detail::make_dir_exclusive(path: const u8[:]) -> bool = "k_os_make_dir_exclusive";
extern fn os_detail::copy_file(src: const u8[:], dst: const u8[:]) -> bool = "k_os_copy_file";
extern fn sync_file(path: const u8[:]) -> bool = "k_os_sync_file";       // fsync / FlushFileBuffers
extern fn is_dir(path: const u8[:]) -> bool = "k_os_is_dir";
extern fn delete_dir(path: const u8[:]) -> bool = "k_os_remove_dir";     // an empty one
// Appends each entry's name and a '\n', sorted bytewise, "." and ".." left out.
extern fn list_dir(path: const u8[:], out: u8[>..]&) -> bool = "k_os_list_dir";

// Recursively creates `path` and any missing parent directories (`mkdir -p`).
fn os::make_dir_all(path: const u8[:]) -> bool {
    if path.len == 0 { return false; }
    if os::is_dir(path) { return true; }
    var hos: u8[>..] = [];
    let is_win = host_os(hos) && hos[..] == "windows";
    var cur: u8[>..] = [];
    var i:   i64     = 0;
    // Skip root prefix (`/` on POSIX; `\\server\share\`, `C:\`, or `\` on Windows).
    if is_win && path.len >= 2 && path[1] == ':' {
        cur.append(path[..2]);
        i = 2;
        if i < path.len && (path[i] == '/' || path[i] == '\\') {
            cur.push(path[i]);
            i++;
        }
    } else if is_win && path.len >= 2 && path[0] == '\\' && path[1] == '\\' {
        cur.append("\\\\");
        i = 2;
        for _ in 2 {
            let start = i;
            while i < path.len && path[i] != '/' && path[i] != '\\' { i++; }
            cur.append(path[start..i]);
            if i < path.len && (path[i] == '/' || path[i] == '\\') {
                cur.push(path[i]);
                i++;
            }
        }
    } else if path[0] == '/' || (is_win && path[0] == '\\') {
        cur.push(path[0]);
        i = 1;
    }
    while i < path.len {
        let start = i;
        while i < path.len && path[i] != '/' && !(is_win && path[i] == '\\') { i++; }
        if i > start {
            if cur.len > 0 && cur[cur.len - 1] != '/' && !(is_win && cur[cur.len - 1] == '\\') {
                cur.push('/');
            }
            cur.append(path[start..i]);
            if !os::make_dir(cur[..]) { return false; }
        }
        while i < path.len && (path[i] == '/' || (is_win && path[i] == '\\')) { i++; }
    }
    return os::is_dir(path);
}

// Recursively removes a directory tree iteratively without following symbolic links.
// Returns true if `path` does not exist afterwards.
fn os::remove_dir_all(path: const u8[:]) -> bool {
    if path.len == 0 { return false; }
    let kind = stat_kind(path, false);
    if kind == 0 { return true; }
    if kind != 2 {
        return os::delete_file(path) || (kind == 3 && os::delete_dir(path));
    }
    var buf:      u8[>..]  = [];
    var starts:   i64[>..] = [];
    var lens:     i64[>..] = [];
    var expanded: u8[>..]  = [];
    starts.push(0);
    lens.push(path.len);
    expanded.push(0);
    buf.append(path);
    var cur:     u8[>..] = [];
    var entries: u8[>..] = [];
    var child:   u8[>..] = [];
    while starts.len > 0 {
        let top = starts.len - 1;
        let s = starts[top];
        let n = lens[top];
        if expanded[top] != 0 {
            cur.clear();
            cur.append(buf[s..s + n]);
            starts.pop();
            lens.pop();
            expanded.pop();
            buf.resize(s);
            if !os::delete_dir(cur[..]) { return false; }
            continue;
        }
        expanded[top] = 1;
        cur.clear();
        cur.append(buf[s..s + n]);
        entries.clear();
        if !os::list_dir(cur[..], entries) { return false; }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = pos;
            while end < entries.len && entries[end] != '\n' { end++; }
            if end > pos {
                child.clear();
                child.append(cur[..]);
                if cur.len > 0 && cur[cur.len - 1] != '/' && cur[cur.len - 1] != '\\' {
                    child.push('/');
                }
                child.append(entries[pos..end]);
                let ckind = stat_kind(child[..], false);
                if ckind == 2 {
                    starts.push(buf.len);
                    lens.push(child.len);
                    expanded.push(0);
                    buf.append(child[..]);
                } else if ckind != 0 {
                    if !os::delete_file(child[..]) && !(ckind == 3 && os::delete_dir(child[..])) { return false; }
                }
            }
            pos = end + 1;
        }
    }
    return true;
}

// Creates a uniquely named temporary directory inside the OS temp directory and appends its path to `out`.
fn os::create_temp_dir(prefix: const u8[:], out: u8[>..]&) -> bool {
    for pi in prefix.len {
        let b = prefix[pi];
        if b == '/' || b == '\\' || b == ':' || b == 0 ||
           (b == '.' && pi + 1 < prefix.len && prefix[pi + 1] == '.') {
            return false;
        }
    }
    var base: u8[>..] = [];
    if !temp_dir(base) || base.len == 0 { return false; }
    let hex_chars = "0123456789abcdef";
    for attempt in 64 {
        var rnd: u8[8] = [0; 8];
        if !random_bytes(rnd[..]) { return false; }
        var cand: u8[>..] = [];
        cand.append(base[..]);
        if base[base.len - 1] != '/' && base[base.len - 1] != '\\' { cand.push('/'); }
        cand.append(prefix);
        for b in rnd {
            cand.push(hex_chars[(b >> 4) as i64]);
            cand.push(hex_chars[(b & 15) as i64]);
        }
        if os_detail::make_dir_exclusive(cand[..]) {
            out.append(cand[..]);
            return true;
        }
    }
    return false;
}

// Copies `src` to `dst` in streamed chunks, safe on same-file copy and preserving permissions on POSIX.
fn os::copy_file(src: const u8[:], dst: const u8[:]) -> bool {
    return os_detail::copy_file(src, dst);
}

fn make_dir_all(path: const u8[:]) -> bool { return os::make_dir_all(path); }
fn remove_dir_all(path: const u8[:]) -> bool { return os::remove_dir_all(path); }
fn create_temp_dir(prefix: const u8[:], out: u8[>..]&) -> bool { return os::create_temp_dir(prefix, out); }
fn copy_file(src: const u8[:], dst: const u8[:]) -> bool { return os::copy_file(src, dst); }

// Standard streams.
extern fn read_line(out: u8[>..]&) -> bool = "k_os_read_line";  // one line of stdin, no newline; false at end
extern fn read_stdin(out: u8[>..]&) = "k_os_read_stdin";        // everything until end of input
extern fn read_stdin(out: u8[>..]&, max: i64) -> bool = "k_os_read_stdin_max";  // up to max bytes; false at end
extern fn write_stdout(s: const u8[:]) = "k_os_write_stdout";
extern fn write_stderr(s: const u8[:]) = "k_os_write_stderr";
extern fn flush_stdout() = "k_os_flush_stdout";

// Arguments and environment.
extern fn arg_count() -> i64 = "k_os_arg_count";
extern fn arg(i: i64, out: u8[>..]&) = "k_os_arg";            // appends argument i (0 = the program)
extern fn env(name: const u8[:], out: u8[>..]&) -> bool = "k_os_getenv";

// Application resources: the entry source's directory in JIT, the executable's
// directory in AOT (Contents/Resources/ in a macOS .app). Absolute UTF-8 with
// a trailing separator, ready to concatenate. Ordinary file paths still use cwd.
// The builder form appends nothing on failure; the string form aborts on failure.
extern fn resource_dir(out: u8[>..]&) -> bool = "k_os_resource_dir";
fn resource_dir() -> u8[>..] {
    var out: u8[>..] = [];
    if !resource_dir(out) { abort("cannot locate the application resource directory"); }
    return out;
}

// The bytes behind args(): populated once into grow-only storage so repeated
// calls never leak memory while handed-out slices stay valid forever.
var argv_text:   u8[>..]  = [];
var argv_starts: i64[>..] = [];
var argv_lens:   i64[>..] = [];
var argv_loaded: bool     = false;

fn args() -> u8[:][>..] {
    if !argv_loaded {
        for i in arg_count() {
            let start = argv_text.len;
            arg(i, argv_text);
            argv_starts.push(start);
            argv_lens.push(argv_text.len - start);
        }
        argv_loaded = true;
    }
    var out: u8[:][>..] = [];
    for i in argv_starts.len {
        let s = argv_starts[i];
        out.push(argv_text[s..s + argv_lens[i]]);
    }
    return out;
}

// Time.
extern fn time_ns() -> i64 = "k_os_time_ns";    // wall clock, nanoseconds since the epoch
extern fn clock_ns() -> i64 = "k_os_clock_ns";  // monotonic, high resolution
extern fn sleep_ms(ms: i64) = "k_os_sleep_ms";

// Cancellable async timers, subprocesses, and file I/O.
struct TimerTask { token: u64 }
struct SpawnTask { token: u64 }
struct FileReadTask { token: u64 }
struct FileWriteTask { token: u64 }

extern fn timer_open(ms: i64) -> own TimerTask = "k_os_timer_open";
extern fn timer_discard(task: own TimerTask) = "k_os_timer_discard";
extern fn spawn_task_open(argv: const u8[:], out: const u8[:], err: const u8[:], timeout_ms: i64) -> own SpawnTask = "k_os_spawn_task_open";
extern fn spawn_task_discard(task: own SpawnTask) = "k_os_spawn_task_discard";
extern fn file_read_task_open(path: const u8[:]) -> own FileReadTask = "k_os_file_read_open";
extern fn file_read_task_discard(task: own FileReadTask) = "k_os_file_read_discard";
extern fn file_buf_take(buf_id: u64, out: u8[>..]&) -> bool = "k_os_file_buf_take";
extern fn file_buf_free(buf_id: u64) = "k_os_file_buf_free";
extern fn file_write_task_open(path: const u8[:], data: const u8[:], atomic: bool) -> own FileWriteTask = "k_os_file_write_open";
extern fn file_write_task_discard(task: own FileWriteTask) = "k_os_file_write_discard";

async fn delay_ms(ms: i64) -> i32 {
    return await native_task<i32>(timer_open(ms));
}

async fn spawn_async(argv: const u8[:], out: const u8[:], err: const u8[:], timeout_ms: i64) -> i32 {
    return await native_task<i32>(spawn_task_open(argv, out, err, timeout_ms));
}

async fn read_file_async(path: const u8[:], out: u8[>..]&) -> bool {
    let buf_id = await native_task<u64>(file_read_task_open(path));
    if buf_id == 0 { return false; }
    return file_buf_take(buf_id, out);
}

async fn write_file_async(path: const u8[:], data: const u8[:]) -> bool {
    return await native_task<i32>(file_write_task_open(path, data, false)) != 0;
}

async fn write_file_atomic_async(path: const u8[:], data: const u8[:]) -> bool {
    return await native_task<i32>(file_write_task_open(path, data, true)) != 0;
}

// A nanosecond count past 2^53 rounds to the nearest f64. A sleep is whole
// milliseconds, truncated: `as!`, since that drops the fraction on purpose.
fn time() -> f64 { time_ns() / 1000000000.0 }
fn clock() -> f64 { clock_ns() / 1000000000.0 }
fn sleep(seconds: f64) { sleep_ms((seconds * 1000.0) as! i64) }

// Entropy, for seeding an rng.
extern fn random_seed() -> u64 = "k_os_random_u64";

// Fills out with cryptographically secure random bytes from the OS, for
// keys and nonces: getentropy(3), or ProcessPrng on Windows. False if the OS
// gives none, and then out is not to be used.
extern fn random_bytes(out: u8[:]) -> bool = "k_os_random_bytes";

// Extended filesystem, environment, host, and subprocess primitives.
extern fn flush_stderr() = "k_os_flush_stderr";
extern fn cwd(out: u8[>..]&) -> bool = "k_os_cwd";
extern fn chdir(path: const u8[:]) -> bool = "k_os_chdir";
extern fn realpath(path: const u8[:], out: u8[>..]&) -> bool = "k_os_realpath";
extern fn temp_dir(out: u8[>..]&) -> bool = "k_os_temp_dir";
extern fn stat_kind(path: const u8[:], follow_links: bool) -> i32 = "k_os_stat_kind";
extern fn stat_mode(path: const u8[:], follow_links: bool) -> i32 = "k_os_stat_mode";
extern fn stat_size(path: const u8[:], follow_links: bool) -> i64 = "k_os_stat_size";
extern fn stat_mtime(path: const u8[:], follow_links: bool) -> i64 = "k_os_stat_mtime";
extern fn readlink(path: const u8[:], out: u8[>..]&) -> bool = "k_os_readlink";
extern fn symlink(target: const u8[:], linkpath: const u8[:]) -> bool = "k_os_symlink";
extern fn chmod(path: const u8[:], mode: i32) -> bool = "k_os_chmod";
extern fn utimes(path: const u8[:], mtime_sec: i64) -> bool = "k_os_utimes";
extern fn is_tty(fd: i32) -> bool = "k_os_is_tty";
extern fn tty_cols(fd: i32) -> i32 = "k_os_tty_cols";
extern fn enable_vt(fd: i32) -> bool = "k_os_enable_vt";
extern fn read_line_noecho(out: u8[>..]&) -> bool = "k_os_read_line_noecho";
extern fn getuid() -> i32 = "k_os_getuid";
extern fn getgid() -> i32 = "k_os_getgid";
extern fn getpid() -> i32 = "k_os_getpid";
extern fn env_all(out: u8[>..]&) -> bool = "k_os_env_all";
extern fn setenv(name: const u8[:], val: const u8[:]) -> bool = "k_os_setenv";
extern fn unsetenv(name: const u8[:]) -> bool = "k_os_unsetenv";
extern fn host_os(out: u8[>..]&) -> bool = "k_os_host_os";
extern fn host_arch(out: u8[>..]&) -> bool = "k_os_host_arch";
extern fn hostname(out: u8[>..]&) -> bool = "k_os_hostname";

extern fn proc_spawn_ex_raw(argv: const u8[:], cwd_path: const u8[:], env_nul: const u8[:],
                            stdin_data: const u8[:], flags: i64) -> i64 = "k_os_proc_spawn_ex_flags";
fn proc_spawn_ex(argv: const u8[:], cwd_path: const u8[:], env_nul: const u8[:],
                 inherit_env: bool, stdin_data: const u8[:],
                 pipe_out: bool, pipe_err: bool) -> i64 {
    var flags: i64 = 0;
    if inherit_env { flags |= 1; }
    if pipe_out { flags |= 2; }
    if pipe_err { flags |= 4; }
    return proc_spawn_ex_raw(argv, cwd_path, env_nul, stdin_data, flags);
}
extern fn proc_poll(id: i64, timeout_ms: i32) -> i32 = "k_os_proc_poll";
extern fn proc_read_out(id: i64, out: u8[>..]&, max: i64) -> i64 = "k_os_proc_read_out";
extern fn proc_read_err(id: i64, out: u8[>..]&, max: i64) -> i64 = "k_os_proc_read_err";
extern fn proc_wait(id: i64) -> i32 = "k_os_proc_wait";
extern fn proc_kill(id: i64, sig: i32) -> bool = "k_os_proc_kill";
extern fn proc_close(id: i64) = "k_os_proc_close";

// Signal-based graceful cancellation, SIGHUP reload, zero-poll async cancel wait,
// cross-thread cancel slots, and stdout mutex.
extern fn install_cancel_handlers() = "k_os_install_cancel_handlers";
extern fn is_cancelled() -> bool = "k_os_is_cancelled";
extern fn request_cancel() = "k_os_request_cancel";
extern fn reset_cancel() = "k_os_reset_cancel";
extern fn reload_requested() -> bool = "k_os_reload_requested";
extern fn clear_reload() = "k_os_clear_reload";
extern fn last_signal() -> i32 = "k_os_last_signal";
extern fn last_error() -> i32 = "k_os_last_error";
struct CancelWaitTask { token: u64 }
extern fn cancel_wait_open() -> own CancelWaitTask = "k_os_cancel_wait_open";
extern fn cancel_wait_discard(task: own CancelWaitTask) = "k_os_cancel_wait_discard";
async fn os::wait_cancel_async() -> bool {
    return await native_task<i32>(cancel_wait_open()) != 0;
}
async fn wait_cancel_async() -> bool {
    return await os::wait_cancel_async();
}
extern fn cancel_slot_alloc() -> i64 = "k_os_cancel_slot_alloc";
extern fn cancel_slot_set(slot: i64) = "k_os_cancel_slot_set";
extern fn cancel_slot_get(slot: i64) -> bool = "k_os_cancel_slot_get";
extern fn cancel_slot_free(slot: i64) = "k_os_cancel_slot_free";
extern fn stdout_lock() = "k_os_stdout_lock";
extern fn stdout_unlock() = "k_os_stdout_unlock";

// Namespaced `os::` helpers and host facts / lstat / read_dir / sysctl queries.
extern fn os::read_file(path: const u8[:], out: u8[>..]&) -> bool = "k_os_read_file";
extern fn os::write_file(path: const u8[:], data: const u8[:]) -> bool = "k_os_write_file";
extern fn os::delete_file(path: const u8[:]) -> bool = "k_os_remove_file";
extern fn os::make_dir(path: const u8[:]) -> bool = "k_os_make_dir";
extern fn os::is_dir(path: const u8[:]) -> bool = "k_os_is_dir";
extern fn os::delete_dir(path: const u8[:]) -> bool = "k_os_remove_dir";
extern fn os::list_dir(path: const u8[:], out: u8[>..]&) -> bool = "k_os_list_dir";

struct os::DiskStats {
    total_bytes: i64 = 0,
    avail_bytes: i64 = 0,
}

struct os::FileStat {
    kind:  i32 = 0,
    mode:  i32 = 0,
    size:  i64 = 0,
    mtime: i64 = 0,
}

struct os::DirEntry {
    name: u8[..256] = "",
    kind: i32       = 0,
}

extern fn os::uname_release(out: u8[>..]&) -> bool = "k_os_uname_release";
extern fn os::cpu_count() -> i64 = "k_os_cpu_count";
extern fn os::cpu_brand(out: u8[>..]&) -> bool = "k_os_cpu_brand";
extern fn os::mem_total_bytes() -> i64 = "k_os_mem_total_bytes";
extern fn os::mem_available_bytes() -> i64 = "k_os_mem_available_bytes";
extern fn os_detail::disk_stats_raw(path: const u8[:], total_out: i64&, avail_out: i64&) -> bool = "k_os_disk_stats";
extern fn os::host_uuid(out: u8[>..]&) -> bool = "k_os_host_uuid";
extern fn os_detail::lstat_raw(path: const u8[:], kind_out: i32&, mode_out: i32&, size_out: i64&, mtime_out: i64&) -> bool = "k_os_lstat";
extern fn os_detail::read_dir_typed_raw(path: const u8[:], out: u8[>..]&) -> bool = "k_os_read_dir_typed";
extern fn os_detail::sysctl_u64_raw(name: const u8[:], out_val: u64&) -> bool = "k_os_sysctl_u64";
extern fn os::sysctl_str(name: const u8[:], out: u8[>..]&) -> bool = "k_os_sysctl_str";

fn os::disk_stats(path: const u8[:]) -> os::DiskStats, bool {
    var tot: i64 = 0;
    var av: i64 = 0;
    if !os_detail::disk_stats_raw(path, tot, av) {
        return os::DiskStats { .. }, false;
    }
    return os::DiskStats { total_bytes: tot, avail_bytes: av }, true;
}

fn os::lstat(path: const u8[:]) -> os::FileStat, bool {
    var k: i32 = 0;
    var m: i32 = 0;
    var sz: i64 = 0;
    var mt: i64 = 0;
    if !os_detail::lstat_raw(path, k, m, sz, mt) {
        return os::FileStat { .. }, false;
    }
    return os::FileStat { kind: k, mode: m, size: sz, mtime: mt }, true;
}

fn os::read_dir(path: const u8[:], out: os::DirEntry[>..]&) -> bool {
    var raw: u8[>..] = [];
    if !os_detail::read_dir_typed_raw(path, raw) { return false; }
    var pos: i64 = 0;
    while pos < raw.len {
        var end = pos;
        while end < raw.len && raw[end] != '\n' { end += 1; }
        if end > pos + 1 {
            let kc = raw[pos];
            let k: i32 = if kc == 'f' { 1 } else if kc == 'd' { 2 } else if kc == 'l' { 3 } else if kc == 'o' { 4 } else { 0 };
            let nm = raw[pos + 1..end];
            var entry = os::DirEntry { kind: k };
            let take = if nm.len > 256 { 256 } else { nm.len };
            entry.name.append(nm[..take]);
            out.push(entry);
        }
        pos = end + 1;
    }
    return true;
}

fn os::sysctl_u64(name: const u8[:]) -> u64, bool {
    var v: u64 = 0;
    if !os_detail::sysctl_u64_raw(name, v) { return 0, false; }
    return v, true;
}

fn os::create_temp_dir(prefix: const u8[:], out: u8[>..]&) -> bool {
    var base: u8[>..] = [];
    if !temp_dir(base) || base.len == 0 { return false; }
    let hex_chars = "0123456789abcdef";
    for _ in 64 {
        var rnd: u8[8] = [0; 8];
        if !random_bytes(rnd[..]) { return false; }
        var cand: u8[>..] = [];
        cand.append(base[..]);
        if base[base.len - 1] != '/' && base[base.len - 1] != '\\' { cand.push('/'); }
        cand.append(prefix);
        for b in rnd {
            cand.push(hex_chars[(b >> 4) as i64]);
            cand.push(hex_chars[(b & 15) as i64]);
        }
        if stat_kind(cand[..], false) == 0 && os::make_dir(cand[..]) {
            out.append(cand[..]);
            return true;
        }
    }
    return false;
}

fn os::remove_dir_all(path: const u8[:]) -> bool {
    let kind = stat_kind(path, false);
    if kind == 0 { return true; }
    if kind != 2 { return os::delete_file(path); }
    var buf: u8[>..] = [];
    var starts: i64[>..] = [];
    var lens: i64[>..] = [];
    var expanded: u8[>..] = [];
    starts.push(0); lens.push(path.len); expanded.push(0); buf.append(path);
    var cur: u8[>..] = [];
    var entries: u8[>..] = [];
    var child: u8[>..] = [];
    while starts.len > 0 {
        let top = starts.len - 1;
        let s = starts[top]; let n = lens[top];
        if expanded[top] != 0 {
            cur.clear(); cur.append(buf[s..s + n]);
            starts.pop(); lens.pop(); expanded.pop(); buf.resize(s);
            if !os::delete_dir(cur[..]) { return false; }
            continue;
        }
        expanded[top] = 1;
        cur.clear(); cur.append(buf[s..s + n]);
        entries.clear();
        if !os::list_dir(cur[..], entries) { return false; }
        var pos: i64 = 0;
        while pos < entries.len {
            var end = pos;
            while end < entries.len && entries[end] != '\n' { end += 1; }
            if end > pos {
                child.clear(); child.append(cur[..]); child.push('/'); child.append(entries[pos..end]);
                let ckind = stat_kind(child[..], false);
                if ckind == 2 {
                    starts.push(buf.len); lens.push(child.len); expanded.push(0); buf.append(child[..]);
                } else if ckind != 0 {
                    if !os::delete_file(child[..]) { return false; }
                }
            }
            pos = end + 1;
        }
    }
    return true;
}

fn uname_release(out: u8[>..]&) -> bool { return os::uname_release(out); }
fn cpu_count() -> i64 { return os::cpu_count(); }
fn cpu_brand(out: u8[>..]&) -> bool { return os::cpu_brand(out); }
fn mem_total_bytes() -> i64 { return os::mem_total_bytes(); }
fn mem_available_bytes() -> i64 { return os::mem_available_bytes(); }
fn disk_stats(path: const u8[:]) -> os::DiskStats, bool { return os::disk_stats(path); }
fn host_uuid(out: u8[>..]&) -> bool { return os::host_uuid(out); }
fn lstat(path: const u8[:]) -> os::FileStat, bool { return os::lstat(path); }
fn read_dir(path: const u8[:], out: os::DirEntry[>..]&) -> bool { return os::read_dir(path, out); }
fn sysctl_u64(name: const u8[:]) -> u64, bool { return os::sysctl_u64(name); }
fn sysctl_str(name: const u8[:], out: u8[>..]&) -> bool { return os::sysctl_str(name, out); }
