// The K standard library: `sys` — read-only host facts and platform device probes.
namespace sys;

import std;
import os;

// On macOS with an Apple IOAccelerator, returns iogpu.wired_limit_mb (0 if ENOENT, -1 if unavailable).
// On non-Apple platforms, always returns -1 with zero framework link dependencies.
extern fn apple_gpu_wired_limit_mb() -> i64 = "k_sys_apple_gpu_wired_limit_mb";

fn uname_release(out: u8[>..]&) -> bool { return os::uname_release(out); }
fn cpu_count() -> i64 { return os::cpu_count(); }
fn cpu_brand(out: u8[>..]&) -> bool { return os::cpu_brand(out); }
fn mem_total_bytes() -> i64 { return os::mem_total_bytes(); }
fn mem_available_bytes() -> i64 { return os::mem_available_bytes(); }
fn disk_stats(path: const u8[:]) -> os::DiskStats, bool { return os::disk_stats(path); }
fn host_uuid(out: u8[>..]&) -> bool { return os::host_uuid(out); }
