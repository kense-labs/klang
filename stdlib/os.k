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
extern fn is_dir(path: const u8[:]) -> bool = "k_os_is_dir";
extern fn delete_dir(path: const u8[:]) -> bool = "k_os_remove_dir";     // an empty one
// Appends each entry's name and a '\n', sorted bytewise, "." and ".." left out.
extern fn list_dir(path: const u8[:], out: u8[>..]&) -> bool = "k_os_list_dir";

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

// The bytes behind args(): grow-only, so the slices handed out stay valid
// however many times it is called.
var argv_text: u8[>..] = [];

fn args() -> u8[:][>..] {
    var out: u8[:][>..] = [];
    for i in arg_count() {
        let start = argv_text.len;
        arg(i, argv_text);
        out.push(argv_text[start..]);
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

// Signal-based graceful cancellation, cross-thread cancel slots, and stdout mutex.
extern fn install_cancel_handlers() = "k_os_install_cancel_handlers";
extern fn is_cancelled() -> bool = "k_os_is_cancelled";
extern fn request_cancel() = "k_os_request_cancel";
extern fn reset_cancel() = "k_os_reset_cancel";
extern fn cancel_slot_alloc() -> i64 = "k_os_cancel_slot_alloc";
extern fn cancel_slot_set(slot: i64) = "k_os_cancel_slot_set";
extern fn cancel_slot_get(slot: i64) -> bool = "k_os_cancel_slot_get";
extern fn cancel_slot_free(slot: i64) = "k_os_cancel_slot_free";
extern fn stdout_lock() = "k_os_stdout_lock";
extern fn stdout_unlock() = "k_os_stdout_unlock";
