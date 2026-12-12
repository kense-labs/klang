import std;
import os;
import sha256 from "../../src/k";

fn blur_names() -> (const u8[:])[9] {
    return ["K_blur.k", "K_blur_rows.k", "K_blur_four.k",
                 "fat_blur_index.rs", "thin_blur_index.rs",
                 "fat_blur_windows.rs", "thin_blur_windows.rs",
                 "fat_blur_four.rs", "thin_blur_four.rs"];
}

fn main() {
    let av = args();
    if av.len == 3 && av[1] == "--check" {
        summarize(av[2]);
        return;
    }
    if av.len != 2 { exit(2); }
    probe_ready(av[1]);
}

// Measure the observation of the full blur payload separately from exit.
// Keep collecting until both EOF and process completion. Never subtract a
// fixed delay from the measured process time.
fn probe_ready(dir: const u8[:]) {
    var hos: u8[>..] = [];
    if !is_dir(dir) || !host_os(hos) { exit(2); }
    let suffix = if hos[..] == "windows" { ".exe" } else { ".bin" };
    let names = blur_names();
    print("round,slot,program,spawn_ns,ready_ns,total_ns");
    for round in names.len {
        for slot in names.len {
            let name = names[(slot + round) % names.len];
            var cmd: u8[>..] = [];
            cmd.append(dir); cmd.push('/'); cmd.append(name); cmd.append(suffix); cmd.push(0);
            var data: u8[>..] = [];
            let start = clock_ns();
            let pid = proc_spawn_ex(cmd[..], "", "", true, "", true, false);
            let spawned = clock_ns();
            if pid < 0 { exit(1); }
            var ready: i64 = 0;
            var eof = false;
            var done = false;
            while !done || !eof {
                if clock_ns() - start >= 180000000000 { break; }
                let mask = proc_poll(pid, 1);
                if mask < 0 { break; }
                done = (mask & 4) != 0;
                if !eof && (done || (mask & 1) != 0) {
                    let got = proc_read_out(pid, data, 16 - data.len);
                    if got == 0 { eof = true; }
                    if got == -1 || data.len > 15 { break; }
                    if data.len == 15 && ready == 0 { ready = clock_ns(); }
                }
            }
            if !done { let _ = proc_kill(pid, 9); }
            let rc = proc_wait(pid);
            let end = clock_ns();
            proc_close(pid);
            if !eof || !done || rc != 0 || data.len != 15 || ready == 0 ||
               end - start >= 180000000000 { exit(1); }
            var hash: u8[>..] = [];
            sh_sha256_hex(data[..], hash);
            if hash[..] != "ffb41c5f54a3e5f67a740d2adb548b87f3dc6b635d86bd3fd6d705e89a517676" { exit(1); }
            print(round, ",", slot, ",", name, ",", spawned-start, ",", ready-start, ",", end-start);
        }
    }
}

// The three timestamps are elapsed nanoseconds from the same start.
fn number(s: const u8[:]) -> i64 {
    let n, ok = parse_int(s);
    if !ok || n < 0 || str(n)[..] != s { exit(1); }
    return n;
}

fn summarize(path: const u8[:]) {
    var input: u8[>..] = [];
    if !read_file(path, input) { exit(2); }
    let names = blur_names();
    let lines = split(input[..], '\n');
    if lines.len != 83 || lines[82].len != 0 ||
       lines[0] != "round,slot,program,spawn_ns,ready_ns,total_ns" { exit(1); }
    var gaps: i64[9][9] = [[0; 9]; 9];
    var all: i64[81] = [0; 81];
    var slow = 0;
    for i in 81 {
        let row = split(lines[i + 1], ',');
        let round = i / 9;
        let slot = i % 9;
        let id = (round + slot) % 9;
        if row.len != 6 || number(row[0]) != round || number(row[1]) != slot ||
           row[2] != names[id] { exit(1); }
        let launched = number(row[3]);
        let ready = number(row[4]);
        let end = number(row[5]);
        if launched > ready || ready == 0 || ready > end || end >= 180000000000 { exit(1); }
        gaps[id][round] = end - ready;
        all[i] = end - ready;
        if all[i] > 1900000000 { slow++; }
    }
    print("program,median_gap_ns,over_1900ms");
    for id in 9 {
        var delayed = 0;
        for gap in gaps[id] { if gap > 1900000000 { delayed++; } }
        sort(gaps[id][..]);
        print(names[id], ",", gaps[id][4], ",", delayed);
    }
    sort(all[..]);
    print("all,", all[40], ",", slow);
}
