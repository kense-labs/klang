import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./tags ./tagloop ./tagmask ../mac/K_push_block.k.bin ../mac/fat_prstop.rs.bin ../mac/thin_prstop.rs.bin ../mac/fat_prblock.rs.bin ../mac/thin_prblock.rs.bin"
    } else if av[1] == "linux" {
        "./tags ./tagloop ./tagmask ../mxlin/K_push_block.k.bin ../mxlin/fat_prstop.rs.bin ../mxlin/thin_prstop.rs.bin ../mxlin/fat_prblock.rs.bin ../mxlin/thin_prblock.rs.bin"
    } else if av[1] == "windows" {
        "tags.exe tagloop.exe tagmask.exe ..\\out\\K_push_block.k.exe ..\\out\\fat_prstop.rs.exe ..\\out\\thin_prstop.rs.exe ..\\out\\fat_prblock.rs.exe ..\\out\\thin_prblock.rs.exe"
    } else { "" };
    for id in 4 { replay_pairs(av[2], roster, 4, id); }
}
