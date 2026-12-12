import std;
import os;

// Windows only. Give each child a fresh path so a previous result cannot
// satisfy the output check before CreateProcess has started the new child.
fn main() {
    let av = args();
    if av.len != 3 || is_dir(av[2]) || file_exists(av[2]) || !make_dir(av[2]) { exit(2); }
    let names = ["K_blur_four.k.exe", "fat_blur_four.rs.exe", "thin_blur_four.rs.exe"];
    let expected = "2048\n502239988\n";
    print("round,slot,program,spawn_ns,ready_ns,total_ns");
    for round in 6 {
        for slot in names.len {
            let name = names[(slot + round) % names.len];
            var cmd: u8[>..] = [];
            cmd.append(av[1]); cmd.push('/'); cmd.append(name); cmd.push(0);
            var path: u8[>..] = [];
            path.append(av[2]); path.push('/'); path.append(str(round * names.len + slot)[..]);
            let start = clock_ns();
            let pid = spawn(cmd[..], path[..], "", 180000);
            let launched = clock_ns();
            if pid < 0 { exit(1); }
            var ready: i64 = 0;
            while clock_ns() - start < 5000000000 {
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
