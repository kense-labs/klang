import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./punr16 ./pfix16 ../macpm19/K_push_block.k.bin ../macpm19/fat_prstop.rs.bin ../macpm19/thin_prstop.rs.bin ../macpm19/fat_plocal.rs.bin"
    } else if av[1] == "linux" {
        "./punr16 ./pfix16 ../linpm19/K_push_block.k.bin ../linpm19/fat_prstop.rs.bin ../linpm19/thin_prstop.rs.bin ../linpm19/fat_plocal.rs.bin"
    } else if av[1] == "windows" {
        "punr16.exe pfix16.exe ..\\winpm19\\K_push_block.k.exe ..\\winpm19\\fat_prstop.rs.exe ..\\winpm19\\thin_prstop.rs.exe ..\\winpm19\\fat_plocal.rs.exe"
    } else { "" };
    replay_pairs(av[2], roster, 3, 1);
}
