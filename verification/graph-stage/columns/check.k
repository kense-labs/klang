import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    if av[1] == "joint" {
        let joint = "./coledge ./K_graph_stage.k ./clangcoledge ./cgraph_stage ./fat_rslice.rs ./thin_rslice.rs";
        for id in 4 { replay_pairs(av[2], joint, 4, id); }
        return;
    }
    require_row(av[1] == "macos" || av[1] == "linux" || av[1] == "windows" || av[1] == "clang", 0);
    let names = if av[1] == "windows" {
        "coledge.exe ..\\out\\K_graph_stage.k.exe ..\\out\\fat_rpre32.rs.exe ..\\out\\thin_rpre32.rs.exe ..\\out\\fat_rinner.rs.exe ..\\out\\thin_rinner.rs.exe ..\\out\\fat_rslice.rs.exe ..\\out\\thin_rslice.rs.exe"
    } else if av[1] == "clang" {
        "./clangcoledge ./cgraph_stage ./fat_rpre32.rs ./thin_rpre32.rs ./fat_rinner.rs ./thin_rinner.rs ./fat_rslice.rs ./thin_rslice.rs"
    } else {
        "./coledge ./K_graph_stage.k ./fat_rpre32.rs ./thin_rpre32.rs ./fat_rinner.rs ./thin_rinner.rs ./fat_rslice.rs ./thin_rslice.rs"
    };
    replay_pairs(av[2], names, 2, 0);
}
