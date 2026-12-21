// Pure-K Linux inference gateway supervisor (`k-inference-supervisor`)
// (replaces extensions/cordis/src/gateway_supervisor.cpp).
// Uses Linux libc syscalls via ffi::dlopen("libc.so.6") + extern ptr fn.

import std;
import os;
import ffi;
import cordis_graph from "../pkg";

const USAGE: const u8[:] =
    "usage: k-inference-supervisor --worker-cgroup DIR --memory-budget-mib MIB\n       [--reload MARKER PROVIDER LOCK --rollback-file FILE] [--workspace]\n       -- MANIFEST LOCK PORT PENDING DEADLINE_MS MAX_ELEMENTS CHUNK_ELEMENTS REQUESTS\n";

const CGROUP2_SUPER_MAGIC: u64 = 1667723888; // 0x63677270
const SIGINT:              i32 = 2;
const SIGKILL:             i32 = 9;
const SIGTERM:             i32 = 15;
const SIGCHLD:             i32 = 17;
const SIG_BLOCK:           i32 = 0;
const SIG_SETMASK:         i32 = 2;
const PR_SET_PDEATHSIG:    i32 = 1;
const WNOHANG:             i32 = 1;
const EINTR:               i32 = 4;
const ENOENT:              i32 = 2;
const W_OK:                i32 = 2;
const AT_SYMLINK_NOFOLLOW: i32 = 256;
const O_RDONLY:            i32 = 0;
const O_WRONLY:            i32 = 1;
const O_CREAT:             i32 = 64;
const O_EXCL:              i32 = 128;
fn is_arm64_host() -> bool {
    var a: u8[>..] = [];
    let _ = host_arch(a);
    return a[..] == "arm64" || a[..] == "aarch64";
}
fn o_directory() -> i32 {
    if is_arm64_host() { return 16384; }
    return 65536;
}
fn o_nofollow() -> i32 {
    if is_arm64_host() { return 32768; }
    return 131072;
}
const O_CLOEXEC: i32 = 524288;

extern ptr fn c_open3(fp: u64, path: u64, flags: i32, mode: u32) -> i32;
extern ptr fn c_openat4(fp: u64, dirfd: i32, path: u64, flags: i32, mode: u32) -> i32;
extern ptr fn c_close(fp: u64, fd: i32) -> i32;
extern ptr fn c_read(fp: u64, fd: i32, buf: u64, n: u64) -> i64;
extern ptr fn c_write(fp: u64, fd: i32, buf: u64, n: u64) -> i64;
extern ptr fn c_fsync(fp: u64, fd: i32) -> i32;
extern ptr fn c_faccessat(fp: u64, dirfd: i32, path: u64, mode: i32, flags: i32) -> i32;
extern ptr fn c_fstatfs(fp: u64, fd: i32, buf: u64) -> i32;
extern ptr fn c_fstatat(fp: u64, dirfd: i32, path: u64, buf: u64, flags: i32) -> i32;
extern ptr fn c_fork(fp: u64) -> i32;
extern ptr fn c_execv(fp: u64, path: u64, argv: u64) -> i32;
extern ptr fn c_waitpid(fp: u64, pid: i32, st: u64, opts: i32) -> i32;
extern ptr fn c_kill(fp: u64, pid: i32, sig: i32) -> i32;
extern ptr fn c_prctl(fp: u64, opt: i32, a2: u64, a3: u64, a4: u64, a5: u64) -> i32;
extern ptr fn c_getppid(fp: u64) -> i32;
extern ptr fn c_exit_raw(fp: u64, code: i32);
extern ptr fn c_sig1(fp: u64, set: u64) -> i32;
extern ptr fn c_sig2(fp: u64, set: u64, sig: i32) -> i32;
extern ptr fn c_sigprocmask(fp: u64, how: i32, set: u64, old: u64) -> i32;
extern ptr fn c_sigaction(fp: u64, sig: i32, act: u64, old: u64) -> i32;
extern ptr fn c_sigwaitinfo(fp: u64, set: u64, info: u64) -> i32;
extern ptr fn c_sigtimedwait(fp: u64, set: u64, info: u64, ts: u64) -> i32;
extern ptr fn c_errno_loc(fp: u64) -> u64;
extern ptr fn c_strerror(fp: u64, err: i32) -> u64;

struct Libc {
    h:            u64 = 0,
    open:         u64 = 0,
    openat:       u64 = 0,
    close:        u64 = 0,
    read:         u64 = 0,
    write:        u64 = 0,
    fsync:        u64 = 0,
    faccessat:    u64 = 0,
    fstatfs:      u64 = 0,
    fstatat:      u64 = 0,
    fork:         u64 = 0,
    execv:        u64 = 0,
    waitpid:      u64 = 0,
    kill:         u64 = 0,
    prctl:        u64 = 0,
    getppid:      u64 = 0,
    _exit:        u64 = 0,
    sigemptyset:  u64 = 0,
    sigaddset:    u64 = 0,
    sigdelset:    u64 = 0,
    sigprocmask:  u64 = 0,
    sigaction:    u64 = 0,
    sigwaitinfo:  u64 = 0,
    sigtimedwait: u64 = 0,
    errno_loc:    u64 = 0,
    strerror:     u64 = 0,
}

var g_lc = Libc {};

fn die(msg: const u8[:]) {
    write_stderr("gateway supervisor: ");
    write_stderr(msg);
    write_stderr("\n");
    flush_stderr();
    exit(1);
}

fn cur_errno() -> i32 {
    let p = c_errno_loc(g_lc.errno_loc);
    if p == 0 { 0 } else { ffi::load_i32(p) }
}

fn die_sys(op: const u8[:]) {
    let e = cur_errno();
    var em: u8[>..] = [];
    if g_lc.strerror != 0 {
        let p = c_strerror(g_lc.strerror, e);
        if p != 0 { let _ = ffi::cstr(p, em); }
    }
    die(str(op, ": ", if em.len > 0 { em[..] } else { "system error" })[..]);
}

fn init_libc() {
    var h = ffi::dlopen("libc.so.6");
    if h == 0 { h = ffi::dlopen(""); }
    if h == 0 { die("cannot open libc"); }
    g_lc.h = h;
    g_lc.open = ffi::dlsym(h, "open");
    g_lc.openat = ffi::dlsym(h, "openat");
    g_lc.close = ffi::dlsym(h, "close");
    g_lc.read = ffi::dlsym(h, "read");
    g_lc.write = ffi::dlsym(h, "write");
    g_lc.fsync = ffi::dlsym(h, "fsync");
    g_lc.faccessat = ffi::dlsym(h, "faccessat");
    g_lc.fstatfs = ffi::dlsym(h, "fstatfs");
    g_lc.fstatat = ffi::dlsym(h, "fstatat");
    g_lc.fork = ffi::dlsym(h, "fork");
    g_lc.execv = ffi::dlsym(h, "execv");
    g_lc.waitpid = ffi::dlsym(h, "waitpid");
    g_lc.kill = ffi::dlsym(h, "kill");
    g_lc.prctl = ffi::dlsym(h, "prctl");
    g_lc.getppid = ffi::dlsym(h, "getppid");
    g_lc._exit = ffi::dlsym(h, "_exit");
    g_lc.sigemptyset = ffi::dlsym(h, "sigemptyset");
    g_lc.sigaddset = ffi::dlsym(h, "sigaddset");
    g_lc.sigdelset = ffi::dlsym(h, "sigdelset");
    g_lc.sigprocmask = ffi::dlsym(h, "sigprocmask");
    g_lc.sigaction = ffi::dlsym(h, "sigaction");
    g_lc.sigwaitinfo = ffi::dlsym(h, "sigwaitinfo");
    g_lc.sigtimedwait = ffi::dlsym(h, "sigtimedwait");
    g_lc.errno_loc = ffi::dlsym(h, "__errno_location");
    g_lc.strerror = ffi::dlsym(h, "strerror");
    if g_lc.open == 0 || g_lc.openat == 0 || g_lc.close == 0 || g_lc.read == 0 || g_lc.write == 0 ||
       g_lc.fsync == 0 || g_lc.faccessat == 0 || g_lc.fstatfs == 0 || g_lc.fstatat == 0 || g_lc.fork == 0 ||
       g_lc.execv == 0 || g_lc.waitpid == 0 || g_lc.kill == 0 || g_lc.prctl == 0 || g_lc.getppid == 0 ||
       g_lc._exit == 0 || g_lc.sigemptyset == 0 || g_lc.sigaddset == 0 || g_lc.sigdelset == 0 ||
       g_lc.sigprocmask == 0 || g_lc.sigaction == 0 || g_lc.sigwaitinfo == 0 || g_lc.sigtimedwait == 0 ||
       g_lc.errno_loc == 0 {
        die("missing required libc symbol");
    }
}

fn cstr_alloc(s: const u8[:]) -> u64 {
    let p = ffi::alloc(s.len + 1);
    if s.len > 0 { let _ = ffi::write_bytes(p, s); }
    ffi::store_u8(p + (s.len as u64), 0);
    p
}

fn parse_u64(s: const u8[:]) -> u64 {
    if s.len == 0 { die(str("expected an integer, got ", s)[..]); }
    var v: u64 = 0;
    for i in 0..s.len {
        let ch = s[i];
        if ch < '0' || ch > '9' { die(str("expected an integer, got ", s)[..]); }
        let d = (ch - '0') as u64;
        if v > (18446744073709551615 - d) / 10 { die(str("expected an integer, got ", s)[..]); }
        v = v * 10 + d;
    }
    v
}

fn read_attr(group_fd: i32, name: const u8[:], out: u8[>..]&) {
    let np = cstr_alloc(name);
    let fd = c_openat4(g_lc.openat, group_fd, np, O_RDONLY | O_CLOEXEC | o_nofollow(), 0);
    ffi::free(np);
    if fd < 0 { die_sys(name); }
    let buf = ffi::alloc(1024);
    let n = c_read(g_lc.read, fd, buf, 1024);
    let _ = c_close(g_lc.close, fd);
    if n < 0 { ffi::free(buf); die_sys(name); }
    if n == 0 || n == 1024 || ffi::load_u8(buf + ((n - 1) as u64)) != '\n' {
        ffi::free(buf);
        die(str("invalid cgroup attribute ", name)[..]);
    }
    let _ = ffi::bytes(buf, n - 1, out);
    ffi::free(buf);
}

fn read_counter(group_fd: i32, attr: const u8[:], key: const u8[:]) -> u64 {
    var txt: u8[>..] = [];
    read_attr(group_fd, attr, txt);
    var i: i64 = 0;
    while i < txt.len {
        while i < txt.len && (txt[i] == ' ' || txt[i] == '\t' || txt[i] == '\r' || txt[i] == '\n') { i += 1; }
        let ks = i;
        while i < txt.len && txt[i] != ' ' && txt[i] != '\t' && txt[i] != '\r' && txt[i] != '\n' { i += 1; }
        let ke = i;
        while i < txt.len && (txt[i] == ' ' || txt[i] == '\t' || txt[i] == '\r' || txt[i] == '\n') { i += 1; }
        let vs = i;
        while i < txt.len && txt[i] != ' ' && txt[i] != '\t' && txt[i] != '\r' && txt[i] != '\n' { i += 1; }
        let ve = i;
        if ke > ks && ve > vs && cordis_graph::bytes_eq(txt[ks..ke], key) {
            return parse_u64(txt[vs..ve]);
        }
    }
    die(str("missing cgroup counter ", key)[..]);
    0
}

export raw "k_sup_noop_sig" fn noop_sig(sig: i32) { let _ = sig; }

fn stop_signal(sig: i32) -> bool { sig == SIGINT || sig == SIGTERM }

fn pending_stop(stop_set: u64) -> i32 {
    let ts = ffi::alloc(16);
    let sig = c_sigtimedwait(g_lc.sigtimedwait, stop_set, 0, ts);
    ffi::free(ts);
    if stop_signal(sig) { sig } else { 0 }
}

fn parent_of(p: const u8[:]) -> const u8[:] {
    var last: i64 = -1;
    for i in 0..p.len { if p[i] == '/' { last = i; } }
    if last < 0 { return "."; }
    if last == 0 { return "/"; }
    p[0..last]
}

fn filename_of(p: const u8[:]) -> const u8[:] {
    var last: i64 = -1;
    for i in 0..p.len { if p[i] == '/' { last = i; } }
    if last < 0 { return p; }
    p[(last + 1)..p.len]
}

fn main() {
    let av = args();
    if av.len == 2 && cordis_graph::bytes_eq(av[1], "--help") {
        write_stdout(USAGE);
        flush_stdout();
        return;
    }

    var opt_group:    u8[>..] = [];
    var opt_rollback: u8[>..] = [];
    var opt_budget:   u64     = 0;
    var opt_ws = false;
    var opt_reload = cordis_graph::StrList {};
    var opt_args = cordis_graph::StrList {};

    var ai: i64 = 1;
    while ai < av.len && !cordis_graph::bytes_eq(av[ai], "--") {
        let fl = av[ai];
        if cordis_graph::bytes_eq(fl, "--worker-cgroup") && opt_group.len == 0 {
            ai += 1;
            if ai >= av.len { die("missing supervisor option value"); }
            opt_group.append(av[ai]);
        } else if cordis_graph::bytes_eq(fl, "--memory-budget-mib") && opt_budget == 0 {
            ai += 1;
            if ai >= av.len { die("missing supervisor option value"); }
            opt_budget = parse_u64(av[ai]);
            if opt_budget == 0 || opt_budget > 4294967295 { die("invalid memory budget"); }
        } else if cordis_graph::bytes_eq(fl, "--workspace") && !opt_ws {
            opt_ws = true;
        } else if cordis_graph::bytes_eq(fl, "--rollback-file") && opt_rollback.len == 0 {
            ai += 1;
            if ai >= av.len { die("missing supervisor option value"); }
            opt_rollback.append(av[ai]);
        } else if cordis_graph::bytes_eq(fl, "--reload") && opt_reload.items.len == 0 {
            if ai + 3 >= av.len { die("missing supervisor option value"); }
            cordis_graph::strlist_push(opt_reload, av[ai + 1]);
            cordis_graph::strlist_push(opt_reload, av[ai + 2]);
            cordis_graph::strlist_push(opt_reload, av[ai + 3]);
            ai += 3;
        } else {
            die(str("invalid or duplicate supervisor option ", fl)[..]);
        }
        ai += 1;
    }
    if ai >= av.len || av.len - ai - 1 != 8 || opt_group.len == 0 || opt_budget == 0 ||
       (opt_reload.items.len == 0) != (opt_rollback.len == 0) {
        die(USAGE);
    }
    for k in (ai + 1)..av.len { cordis_graph::strlist_push(opt_args, av[k]); }
    let port = parse_u64(cordis_graph::strlist_get(opt_args, 2));
    if port == 0 || port > 65535 { die("the supervisor requires a fixed nonzero port"); }

    init_libc();

    var exe_self: u8[>..] = [];
    if !realpath("/proc/self/exe", exe_self) { die("cannot resolve /proc/self/exe"); }
    let gw_exe = str(parent_of(exe_self[..]), "/k-inference-gateway");

    let gp = cstr_alloc(opt_group[..]);
    let group_fd = c_open3(g_lc.open, gp, O_RDONLY | o_directory() | O_CLOEXEC, 0);
    ffi::free(gp);
    if group_fd < 0 { die_sys("open worker cgroup"); }

    let sfs = ffi::alloc(128);
    if c_fstatfs(g_lc.fstatfs, group_fd, sfs) != 0 { die_sys("stat worker cgroup"); }
    let ftype = ffi::load_u64(sfs);
    ffi::free(sfs);
    if ftype != CGROUP2_SUPER_MAGIC { die("worker cgroup must use cgroup v2"); }

    var mmax: u8[>..] = [];
    var swap: u8[>..] = [];
    var oom:  u8[>..] = [];
    read_attr(group_fd, "memory.max", mmax);
    read_attr(group_fd, "memory.swap.max", swap);
    read_attr(group_fd, "memory.oom.group", oom);
    if cordis_graph::bytes_eq(mmax[..], "max") || parse_u64(mmax[..]) > opt_budget * 1048576 ||
       !cordis_graph::bytes_eq(swap[..], "0") || !cordis_graph::bytes_eq(oom[..], "1") {
        die("worker cgroup needs its own memory cap, no swap and memory.oom.group=1");
    }

    var state_fd: i32 = -1;
    let rb_file = filename_of(opt_rollback[..]);
    if opt_rollback.len > 0 {
        if rb_file.len == 0 { die("expected a rollback file name"); }
        let rdp = cstr_alloc(parent_of(opt_rollback[..]));
        state_fd = c_open3(g_lc.open, rdp, O_RDONLY | o_directory() | O_CLOEXEC, 0);
        ffi::free(rdp);
        if state_fd < 0 { die_sys("open rollback directory"); }
    }
    var rolled_back = false;
    if state_fd >= 0 {
        let stbuf = ffi::alloc(256);
        let rfp = cstr_alloc(rb_file);
        let rc = c_fstatat(g_lc.fstatat, state_fd, rfp, stbuf, AT_SYMLINK_NOFOLLOW);
        ffi::free(rfp);
        if rc == 0 {
            // Check S_IFREG directly from fstatat(state_fd, ..., AT_SYMLINK_NOFOLLOW) to avoid path TOCTOU.
            // Linux struct stat: st_mode is u32 at offset 16 (aarch64 asm-generic) or 24 (x86_64).
            let mode_off: u64 = if is_arm64_host() { 16 } else { 24 };
            let st_mode = ffi::load_u32(stbuf + mode_off);
            if (st_mode & 61440) != 32768 {
                ffi::free(stbuf);
                die("rollback file must be a regular file");
            }
            rolled_back = true;
        } else if cur_errno() != ENOENT {
            ffi::free(stbuf);
            die_sys("stat rollback file");
        }
        ffi::free(stbuf);
    }
    var allow_reload = opt_reload.items.len > 0 && !rolled_back;
    if allow_reload {
        let dot = cstr_alloc(".");
        if c_faccessat(g_lc.faccessat, state_fd, dot, W_OK, 0) != 0 {
            ffi::free(dot);
            die_sys("check rollback directory");
        }
        ffi::free(dot);
    }

    // Install signal masks (sigset_t is 128 bytes on Linux).
    let stop_set = ffi::alloc(128);
    let wait_set = ffi::alloc(128);
    let orig_set = ffi::alloc(128);
    let _ = c_sig1(g_lc.sigemptyset, stop_set);
    let _ = c_sig2(g_lc.sigaddset, stop_set, SIGINT);
    let _ = c_sig2(g_lc.sigaddset, stop_set, SIGTERM);
    ffi::memcpy(wait_set, stop_set, 128);
    let _ = c_sig2(g_lc.sigaddset, wait_set, SIGCHLD);
    if c_sigprocmask(g_lc.sigprocmask, SIG_BLOCK, wait_set, orig_set) != 0 {
        die_sys("block supervisor signals");
    }
    let sa = ffi::alloc(160);
    ffi::store_u64(sa, c_fn_ptr(noop_sig));
    if c_sigaction(g_lc.sigaction, SIGINT, sa, 0) != 0 ||
       c_sigaction(g_lc.sigaction, SIGTERM, sa, 0) != 0 {
        die_sys("install supervisor signals");
    }
    ffi::store_u64(sa, 0); // SIG_DFL
    if c_sigaction(g_lc.sigaction, SIGCHLD, sa, 0) != 0 {
        die_sys("enable child reaping");
    }

    var attempt: i32 = 0;
    loop {
        let s0 = pending_stop(stop_set);
        if s0 != 0 { exit(128 + s0); }
        if read_counter(group_fd, "cgroup.events", "populated") != 0 {
            die("the worker cgroup must be empty and outside the supervisor's cgroup");
        }
        let before = read_counter(group_fd, "memory.events.local", "oom_kill");

        var cmd = cordis_graph::StrList {};
        cordis_graph::strlist_push(cmd, gw_exe[..]);
        for i in 0..opt_args.items.len { cordis_graph::strlist_push(cmd, cordis_graph::strlist_get(opt_args, i)); }
        if allow_reload {
            for i in 0..opt_reload.items.len { cordis_graph::strlist_push(cmd, cordis_graph::strlist_get(opt_reload, i)); }
        }
        if opt_ws { cordis_graph::strlist_push(cmd, "--workspace"); }
        cordis_graph::strlist_push(cmd, "--memory-budget-mib");
        var bstr: u8[>..] = [];
        format(bstr, opt_budget);
        cordis_graph::strlist_push(cmd, bstr[..]);

        let cg_procs = cstr_alloc("cgroup.procs");
        let mem_fd = c_openat4(g_lc.openat, group_fd, cg_procs, O_WRONLY | O_CLOEXEC | o_nofollow(), 0);
        ffi::free(cg_procs);
        if mem_fd < 0 { die_sys("open worker cgroup.procs"); }

        let argv_p = ffi::alloc((cmd.items.len + 1) * 8);
        for i in 0..cmd.items.len {
            ffi::store_u64(argv_p + ((i * 8) as u64), cstr_alloc(cordis_graph::strlist_get(cmd, i)));
        }
        ffi::store_u64(argv_p + ((cmd.items.len * 8) as u64), 0);

        let parent = getpid();
        let pid = c_fork(g_lc.fork);
        if pid < 0 { die_sys("fork inference worker"); }
        if pid == 0 {
            if c_prctl(g_lc.prctl, PR_SET_PDEATHSIG, SIGKILL as u64, 0, 0, 0) != 0 { c_exit_raw(g_lc._exit, 125); }
            if c_getppid(g_lc.getppid) != parent { c_exit_raw(g_lc._exit, 125); }
            let znl = cstr_alloc("0\n");
            if c_write(g_lc.write, mem_fd, znl, 2) != 2 { c_exit_raw(g_lc._exit, 125); }
            let dfl = ffi::alloc(160);
            let _ = c_sigaction(g_lc.sigaction, SIGTERM, dfl, 0);
            let _ = c_sigaction(g_lc.sigaction, SIGINT, dfl, 0);
            let mask = ffi::alloc(128);
            ffi::memcpy(mask, orig_set, 128);
            let _ = c_sig2(g_lc.sigdelset, mask, SIGTERM);
            let _ = c_sig2(g_lc.sigdelset, mask, SIGINT);
            if c_sigprocmask(g_lc.sigprocmask, SIG_SETMASK, mask, 0) != 0 { c_exit_raw(g_lc._exit, 125); }
            let _ = c_execv(g_lc.execv, ffi::load_u64(argv_p), argv_p);
            c_exit_raw(g_lc._exit, 125);
        }
        let _ = c_close(g_lc.close, mem_fd);
        for i in 0..cmd.items.len { ffi::free(ffi::load_u64(argv_p + ((i * 8) as u64))); }
        ffi::free(argv_p);

        var stop_sig: i32 = 0;
        let st_slot = ffi::alloc(4);
        loop {
            let r = c_waitpid(g_lc.waitpid, pid, st_slot, WNOHANG);
            if r == pid { break; }
            if r < 0 {
                if cur_errno() == EINTR { continue; }
                die_sys("wait for inference worker");
            }
            let ev = c_sigwaitinfo(g_lc.sigwaitinfo, wait_set, 0);
            if ev < 0 && cur_errno() != EINTR { die_sys("wait for supervisor signal"); }
            if stop_signal(ev) {
                stop_sig = ev;
                let _ = c_kill(g_lc.kill, pid, ev);
            }
        }
        let status = ffi::load_i32(st_slot);
        ffi::free(st_slot);
        if stop_sig == 0 { stop_sig = pending_stop(stop_set); }
        if stop_sig != 0 { exit(128 + stop_sig); }

        let sig_num = status & 127;
        if sig_num == 0 { exit((status >> 8) & 255); }
        if sig_num != SIGKILL || attempt != 0 { exit(128 + sig_num); }
        let after = read_counter(group_fd, "memory.events.local", "oom_kill");
        if after <= before { exit(128 + SIGKILL); }
        if allow_reload {
            let rfp = cstr_alloc(rb_file);
            let rfd = c_openat4(g_lc.openat, state_fd, rfp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | o_nofollow(), 384);
            ffi::free(rfp);
            if rfd < 0 { die_sys("create rollback file"); }
            let ok_sync = c_fsync(g_lc.fsync, rfd) == 0 && c_fsync(g_lc.fsync, state_fd) == 0;
            let _ = c_close(g_lc.close, rfd);
            if !ok_sync { die_sys("persist rollback file"); }
            allow_reload = false;
        }
        write_stderr(str("gateway supervisor: oom_kill ", before, " -> ", after,
                         ", restarting with the stable lock\n")[..]);
        flush_stderr();
        attempt += 1;
    }
}
