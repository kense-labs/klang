// Shared 16-benchmark canonical single-commit E2E roster (sizes and SHA-256 digests
// match bench/diagnostics/linux_medium.k). Used by both run_e2e.k and check.k.

fn e2e_case_count() -> i64 { 16 }

fn e2e_case_name(i: i64) -> const u8[:] {
    if i == 0 { return "sum"; }
    if i == 1 { return "push"; }
    if i == 2 { return "strlist"; }
    if i == 3 { return "records"; }
    if i == 4 { return "tree"; }
    if i == 5 { return "interp"; }
    if i == 6 { return "graph"; }
    if i == 7 { return "words"; }
    if i == 8 { return "particles"; }
    if i == 9 { return "sexp"; }
    if i == 10 { return "lru"; }
    if i == 11 { return "scene"; }
    if i == 12 { return "calc"; }
    if i == 13 { return "bintrees"; }
    if i == 14 { return "respond"; }
    return "blur";
}

fn e2e_case_size(i: i64) -> const u8[:] {
    if i == 0 { return "16000000"; }
    if i == 1 { return "16000000"; }
    if i == 2 { return "2000000"; }
    if i == 3 { return "4000000"; }
    if i == 4 { return "20"; }
    if i == 5 { return "20"; }
    if i == 6 { return "500000"; }
    if i == 7 { return "4000000"; }
    if i == 8 { return "1000000"; }
    if i == 9 { return "100000"; }
    if i == 10 { return "8000000"; }
    if i == 11 { return "14"; }
    if i == 12 { return "400000"; }
    if i == 13 { return "17"; }
    if i == 14 { return "400000"; }
    return "2048";
}

fn e2e_case_sha(i: i64) -> const u8[:] {
    if i == 0 { return "2885487f0bab49ed64d165bce5f7368a7f3b18c376d258751dfd4ecee4e0f4a9"; }
    if i == 1 { return "840820d12c69572aadd14362cadbb7ff850afc2d872d5dda9d0615dd27c4681b"; }
    if i == 2 { return "10d0bb7abd9e09b46f72038e958bbce8c6ea09dea62f9becd0c50ef1d9f4615d"; }
    if i == 3 { return "5177f6ca1737db00359080f3373bffe1838f0c3cfc54b96254a7a85c0932d184"; }
    if i == 4 { return "0b5bc7d81fb07a1f2cbadebcca90d854179d15b38a2fbb0c2a1aaa6f02f543a2"; }
    if i == 5 { return "3245b940c23378367c6270fdc3dbc487d628f92683a34168dd072ae704bb20c3"; }
    if i == 6 { return "06b3555337d0a1ac1923cc01e3a523a19a4df374565435fb001f9f44dc225f9c"; }
    if i == 7 { return "86f100a1d9f53b4695d42bb07981c266c569881f92ef7815c5c2ccfde7bb1144"; }
    if i == 8 { return "89f150fba813ddf47c6258a5f8a432e21d02285109f67ca01327422d317ee022"; }
    if i == 9 { return "4eb9865d1ea5026bbc7c38a675f496929d193cfd1210115af945950799a3da85"; }
    if i == 10 { return "c4d31e25c1ddf44c2da4c7c774e094e33ff2878de9dbb6c6e5c5415089dcfd91"; }
    if i == 11 { return "2725ce984d7d1b60afac4cc2524f51bc9ff13f06e943d63d34479a22f7994e8f"; }
    if i == 12 { return "bfe792f085be1473fb18429eada295cec8facba92ea57ac866af6b1f81362969"; }
    if i == 13 { return "f71d35e1d6cfeff9e67d1bb0a56407ec53c80059a74b1efff440ca935dafc13e"; }
    if i == 14 { return "dd00439dccd2e13fa6f3961bc3a1e89249c5911e3eaf42ae98decfe209199a9f"; }
    return "ffb41c5f54a3e5f67a740d2adb548b87f3dc6b635d86bd3fd6d705e89a517676";
}

// Space-separated labels: first is always K/<path>, followed by optional matched Rust
// controls (fat/thin), then original bench/rust controls (fat/thin).
fn e2e_case_roster(i: i64) -> const u8[:] {
    if i == 0 { return "K/bench/klang/sum.k fat/bench/rust/sum.rs thin/bench/rust/sum.rs"; }
    if i == 1 { return "K/bench/klang/push_block.k fat/verification/push-clean/prstop.rs thin/verification/push-clean/prstop.rs fat/verification/push-clean/plocal.rs thin/verification/push-clean/plocal.rs fat/bench/rust/push.rs thin/bench/rust/push.rs"; }
    if i == 2 { return "K/bench/klang/strlist_borrowed.k fat/bench/rust/strlist_borrowed.rs thin/bench/rust/strlist_borrowed.rs fat/bench/rust/strlist_owned.rs thin/bench/rust/strlist_owned.rs"; }
    if i == 3 { return "K/bench/klang/records_compact.k fat/verification/platforms/pure-k-e2e/matched/rrecords_compact.rs thin/verification/platforms/pure-k-e2e/matched/rrecords_compact.rs fat/bench/rust/records.rs thin/bench/rust/records.rs"; }
    if i == 4 { return "K/bench/klang/tree_leaf.k fat/verification/platforms/pure-k-e2e/matched/rtree_leaf.rs thin/verification/platforms/pure-k-e2e/matched/rtree_leaf.rs fat/bench/rust/tree_arena.rs thin/bench/rust/tree_arena.rs fat/bench/rust/tree_box.rs thin/bench/rust/tree_box.rs"; }
    if i == 5 { return "K/bench/klang/interp_eval8.k fat/verification/interp-eval8/rinterp_eval8.rs thin/verification/interp-eval8/rinterp_eval8.rs fat/bench/rust/interp_arena.rs thin/bench/rust/interp_arena.rs"; }
    if i == 6 { return "K/bench/klang/graph_msbfs.k fat/verification/graph-msbfs/rmsbfs.rs thin/verification/graph-msbfs/rmsbfs.rs fat/bench/rust/graph_csr.rs thin/bench/rust/graph_csr.rs"; }
    if i == 7 { return "K/bench/klang/words_carry.k fat/verification/platforms/pure-k-e2e/matched/rwords_carry.rs thin/verification/platforms/pure-k-e2e/matched/rwords_carry.rs fat/bench/rust/words_open.rs thin/bench/rust/words_open.rs fat/bench/rust/words_hashmap.rs thin/bench/rust/words_hashmap.rs"; }
    if i == 8 { return "K/bench/klang/particles_vec.k fat/verification/clang-float-vec/rptabs32.rs thin/verification/clang-float-vec/rptabs32.rs fat/bench/rust/particles_scalar.rs thin/bench/rust/particles_scalar.rs"; }
    if i == 9 { return "K/bench/klang/sexp_inline.k fat/verification/sexp-inline/rsexp_inline.rs thin/verification/sexp-inline/rsexp_inline.rs fat/bench/rust/sexp_arena.rs thin/bench/rust/sexp_arena.rs"; }
    if i == 10 { return "K/bench/klang/lru_log.k fat/verification/lru-log/rlog32.rs thin/verification/lru-log/rlog32.rs fat/bench/rust/lru_open.rs thin/bench/rust/lru_open.rs"; }
    if i == 11 { return "K/bench/klang/scene_stride.k fat/bench/rust/scene_arena.rs thin/bench/rust/scene_arena.rs"; }
    if i == 12 { return "K/bench/klang/calc_table.k fat/bench/rust/calc_arena.rs thin/bench/rust/calc_arena.rs"; }
    if i == 13 { return "K/bench/klang/bintrees_bottom.k fat/verification/platforms/pure-k-e2e/matched/rbintrees_bottom.rs thin/verification/platforms/pure-k-e2e/matched/rbintrees_bottom.rs fat/bench/rust/bintrees_arena.rs thin/bench/rust/bintrees_arena.rs"; }
    if i == 14 { return "K/bench/klang/respond_reuse.k fat/bench/rust/respond_stream.rs thin/bench/rust/respond_stream.rs"; }
    return "K/bench/klang/blur_four.k fat/verification/platforms/pure-k-e2e/matched/rblur_four.rs thin/verification/platforms/pure-k-e2e/matched/rblur_four.rs fat/bench/rust/blur_windows.rs thin/bench/rust/blur_windows.rs fat/bench/rust/blur_index.rs thin/bench/rust/blur_index.rs";
}

// Index in roster where original bench/rust controls start (1 if bench/rust is already same-algorithm).
fn e2e_case_orig_start(i: i64) -> i64 {
    if i == 1 { return 5; } // push: 1..4 are prstop/plocal, 5..6 are bench/rust/push.rs
    if i == 3 || i == 4 || i == 5 || i == 6 || i == 7 || i == 8 || i == 9 || i == 10 || i == 13 || i == 15 { return 3; } // 1..2 matched, 3.. orig
    return 1;
}
