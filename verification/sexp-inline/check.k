import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" {
        "./sexp_inline ../macsx11/K_sexp_roots.k.bin ./fat_rsexp_inline ./thin_rsexp_inline ../macsx11/fat_sexp_arena_roots.rs.bin ../macsx11/thin_sexp_arena_roots.rs.bin"
    } else if av[1] == "linux" {
        "./sexp_inline ../linux688/sx11/K_sexp_roots.k.bin ./fat_rsexp_inline ./thin_rsexp_inline ../linux688/sx11/fat_sexp_arena_roots.rs.bin ../linux688/sx11/thin_sexp_arena_roots.rs.bin"
    } else if av[1] == "windows" {
        "sexp_inline.exe ..\\..\\sx11\\K_sexp_roots.k.exe fat_rsexp_inline.exe thin_rsexp_inline.exe ..\\..\\sx11\\fat_sexp_arena_roots.rs.exe ..\\..\\sx11\\thin_sexp_arena_roots.rs.exe"
    } else { "" };
    for id in 2 { replay_pairs(av[2], roster, 2, id); }
}
