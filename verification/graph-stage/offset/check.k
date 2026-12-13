import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./stageraw32 ./stageearly ./mac/K_graph_stage.k.bin ./mac/fat_r75.rs.bin ./mac/thin_r75.rs.bin ./mac/fat_rpre32.rs.bin ./mac/thin_rpre32.rs.bin ./mac/fat_rslice.rs.bin ./mac/thin_rslice.rs.bin"
    } else if av[1] == "linux" {
        "./stageraw32 ./stageearly ../lg52/K_graph_stage.k.bin ../lg52/fat_r75.rs.bin ../lg52/thin_r75.rs.bin ../lg52/fat_rpre32.rs.bin ../lg52/thin_rpre32.rs.bin ../lg52/fat_rslice.rs.bin ../lg52/thin_rslice.rs.bin"
    } else if av[1] == "windows" {
        "stageraw32.exe stageearly.exe ..\\wg52\\K_graph_stage.k.exe ..\\wg52\\fat_r75.rs.exe ..\\wg52\\thin_r75.rs.exe ..\\wg52\\fat_rpre32.rs.exe ..\\wg52\\thin_rpre32.rs.exe ..\\wg52\\fat_rslice.rs.exe ..\\wg52\\thin_rslice.rs.exe"
    } else { "" };
    for id in 3 { replay_pairs(av[2], roster, 3, id); }
}
