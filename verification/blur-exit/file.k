import std;
import os;

// Windows executable names. Unix hosts can link the native executables
// under the same names. Give each launch a fresh file to avoid stale output.
// In blocking mode use an outer timeout for the entire invocation.
fn matrix_names() -> (const u8[:])[14] {
    return ["K_blur.k.exe", "K_blur_rows.k.exe", "K_blur_four.k.exe",
            "fat_blur_index.rs.exe", "thin_blur_index.rs.exe",
            "fat_blur_windows.rs.exe", "thin_blur_windows.rs.exe",
            "fat_blur_four.rs.exe", "thin_blur_four.rs.exe",
            "K_interp.k.exe", "fat_interp_arena.rs.exe", "thin_interp_arena.rs.exe",
            "fat_interp_box.rs.exe", "thin_interp_box.rs.exe"];
}

fn interp_names() -> (const u8[:])[6] {
    return ["../bits/reduce.exe", "K_interp.k.exe", "fat_interp_arena.rs.exe",
            "thin_interp_arena.rs.exe", "fat_interp_box.rs.exe", "thin_interp_box.rs.exe"];
}

fn main() {
    let av = args();
    if av.len == 3 && (av[1] == "--check-matrix" || av[1] == "--check-interp" || av[1] == "--group-matrix") {
        summarize(av[2], av[1] == "--group-matrix", av[1] == "--check-interp");
        return;
    }
    let interp = av.len == 4 && av[3] == "--interp";
    let matrix = interp || (av.len == 4 && av[3] == "--matrix");
    if (av.len != 3 && !matrix) || is_dir(av[2]) || file_exists(av[2]) || !make_dir(av[2]) { exit(2); }
    let original = ["K_blur_four.k.exe", "fat_blur_four.rs.exe", "thin_blur_four.rs.exe"];
    let all_names = matrix_names();
    let variants = interp_names();
    let names = if interp { variants[..] } else if matrix { all_names[..] } else { original[..] };
    let rounds = if matrix { names.len } else { 6 };
    print("round,slot,program,spawn_ns,ready_ns,total_ns");
    for round in rounds {
        for slot in names.len {
            let id = (slot + round) % names.len;
            let name = names[id];
            let expected = if !interp && id < 9 { "2048\n502239988\n" } else { "294997\n950682\n" };
            var cmd: u8[>..] = [];
            cmd.append(av[1]); cmd.push('/'); cmd.append(name); cmd.push(0);
            var path: u8[>..] = [];
            path.append(av[2]); path.push('/'); path.append(str(round * names.len + slot)[..]);
            let start = clock_ns();
            let pid = spawn(cmd[..], path[..], "", if matrix { 0 } else { 180000 });
            let launched = clock_ns();
            if pid < 0 { exit(1); }
            var ready: i64 = 0;
            let limit = if matrix { 15000000000 } else { 5000000000 };
            while clock_ns() - start < limit {
                var data: u8[>..] = [];
                if read_file(path[..], data) && data[..] == expected {
                    ready = clock_ns();
                    break;
                }
                sleep_ms(5);
            }
            let status = wait(pid as u64);
            let end = clock_ns();
            child_close(pid as u64);
            var final: u8[>..] = [];
            if status != 0 || ready == 0 || !read_file(path[..], final) || final[..] != expected { exit(1); }
            print(round, ",", slot, ",", name, ",", launched - start, ",", ready - start, ",", end - start);
        }
    }
}

// Replay the complete rotation. The capture process must also exit
// successfully. No timing is removed from the end-to-end measurements.
fn number(s: const u8[:]) -> i64 {
    let n, ok = parse_int(s);
    if !ok || n < 0 || str(n)[..] != s { exit(1); }
    return n;
}

fn median(values: i64[:]) -> f64 {
    sort(values);
    let mid = values.len / 2;
    return values[mid-1] * 0.5 + values[mid] * 0.5;
}

fn summarize(path: const u8[:], grouped: bool, interp: bool) {
    let all_names = matrix_names();
    let variants = interp_names();
    let names = if interp { variants[..] } else { all_names[..] };
    let n = names.len;
    var data: u8[>..] = [];
    if !read_file(path, data) { exit(2); }
    let rows = split(data[..], '\n');
    if rows.len != n * n + 2 || rows[n*n+1].len != 0 ||
       rows[0] != "round,slot,program,spawn_ns,ready_ns,total_ns" { exit(1); }
    var launch: i64[14][14] = [[0; 14]; 14];
    var ready: i64[14][14] = [[0; 14]; 14];
    var gap: i64[14][14] = [[0; 14]; 14];
    var total: i64[14][14] = [[0; 14]; 14];
    for r in n {
        for slot in n {
            let id = (r + slot) % n;
            let row = split(rows[1 + n*r + slot], ',');
            if row.len != 6 || number(row[0]) != r || number(row[1]) != slot ||
               row[2] != names[id] { exit(1); }
            let a = number(row[3]);
            let b = number(row[4]);
            let c = number(row[5]);
            if a > b || b == 0 || b > c { exit(1); }
            launch[id][r] = a;
            ready[id][r] = b;
            gap[id][r] = c - b;
            total[id][r] = c;
        }
    }
    let groups = ["blur_K", "blur_Rust", "interp_K", "interp_Rust"];
    print("group,samples,median_launch_ns,median_ready_ns,median_gap_ns,median_total_ns,gaps_over_1900ms");
    for group in (if grouped { groups.len } else { n }) {
        var launches: i64[..84] = [];
        var outputs: i64[..84] = [];
        var gaps: i64[..84] = [];
        var totals: i64[..84] = [];
        var slow = 0;
        for id in n {
            let which = if id < 3 { 0 } else if id < 9 { 1 } else if id == 9 { 2 } else { 3 };
            if (if grouped { which } else { id }) != group { continue; }
            for r in n {
                launches.push(launch[id][r]);
                outputs.push(ready[id][r]);
                gaps.push(gap[id][r]);
                totals.push(total[id][r]);
                if gap[id][r] > 1900000000 { slow++; }
            }
        }
        let label = if grouped { groups[group] } else { names[group] };
        print(label, ",", gaps.len, ",", median(launches[..]), ",", median(outputs[..]),
              ",", median(gaps[..]), ",", median(totals[..]), ",", slow);
    }
}
