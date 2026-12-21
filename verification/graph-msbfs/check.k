import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./graph_msbfs ./stageraw32 ./mac/K_graph_stage.k.bin ./fat_rmsbfs ./thin_rmsbfs ./mac/fat_r75.rs.bin ./mac/thin_r75.rs.bin ./mac/fat_rslice.rs.bin ./mac/thin_rslice.rs.bin"
    } else if av[1] == "linux" {
        "./graph_msbfs ./stageraw32 ../lg52/K_graph_stage.k.bin ./fat_rmsbfs ./thin_rmsbfs ../lg52/fat_r75.rs.bin ../lg52/thin_r75.rs.bin ../lg52/fat_rslice.rs.bin ../lg52/thin_rslice.rs.bin"
    } else if av[1] == "windows" {
        "graph_msbfs.exe stageraw32.exe ..\\wg52\\K_graph_stage.k.exe fat_rmsbfs.exe thin_rmsbfs.exe ..\\wg52\\fat_r75.rs.exe ..\\wg52\\thin_r75.rs.exe ..\\wg52\\fat_rslice.rs.exe ..\\wg52\\thin_rslice.rs.exe"
    } else { "" };
    for id in 3 { replay_pairs(av[2], roster, 3, id); }
}
