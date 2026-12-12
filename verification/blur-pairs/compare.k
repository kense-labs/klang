import std;
import os;
fn main() {
    let av = args();
    let n = av.len - 1;
    assert(n == 10);
    var reference: u8[>..] = [];
    for r in 0..(4 * n) {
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
            if r == 0 && slot == 0 { reference.append(data[..]); }
            assert(data.len > 0 && data[..] == reference[..]);
            if r >= n { print(av[id][..], ",", r - n, ",", slot, ",", elapsed); }
        }
    }
}
