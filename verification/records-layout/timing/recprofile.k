import std;
import os;
fn main() {
    let av = args();
    let n = av.len - 1;
    print("program,round,slot,spawn_ns,total_ns,build_ns,replay_ns");
    for r in 0..(11 * n) {
        for slot in n {
            let id = (slot + r) % n + 1;
            var cmd: u8[>..] = [];
            cmd.append(av[id][..]); cmd.push(0);
            let start = clock_ns();
            let pid = spawn(cmd[..], "out.txt", "", 0);
            assert(pid >= 0);
            let launched = clock_ns() - start;
            let status = wait(pid as u64);
            let elapsed = clock_ns() - start;
            child_close(pid as u64);
            assert(status == 0);
            var data: u8[>..] = [];
            assert(read_file("out.txt", data));
            let lines = split(data[..], '\n');
            assert(lines.len == 4 && lines[1] == "4000000" && lines[2] == "701055136604" && lines[3].len == 0);
            if r >= n { print(av[id][..], ",", r - n, ",", slot, ",", launched, ",", elapsed, ",", lines[0]); }
        }
    }
}
