import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./windowmerge ../mac/K_lru_window.k.bin ../mac/fat_revheap.rs.bin ../mac/thin_revheap.rs.bin ../mac/fat_rheap.rs.bin ../mac/thin_rheap.rs.bin ../mac/fat_rbi.rs.bin ../mac/thin_rbi.rs.bin ../mac/fat_revlink.rs.bin ../mac/thin_revlink.rs.bin"
    } else if av[1] == "linux" {
        "./windowmerge ../mxlin/K_lru_window.k.bin ../mxlin/fat_revheap.rs.bin ../mxlin/thin_revheap.rs.bin ../mxlin/fat_rheap.rs.bin ../mxlin/thin_rheap.rs.bin ../mxlin/fat_rbi.rs.bin ../mxlin/thin_rbi.rs.bin ../mxlin/fat_revlink.rs.bin ../mxlin/thin_revlink.rs.bin"
    } else if av[1] == "windows" {
        "windowmerge.exe ..\\out\\K_lru_window.k.exe ..\\out\\fat_revheap.rs.exe ..\\out\\thin_revheap.rs.exe ..\\out\\fat_rheap.rs.exe ..\\out\\thin_rheap.rs.exe ..\\out\\fat_rbi.rs.exe ..\\out\\thin_rbi.rs.exe ..\\out\\fat_revlink.rs.exe ..\\out\\thin_revlink.rs.exe"
    } else { "" };
    replay_pairs(av[2], roster, 2, 0);
}
