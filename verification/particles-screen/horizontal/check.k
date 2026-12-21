import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" || av[1] == "linux-mixed" {
        "./linear ./pg20 ./axis40fat ./axis40thin ./axis32fat ./axis32thin ./ptabs20fat ./ptgroup20fat"
    } else if av[1] == "linux" {
        "./linear ./pg20gcc ./axis40fat ./axis40thin ./axis32fat ./axis32thin ./ptabs20fat ./ptgroup20fat"
    } else if av[1] == "linux-clang" {
        "./linearclang ./pg20clang ./axis40fat ./axis40thin ./axis32fat ./axis32thin ./ptabs20fat ./ptgroup20fat"
    } else if av[1] == "windows" {
        "linear.exe pg20.exe axis40fat.exe axis40thin.exe axis32fat.exe axis32thin.exe ptabs20fat.exe ptgroup20fat.exe"
    } else { "" };
    require_row(roster.len > 0, 0);
    replay_pairs(av[2], roster, 2, 0);
}
