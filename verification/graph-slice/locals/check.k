import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./rawe32 ./row64 ../mac/K_graph_slice.k.bin ../mac/fat_rslice.rs.bin ../mac/thin_rslice.rs.bin ../mac/thin_rpre32.rs.bin ../mac/fat_rows8.rs.bin"
    } else if av[1] == "linux" {
        "./rawe32 ./row64 ../mxlin/K_graph_slice.k.bin ../mxlin/fat_rslice.rs.bin ../mxlin/thin_rslice.rs.bin ../mxlin/thin_rpre32.rs.bin ../mxlin/fat_rows8.rs.bin"
    } else if av[1] == "windows" {
        "rawe32.exe row64.exe ..\\out\\K_graph_slice.k.exe ..\\out\\fat_rslice.rs.exe ..\\out\\thin_rslice.rs.exe ..\\out\\thin_rpre32.rs.exe ..\\out\\fat_rows8.rs.exe"
    } else { "" };
    for id in 3 { replay_pairs(av[2], roster, 3, id); }
}
