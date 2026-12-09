// Builtins taking integer or slice arguments must dereference plain references
// passed by reference (e.g. `i64&`, `u8&`, `T[:]&`) in both typecheck and C codegen.

fn use_ref_args(n: i64&, drop: i64&, fill: u8&) -> i64 {
    var bytes: u8[>..] = [];
    bytes.resize(n, fill);
    let checked = bytes.check_length(n);
    var scratch: u8[>..] = [];
    var grown: u8[>..] = [];
    grown.resize(n, scratch.push(7));
    bytes.pop_n(drop);
    return checked + bytes.len + bytes[0] + grown[0];
}

fn use_pool_refs(idx: i64&, n1: i64&, n2: i64&) -> i64 {
    reusable var slots: i64[>..] = [];
    let _ = slots.alloc_index(10);
    let _ = slots.alloc_index(20);
    slots.free(idx);
    let reused = slots.alloc_index(30);

    reusable[] var runs: i64[>..] = [];
    var s = runs.alloc_slice(n1);
    let sr: i64[:]& .= s;
    s = runs.realloc_slice(sr, n2);
    let sr2: i64[:]& .= s;
    let pos = runs.range_index(sr2);
    var copy_dst: i64[2] = [0; 2];
    copy_dst[..].move_from(sr2);
    runs.free_slice(sr2);
    return reused + pos + copy_dst.len;
}

fn main() {
    var n: i64 = 5;
    var drop: i64 = 2;
    var fill: u8 = 9;
    let r1 = use_ref_args(n, drop, fill);

    var idx: i64 = 1;
    var n1: i64 = 1;
    var n2: i64 = 2;
    let r2 = use_pool_refs(idx, n1, n2);

    print(r1, " ", r2, "\n");
}
