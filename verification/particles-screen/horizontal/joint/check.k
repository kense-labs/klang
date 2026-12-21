import os;
import paired_screen from "../../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    require_row(av[1] == "windows" || av[1] == "linux" || av[1] == "macos", 0);
    let roster = if av[1] == "windows" {
        "jlinear.exe linear.exe joint32fat.exe joint32thin.exe joint40fat.exe joint40thin.exe axis32fat.exe axis32thin.exe"
    } else {
        "./jlinear ./linear ./joint32fat ./joint32thin ./joint40fat ./joint40thin ./axis32fat ./axis32thin"
    };
    replay_pairs(av[2], roster, 2, 0);
}
