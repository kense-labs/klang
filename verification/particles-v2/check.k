// Paired bootstrap CSV verifier for verification/particles-v2/ (6 programs x 30 rounds = 180 rows).
import os;
import paired_screen from "..";

fn main() {
    let av = args();
    require_row(av.len == 3, 0);
    let roster = if av[1] == "macos" || av[1] == "linux-gcc" || av[1] == "linux-clang" {
        "./particles_vec ./particles_scalar ./fat_rptabs32 ./thin_rptabs32 ./fat_particles_scalar ./thin_particles_scalar"
    } else if av[1] == "windows" {
        "particles_vec.exe particles_scalar.exe fat_rptabs32.exe thin_rptabs32.exe fat_particles_scalar.exe thin_particles_scalar.exe"
    } else { "" };
    for id in 2 { replay_pairs(av[2], roster, 2, id); }
}
