import host_hooks from "../../src/k";
import ffi;

export raw "check_hook_input" fn input(data: const u8&, n: i64) -> i64 {
    if n == 0 { return 17; }
    assert(n == 2 && data == 23);
    return 19;
}

export raw "check_hook_copy" fn copy_byte(dst: u8&, n: i64) {
    assert(n == 2);
    dst = 31;
}

export raw "check_hook_read" fn read_into(dst: u8&, n: i64) -> i64 {
    assert(n == 2);
    dst = 37;
    return 1;
}

fn main() {
    let table = ffi::alloc(33 * 8);
    assert(table != 0);
    ffi::store_u64(table + 104, c_fn_ptr(input));
    ffi::store_u64(table + 24, c_fn_ptr(copy_byte));
    ffi::store_u64(table + 224, c_fn_ptr(read_into));
    var bytes: u8[4] = [7, 23, 41, 53];
    assert(klang_sh_host_runtime_file("") == 0);
    hh_bind(table);
    assert(klang_sh_host_runtime_file("") == 17);
    assert(klang_sh_host_runtime_file(bytes[1..3]) == 19);
    klang_sh_host_reply_copy(bytes[0..0]);
    klang_sh_host_reply_copy(bytes[1..3]);
    assert(bytes[1] == 31);
    assert(hh_dap_proc_read_stdout(bytes[0..0]) == 0);
    assert(hh_dap_proc_read_stdout(bytes[1..3]) == 1);
    assert(bytes[0] == 7 && bytes[1] == 37 && bytes[2] == 41 && bytes[3] == 53);
    hh_bind(0);
    ffi::free(table);
    print("host hooks ok");
}
