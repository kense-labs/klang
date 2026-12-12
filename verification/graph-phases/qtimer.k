import std;
import os;
fn main() {
    let av = args();
    let n = av.len - 1;
    for r in 0..(11 * n) {
        for slot in n {
            let id = (slot + r) % n + 1;
            var cmd: u8[>..] = [];
            cmd.append(av[id][..]); cmd.push(0);
            let start = clock_ns();
            let pid = spawn(cmd[..], "out.txt", "", 0);
            assert(pid >= 0);
            let status = wait(pid as u64);
            let elapsed = clock_ns() - start;
            child_close(pid as u64);
            assert(status == 0);
            var data: u8[>..] = [];
            assert(read_file("out.txt", data));
            var clean: u8[>..] = [];
            for c in data { if c != 13 { clean.push(c); } }
            let lines = split(clean[..], '\n');
            assert(lines.len == 4 && lines[0] == "4500000" && lines[1] == "12991077");
            if r >= n { print(av[id][..], ",", r - n, ",", slot, ",", elapsed, ",", lines[2]); }
        }
    }
}
