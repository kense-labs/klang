import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    require_row(av[1] == "macos" || av[1] == "linux" || av[1] == "windows", 0);
    let names = if av[1] == "windows" {
        "qcopy.exe ..\\out\\K_graph_slice.k.exe ..\\out\\fat_r75.rs.exe ..\\out\\thin_r75.rs.exe ..\\out\\fat_rows8.rs.exe ..\\out\\thin_rows8.rs.exe ..\\out\\fat_rinner.rs.exe ..\\out\\thin_rinner.rs.exe"
    } else {
        "./qcopy ./K_graph_slice.k ./fat_r75.rs ./thin_r75.rs ./fat_rows8.rs ./thin_rows8.rs ./fat_rinner.rs ./thin_rinner.rs"
    };
    replay_pairs(av[2], names, 2, 0);
}
