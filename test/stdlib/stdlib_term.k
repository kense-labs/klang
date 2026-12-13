import std;
import os;
import term;

fn main() {
    var plat: u8[>..] = [];
    assert(host_os(plat));
    let is_posix = plat[..] != "windows" && plat[..] != "wasi";
    assert(term::uses_vt_input() == is_posix);

    // Probe TTY state and viewport queries cleanly (may be redirected in test runners).
    let tty = term::is_tty_io();
    let w, h, sz_ok = term::size();
    let pw, ph, px_ok = term::pixels();
    if sz_ok {
        assert(w > 0 && h > 0);
    } else {
        assert(w == 0 && h == 0);
    }
    if px_ok {
        assert(pw >= 0 && ph >= 0);
    } else {
        assert(pw == 0 && ph == 0);
    }

    // Raw mode lifecycle, alt-screen flag, and generation/size snapshots.
    let gen0 = term::raw_generation();
    let rw0, rh0 = term::raw_size();
    assert(rw0 == -1 && rh0 == -1);
    assert(term::disable_raw()); // idempotent when depth == 0
    term::set_alt_screen(true);
    term::set_alt_screen(false);
    if !tty {
        if term::enable_raw() {
            // Half-TTY environments (e.g. PTY stdin with piped stdout) can still
            // enter raw mode on stdin; ensure matching disable_raw restores state.
            assert(term::raw_generation() == gen0 + 1);
            assert(term::disable_raw());
            assert(term::raw_generation() == gen0 + 2);
        } else {
            assert(term::raw_generation() == gen0);
        }
    }

    // Cursor position returns false on POSIX/WASI (pure K uses DSR).
    let cx, cy, cur_ok = term::cursor_position();
    if is_posix || plat[..] == "wasi" {
        assert(!cur_ok && cx == 0 && cy == 0);
    }

    // Empty read_raw returns 0 on POSIX and -1 on Windows/WASI.
    var empty_buf: u8[0] = [];
    let rr = term::read_raw(empty_buf[..], 0);
    if is_posix { assert(rr == 0); } else { assert(rr == -1); }

    // Win32 raw record reader returns -1 on POSIX/WASI.
    var rec = term::WinInputRecord { .. };
    if is_posix || plat[..] == "wasi" {
        assert(term::read_win_record(rec, 0) == -1);
        assert(rec.event_type == 0);
    }

    // Reliable write & write_cursor (empty writes are no-ops; write final "ok\n").
    assert(term::write(""));
    let wc_ok = term::write_cursor("", 0, 0);
    if is_posix || plat[..] == "wasi" { assert(wc_ok); }
    assert(term::write("ok\n"));
}
