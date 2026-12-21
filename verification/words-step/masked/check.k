import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    require_row(av[1] == "macos" || av[1] == "linux" || av[1] == "windows", 0);
    let names = if av[1] == "windows" {
        "masked.exe bits.exe baseline.exe bits32fat.exe bits32thin.exe bits64fat.exe bits64thin.exe basefat.exe basethin.exe"
    } else {
        "./masked ./bits ./baseline ./bits32fat ./bits32thin ./bits64fat ./bits64thin ./basefat ./basethin"
    };
    replay_pairs(av[2], names, 3, 0);
}
