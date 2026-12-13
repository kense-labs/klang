// Paired bootstrap CSV verifier for verification/graph-msbfs-v2/ (6 programs x 30 rounds = 180 rows).
import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" || av[1] == "linux" {
        "./graph_msbfs ./graph_stage ./fat_rmsbfs ./thin_rmsbfs ./fat_graph_csr ./thin_graph_csr"
    } else if av[1] == "windows" {
        "graph_msbfs.exe graph_stage.exe fat_rmsbfs.exe thin_rmsbfs.exe fat_graph_csr.exe thin_graph_csr.exe"
    } else { "" };
    for id in 2 { replay_pairs(av[2], roster, 2, id); }
}
