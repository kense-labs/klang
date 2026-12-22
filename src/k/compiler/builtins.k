// Pure-K self-hosted compiler — builtin function table (`src/builtins.h`).
// Uses O(1) length + first-byte dispatch (zero hash table allocation).

import strutil;
import .ast;

// Builtin flags (matching src/builtins.h BuiltinFlags)
const BF_MEMBER:    u16 = 1;
const BF_PROPERTY:  u16 = 2;
const BF_TYARGS:    u16 = 4;
const BF_WRITE:     u16 = 8;
const BF_REUSABLE:  u16 = 16;
const BF_SHRINKS:   u16 = 32;
const BF_SLICEPOOL: u16 = 64;
const BF_OUTARG:    u16 = 128;

// Receiver kind masks (matching src/builtins.h BuiltinRecv)
const BR_FIXED:      u8 = 1;
const BR_VAR:        u8 = 2;
const BR_LIMITED:    u8 = 4;
const BR_GROW:       u8 = 8;
const BR_GROWSHRINK: u8 = 16;
const BR_SLICE:      u8 = 32;
const BR_ANY:        u8 = 63;
const BR_GROWABLE:   u8 = 28; // LIMITED | GROW | GROWSHRINK
const BR_INDEXABLE:  u8 = 29; // FIXED | LIMITED | GROW | GROWSHRINK
const BR_SHRINKABLE: u8 = 28; // LIMITED | GROWSHRINK | GROW

// Builtin kinds (matching src/builtins.h BuiltinKind)
const B_NONE:                   i8 = -1;
const B_PRINT:                  i8 = 0;
const B_STR:                    i8 = 1;
const B_FORMAT:                 i8 = 2;
const B_ASSERT:                 i8 = 3;
const B_ABORT:                  i8 = 4;
const B_EXIT:                   i8 = 5;
const B_HARDWARE_THREADS:       i8 = 6;
const B_THREAD_SPAWN:           i8 = 7;
const B_THREAD_SPAWN_CONTAINED: i8 = 8;
const B_THREAD_WAIT:            i8 = 9;
const B_QPUT:                   i8 = 10;
const B_QGET:                   i8 = 11;
const B_QPOLL:                  i8 = 12;
const B_QLIMIT:                 i8 = 13;
const B_DEFAULT:                i8 = 14;
const B_COPY:                   i8 = 15;
const B_MOVE_FROM:              i8 = 16;
const B_TO_BYTES:               i8 = 17;
const B_BYTES_OF:               i8 = 18;
const B_FROM_BYTES:             i8 = 19;
const B_EMBED_SHADER:           i8 = 20;
const B_EMBED_FILE:             i8 = 21;
const B_FILE:                   i8 = 22;
const B_LINE:                   i8 = 23;
const B_LEN:                    i8 = 24;
const B_CAP:                    i8 = 25;
const B_INDEX_OF:               i8 = 26;
const B_RANGE_INDEX:            i8 = 27;
const B_CHECK_LENGTH:           i8 = 28;
const B_PUSH:                   i8 = 29;
const B_APPEND:                 i8 = 30;
const B_POP:                    i8 = 31;
const B_POP_N:                  i8 = 32;
const B_RESIZE:                 i8 = 33;
const B_CLEAR:                  i8 = 34;
const B_ALLOC_INDEX:            i8 = 35;
const B_ALLOC_REF:              i8 = 36;
const B_FREE:                   i8 = 37;
const B_ALLOC_SLICE:            i8 = 38;
const B_REALLOC_SLICE:          i8 = 39;
const B_FREE_SLICE:             i8 = 40;
const B_C_FN_PTR:               i8 = 41;
const B_PROVE:                  i8 = 42;
const B_REQUIRE:                i8 = 43;
const B_ENSURE:                 i8 = 44;
const B_OLD:                    i8 = 45;
const B_DISTINCT:               i8 = 46;
const B_SEQ_EMPTY:              i8 = 47;
const B_SEQ_LEN:                i8 = 48;
const B_SEQ_GET:                i8 = 49;
const B_SEQ_PUSH:               i8 = 50;
const B_SEQ_SET:                i8 = 51;
const B_SEQ_POP:                i8 = 52;
const B_MAP_EMPTY:              i8 = 53;
const B_MAP_CONTAINS:           i8 = 54;
const B_MAP_GET:                i8 = 55;
const B_MAP_PUT:                i8 = 56;
const B_MAP_REMOVE:             i8 = 57;
const B_COUNT:                  i8 = 58;

struct BuiltinMeta {
    minargs: u8  = 0,
    maxargs: u8  = 0,
    arg_ch:  u8  = 0, // 0=custom/none, 'i', 'e', 'a'
    ret_ch:  u8  = 0, // 0=custom/void, 'i', 'e', 'r', 's'
    recv:    u8  = 0,
    flags:   u16 = 0,
}

fn comp_recv_kind_of(tid: u32) -> u8 {
    if tid == NO_ID { return 0; }
    let t = g_ast_types[tid as i64];
    if t.kind == TY_SLICE { return BR_SLICE; }
    if t.kind != TY_ARRAY { return 0; }
    match t.akind {
        AK_FIXED => BR_FIXED,
        AK_VAR => BR_VAR,
        AK_LIMITED => BR_LIMITED,
        AK_GROW => BR_GROW,
        AK_GROWSHRINK => BR_GROWSHRINK,
        _ => 0,
    }
}

// O(1) length + first-byte dispatch over all 41 builtin names.
fn comp_lookup_builtin(name: const u8[:]) -> i8 {
    let n = name.len;
    if n < 3 || n > 22 { return B_NONE; }
    let c0 = name[0];
    match n {
        3 => {
            if c0 == 's' && sh_bytes_eq(name, "str") { return B_STR; }
            if c0 == 'l' && sh_bytes_eq(name, "len") { return B_LEN; }
            if c0 == 'c' && sh_bytes_eq(name, "cap") { return B_CAP; }
            if c0 == 'p' && sh_bytes_eq(name, "pop") { return B_POP; }
            if c0 == 'o' && sh_bytes_eq(name, "old") { return B_OLD; }
        },
        4 => {
            if c0 == 'e' && sh_bytes_eq(name, "exit") { return B_EXIT; }
            if c0 == 'q' {
                if sh_bytes_eq(name, "qput") { return B_QPUT; }
                if sh_bytes_eq(name, "qget") { return B_QGET; }
            }
            if c0 == 'c' && sh_bytes_eq(name, "copy") { return B_COPY; }
            if c0 == 'p' && sh_bytes_eq(name, "push") { return B_PUSH; }
            if c0 == 'f' && sh_bytes_eq(name, "free") { return B_FREE; }
        },
        5 => {
            if c0 == 'p' {
                if sh_bytes_eq(name, "print") { return B_PRINT; }
                if sh_bytes_eq(name, "pop_n") { return B_POP_N; }
                if sh_bytes_eq(name, "prove") { return B_PROVE; }
            }
            if c0 == 'a' && sh_bytes_eq(name, "abort") { return B_ABORT; }
            if c0 == 'q' && sh_bytes_eq(name, "qpoll") { return B_QPOLL; }
            if c0 == 'c' && sh_bytes_eq(name, "clear") { return B_CLEAR; }
        },
        6 => {
            if c0 == 'f' && sh_bytes_eq(name, "format") { return B_FORMAT; }
            if c0 == 'a' {
                if sh_bytes_eq(name, "assert") { return B_ASSERT; }
                if sh_bytes_eq(name, "append") { return B_APPEND; }
            }
            if c0 == 'q' && sh_bytes_eq(name, "qlimit") { return B_QLIMIT; }
            if c0 == 'r' && sh_bytes_eq(name, "resize") { return B_RESIZE; }
        },
        7 => {
            if c0 == 'd' && sh_bytes_eq(name, "default") { return B_DEFAULT; }
            if c0 == 's' {
                if sh_bytes_eq(name, "seq_len") { return B_SEQ_LEN; }
                if sh_bytes_eq(name, "seq_get") { return B_SEQ_GET; }
                if sh_bytes_eq(name, "seq_set") { return B_SEQ_SET; }
                if sh_bytes_eq(name, "seq_pop") { return B_SEQ_POP; }
            }
            if c0 == 'm' {
                if sh_bytes_eq(name, "map_get") { return B_MAP_GET; }
                if sh_bytes_eq(name, "map_put") { return B_MAP_PUT; }
            }
        },
        8 => {
            if c0 == 't' && sh_bytes_eq(name, "to_bytes") { return B_TO_BYTES; }
            if c0 == 'b' && sh_bytes_eq(name, "bytes_of") { return B_BYTES_OF; }
            if c0 == 's' {
                if sh_bytes_eq(name, "src_file") { return B_FILE; }
                if sh_bytes_eq(name, "src_line") { return B_LINE; }
                if sh_bytes_eq(name, "seq_push") { return B_SEQ_PUSH; }
            }
            if c0 == 'i' && sh_bytes_eq(name, "index_of") { return B_INDEX_OF; }
            if c0 == 'c' && sh_bytes_eq(name, "c_fn_ptr") { return B_C_FN_PTR; }
            if c0 == 'd' && sh_bytes_eq(name, "distinct") { return B_DISTINCT; }
        },
        9 => {
            if c0 == 'm' {
                if sh_bytes_eq(name, "move_from") { return B_MOVE_FROM; }
                if sh_bytes_eq(name, "map_empty") { return B_MAP_EMPTY; }
            }
            if c0 == 's' && sh_bytes_eq(name, "seq_empty") { return B_SEQ_EMPTY; }
            if c0 == 'a' && sh_bytes_eq(name, "alloc_ref") { return B_ALLOC_REF; }
        },
        10 => {
            if c0 == 'f' {
                if sh_bytes_eq(name, "from_bytes") { return B_FROM_BYTES; }
                if sh_bytes_eq(name, "free_slice") { return B_FREE_SLICE; }
            }
            if c0 == 'e' && sh_bytes_eq(name, "embed_file") { return B_EMBED_FILE; }
            if c0 == 'm' && sh_bytes_eq(name, "map_remove") { return B_MAP_REMOVE; }
            if c0 == '_' && sh_bytes_eq(name, "__k_ensure") { return B_ENSURE; }
        },
        11 => {
            if c0 == 't' && sh_bytes_eq(name, "thread_wait") { return B_THREAD_WAIT; }
            if c0 == 'r' && sh_bytes_eq(name, "range_index") { return B_RANGE_INDEX; }
            if c0 == 'a' {
                if sh_bytes_eq(name, "alloc_index") { return B_ALLOC_INDEX; }
                if sh_bytes_eq(name, "alloc_slice") { return B_ALLOC_SLICE; }
            }
            if c0 == '_' && sh_bytes_eq(name, "__k_require") { return B_REQUIRE; }
        },
        12 => {
            if c0 == 't' && sh_bytes_eq(name, "thread_spawn") { return B_THREAD_SPAWN; }
            if c0 == 'e' && sh_bytes_eq(name, "embed_shader") { return B_EMBED_SHADER; }
            if c0 == 'c' && sh_bytes_eq(name, "check_length") { return B_CHECK_LENGTH; }
            if c0 == 'm' && sh_bytes_eq(name, "map_contains") { return B_MAP_CONTAINS; }
        },
        13 => {
            if c0 == 'r' && sh_bytes_eq(name, "realloc_slice") { return B_REALLOC_SLICE; }
        },
        16 => {
            if c0 == 'h' && sh_bytes_eq(name, "hardware_threads") { return B_HARDWARE_THREADS; }
        },
        22 => {
            if c0 == 't' && sh_bytes_eq(name, "thread_spawn_contained") { return B_THREAD_SPAWN_CONTAINED; }
        },
        _ => {},
    }
    return B_NONE;
}

fn comp_builtin_meta(k: i8) -> BuiltinMeta {
    match k {
        B_PRINT => BuiltinMeta { minargs: 0, maxargs: 99 },
        B_STR => BuiltinMeta { minargs: 0, maxargs: 99 },
        B_FORMAT => BuiltinMeta { minargs: 1, maxargs: 99, recv: BR_GROWABLE, flags: BF_MEMBER | BF_WRITE },
        B_ASSERT => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_PROVE => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_REQUIRE => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_ENSURE => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_OLD => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_DISTINCT => BuiltinMeta { minargs: 2, maxargs: 2 },
        B_SEQ_EMPTY => BuiltinMeta { minargs: 0, maxargs: 0, flags: BF_TYARGS },
        B_SEQ_LEN => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_SEQ_GET => BuiltinMeta { minargs: 2, maxargs: 2 },
        B_SEQ_PUSH => BuiltinMeta { minargs: 2, maxargs: 2 },
        B_SEQ_SET => BuiltinMeta { minargs: 3, maxargs: 3 },
        B_SEQ_POP => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_MAP_EMPTY => BuiltinMeta { minargs: 0, maxargs: 0, flags: BF_TYARGS },
        B_MAP_CONTAINS => BuiltinMeta { minargs: 2, maxargs: 2 },
        B_MAP_GET => BuiltinMeta { minargs: 2, maxargs: 2 },
        B_MAP_PUT => BuiltinMeta { minargs: 3, maxargs: 3 },
        B_MAP_REMOVE => BuiltinMeta { minargs: 2, maxargs: 2 },
        B_ABORT => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_EXIT => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_HARDWARE_THREADS => BuiltinMeta { minargs: 0, maxargs: 0, ret_ch: 'i' },
        B_THREAD_SPAWN => BuiltinMeta { minargs: 1, maxargs: 99, ret_ch: 'i' },
        B_THREAD_SPAWN_CONTAINED => BuiltinMeta { minargs: 1, maxargs: 99, ret_ch: 'i' },
        B_THREAD_WAIT => BuiltinMeta { minargs: 1, maxargs: 2, flags: BF_OUTARG },
        B_QPUT => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_QGET => BuiltinMeta { minargs: 0, maxargs: 1, flags: BF_TYARGS },
        B_QPOLL => BuiltinMeta { minargs: 0, maxargs: 0, flags: BF_TYARGS },
        B_QLIMIT => BuiltinMeta { minargs: 1, maxargs: 1, flags: BF_TYARGS },
        B_DEFAULT => BuiltinMeta { minargs: 0, maxargs: 0, flags: BF_TYARGS },
        B_COPY => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_MOVE_FROM => BuiltinMeta { minargs: 2, maxargs: 2, recv: BR_SLICE, flags: BF_MEMBER | BF_WRITE },
        B_TO_BYTES => BuiltinMeta { minargs: 1, maxargs: 2, recv: BR_ANY, flags: BF_MEMBER | BF_OUTARG },
        B_BYTES_OF => BuiltinMeta { minargs: 1, maxargs: 1, recv: BR_ANY, flags: BF_MEMBER },
        B_FROM_BYTES => BuiltinMeta { minargs: 1, maxargs: 1, flags: BF_TYARGS },
        B_EMBED_SHADER => BuiltinMeta { minargs: 1, maxargs: 99 },
        B_EMBED_FILE => BuiltinMeta { minargs: 1, maxargs: 1 },
        B_FILE => BuiltinMeta { minargs: 0, maxargs: 0 },
        B_LINE => BuiltinMeta { minargs: 0, maxargs: 0, ret_ch: 'i' },
        B_LEN => BuiltinMeta { minargs: 1, maxargs: 1, ret_ch: 'i', recv: BR_ANY, flags: BF_MEMBER | BF_PROPERTY },
        B_CAP => BuiltinMeta { minargs: 1, maxargs: 1, ret_ch: 'i', recv: BR_LIMITED, flags: BF_MEMBER | BF_PROPERTY },
        B_INDEX_OF => BuiltinMeta { minargs: 2, maxargs: 2, ret_ch: 'i', recv: BR_INDEXABLE, flags: BF_MEMBER },
        B_RANGE_INDEX => BuiltinMeta { minargs: 2, maxargs: 3, ret_ch: 'i', recv: BR_INDEXABLE, flags: BF_MEMBER },
        B_CHECK_LENGTH => BuiltinMeta { minargs: 2, maxargs: 3, arg_ch: 'i', ret_ch: 'i', recv: BR_GROW | BR_GROWSHRINK, flags: BF_MEMBER },
        B_PUSH => BuiltinMeta { minargs: 2, maxargs: 2, arg_ch: 'e', ret_ch: 'r', recv: BR_GROWABLE, flags: BF_MEMBER | BF_WRITE },
        B_APPEND => BuiltinMeta { minargs: 2, maxargs: 2, arg_ch: 'a', recv: BR_GROWABLE, flags: BF_MEMBER | BF_WRITE },
        B_POP => BuiltinMeta { minargs: 1, maxargs: 1, ret_ch: 'e', recv: BR_SHRINKABLE, flags: BF_MEMBER | BF_WRITE | BF_SHRINKS },
        B_POP_N => BuiltinMeta { minargs: 2, maxargs: 2, arg_ch: 'i', recv: BR_SHRINKABLE, flags: BF_MEMBER | BF_WRITE | BF_SHRINKS },
        B_RESIZE => BuiltinMeta { minargs: 2, maxargs: 3, recv: BR_SHRINKABLE, flags: BF_MEMBER | BF_WRITE | BF_SHRINKS },
        B_CLEAR => BuiltinMeta { minargs: 1, maxargs: 1, recv: BR_SHRINKABLE, flags: BF_MEMBER | BF_WRITE | BF_SHRINKS },
        B_ALLOC_INDEX => BuiltinMeta { minargs: 2, maxargs: 2, arg_ch: 'e', ret_ch: 'i', recv: BR_GROW, flags: BF_MEMBER | BF_WRITE | BF_REUSABLE },
        B_ALLOC_REF => BuiltinMeta { minargs: 2, maxargs: 2, arg_ch: 'e', ret_ch: 'r', recv: BR_GROW, flags: BF_MEMBER | BF_WRITE | BF_REUSABLE },
        B_FREE => BuiltinMeta { minargs: 2, maxargs: 2, arg_ch: 'i', recv: BR_GROW, flags: BF_MEMBER | BF_WRITE | BF_REUSABLE },
        B_ALLOC_SLICE => BuiltinMeta { minargs: 2, maxargs: 2, ret_ch: 's', recv: BR_GROW, flags: BF_MEMBER | BF_WRITE | BF_SLICEPOOL },
        B_REALLOC_SLICE => BuiltinMeta { minargs: 3, maxargs: 3, ret_ch: 's', recv: BR_GROW, flags: BF_MEMBER | BF_WRITE | BF_SLICEPOOL },
        B_FREE_SLICE => BuiltinMeta { minargs: 2, maxargs: 2, recv: BR_GROW, flags: BF_MEMBER | BF_WRITE | BF_SLICEPOOL },
        B_C_FN_PTR => BuiltinMeta { minargs: 1, maxargs: 1 },
        _ => BuiltinMeta {},
    }
}

fn comp_builtin_grows(k: i8) -> const u8[:] {
    match k {
        B_FORMAT => "format into",
        B_THREAD_WAIT => "append to",
        B_TO_BYTES => "append to",
        B_PUSH => "push into",
        B_APPEND => "append to",
        B_RESIZE => "resize",
        B_ALLOC_INDEX => "allocate in",
        B_ALLOC_REF => "allocate in",
        B_ALLOC_SLICE => "allocate in",
        B_REALLOC_SLICE => "allocate in",
        _ => "",
    }
}
