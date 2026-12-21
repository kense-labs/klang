// Windows diagnostic for the three known short-output programs only.
// Use a fresh directory and an outer timeout. Results include process exit.
import std;
import os;

fn main() {
    let av = args();
    if av.len != 5 || file_exists(av[1]) || is_dir(av[1]) || !make_dir(av[1]) { exit(2); }
    var path: u8[>..] = [];
    path.append(av[1]); path.append("/result.txt");
    print("round,slot,program,pipe,launch_ns,total_ns");
    for r in 36 {
        for slot in 6 {
            let id = (r + slot) % 6;
            let program = id % 3;
            let pipe = id >= 3;
            var cmd: u8[>..] = [];
            cmd.append(av[2 + program]); cmd.push(0);
            var data: u8[>..] = [];
            let begin = clock_ns();
            let pid = if pipe { proc_spawn_ex(cmd[..], "", "", true, "", true, false) }
                      else { spawn(cmd[..], path[..], "", 0) };
            let launch = clock_ns();
            if pid < 0 { exit(1); }
            let status = if pipe { proc_wait(pid) } else { wait(pid as u64) };
            let end = clock_ns();
            if pipe {
                // At most 17 bytes expected. Reject partial, excess or missing output.
                let count = proc_read_out(pid, data, 64);
                let extra = proc_read_out(pid, data, 64);
                proc_close(pid);
                if count <= 0 || extra != 0 { exit(1); }
            } else {
                child_close(pid as u64);
                if !read_file(path[..], data) { exit(1); }
            }
            if status != 0 || data[..] != "4500000\n12991077\n" { exit(1); }
            if r >= 6 {
                print(r - 6, ",", slot, ",", program, ",", id / 3, ",", launch - begin, ",", end - begin);
            }
        }
    }
}
