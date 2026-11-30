// Imported C header ABI fixture: verifies compile-time layout parity via
// c_headers = ["pkg_header_abi.h"] alongside runtime calls with padded structs,
// nested arrays, out-references, mutable/const slices, and owned C handles (§9.6).
struct Record {
    tag: u8,
    pad,
    count: i32,
    weight: f64,
}

struct Nested {
    head: Record,
    flags: i16,
    pad 2,
    values: i32[3],
}

struct AbiHandle {
    token: u64,
}

struct PaddedPtr {
    tag: u8,
    pad,
    ptr: const Record&,
}

struct PaddedSlice {
    tag: u8,
    pad,
    view: const u8[:],
}

extern fn abi_make_record(tag: u8, count: i32, weight: f64) -> Record;
extern fn abi_check_nested(n: Nested, out_sum: i64&) -> i32;
extern fn abi_check_record_ref(r: const Record&) -> i32;
extern fn abi_transform_slice(label: const u8[:], items: i32[:]) -> i64;
extern fn abi_handle_open(value: i32) -> own AbiHandle;
extern fn abi_handle_read(borrow h: AbiHandle) -> i32;
extern fn abi_handle_close(h: own AbiHandle);
extern fn abi_handle_opened() -> i32;
extern fn abi_handle_closed() -> i32;

async fn use_c_handle(seed: i32) -> own AbiHandle {
    await yield_now();
    return abi_handle_open(seed);
}

fn main() {
    let r = abi_make_record(7, 12, 2.5);
    let n = Nested { head: r, flags: 5, values: [10, 20, 30] };
    var total: i64 = 0;
    let ok = abi_check_nested(n, total);
    print("nested ", ok, " ", total);

    let pp = PaddedPtr { tag: 3, ptr: r };
    let ps = PaddedSlice { tag: 4, view: "wasi" };
    print("ptr ", pp.tag, " ", abi_check_record_ref(pp.ptr), " ", ps.tag, " ", ps.view.len);

    var nums: i32[3] = [3, 4, 5];
    let acc = abi_transform_slice("abi", nums[..]);
    print("slice ", acc, " ", nums[0], " ", nums[1], " ", nums[2]);

    let h = use_c_handle(99).join();
    print("handle ", abi_handle_read(h), " ", abi_handle_opened(), " ", abi_handle_closed());
    abi_handle_close(h);
    print("closed ", abi_handle_opened(), " ", abi_handle_closed());
}
