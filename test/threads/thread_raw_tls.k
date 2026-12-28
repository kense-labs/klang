// Foreign workers enter through raw callbacks and own their data stacks.
// The only shared mutable data is the explicitly allocated atomic counter.
import ffi;

export raw "k_test_tls_worker" fn tls_worker(counter: u64) {
    var local: i64[>..] = [];
    for i in 0..256 { local.push(i); }
    assert(local[255] == 255);
    ffi::atomic_add_i64(counter, local.len);
}

fn main() {
    let counter = ffi::alloc(8);
    assert(counter != 0);
    defer ffi::free(counter);
    ffi::atomic_store_i64(counter, 0);
    let worker = c_fn_ptr(tls_worker);
    let a = ffi::thread_spawn_raw(worker, counter);
    let b = ffi::thread_spawn_raw(worker, counter);
    assert(a != 0 && b != 0);
    ffi::thread_join_raw(a);
    ffi::thread_join_raw(b);
    print(ffi::atomic_load_i64(counter));
}
