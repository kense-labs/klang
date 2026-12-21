// The K standard library: `term`: thin cross-platform terminal TTY control
// primitives backed by src/runtime/runtime_os.h (POSIX termios/poll/SIGWINCH,
// Windows Console API, and WASI stubs). Escape-sequence and Win32 record
// decoding stays in pure K.

namespace term;

import std;

// Raw Win32 INPUT_RECORD scalar payload returned by `read_win_record`.
struct WinInputRecord {
    event_type: i32 = 0,
    a:          i32 = 0,
    b:          i32 = 0,
    c:          i32 = 0,
    d:          i32 = 0,
    e:          u32 = 0,
    f:          u32 = 0,
    win_left:   i32 = 0,
    win_top:    i32 = 0,
}

// Platform capability probes.
// `uses_vt_input` is true on POSIX and false on Windows and WASI.
extern fn uses_vt_input() -> bool = "k_term_uses_vt_input";
// True when both stdin and stdout are attached to an interactive terminal.
extern fn is_tty_io() -> bool = "k_term_is_tty_io";

extern fn size_raw(width: i32&, height: i32&) -> bool = "k_term_size";
extern fn pixels_raw(width: i32&, height: i32&) -> bool = "k_term_pixels";
extern fn raw_size_raw(width: i32&, height: i32&) = "k_term_raw_size";
extern fn cursor_position_raw(x: i32&, y: i32&) -> bool = "k_term_cursor_position";

// Visible terminal viewport size in character cells: (width, height, ok).
fn size() -> i32, i32, bool {
    var width:  i32 = 0;
    var height: i32 = 0;
    let ok = size_raw(width, height);
    return width, height, ok;
}

// Terminal viewport pixel dimensions: (width, height, ok).
fn pixels() -> i32, i32, bool {
    var width:  i32 = 0;
    var height: i32 = 0;
    let ok = pixels_raw(width, height);
    return width, height, ok;
}

// Reference-counted raw terminal mode lifecycle and emergency restore state.
extern fn enable_raw() -> bool = "k_term_enable_raw";
extern fn disable_raw() -> bool = "k_term_disable_raw";
extern fn set_alt_screen(active: bool) = "k_term_set_alt_screen";
extern fn raw_generation() -> i64 = "k_term_raw_generation";

// Viewport size captured when entering outermost raw mode, or (-1, -1) outside raw mode.
fn raw_size() -> i32, i32 {
    var width:  i32 = -1;
    var height: i32 = -1;
    raw_size_raw(width, height);
    return width, height;
}

// Reliable terminal output and cursor synchronization.
extern fn write(bytes: const u8[:]) -> bool = "k_term_write";
extern fn write_cursor(bytes: const u8[:], x: i32, y: i32) -> bool = "k_term_write_cursor";

// Cursor position relative to the visible window on Windows; returns (0, 0, false) on POSIX/WASI.
fn cursor_position() -> i32, i32, bool {
    var x: i32 = 0;
    var y: i32 = 0;
    let ok = cursor_position_raw(x, y);
    return x, y, ok;
}

// POSIX raw stdin read with SIGWINCH self-pipe wakeup: > 0 bytes read, 0 timeout/resize, -1 EOF/error.
// Returns -1 on Windows and WASI.
extern fn read_raw(out: u8[:], timeout_ms: i32) -> i32 = "k_term_read_raw";

// Windows Console single raw INPUT_RECORD read: 1 record read, 0 timeout, -1 error/unsupported.
extern fn read_win_record(event_type: i32&, a: i32&, b: i32&, c: i32&, d: i32&,
                          e: u32&, f: u32&, win_left: i32&, win_top: i32&,
                          timeout_ms: i32) -> i32 = "k_term_read_win_record";

fn read_win_record(rec: WinInputRecord&, timeout_ms: i32) -> i32 {
    var et: i32 = 0; var a: i32 = 0; var b: i32 = 0; var c: i32 = 0; var d: i32 = 0;
    var e:  u32 = 0; var f: u32 = 0; var wl: i32 = 0; var wt: i32 = 0;
    let rc = read_win_record(et, a, b, c, d, e, f, wl, wt, timeout_ms);
    rec = WinInputRecord {
        event_type: et, a: a, b: b, c: c, d: d, e: e, f: f, win_left: wl, win_top: wt,
    };
    return rc;
}
