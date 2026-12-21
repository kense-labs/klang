import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./b16 ./b32 ./b128 ../mac/K_sum.k.bin ../mac/fat_sum.rs.bin ../mac/thin_sum.rs.bin"
    } else if av[1] == "linux" {
        "./b16 ./b32 ./b128 ../mxlin/K_sum.k.bin ../mxlin/fat_sum.rs.bin ../mxlin/thin_sum.rs.bin"
    } else if av[1] == "windows" {
        "b16.exe b32.exe b128.exe ..\\out\\K_sum.k.exe ..\\out\\fat_sum.rs.exe ..\\out\\thin_sum.rs.exe"
    } else { "" };
    replay_pairs(av[2], roster, 4, 0);
}
