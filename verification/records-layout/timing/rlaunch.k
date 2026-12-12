import std;
import os;
fn main() {
    let av = args();
    for r in 22 {
        for s in 2 {
            let k = (r + s) % 2;
            var cmd: u8[>..] = [];
            cmd.append(av[1][..]); cmd.push(0);
            let start = clock_ns();
            let pid = spawn(cmd[..], if k == 0 { "launchout.txt" } else { "" }, "", 0);
            let launched = clock_ns() - start;
            assert(pid >= 0);
            let status = wait(pid as u64);
            let elapsed = clock_ns() - start;
            child_close(pid as u64);
            assert(status == 0);
            if r >= 2 { print("measure,", r - 2, ",", s, ",", k, ",", launched, ",", elapsed); }
        }
    }
}
