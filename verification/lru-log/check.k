import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./lru_log_safe ./K_lru_window.k.bin ./K_lru_tail.k.bin ./fat_rlog32 ./thin_rlog32 ./fat_revheap.rs.bin ./thin_revheap.rs.bin"
    } else if av[1] == "linux" {
        "./lru_log_safe ../llr342/K_lru_window.k.bin ../llr342/K_lru_tail.k.bin ./fat_rlog32 ./thin_rlog32 ../llr342/fat_revheap.rs.bin ../llr342/thin_revheap.rs.bin"
    } else if av[1] == "windows" {
        "lru_log_safe.exe ..\\wlr342\\K_lru_window.k.exe ..\\wlr342\\K_lru_tail.k.exe fat_rlog32.exe thin_rlog32.exe ..\\wlr342\\fat_revheap.rs.exe ..\\wlr342\\thin_revheap.rs.exe"
    } else { "" };
    for id in 3 { replay_pairs(av[2], roster, 3, id); }
}
