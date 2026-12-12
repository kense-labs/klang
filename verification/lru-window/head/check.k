import os;
import paired_screen from "../..";

fn main() {
    let av = args();
    let matched = av.len == 4 && av[3] == "--matched";
    require_row(av.len == 3 || matched, 0);
    let roster = if av[1] == "macos" {
        if matched {
            "./headlate ../macfull1/K_lru_tail.k.bin ./hrevfat ./hrevthin ../macfull1/fat_revheap.rs.bin ../macfull1/thin_revheap.rs.bin"
        } else {
            "./headlate ./headtail ../macfull1/K_lru_tail.k.bin ../macfull1/K_lru_heap.k.bin ../macfull1/fat_revheap.rs.bin ../macfull1/thin_revheap.rs.bin"
        }
    } else if av[1] == "linux" {
        if matched {
            "./headlate ../lr34/K_lru_tail.k.bin ./hrevfat ./hrevthin ../lr34/fat_revheap.rs.bin ../lr34/thin_revheap.rs.bin"
        } else {
            "./headlate ./headtail ../lr34/K_lru_tail.k.bin ../lr34/K_lru_heap.k.bin ../lr34/fat_revheap.rs.bin ../lr34/thin_revheap.rs.bin"
        }
    } else if av[1] == "windows" {
        if matched {
            "headlate.exe K_lru_tail.k.exe hrevfat.exe hrevthin.exe fat_revheap.rs.exe thin_revheap.rs.exe"
        } else {
            "headlate.exe headtail.exe K_lru_tail.k.exe K_lru_heap.k.exe fat_revheap.rs.exe thin_revheap.rs.exe"
        }
    } else { "" };
    require_row(roster.len > 0, 0);
    replay_pairs(av[2], roster, if matched { 2 } else { 4 }, 0);
}
