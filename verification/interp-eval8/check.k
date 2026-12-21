import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" || av[1] == "linux" {
        "./interp_eval8 ./k_interp_orig ./fat_rinterp_eval8 ./thin_rinterp_eval8 ./fat_interp_arena ./thin_interp_arena"
    } else if av[1] == "windows" {
        "interp_eval8.exe k_interp_orig.exe fat_rinterp_eval8.exe thin_rinterp_eval8.exe fat_interp_arena.exe thin_interp_arena.exe"
    } else { "" };
    for id in 2 { replay_pairs(av[2], roster, 2, id); }
}
