// Shared roster. Both the runner and the verifier provide check().
fn linux_medium(lines: (const u8[:])[:], matched: bool, portable: bool, output_only: bool, graph_count: i64, expanded: bool, grouped_write: bool = false, list_count: i64 = 5,
                focus: const u8[:] = "") -> i64 {
    var pos = if output_only { 0 } else { 1 };
    pos = check(lines, pos, "sum", "16000000",
        "K/sum.k fat/sum.rs thin/sum.rs",
        "2885487f0bab49ed64d165bce5f7368a7f3b18c376d258751dfd4ecee4e0f4a9");
    pos = check(lines, pos, "push", "16000000",
        if focus == "matrix" || focus == "push-matched" {
            "K/push.k K/push_packed.k K/push_grouped.k K/push_write.k K/push_stop.k K/push_split.k K/push_block.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs fat/ppush.rs thin/ppush.rs fat/plocal.rs thin/plocal.rs fat/prblock.rs thin/prblock.rs fat/prstop.rs thin/prstop.rs"
        } else if focus == "push-block" {
            "K/push.k K/push_packed.k K/push_grouped.k K/push_write.k K/push_stop.k K/push_split.k K/push_block.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs fat/ppush.rs thin/ppush.rs fat/plocal.rs thin/plocal.rs"
        } else if focus == "push" {
            "K/push.k K/push_packed.k K/push_grouped.k K/push_write.k K/push_stop.k K/push_split.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs fat/ppush.rs thin/ppush.rs fat/plocal.rs thin/plocal.rs"
        } else if grouped_write {
            "K/push.k K/push_packed.k K/push_grouped.k K/push_write.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs fat/ppush.rs thin/ppush.rs fat/plocal.rs thin/plocal.rs"
        } else if portable {
            "K/push.k K/push_packed.k K/push_grouped.k fat/push.rs thin/push.rs"
        } else {
            "K/push.k K/push_packed.k K/push_grouped.k fat/push.rs thin/push.rs fat/local.rs thin/local.rs fat/ppush.rs thin/ppush.rs fat/plocal.rs thin/plocal.rs"
        },
        "840820d12c69572aadd14362cadbb7ff850afc2d872d5dda9d0615dd27c4681b");
    pos = check(lines, pos, "strlist", "2000000",
        if list_count == 7 {
            "K/strlist.k K/strlist_borrowed.k K/strlist_offsets.k fat/strlist_owned.rs thin/strlist_owned.rs fat/strlist_borrowed.rs thin/strlist_borrowed.rs"
        } else if list_count == 6 {
            "K/strlist.k K/strlist_borrowed.k fat/strlist_owned.rs thin/strlist_owned.rs fat/strlist_borrowed.rs thin/strlist_borrowed.rs"
        } else {
            "K/strlist.k fat/strlist_owned.rs thin/strlist_owned.rs fat/strlist_borrowed.rs thin/strlist_borrowed.rs"
        },
        "10d0bb7abd9e09b46f72038e958bbce8c6ea09dea62f9becd0c50ef1d9f4615d");
    pos = check(lines, pos, "records", "4000000",
        if focus == "matrix" || focus == "records" {
            "K/records_var.k K/records_inline.k K/records_columns.k K/records_compact.k fat/records.rs thin/records.rs"
        } else {
            "K/records_var.k fat/records.rs thin/records.rs"
        },
        "5177f6ca1737db00359080f3373bffe1838f0c3cfc54b96254a7a85c0932d184");
    pos = check(lines, pos, "tree", "20",
        if focus == "matrix" || focus == "tree" {
            "K/tree.k K/tree_leaf.k fat/tree_box.rs thin/tree_box.rs fat/tree_arena.rs thin/tree_arena.rs fat/tree_box_leaf.rs thin/tree_box_leaf.rs fat/tree_arena_leaf.rs thin/tree_arena_leaf.rs"
        } else { "K/tree.k fat/tree_box.rs thin/tree_box.rs fat/tree_arena.rs thin/tree_arena.rs" },
        "0b5bc7d81fb07a1f2cbadebcca90d854179d15b38a2fbb0c2a1aaa6f02f543a2");
    pos = check(lines, pos, "interp", "20",
        "K/interp.k fat/interp_box.rs thin/interp_box.rs fat/interp_arena.rs thin/interp_arena.rs",
        "3245b940c23378367c6270fdc3dbc487d628f92683a34168dd072ae704bb20c3");
    let graph_names = if portable {
            if graph_count == 11 {
                "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs K/graph_layers.k K/graph_replay.k K/graph_frontier.k"
            } else if graph_count == 12 {
                "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs K/graph_layers.k K/graph_replay.k K/graph_frontier.k K/graph_rows.k"
            } else if graph_count == 13 {
                "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs K/graph_layers.k K/graph_replay.k K/graph_frontier.k K/graph_rows.k K/graph_first.k"
            } else {
                "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs K/graph_layers.k K/graph_replay.k K/graph_frontier.k K/graph_rows.k K/graph_first.k K/graph_index.k"
            }
        } else if expanded {
            "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs K/graph_layers.k K/graph_replay.k fat/rlevel.rs thin/rlevel.rs fat/rrev.rs thin/rrev.rs fat/rfused.rs thin/rfused.rs fat/rreplay.rs thin/rreplay.rs K/graph_frontier.k K/graph_rows.k K/graph_first.k K/graph_index.k fat/spec.rs thin/spec.rs fat/fixed.rs thin/fixed.rs fat/hybrid.rs thin/hybrid.rs fat/split.rs thin/split.rs fat/rows4.rs thin/rows4.rs fat/rows8.rs thin/rows8.rs fat/compact8.rs thin/compact8.rs fat/r75.rs thin/r75.rs fat/rpre16.rs thin/rpre16.rs fat/rpre32.rs thin/rpre32.rs fat/rpre64.rs thin/rpre64.rs fat/rinner.rs thin/rinner.rs fat/rslice.rs thin/rslice.rs"
        } else if matched {
            "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs K/graph_layers.k K/graph_replay.k fat/rlevel.rs thin/rlevel.rs fat/rrev.rs thin/rrev.rs fat/rfused.rs thin/rfused.rs fat/rreplay.rs thin/rreplay.rs"
        } else {
            "K/graph.k K/graph_csr.k fat/graph_nested.rs thin/graph_nested.rs fat/graph_csr.rs thin/graph_csr.rs fat/graph_arena.rs thin/graph_arena.rs"
        };
    var staged_names: u8[>..] = [];
    if graph_count == 51 || graph_count == 52 {
        staged_names.append(graph_names);
        staged_names.append(" K/graph_slice.k K/graph_stage.k K/graph_mixed.k");
        if graph_count == 52 { staged_names.append(" K/row64.k"); }
    }
    pos = check(lines, pos, "graph", "500000",
        if graph_count == 51 || graph_count == 52 { staged_names[..] } else { graph_names },
        "06b3555337d0a1ac1923cc01e3a523a19a4df374565435fb001f9f44dc225f9c");
    pos = check(lines, pos, "words", "4000000",
        if focus == "matrix" || focus == "words-step" {
            "K/words.k K/words_dictionary.k fat/words_hashmap.rs thin/words_hashmap.rs fat/words_open.rs thin/words_open.rs K/words_pair.k fat/words_pair.rs thin/words_pair.rs K/words_step.k fat/words_step.rs thin/words_step.rs"
        } else if focus == "words" {
            "K/words.k K/words_dictionary.k fat/words_hashmap.rs thin/words_hashmap.rs fat/words_open.rs thin/words_open.rs K/words_pair.k fat/words_pair.rs thin/words_pair.rs"
        } else { "K/words.k K/words_dictionary.k fat/words_hashmap.rs thin/words_hashmap.rs fat/words_open.rs thin/words_open.rs" },
        "86f100a1d9f53b4695d42bb07981c266c569881f92ef7815c5c2ccfde7bb1144");
    pos = check(lines, pos, "particles", "1000000",
        "K/particles.k K/particles_scalar.k fat/particles.rs thin/particles.rs fat/particles_scalar.rs thin/particles_scalar.rs",
        "89f150fba813ddf47c6258a5f8a432e21d02285109f67ca01327422d317ee022");
    pos = check(lines, pos, "sexp", "100000",
        if focus == "matrix" || focus == "sexp-matched" {
            "K/sexp.k K/sexp_links.k K/sexp_roots.k fat/sexp_box.rs thin/sexp_box.rs fat/sexp_arena.rs thin/sexp_arena.rs fat/sexp_arena_roots.rs thin/sexp_arena_roots.rs fat/sexp_box_roots.rs thin/sexp_box_roots.rs"
        } else if focus == "sexp" {
            "K/sexp.k K/sexp_links.k K/sexp_roots.k fat/sexp_box.rs thin/sexp_box.rs fat/sexp_arena.rs thin/sexp_arena.rs"
        } else {
            "K/sexp.k K/sexp_links.k fat/sexp_box.rs thin/sexp_box.rs fat/sexp_arena.rs thin/sexp_arena.rs"
        },
        "4eb9865d1ea5026bbc7c38a675f496929d193cfd1210115af945950799a3da85");
    pos = check(lines, pos, "lru", "8000000",
        if portable {
            "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs K/lru_columns.k K/lru_batch.k K/lru_bidirectional.k K/lru_heap.k"
        } else if focus == "matrix" || focus == "lru" {
            "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs fat/dense.rs thin/dense.rs K/lru_columns.k K/lru_batch.k K/lru_bidirectional.k K/lru_heap.k fat/rflat.rs thin/rflat.rs fat/rbatch.rs thin/rbatch.rs fat/rwalk.rs thin/rwalk.rs fat/rbi.rs thin/rbi.rs fat/rheap.rs thin/rheap.rs fat/rlinks.rs thin/rlinks.rs fat/rnext.rs thin/rnext.rs fat/rprev.rs thin/rprev.rs K/lru_tail.k fat/revheap.rs thin/revheap.rs fat/revlink.rs thin/revlink.rs K/lru_window.k"
        } else if expanded {
            "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs fat/dense.rs thin/dense.rs K/lru_columns.k K/lru_batch.k K/lru_bidirectional.k K/lru_heap.k fat/rflat.rs thin/rflat.rs fat/rbatch.rs thin/rbatch.rs fat/rwalk.rs thin/rwalk.rs fat/rbi.rs thin/rbi.rs fat/rheap.rs thin/rheap.rs fat/rlinks.rs thin/rlinks.rs fat/rnext.rs thin/rnext.rs fat/rprev.rs thin/rprev.rs K/lru_tail.k fat/revheap.rs thin/revheap.rs fat/revlink.rs thin/revlink.rs"
        } else if matched {
            "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs fat/dense.rs thin/dense.rs K/lru_columns.k K/lru_batch.k K/lru_bidirectional.k K/lru_heap.k fat/rflat.rs thin/rflat.rs fat/rbatch.rs thin/rbatch.rs fat/rwalk.rs thin/rwalk.rs fat/rbi.rs thin/rbi.rs fat/rheap.rs thin/rheap.rs fat/rlinks.rs thin/rlinks.rs fat/rnext.rs thin/rnext.rs fat/rprev.rs thin/rprev.rs"
        } else {
            "K/lru.k K/lru_dense.k fat/lru_hashmap.rs thin/lru_hashmap.rs fat/lru_open.rs thin/lru_open.rs fat/dense.rs thin/dense.rs"
        },
        "c4d31e25c1ddf44c2da4c7c774e094e33ff2878de9dbb6c6e5c5415089dcfd91");
    pos = check(lines, pos, "scene", "14",
        if focus == "matrix" || focus == "scene" {
            "K/scene.k K/scene_stride.k K/scene_fused.k fat/scene_box.rs thin/scene_box.rs fat/scene_arena.rs thin/scene_arena.rs"
        } else {
            "K/scene.k fat/scene_box.rs thin/scene_box.rs fat/scene_arena.rs thin/scene_arena.rs"
        },
        "2725ce984d7d1b60afac4cc2524f51bc9ff13f06e943d63d34479a22f7994e8f");
    pos = check(lines, pos, "calc", "400000",
        if focus == "matrix" || focus == "calc" {
            "K/calc.k K/calc_table.k fat/calc_box.rs thin/calc_box.rs fat/calc_arena.rs thin/calc_arena.rs"
        } else {
            "K/calc.k fat/calc_box.rs thin/calc_box.rs fat/calc_arena.rs thin/calc_arena.rs"
        },
        "bfe792f085be1473fb18429eada295cec8facba92ea57ac866af6b1f81362969");
    pos = check(lines, pos, "bintrees", "17",
        if focus == "matrix" || focus == "bintrees" {
            "K/bintrees.k K/bintrees_bottom.k fat/bintrees_box.rs thin/bintrees_box.rs fat/bintrees_arena.rs thin/bintrees_arena.rs fat/bintrees_box_bottom.rs thin/bintrees_box_bottom.rs fat/bintrees_arena_bottom.rs thin/bintrees_arena_bottom.rs"
        } else { "K/bintrees.k fat/bintrees_box.rs thin/bintrees_box.rs fat/bintrees_arena.rs thin/bintrees_arena.rs" },
        "f71d35e1d6cfeff9e67d1bb0a56407ec53c80059a74b1efff440ca935dafc13e");
    pos = check(lines, pos, "respond", "400000",
        if focus == "matrix" || focus == "respond" {
            "K/respond.k K/respond_stream.k K/respond_reuse.k fat/respond_dto.rs thin/respond_dto.rs fat/respond_stream.rs thin/respond_stream.rs"
        } else {
            "K/respond.k K/respond_stream.k fat/respond_dto.rs thin/respond_dto.rs fat/respond_stream.rs thin/respond_stream.rs"
        },
        "dd00439dccd2e13fa6f3961bc3a1e89249c5911e3eaf42ae98decfe209199a9f");
    pos = check(lines, pos, "blur", "2048",
        if portable {
            "K/blur.k K/blur_rows.k K/blur_four.k fat/blur_index.rs thin/blur_index.rs fat/blur_windows.rs thin/blur_windows.rs"
        } else {
            "K/blur.k K/blur_rows.k K/blur_four.k fat/blur_index.rs thin/blur_index.rs fat/blur_windows.rs thin/blur_windows.rs fat/blur_four.rs thin/blur_four.rs"
        },
        "ffb41c5f54a3e5f67a740d2adb548b87f3dc6b635d86bd3fd6d705e89a517676");
    return pos;
}

// The matrix combines the latest complete, digest-bearing roster for each case.
let MATRIX_BUILDS = 203;
let MATRIX_ROWS = 7713;
let MATRIX_INPUTS = "ebb249a8b0e95f3935dfed86ceba882913274573eaa7cff89f8da8c4f113ce2c";

fn matrix_medium(lines: (const u8[:])[:]) -> i64 {
    return linux_medium(lines, true, false, false, 51, true, false, 7, "matrix");
}
