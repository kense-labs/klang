import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "../macblock/K_push_block.k.bin ../macblock/K_push_split.k.bin ./prblockfat ./prblockthin ./prstopfat ./prstopthin ../macblock/fat_plocal.rs.bin ../macblock/thin_plocal.rs.bin"
    } else if av[1] == "linux" {
        "../blockresults/K_push_block.k.bin ../blockresults/K_push_split.k.bin ./prblockfat ./prblockthin ./prstopfat ./prstopthin ../blockresults/fat_plocal.rs.bin ../blockresults/thin_plocal.rs.bin"
    } else if av[1] == "windows" {
        "..\\blockresults\\K_push_block.k.exe ..\\blockresults\\K_push_split.k.exe prblockfat.exe prblockthin.exe prstopfat.exe prstopthin.exe ..\\blockresults\\fat_plocal.rs.exe ..\\blockresults\\thin_plocal.rs.exe"
    } else { "" };
    replay_pairs(av[2], roster);
}
