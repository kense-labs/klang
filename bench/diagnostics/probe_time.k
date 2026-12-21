import std;
import os;
import sha256 from "../../src/k";

fn main() {
    let av = args();
    if av.len != 3 {
        print("usage: probe_time MATRIX_DIR NEW_CAPTURE_FILE");
        exit(2);
    }
    if !is_dir(av[1]) || file_exists(av[2]) || is_dir(av[2]) { exit(2); }
    let names = ["K_interp.k.exe", "fat_interp_box.rs.exe", "thin_interp_box.rs.exe",
                 "fat_interp_arena.rs.exe", "thin_interp_arena.rs.exe"];
    print("round,slot,program,spawn_ns,wait_ns");
    for round in 10 {
        for slot in 5 {
            let name = names[(slot + round) % 5];
            var cmd: u8[>..] = [];
            cmd.append(av[1]); cmd.push('/'); cmd.append(name); cmd.push(0); cmd.push(0);
            let t0 = clock_ns();
            let pid = spawn(cmd[..], av[2], "", 180000);
            let t1 = clock_ns();
            if pid < 0 { exit(1); }
            let rc = wait(pid as u64);
            let t2 = clock_ns();
            child_close(pid as u64);
            var data: u8[>..] = [];
            if rc != 0 || !read_file(av[2], data) { exit(1); }
            var hash: u8[>..] = [];
            sh_sha256_hex(data[..], hash);
            if hash[..] != "3245b940c23378367c6270fdc3dbc487d628f92683a34168dd072ae704bb20c3" { exit(1); }
            print(round, ",", slot, ",", name, ",", t1-t0, ",", t2-t1);
        }
    }
}
