import os;
import paired_screen from "../..";
fn main() {
    let av = args();
    let split_group = av.len == 4 && av[3] == "--split";
    let group20 = av.len == 4 && av[3] == "--group20";
    let fused = av.len == 4 && av[3] == "--fused";
    require_row((av.len == 3 || split_group || group20 || fused) && (av[1] == "arm" || av[1] == "windows"), 0);
    let roster = if fused && av[1] == "windows" {
        "pfuse.exe pg20.exe rfabsfat.exe rfabsthin.exe rfgroupfat.exe rfgroupthin.exe ptabs20fat.exe ptabs20thin.exe ptgroup20fat.exe ptgroup20thin.exe"
    } else if fused {
        "./pfuse ./pg20 ./rfabsfat ./rfabsthin ./rfgroupfat ./rfgroupthin ./ptabs20fat ./ptabs20thin ./ptgroup20fat ./ptgroup20thin"
    } else if group20 && av[1] == "windows" {
        "pg20.exe pg16.exe ptgroup20fat.exe ptgroup20thin.exe ptabs20fat.exe ptabs20thin.exe ptabs16fat.exe ptabs16thin.exe"
    } else if group20 {
        "./pg20 ./pg16 ./ptgroup20fat ./ptgroup20thin ./ptabs20fat ./ptabs20thin ./ptabs16fat ./ptabs16thin"
    } else if split_group && av[1] == "windows" {
        "pg16.exe pa12.exe ptgroup16fat.exe ptgroup16thin.exe ptabs16fat.exe ptabs16thin.exe ra12fat.exe ra12thin.exe"
    } else if split_group {
        "./pg16 ./pa12 ./ptgroup16fat ./ptgroup16thin ./ptabs16fat ./ptabs16thin ./ra12fat ./ra12thin"
    } else if av[1] == "windows" {
        "pa8.exe pa12.exe ra8fat.exe ra8thin.exe ra12fat.exe ra12thin.exe pm12fat.exe pm12thin.exe"
    } else {
        "./pa8 ./pa12 ./ra8fat ./ra8thin ./ra12fat ./ra12thin ./pm12fat ./pm12thin"
    };
    replay_pairs(av[2], roster);
}
