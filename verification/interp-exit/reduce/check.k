import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./reduce ../mac/K_interp.k.bin ../mac/fat_interp_arena.rs.bin ../mac/thin_interp_arena.rs.bin ../mac/fat_interp_box.rs.bin ../mac/thin_interp_box.rs.bin"
    } else if av[1] == "linux" {
        "./reduce ../mxlin/K_interp.k.bin ../mxlin/fat_interp_arena.rs.bin ../mxlin/thin_interp_arena.rs.bin ../mxlin/fat_interp_box.rs.bin ../mxlin/thin_interp_box.rs.bin"
    } else if av[1] == "windows" {
        "reduce.exe ..\\out\\K_interp.k.exe ..\\out\\fat_interp_arena.rs.exe ..\\out\\thin_interp_arena.rs.exe ..\\out\\fat_interp_box.rs.exe ..\\out\\thin_interp_box.rs.exe"
    } else { "" };
    replay_pairs(av[2], roster, 2, 0);
}
